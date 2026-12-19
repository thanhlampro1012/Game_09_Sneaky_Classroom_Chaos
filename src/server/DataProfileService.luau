--!strict
-- src/server/DataProfileService.luau
-- Lưu trữ tiến trình người chơi bằng DataStoreService có bọc pcall, retry, gộp tiến trình không mất xu khi đang tải và BindToClose an toàn

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local GameTypes = require(Shared:WaitForChild("GameTypes"))

type PlayerSavedProfile = GameTypes.PlayerSavedProfile
type LoadState = "none" | "loading" | "loaded" | "failed"

local STORE_NAME = "SneakyClassroomProfile_v1"
local INITIAL_COINS = 50
local MAX_DATASTORE_RETRIES = 2

local VALID_UPGRADES: { [string]: boolean } = {}
for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
	VALID_UPGRADES[upg.id] = true
end

local DataProfileService = {}

local profiles: { [number]: PlayerSavedProfile } = {}
local loadStateByUser: { [number]: LoadState } = {}
local pendingCoinDeltaByUser: { [number]: number } = {}
local dataStore: DataStore? = nil

local okStore, storeResult = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)
if okStore then
	dataStore = storeResult
end

local function createDefaultProfile(): PlayerSavedProfile
	return {
		PrankCoins = INITIAL_COINS,
		TotalScore = 0,
		FriendsFramed = 0,
		TeacherCatches = 0,
		HallwaySaves = 0,
		OwnedUpgrades = {},
	}
end

local function sanitizeProfile(raw: unknown): PlayerSavedProfile
	local clean = createDefaultProfile()
	if type(raw) ~= "table" then
		return clean
	end
	local tbl = raw :: { [string]: unknown }

	local function safeNonNegInt(v: unknown, fallback: number): number
		if type(v) == "number" and v == v and math.abs(v) ~= math.huge then
			return math.max(0, math.floor(v))
		end
		return fallback
	end

	clean.PrankCoins = safeNonNegInt(tbl.PrankCoins, INITIAL_COINS)
	clean.TotalScore = safeNonNegInt(tbl.TotalScore, 0)
	clean.FriendsFramed = safeNonNegInt(tbl.FriendsFramed, 0)
	clean.TeacherCatches = safeNonNegInt(tbl.TeacherCatches, 0)
	clean.HallwaySaves = safeNonNegInt(tbl.HallwaySaves, 0)

	if type(tbl.OwnedUpgrades) == "table" then
		for k, v in pairs(tbl.OwnedUpgrades :: { [unknown]: unknown }) do
			if type(k) == "string" and #k <= 48 and VALID_UPGRADES[k] == true and v == true then
				clean.OwnedUpgrades[k] = true
			end
		end
	end

	return clean
end

local function cloneProfile(src: PlayerSavedProfile): PlayerSavedProfile
	local upgradesCopy: { [string]: boolean } = {}
	for k, v in pairs(src.OwnedUpgrades) do
		if v == true then
			upgradesCopy[k] = true
		end
	end
	return {
		PrankCoins = src.PrankCoins,
		TotalScore = src.TotalScore,
		FriendsFramed = src.FriendsFramed,
		TeacherCatches = src.TeacherCatches,
		HallwaySaves = src.HallwaySaves,
		OwnedUpgrades = upgradesCopy,
	}
end

local function ensureSessionProfile(userId: number): PlayerSavedProfile
	local existing = profiles[userId]
	if existing then
		return existing
	end
	local created = createDefaultProfile()
	profiles[userId] = created
	if loadStateByUser[userId] == nil then
		loadStateByUser[userId] = "none"
	end
	return created
end

local function ensureLeaderstats(player: Player): (IntValue?, IntValue?)
	if player.Parent == nil then
		return nil, nil
	end
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
		ls = folder
	end
	local coinsVal = ls:FindFirstChild("Xu Quậy")
	if not coinsVal then
		local iv = Instance.new("IntValue")
		iv.Name = "Xu Quậy"
		iv.Value = INITIAL_COINS
		iv.Parent = ls
		coinsVal = iv
	end
	local framedVal = ls:FindFirstChild("Đổ Tội")
	if not framedVal then
		local iv = Instance.new("IntValue")
		iv.Name = "Đổ Tội"
		iv.Value = 0
		iv.Parent = ls
		framedVal = iv
	end
	local cOut = if coinsVal and coinsVal:IsA("IntValue") then coinsVal else nil
	local fOut = if framedVal and framedVal:IsA("IntValue") then framedVal else nil
	return cOut, fOut
end

function DataProfileService.syncLeaderstats(player: Player)
	local prof = profiles[player.UserId]
	if not prof or player.Parent == nil then
		return
	end
	local coinsVal, framedVal = ensureLeaderstats(player)
	if coinsVal then
		coinsVal.Value = prof.PrankCoins
	end
	if framedVal then
		framedVal.Value = prof.FriendsFramed
	end
end

