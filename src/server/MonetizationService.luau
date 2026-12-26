--!strict
-- src/server/MonetizationService.luau
-- Xử lý Gamepass (cache non-yielding), Developer Products (chống trùng PurchaseId), chế độ test Studio và Chốt chặn chống mua phí Robux

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameTypes = require(Shared:WaitForChild("GameTypes"))
local MonetizationConfig = require(Shared:WaitForChild("MonetizationConfig"))
local ReceiptRecovery = require(Shared:WaitForChild("ReceiptRecovery"))
local DataProfileService = require(script.Parent:WaitForChild("DataProfileService"))

type ReceiptInfo = GameTypes.ReceiptInfo

export type PurchaseCallbacks = {
	isPlayerInHallway: (player: Player) -> boolean,
	isAlreadyTeacherOrQueuedFirst: (player: Player) -> boolean,
	canSpawnOpponentHotpotBomb: (player: Player) -> boolean,
	grantTeacherTicket: (player: Player) -> (),
	spawnRowHotpotBomb: (player: Player) -> boolean,
	grantHallwayPardon: (player: Player) -> (),
	refundFailedDevProduct: (player: Player, coins: number, reasonMsg: string) -> (),
	onGamepassUnlocked: (player: Player, passKey: string) -> (),
	notifyPlayer: (player: Player, msg: string) -> (),
}

local MonetizationService = {}

local ownedPassesCache: { [string]: boolean } = {}
local processedReceiptIds: { [string]: boolean } = {}
local processedReceiptOrder: { string } = {}
local receiptBusy: { [number]: boolean } = {}
local MAX_RECEIPT_CACHE = 500
local callbacksRef: PurchaseCallbacks? = nil

local function cacheKey(userId: number, passKey: string): string
	return tostring(userId) .. ":" .. passKey
end

local function recordProcessedReceipt(purchaseId: string)
	if processedReceiptIds[purchaseId] then
		return
	end
	processedReceiptIds[purchaseId] = true
	table.insert(processedReceiptOrder, purchaseId)
	if #processedReceiptOrder > MAX_RECEIPT_CACHE then
		local oldest = table.remove(processedReceiptOrder, 1)
		if oldest then
			processedReceiptIds[oldest] = nil
		end
	end
end

-- Tải trước quyền sở hữu Gamepass bất đồng bộ khi người chơi vào phòng để hasGamepass luôn O(1) không yield Heartbeat
function MonetizationService.preloadPlayerPasses(player: Player)
	local userId = player.UserId
	for passKey, item in pairs(MonetizationConfig.GAMEPASSES) do
		local ck = cacheKey(userId, passKey)
		if ownedPassesCache[ck] == nil then
			if item.assetId <= 0 then
				ownedPassesCache[ck] = false
			else
				task.spawn(function()
					local ok = false
					local owns = false
					for attempt = 1, 3 do
						local callOk, callRes = pcall(function()
							return MarketplaceService:UserOwnsGamePassAsync(userId, item.assetId)
						end)
						if callOk then
							ok = true
							owns = (callRes == true)
							break
						end
						if attempt < 3 then
							task.wait(0.5 * attempt)
						end
					end
					if player.Parent ~= nil and ok then
						ownedPassesCache[ck] = owns
						-- Nếu chủ VIP Cuối Lớp vừa vào phòng và kết quả API về sau lúc xếp bàn đầu, tự dời lên bàn VIP cuối lớp
						if owns and passKey == "vip_backrow" and callbacksRef then
							callbacksRef.onGamepassUnlocked(player, passKey)
						end
					end
				end)
			end
		end
	end
end

-- Luôn đọc từ cache bộ nhớ (0 yield, an toàn gọi trong Heartbeat / 16 người chơi)
function MonetizationService.hasGamepass(player: Player, passKey: string): boolean
	local ck = cacheKey(player.UserId, passKey)
	return ownedPassesCache[ck] == true
end

function MonetizationService.getOwnedGamepassesMap(player: Player): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for passKey, _ in pairs(MonetizationConfig.GAMEPASSES) do
		if MonetizationService.hasGamepass(player, passKey) then
			out[passKey] = true
		end
	end
	return out
end

