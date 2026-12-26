--!strict
-- tests/run.luau · Unit test bố cục HUD thuần cho Game 09 (chạy: lune run tests/run.luau)

local HudLayout = require("../src/client/HudLayout")
local ReceiptRecovery = require("../src/shared/ReceiptRecovery")

local passed = 0
local failed = 0
local failures: { string } = {}

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		table.insert(failures, name .. " -> " .. tostring(err))
	end
end

local function expect(cond: boolean, msg: string)
	if not cond then
		error(msg, 2)
	end
end

local SIZES = {
	{ 320, 568 },
	{ 360, 740 },
	{ 392, 844 },
	{ 844, 390 },
	{ 740, 360 },
	{ 768, 1024 },
	{ 1024, 768 },
	{ 1366, 768 },
	{ 1920, 1080 },
}
local INSETS = { 0, 36, 58 }

local function inside(r: HudLayout.Rect, x0: number, y0: number, w: number, h: number): boolean
	return r.x >= x0 and r.y >= y0 and r.x + r.w <= w and r.y + r.h <= h
end

test("HudLayout: panel chinh nam gon trong man hinh (9 co x touch x 3 inset)", function()
	for _, sz in ipairs(SIZES) do
		for _, touch in ipairs({ true, false }) do
			for _, inset in ipairs(INSETS) do
				local w, h = sz[1], sz[2]
				local L = HudLayout.compute(w, h, touch, inset)
				local tag = string.format("%dx%d touch=%s inset=%d", w, h, tostring(touch), inset)
				expect(L.topBar.y >= inset, tag .. " topBar de Roblox topbar")
				for _, r in ipairs({ L.topBar, L.warningBanner, L.toast, L.actionCluster }) do
					expect(inside(r, 0, inset, w, h), tag .. string.format(" panel tran (%d,%d,%d,%d)", r.x, r.y, r.w, r.h))
				end
				expect(L.actionCluster.w <= 388, tag .. " actionCluster > 388px")
			end
		end
	end
end)

