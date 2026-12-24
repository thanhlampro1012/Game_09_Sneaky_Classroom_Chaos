--!strict
-- src/server/SecurityGuard.luau
-- Lớp bảo mật chống Exploit, NaN/Inf, gói tin giả mạo và Bộ giới hạn tốc độ trượt (Sliding-Window Rate Limiter) chống DoS trên Server

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MonetizationConfig = require(Shared:WaitForChild("MonetizationConfig"))

local SecurityGuard = {}

local MAX_STRING_LEN = 48

local lastEventTimeByPlayer: { [string]: number } = {}
local slidingTimestampsByKey: { [string]: { number } } = {}

local VALID_HALLWAY_ACTIONS: { [string]: boolean } = {
	toss_chalk = true,
	throw_banana = true,
	beg_pardon = true,
}

local VALID_UPGRADE_IDS: { [string]: boolean } = {}
for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
	VALID_UPGRADE_IDS[upg.id] = true
end

local VALID_DESK_SKIN_IDS: { [string]: boolean } = {}
for _, skin in ipairs(GameConfig.DESK_SKINS) do
	VALID_DESK_SKIN_IDS[skin.id] = true
end

local VALID_EMOTE_IDS: { [string]: boolean } = {}
for _, em in ipairs(GameConfig.CLASSROOM_EMOTES) do
	VALID_EMOTE_IDS[em.id] = true
end

function SecurityGuard.isFiniteNumber(val: unknown): boolean
	if type(val) ~= "number" then
		return false
	end
	local n = val :: number
	return n == n and math.abs(n) ~= math.huge
end

function SecurityGuard.isSafeShortString(raw: unknown, maxLen: number?): boolean
	if type(raw) ~= "string" then
		return false
	end
	local limit = maxLen or MAX_STRING_LEN
	local s = raw :: string
	return #s > 0 and #s <= limit
end

-- Bộ giới hạn tốc độ trượt 1 giây (Sliding Window) + hồi chiêu tối thiểu giữa 2 gói tin
function SecurityGuard.checkRateLimit(player: Player, channel: string, minCooldownSec: number, maxPerSec: number): boolean
	local now = os.clock()
	local key = tostring(player.UserId) .. ":" .. channel

	local prev = lastEventTimeByPlayer[key]
	if prev and (now - prev) < minCooldownSec then
		return false
	end

	local timestamps = slidingTimestampsByKey[key]
	if not timestamps then
		timestamps = {}
		slidingTimestampsByKey[key] = timestamps
	end

	-- Loại bỏ các dấu thời gian cũ hơn cửa sổ trượt 1.0 giây
	local writeIdx = 1
	for readIdx = 1, #timestamps do
		if (now - timestamps[readIdx]) < 1.0 then
			timestamps[writeIdx] = timestamps[readIdx]
			writeIdx += 1
		end
	end
	for clearIdx = #timestamps, writeIdx, -1 do
		table.remove(timestamps, clearIdx)
	end

	if #timestamps >= maxPerSec then
		return false
	end

	table.insert(timestamps, now)
	lastEventTimeByPlayer[key] = now
	return true
end

function SecurityGuard.isValidPrankId(raw: unknown): boolean
	if not SecurityGuard.isSafeShortString(raw, MAX_STRING_LEN) then
		return false
	end
	return GameConfig.PRANK_ACTIONS[raw :: string] ~= nil
end

function SecurityGuard.isValidDeskIndex(raw: unknown): boolean
	if not SecurityGuard.isFiniteNumber(raw) then
		return false
	end
	local idx = math.floor(raw :: number)
	return idx == (raw :: number) and idx >= 1 and idx <= GameConfig.DESK_TOTAL
end

-- Cho phép 0 (Lệnh quay đầu quét cả lớp) hoặc 1..16 (Chỉ điểm đích danh bàn vi phạm)
function SecurityGuard.isValidTeacherInspectTarget(raw: unknown): boolean
	if not SecurityGuard.isFiniteNumber(raw) then
		return false
	end
	local idx = math.floor(raw :: number)
	return idx == (raw :: number) and idx >= 0 and idx <= GameConfig.DESK_TOTAL
end

function SecurityGuard.isValidHallwayAction(raw: unknown): boolean
	if not SecurityGuard.isSafeShortString(raw, MAX_STRING_LEN) then
		return false
	end
	return VALID_HALLWAY_ACTIONS[raw :: string] == true
end

function SecurityGuard.isValidUpgradeId(raw: unknown): boolean
	if not SecurityGuard.isSafeShortString(raw, MAX_STRING_LEN) then
		return false
	end
	return VALID_UPGRADE_IDS[raw :: string] == true
end

-- Xác thực chặt lệnh trên kênh ShopUpgradeEvent: nâng cấp F2P, skin bàn học (`skin:<id>`) hoặc lưu cài đặt (`pref:<key>:<0|1>`)
function SecurityGuard.isValidShopOrPrefCommand(raw: unknown): boolean
	if not SecurityGuard.isSafeShortString(raw, MAX_STRING_LEN) then
		return false
	end
	local cmd = raw :: string
	if VALID_UPGRADE_IDS[cmd] == true then
		return true
	end
	if string.sub(cmd, 1, 5) == "skin:" then
		local skinId = string.sub(cmd, 6)
		return VALID_DESK_SKIN_IDS[skinId] == true
	end
	if string.sub(cmd, 1, 6) == "emote:" then
		local emoteId = string.sub(cmd, 7)
		return VALID_EMOTE_IDS[emoteId] == true
	end
	if string.sub(cmd, 1, 5) == "pref:" then
		local rest = string.sub(cmd, 6)
		local colonPos = string.find(rest, ":", 1, true)
		if not colonPos then
			return false
		end
		local prefKey = string.sub(rest, 1, colonPos - 1)
		local prefVal = string.sub(rest, colonPos + 1)
		return GameConfig.CLIENT_PREF_KEYS[prefKey] == true and (prefVal == "0" or prefVal == "1")
	end
	return false
end

function SecurityGuard.isValidMonetizationRequest(rawKind: unknown, rawKey: unknown): boolean
	if not SecurityGuard.isSafeShortString(rawKind, MAX_STRING_LEN) or not SecurityGuard.isSafeShortString(rawKey, MAX_STRING_LEN) then
		return false
	end
	local kind = rawKind :: string
	local key = rawKey :: string
	if kind == "gamepass" then
		return MonetizationConfig.GAMEPASSES[key] ~= nil
	elseif kind == "devproduct" then
		return MonetizationConfig.DEV_PRODUCTS[key] ~= nil
	end
	return false
end

function SecurityGuard.cleanupPlayer(player: Player)
	local prefix = tostring(player.UserId) .. ":"
	for k, _ in pairs(lastEventTimeByPlayer) do
		if string.sub(k, 1, #prefix) == prefix then
			lastEventTimeByPlayer[k] = nil
		end
	end
	for k, _ in pairs(slidingTimestampsByKey) do
		if string.sub(k, 1, #prefix) == prefix then
			slidingTimestampsByKey[k] = nil
		end
	end
end

return table.freeze(SecurityGuard)