local function executeDevProductEffect(player: Player, productKey: string, fromRealReceipt: boolean): boolean
	local cb = callbacksRef
	if not cb then
		return false
	end

	if productKey == "teacher_ticket" then
		cb.grantTeacherTicket(player)
		cb.notifyPlayer(player, "🎟️ Đã kích hoạt Vé Giám Thị! Bạn sẽ làm Giám Thị ở hiệp kế tiếp!")
		return true
	elseif productKey == "row_hotpot_bomb" then
		local spawned = cb.spawnRowHotpotBomb(player)
		if spawned then
			cb.notifyPlayer(player, "🌶️ Đã thả Nồi Lẩu Siêu Cay sang bàn đối thủ trong lớp!")
			return true
		end
		-- Khi từ biên lai thật, trả false để nhánh ProcessReceipt chốt hoàn đúng +75 Xu + xóa PendingReceipts nguyên tử 1 lần duy nhất
		if fromRealReceipt then
			return false
		end
		return false
	elseif productKey == "instant_hallway_pardon" then
		if cb.isPlayerInHallway(player) then
			cb.grantHallwayPardon(player)
			cb.notifyPlayer(player, "📜 Đã dùng Thẻ Ân Xá! Quay trở lại bàn học ngay lập tức!")
			return true
		end
		-- Đã hết phạt hành lang hoặc đang làm Giám Thị -> trả false để ProcessReceipt chốt hoàn +75 Xu (không nhân VIP) qua resolvePendingReceipt
		return false
	end
	return false
end

function MonetizationService.handleClientPurchaseRequest(player: Player, kind: unknown, itemKey: unknown)
	local cb = callbacksRef
	if not cb or type(kind) ~= "string" or type(itemKey) ~= "string" then
		return
	end

	local isStudioFree = RunService:IsStudio() and MonetizationConfig.DEV_FREE_TEST_IN_STUDIO

	if kind == "gamepass" then
		local passDef = MonetizationConfig.GAMEPASSES[itemKey]
		if not passDef then
			return
		end
		if MonetizationService.hasGamepass(player, itemKey) then
			cb.notifyPlayer(player, "✅ Bạn đã sở hữu " .. passDef.name .. " rồi!")
			return
		end
		if isStudioFree then
			ownedPassesCache[cacheKey(player.UserId, itemKey)] = true
			cb.onGamepassUnlocked(player, itemKey)
			cb.notifyPlayer(player, "🧪 [Studio Free Test] Đã mở khóa " .. passDef.name .. "!")
			return
		end
		if passDef.assetId <= 0 then
			warn("[MonetizationService] Live Gamepass missing assetId:", itemKey)
			cb.notifyPlayer(player, "🚧 Gói này đang được cập nhật trên Roblox Store, vui lòng thử lại sau!")
			return
		end
		pcall(function()
			MarketplaceService:PromptGamePassPurchase(player, passDef.assetId)
		end)
		return
	end

	if kind == "devproduct" then
		local prodDef = MonetizationConfig.DEV_PRODUCTS[itemKey]
		if not prodDef then
			return
		end

		-- CHỐT CHẶN BẢO VỆ NGƯỜI CHƠI CHỐNG MUA PHÍ ROBUX:
		if itemKey == "instant_hallway_pardon" and not cb.isPlayerInHallway(player) then
			cb.notifyPlayer(player, "🛡️ Bạn đang ở trong lớp rồi, không cần dùng Thẻ Ân Xá!")
			return
		end

		if itemKey == "teacher_ticket" and cb.isAlreadyTeacherOrQueuedFirst(player) then
			cb.notifyPlayer(player, "🛡️ Bạn đang làm Giám Thị hoặc đã giữ vị trí số 1 hiệp kế tiếp rồi!")
			return
		end

		if itemKey == "row_hotpot_bomb" and not cb.canSpawnOpponentHotpotBomb(player) then
			cb.notifyPlayer(player, "🛡️ Chưa có đối thủ nào đang ngồi trong lớp để thả Nồi Lẩu Siêu Cay!")
			return
		end

		if isStudioFree then
			executeDevProductEffect(player, itemKey, false)
			return
		end

		if prodDef.assetId <= 0 then
			warn("[MonetizationService] Live DevProduct missing assetId:", itemKey)
			cb.notifyPlayer(player, "🚧 Vật phẩm này đang được cập nhật trên Roblox Store, vui lòng thử lại sau!")
			return
		end

		pcall(function()
			MarketplaceService:PromptProductPurchase(player, prodDef.assetId)
		end)
	end
end

function MonetizationService.reconcilePlayerReceipts(player: Player)
	local cb = callbacksRef
	if not cb or player.Parent == nil then
		return
	end
	local uid = player.UserId
	local waited = 0.0
	while player.Parent ~= nil and DataProfileService.isLoading(player) and waited < 12.0 do
		task.wait(0.25)
		waited += 0.25
	end
	if player.Parent == nil then
		return
	end
	-- Dùng chung khóa receiptBusy[uid] với ProcessReceipt để loại trừ hoàn toàn race condition.
	local busyWait = 0.0
	while player.Parent ~= nil and receiptBusy[uid] and busyWait < 6.0 do
		task.wait(0.1)
		busyWait += 0.1
	end
	if player.Parent == nil or receiptBusy[uid] then
		return
	end
	receiptBusy[uid] = true
	local okRec, recoveredCount, totalRefunded = pcall(function()
		return DataProfileService.reconcilePendingReceipts(player)
	end)
	receiptBusy[uid] = nil
	if okRec and recoveredCount > 0 and totalRefunded > 0 then
		cb.notifyPlayer(
			player,
			string.format("🛡️ Đã khôi phục %d giao dịch bị gián đoạn ở phiên trước (+%d Xu Quậy Phá)!", recoveredCount, totalRefunded)
		)
	end