test("HudLayout: topButtons du 2 nut >= 44px, gon trong topBar va khong chong nhau", function()
	for _, sz in ipairs(SIZES) do
		for _, touch in ipairs({ true, false }) do
			for _, inset in ipairs(INSETS) do
				local w, h = sz[1], sz[2]
				local L = HudLayout.compute(w, h, touch, inset)
				local tag = string.format("%dx%d touch=%s inset=%d", w, h, tostring(touch), inset)
				expect(#L.topButtons == 2, tag .. " phai co dung 2 topButtons")
				for i, b in ipairs(L.topButtons) do
					expect(b.w >= 44 and b.h >= 44, tag .. " nut topBar < 44px")
					expect(inside(b, 0, 0, L.topBar.w, L.topBar.h), tag .. " nut topBar tran khung")
					for j = i + 1, #L.topButtons do
						expect(not HudLayout.overlaps(b, L.topButtons[j]), tag .. " topButtons chong nhau")
					end
				end
			end
		end
	end
end)

test("HudLayout: stack HUD chinh khong chong lan nhau", function()
	for _, sz in ipairs(SIZES) do
		for _, touch in ipairs({ true, false }) do
			for _, inset in ipairs(INSETS) do
				local w, h = sz[1], sz[2]
				local L = HudLayout.compute(w, h, touch, inset)
				local tag = string.format("%dx%d touch=%s inset=%d", w, h, tostring(touch), inset)
				local stack = { L.topBar, L.warningBanner, L.toast, L.actionCluster }
				for i = 1, #stack do
					for j = i + 1, #stack do
						expect(not HudLayout.overlaps(stack[i], stack[j]), tag .. string.format(" stack[%d] de stack[%d]", i, j))
					end
				end
			end
		end
	end
end)

test("HudLayout: 4 modal nam gon trong [0..vw, insetTop..vh] va cao >= 180px", function()
	for _, sz in ipairs(SIZES) do
		for _, touch in ipairs({ true, false }) do
			for _, inset in ipairs(INSETS) do
				local w, h = sz[1], sz[2]
				local L = HudLayout.compute(w, h, touch, inset)
				local tag = string.format("%dx%d touch=%s inset=%d", w, h, tostring(touch), inset)
				for _, m in ipairs({ L.shopModal, L.settingsModal, L.summaryCard, L.titleCard }) do
					expect(inside(m, 0, inset, w, h), tag .. string.format(" modal tran (%d,%d,%d,%d)", m.x, m.y, m.w, m.h))
					expect(m.h >= 180, tag .. string.format(" modal qua thap (%d)", m.h))
				end
			end
		end
	end
end)

test("HudLayout: nguong chuyen bo cuc narrow (392x844 vs 844x390 vs 1366x768)", function()
	local m = HudLayout.compute(392, 844, true, 0)
	expect(m.narrow, "392x844 phai narrow")
	local land = HudLayout.compute(844, 390, true, 0)
	expect(not land.narrow, "844x390 khong narrow")
	local pc = HudLayout.compute(1366, 768, false, 0)
	expect(not pc.narrow, "1366x768 khong narrow")
end)

test("ReceiptRecovery: ngat sau commitReceipt truoc hieu ung -> rejoin phuc hoi dung 1 lan +75 xu", function()
	local state: ReceiptRecovery.RecoveryState = {
		coins = 120,
		processedReceipts = {},
		pendingReceipts = {},
	}
	local committed, isFresh = ReceiptRecovery.commit(state, "p_crash_1", "row_hotpot_bomb", function()
		return true
	end)
	expect(committed and isFresh, "commit dau tien phai thanh cong va fresh")
	expect(state.pendingReceipts["p_crash_1"] == "row_hotpot_bomb", "phai luu pendingReceipts")

	-- Gia lap server crash truoc khi chay hieu ung -> nguoi choi rejoin -> reconcilePendingOnLoad
	local count, refund = ReceiptRecovery.reconcilePendingOnLoad(state, function()
		return true
	end)
	expect(count == 1 and refund == 75 and state.coins == 195, "rejoin phai bu dung 1 lan +75 xu")
	expect(state.pendingReceipts["p_crash_1"] == nil, "da xoa pending sau phuc hoi")

	-- Rejoin them lan nua hoac replay cung receipt khong bu lan 2
	local count2, refund2 = ReceiptRecovery.reconcilePendingOnLoad(state, function()
		return true
	end)
	local committed2, isFresh2 = ReceiptRecovery.commit(state, "p_crash_1", "row_hotpot_bomb", function()
		return true
	end)
	expect(count2 == 0 and refund2 == 0 and committed2 and not isFresh2 and state.coins == 195, "khong duoc bu hoac cap thuong lan 2")
end)

test("ReceiptRecovery: hieu ung thanh cong chi xoa pending (0 xu bu); that bai chi bu 75 xu khi luu ben vung", function()
	local state: ReceiptRecovery.RecoveryState = {
		coins = 50,
		processedReceipts = {},
		pendingReceipts = {},
	}
	ReceiptRecovery.commit(state, "p_ok", "teacher_ticket", function()
		return true
	end)
	local rOk = ReceiptRecovery.completeOrRefund(state, "p_ok", true, function()
		return true
	end)
	expect(rOk.outcome == "effect" and rOk.refundedCoins == 0 and state.coins == 50, "hieu ung thanh cong khong cong bu 75 xu")
	expect(state.pendingReceipts["p_ok"] == nil, "da xoa pending sau hieu ung")

	-- Hieu ung loi + luu that bai -> giu pending, khong mat xu; lan rejoin sau luu thanh cong se bu dung 75 xu
	ReceiptRecovery.commit(state, "p_fail", "row_hotpot_bomb", function()
		return true
	end)
	local rFailUnsaved = ReceiptRecovery.completeOrRefund(state, "p_fail", false, function()
		return false
	end)
	expect(rFailUnsaved.saved == false and state.coins == 50 and state.pendingReceipts["p_fail"] == "row_hotpot_bomb", "luu loi giu pending cho rejoin")

	local recCount, recRefund = ReceiptRecovery.reconcilePendingOnLoad(state, function()
		return true
	end)
	expect(recCount == 1 and recRefund == 75 and state.coins == 125, "rejoin phuc hoi dung 75 xu va giu ben vung")
end)

print(string.format("Luau tests: %d passed, %d failed", passed, failed))
for _, f in ipairs(failures) do
	print("  FAIL " .. f)
end
if failed > 0 then
	error(string.format("%d test that bai", failed))
end