function DataProfileService.loadProfile(player: Player): PlayerSavedProfile
	local userId = player.UserId
	local sessionProfile = ensureSessionProfile(userId)
	DataProfileService.syncLeaderstats(player)

	local st = loadStateByUser[userId]
	if st == "loaded" or st == "loading" then
		return sessionProfile
	end

	if not dataStore or userId <= 0 then
		loadStateByUser[userId] = "failed"
		return sessionProfile
	end

	loadStateByUser[userId] = "loading"
	pendingCoinDeltaByUser[userId] = 0

	local loaded: unknown = nil
	local loadOk = false

	for attempt = 1, MAX_DATASTORE_RETRIES do
		local ok, res = pcall(function()
			return (dataStore :: DataStore):GetAsync("u_" .. tostring(userId))
		end)
		if ok then
			loaded = res
			loadOk = true
			break
		end
		if attempt < MAX_DATASTORE_RETRIES then
			task.wait(0.35 * attempt)
		end
	end

	if player.Parent == nil then
		profiles[userId] = nil
		loadStateByUser[userId] = nil
		pendingCoinDeltaByUser[userId] = nil
		return sessionProfile
	end

	if not loadOk then
		loadStateByUser[userId] = "failed"
		pendingCoinDeltaByUser[userId] = nil
		return sessionProfile
	end

	local diskProfile = sanitizeProfile(loaded)
	local cur = profiles[userId]
	local deltaCoins = pendingCoinDeltaByUser[userId] or 0
	pendingCoinDeltaByUser[userId] = nil

	if cur then
		diskProfile.PrankCoins = math.max(0, diskProfile.PrankCoins + deltaCoins)
		diskProfile.TotalScore += cur.TotalScore
		diskProfile.FriendsFramed += cur.FriendsFramed
		diskProfile.TeacherCatches += cur.TeacherCatches
		diskProfile.HallwaySaves += cur.HallwaySaves
		for uk, uv in pairs(cur.OwnedUpgrades) do
			if uv == true and VALID_UPGRADES[uk] == true then
				diskProfile.OwnedUpgrades[uk] = true
			end
		end
	end

	profiles[userId] = diskProfile
	loadStateByUser[userId] = "loaded"
	DataProfileService.syncLeaderstats(player)
	return diskProfile
end

-- Luôn non-yielding & trả đúng bảng phiên duy nhất (không bao giờ đánh rơi Xu kiếm được trong lúc GetAsync đang chạy)
function DataProfileService.getProfile(player: Player): PlayerSavedProfile
	local userId = player.UserId
	local prof = ensureSessionProfile(userId)
	if loadStateByUser[userId] == "none" and player.Parent ~= nil then
		task.spawn(DataProfileService.loadProfile, player)
	end
	return prof
end

function DataProfileService.addCoins(player: Player, delta: number, hasDoublePass: boolean)
	if delta <= 0 or delta ~= delta or math.abs(delta) == math.huge then
		return
	end
	local p = DataProfileService.getProfile(player)
	local finalGain = math.floor(if hasDoublePass then delta * 2 else delta)
	p.PrankCoins += finalGain
	if loadStateByUser[player.UserId] == "loading" then
		pendingCoinDeltaByUser[player.UserId] = (pendingCoinDeltaByUser[player.UserId] or 0) + finalGain
	end
	DataProfileService.syncLeaderstats(player)
end

function DataProfileService.spendCoins(player: Player, cost: number): boolean
	if cost <= 0 or cost ~= cost or math.abs(cost) == math.huge then
		return false
	end
	local cleanCost = math.floor(cost)
	local p = DataProfileService.getProfile(player)
	if p.PrankCoins < cleanCost then
		return false
	end
	p.PrankCoins -= cleanCost
	if loadStateByUser[player.UserId] == "loading" then
		pendingCoinDeltaByUser[player.UserId] = (pendingCoinDeltaByUser[player.UserId] or 0) - cleanCost
	end
	DataProfileService.syncLeaderstats(player)
	return true
end

function DataProfileService.saveProfile(player: Player)
	local userId = player.UserId
	local profile = profiles[userId]
	if not profile or not dataStore or userId <= 0 then
		return
	end
	-- Chống ghi đè mất dữ liệu gốc nếu lần GetAsync ban đầu chưa hoàn tất hoặc gặp lỗi mạng
	if loadStateByUser[userId] ~= "loaded" then
		return
	end

	local snapshot = cloneProfile(profile)
	pcall(function()
		(dataStore :: DataStore):UpdateAsync("u_" .. tostring(userId), function(oldRaw: unknown): PlayerSavedProfile
			if type(oldRaw) ~= "table" then
				return snapshot
			end
			local prev = sanitizeProfile(oldRaw)
			local merged = cloneProfile(snapshot)
			merged.TotalScore = math.max(prev.TotalScore, merged.TotalScore)
			merged.FriendsFramed = math.max(prev.FriendsFramed, merged.FriendsFramed)
			merged.TeacherCatches = math.max(prev.TeacherCatches, merged.TeacherCatches)
			merged.HallwaySaves = math.max(prev.HallwaySaves, merged.HallwaySaves)
			for uk, uv in pairs(prev.OwnedUpgrades) do
				if uv == true and VALID_UPGRADES[uk] == true then
					merged.OwnedUpgrades[uk] = true
				end
			end
			return merged
		end)
	end)
end

function DataProfileService.releaseProfile(player: Player)
	DataProfileService.saveProfile(player)
	local uid = player.UserId
	profiles[uid] = nil
	loadStateByUser[uid] = nil
	pendingCoinDeltaByUser[uid] = nil
end

function DataProfileService.init()
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(DataProfileService.loadProfile, player)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(DataProfileService.loadProfile, player)
	end)

	game:BindToClose(function()
		local pending = 0
		for _, player in ipairs(Players:GetPlayers()) do
			if profiles[player.UserId] and loadStateByUser[player.UserId] == "loaded" then
				pending += 1
				task.spawn(function()
					DataProfileService.saveProfile(player)
					pending -= 1
				end)
			end
		end
		local maxWait = if RunService:IsStudio() then 1.5 else 6.0
		local elapsed = 0.0
		while pending > 0 and elapsed < maxWait do
			task.wait(0.1)
			elapsed += 0.1
		end
	end)
end

return table.freeze(DataProfileService)
