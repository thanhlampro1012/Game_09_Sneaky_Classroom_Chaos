--!strict
-- Chính sách theo dõi và phục hồi biên lai đang xử lý thuần cho Game 09 (dùng chung cho server và unit test Lune).

local ReceiptRecovery = {}

ReceiptRecovery.REFUND_COINS = 75
ReceiptRecovery.MAX_PENDING = 20

export type RecoveryState = {
	coins: number,
	processedReceipts: { [string]: boolean },
	pendingReceipts: { [string]: string },
}

export type ResolutionResult = {
	outcome: "effect" | "refunded" | "noop",
	refundedCoins: number,
	saved: boolean,
}

-- Lọc dữ liệu PendingReceipts đọc từ DataStore để chống key/value bẩn hoặc phình to.
function ReceiptRecovery.sanitizePending(raw: unknown): { [string]: string }
	local out: { [string]: string } = {}
	if type(raw) ~= "table" then
		return out
	end
	local count = 0
	for k, v in pairs(raw :: { [unknown]: unknown }) do
		if count >= ReceiptRecovery.MAX_PENDING then
			break
		end
		if type(k) == "string" and #k > 0 and #k <= 128 and type(v) == "string" and #v > 0 and #v <= 64 then
			out[k] = v
			count += 1
		end
	end
	return out
end

-- Ghi đồng thời biên lai đã nhận và trạng thái chờ thực thi hiệu ứng (commit nguyên tử).
function ReceiptRecovery.commit(
	state: RecoveryState,
	purchaseId: string,
	productKey: string,
	persistFn: () -> boolean
): (boolean, boolean)
	if purchaseId == "" or productKey == "" then
		return false, false
	end
	if state.processedReceipts[purchaseId] == true then
		return true, false
	end
	state.processedReceipts[purchaseId] = true
	state.pendingReceipts[purchaseId] = productKey
	if not persistFn() then
		state.processedReceipts[purchaseId] = nil
		state.pendingReceipts[purchaseId] = nil
		return false, false
	end
	return true, true
end

-- Chốt kết quả sau khi chạy hiệu ứng: hiệu ứng OK -> chỉ xóa pending; thất bại -> hoàn đúng 75 xu 1 lần + lưu bền vững.
function ReceiptRecovery.completeOrRefund(
	state: RecoveryState,
	purchaseId: string,
	effectApplied: boolean,
	persistFn: () -> boolean
): ResolutionResult
	local pendingKey = state.pendingReceipts[purchaseId]
	if pendingKey == nil then
		return { outcome = "noop", refundedCoins = 0, saved = true }
	end
	state.pendingReceipts[purchaseId] = nil
	if effectApplied then
		local ok = persistFn()
		if not ok then
			-- Đã áp dụng hiệu ứng thành công trên phiên hiện tại -> vẫn giữ xóa pending trong bộ nhớ để lần save sau đồng bộ, không hoàn xu trùng.
			return { outcome = "effect", refundedCoins = 0, saved = false }
		end
		return { outcome = "effect", refundedCoins = 0, saved = true }
	end
	-- Hiệu ứng thất bại: bù đúng REFUND_COINS một lần duy nhất; nếu lưu lỗi thì khôi phục pending để rejoin bù lại đúng 1 lần.
	state.coins += ReceiptRecovery.REFUND_COINS
	local ok = persistFn()
	if not ok then
		state.coins = math.max(0, state.coins - ReceiptRecovery.REFUND_COINS)
		state.pendingReceipts[purchaseId] = pendingKey
		return { outcome = "refunded", refundedCoins = 0, saved = false }
	end
	return { outcome = "refunded", refundedCoins = ReceiptRecovery.REFUND_COINS, saved = true }
end

-- Phục hồi mọi biên lai còn treo từ phiên trước bị ngắt (server crash sau commitReceipt) đúng 1 lần khi rejoin.
function ReceiptRecovery.reconcilePendingOnLoad(state: RecoveryState, persistFn: () -> boolean): (number, number)
	local keys: { string } = {}
	for rid in pairs(state.pendingReceipts) do
		table.insert(keys, rid)
	end
	if #keys == 0 then
		return 0, 0
	end
	table.sort(keys)
	local backup: { [string]: string } = {}
	for _, rid in ipairs(keys) do
		backup[rid] = state.pendingReceipts[rid]
		state.pendingReceipts[rid] = nil
	end
	local totalRefund = #keys * ReceiptRecovery.REFUND_COINS
	state.coins += totalRefund
	if not persistFn() then
		state.coins = math.max(0, state.coins - totalRefund)
		for rid, pkey in pairs(backup) do
			state.pendingReceipts[rid] = pkey
		end
		return 0, 0
	end
	return #keys, totalRefund
end

return ReceiptRecovery