end

function MonetizationService.cleanupPlayer(player: Player)
	receiptBusy[player.UserId] = nil
	local prefix = tostring(player.UserId) .. ":"
	for k, _ in pairs(ownedPassesCache) do
		if string.sub(k, 1, #prefix) == prefix then
			ownedPassesCache[k] = nil
		end
	end
end

function MonetizationService.init(callbacks: PurchaseCallbacks)
	callbacksRef = callbacks

	if not RunService:IsStudio() then
		local isReady, warnings = MonetizationConfig.validateLiveReadiness()
		if not isReady then
			for _, w in ipairs(warnings) do
				warn("[MonetizationService LIVE CHECK] " .. w)
			end
		end
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, wasPurchased: boolean)
		if not wasPurchased then
			return
		end
		for key, item in pairs(MonetizationConfig.GAMEPASSES) do
			if item.assetId > 0 and item.assetId == passId then
				ownedPassesCache[cacheKey(player.UserId, key)] = true
				callbacks.onGamepassUnlocked(player, key)
				callbacks.notifyPlayer(player, "🎉 Cảm ơn bạn đã mở khóa " .. item.name .. "!")
			end
		end
	end)

	MarketplaceService.ProcessReceipt = function(receiptInfo: ReceiptInfo): Enum.ProductPurchaseDecision
		local purchaseId = receiptInfo.PurchaseId
		local userId = receiptInfo.PlayerId
		local productId = receiptInfo.ProductId
		if type(purchaseId) ~= "string" or type(userId) ~= "number" or type(productId) ~= "number" then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if processedReceiptIds[purchaseId] then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		if receiptBusy[userId] then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		receiptBusy[userId] = true

		local okCall, res = pcall(function(): Enum.ProductPurchaseDecision
			local player = Players:GetPlayerByUserId(userId)
			if not player then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end

			local waited = 0.0
			while player.Parent ~= nil and DataProfileService.isLoading(player) and waited < 12.0 do
				task.wait(0.25)
				waited += 0.25
			end
			if player.Parent == nil or (not DataProfileService.canPersist(player) and not RunService:IsStudio()) then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end

			if DataProfileService.hasProcessedReceipt(player, purchaseId) then
				recordProcessedReceipt(purchaseId)
				return Enum.ProductPurchaseDecision.PurchaseGranted
			end

			for key, item in pairs(MonetizationConfig.DEV_PRODUCTS) do
				if item.assetId > 0 and item.assetId == productId then
					-- Commit biên lai + đánh dấu PendingReceipts nguyên tử trên DataStore TRƯỚC để chống double-grant và phục hồi nếu server sập giữa chừng
					local committed, isFresh = DataProfileService.commitReceipt(player, purchaseId, key)
					if not committed then
						return Enum.ProductPurchaseDecision.NotProcessedYet
					end
					recordProcessedReceipt(purchaseId)
					if isFresh then
						local execOk, granted = pcall(executeDevProductEffect, player, key, true)
						if execOk and granted then
							DataProfileService.resolvePendingReceipt(player, purchaseId, 0)
						else
							if not execOk then
								warn("[MonetizationService] Loi executeDevProductEffect (" .. key .. "): " .. tostring(granted))
							end
							local savedRefund = DataProfileService.resolvePendingReceipt(player, purchaseId, ReceiptRecovery.REFUND_COINS)
							if savedRefund then
								callbacks.notifyPlayer(player, "🛡️ Hiệu ứng tạm bị gián đoạn! Đã hoàn +75 Xu Quậy Phá thay thế!")
							else
								callbacks.notifyPlayer(player, "🛡️ Hiệu ứng tạm bị gián đoạn! Hệ thống sẽ tự cộng bù +75 Xu ngay khi hồ sơ đồng bộ lại!")
							end
						end
					end
					return Enum.ProductPurchaseDecision.PurchaseGranted
				end
			end
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end)

		receiptBusy[userId] = nil
		if not okCall or typeof(res) ~= "EnumItem" then
			warn("[MonetizationService] Loi ngoai le ProcessReceipt: " .. tostring(res))
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		return res :: Enum.ProductPurchaseDecision
	end
end

return table.freeze(MonetizationService)
