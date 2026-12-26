--!strict
-- src/server/DataProfileService.luau
-- Lưu trữ tiến trình người chơi bằng DataStoreService có bọc pcall, retry, gộp tiến trình không mất xu khi đang tải và BindToClose an toàn

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local GameTypes = require(Shared:WaitForChild("GameTypes"))
local ReceiptRecovery = require(Shared:WaitForChild("ReceiptRecovery"))

type PlayerSavedProfile = GameTypes.PlayerSavedProfile
type SessionLock = GameTypes.SessionLock
type LoadState = "none" | "loading" | "loaded" | "failed"

local IS_STUDIO = RunService:IsStudio()
local STORE_NAME = if IS_STUDIO then "SneakyClassroomProfile_STUDIO_v1" else "SneakyClassroomProfile_v1"
local SCHEMA_VERSION = 2
local SESSION_LOCK_TTL_SEC = 300
local MAX_RECEIPTS_FIFO = 80
local INITIAL_COINS = 50
local MAX_DATASTORE_RETRIES = 3
local CURRENT_JOB_ID = if #game.JobId > 0 then game.JobId else HttpService:GenerateGUID(false)

local VALID_UPGRADES: { [string]: boolean } = {}
for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
	VALID_UPGRADES[upg.id] = true
end

local VALID_DESK_SKINS: { [string]: boolean } = {}
for _, skin in ipairs(GameConfig.DESK_SKINS) do
	VALID_DESK_SKINS[skin.id] = true
end

local DataProfileService = {}

local profiles: { [number]: PlayerSavedProfile } = {}
local loadStateByUser: { [number]: LoadState } = {}
local lockOwnedByUser: { [number]: boolean } = {}
local writingByUser: { [number]: boolean } = {}
local closingByUser: { [number]: boolean } = {}
local diskPendingIdsByUser: { [number]: { string } } = {}
local resolvedReceiptsByUser: { [number]: { [string]: boolean? } } = {}
local pendingCoinDeltaByUser: { [number]: number } = {}
local pendingPrefsByUser: { [number]: { [string]: boolean } } = {}
local pendingEquippedSkinByUser: { [number]: string } = {}
local dailyCheckedInSession: { [number]: boolean } = {}
local activeSaves = 0
local dataStore: DataStore? = nil

local okStore, storeResult = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)
if okStore then
	dataStore = storeResult
end

local function createDefaultPrefs(): { [string]: boolean }
	return {
		potatoMode = false,
		disableShadows = false,
		hideDecorProps = false,
		disableParticles = false,
		disableHighlights = false,
		reduceMotion = false,
		sfxEnabled = true,
		bgmEnabled = true,
		showFps = false,
	}
end

local function mergeReceipts(first: { string }, second: { string }): { string }
	local seen: { [string]: boolean } = {}
	local out: { string } = {}
	for _, rid in ipairs(first) do
		if type(rid) == "string" and #rid > 0 and not seen[rid] then
			seen[rid] = true
			table.insert(out, rid)
		end
	end
	for _, rid in ipairs(second) do
		if type(rid) == "string" and #rid > 0 and not seen[rid] then
			seen[rid] = true
			table.insert(out, rid)
		end
	end
	while #out > MAX_RECEIPTS_FIFO do
		table.remove(out, 1)
	end
	return out
end

local function createDefaultProfile(): PlayerSavedProfile
	return {
		SchemaVersion = SCHEMA_VERSION,
		SessionLock = nil,
		ProcessedReceipts = {},
		PendingReceipts = {},
		PrankCoins = INITIAL_COINS,
		TotalScore = 0,
		FriendsFramed = 0,
		TeacherCatches = 0,
		HallwaySaves = 0,
		OwnedUpgrades = {},
		OwnedDeskSkins = { classic_wood = true },
		EquippedDeskSkin = "classic_wood",
		ClientPrefs = createDefaultPrefs(),
		DailyStreak = 0,
		LastLoginDay = 0,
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
	clean.DailyStreak = math.min(7, safeNonNegInt(tbl.DailyStreak, 0))
	clean.LastLoginDay = safeNonNegInt(tbl.LastLoginDay, 0)

	if type(tbl.OwnedUpgrades) == "table" then
		for k, v in pairs(tbl.OwnedUpgrades :: { [unknown]: unknown }) do
			if type(k) == "string" and #k <= 48 and VALID_UPGRADES[k] == true and v == true then
				clean.OwnedUpgrades[k] = true
			end
		end
	end

	if type(tbl.OwnedDeskSkins) == "table" then
		for k, v in pairs(tbl.OwnedDeskSkins :: { [unknown]: unknown }) do
			if type(k) == "string" and #k <= 48 and VALID_DESK_SKINS[k] == true and v == true then
				clean.OwnedDeskSkins[k] = true
			end
		end
	end
	clean.OwnedDeskSkins["classic_wood"] = true

	if type(tbl.EquippedDeskSkin) == "string" and VALID_DESK_SKINS[tbl.EquippedDeskSkin] == true and clean.OwnedDeskSkins[tbl.EquippedDeskSkin] == true then
		clean.EquippedDeskSkin = tbl.EquippedDeskSkin
	end

	if type(tbl.ClientPrefs) == "table" then
		for k, v in pairs(tbl.ClientPrefs :: { [unknown]: unknown }) do
			if type(k) == "string" and GameConfig.CLIENT_PREF_KEYS[k] == true and type(v) == "boolean" then
				clean.ClientPrefs[k] = v
			end
		end
	end

	if type(tbl.ProcessedReceipts) == "table" then
		local rawReceipts: { string } = {}
		for _, rid in ipairs(tbl.ProcessedReceipts :: { unknown }) do
			if type(rid) == "string" and #rid > 0 then
				table.insert(rawReceipts, rid)
			end
		end
		clean.ProcessedReceipts = mergeReceipts(rawReceipts, {})
	end

	clean.PendingReceipts = ReceiptRecovery.sanitizePending(tbl.PendingReceipts)

	clean.SchemaVersion = SCHEMA_VERSION
	clean.SessionLock = nil

	return clean
end

local function cloneProfile(src: PlayerSavedProfile): PlayerSavedProfile
	local upgradesCopy: { [string]: boolean } = {}
	for k, v in pairs(src.OwnedUpgrades) do
		if v == true then
			upgradesCopy[k] = true
		end
	end
	local skinsCopy: { [string]: boolean } = {}
	for k, v in pairs(src.OwnedDeskSkins) do
		if v == true then
			skinsCopy[k] = true
		end
	end
	skinsCopy["classic_wood"] = true

	local prefsCopy: { [string]: boolean } = {}
	for k, v in pairs(src.ClientPrefs) do
		if GameConfig.CLIENT_PREF_KEYS[k] == true and type(v) == "boolean" then
			prefsCopy[k] = v
		end
	end

	local lockCopy: SessionLock? = nil
	if src.SessionLock then
		lockCopy = {
			jobId = src.SessionLock.jobId,
			lockedAt = src.SessionLock.lockedAt,
		}
	end

	return {
		SchemaVersion = SCHEMA_VERSION,
		SessionLock = lockCopy,
		ProcessedReceipts = mergeReceipts(src.ProcessedReceipts, {}),
		PendingReceipts = ReceiptRecovery.sanitizePending(src.PendingReceipts),
		PrankCoins = src.PrankCoins,
		TotalScore = src.TotalScore,
		FriendsFramed = src.FriendsFramed,
		TeacherCatches = src.TeacherCatches,
		HallwaySaves = src.HallwaySaves,
		OwnedUpgrades = upgradesCopy,
		OwnedDeskSkins = skinsCopy,
		EquippedDeskSkin = src.EquippedDeskSkin,
		ClientPrefs = prefsCopy,
		DailyStreak = src.DailyStreak,
		LastLoginDay = src.LastLoginDay,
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
	assert(ls, "Missing leaderstats folder")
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
	lockOwnedByUser[userId] = false
	pendingCoinDeltaByUser[userId] = 0

	local loaded: unknown = nil
	local loadOk = false

	for attempt = 1, MAX_DATASTORE_RETRIES do
		local acquired: PlayerSavedProfile? = nil
		local lockBusy = false
		local ok, errOrRes = pcall(function()
			return (dataStore :: DataStore):UpdateAsync("u_" .. tostring(userId), function(oldRaw: unknown): PlayerSavedProfile?
				acquired = nil
				lockBusy = false
				local nowSec = os.time()
				if type(oldRaw) == "table" then
					local oldTbl = oldRaw :: { [string]: unknown }
					local oldLock = oldTbl.SessionLock
					if type(oldLock) == "table" then
						local lockTbl = oldLock :: { jobId: unknown, lockedAt: unknown }
						local lockJob = if type(lockTbl.jobId) == "string" then lockTbl.jobId :: string else ""
						local lockedAt = if type(lockTbl.lockedAt) == "number" then lockTbl.lockedAt :: number else 0
						if lockJob ~= "" and lockJob ~= CURRENT_JOB_ID and (nowSec - lockedAt) < SESSION_LOCK_TTL_SEC then
							lockBusy = true
							return nil
						end
					end
				end
				local mig = sanitizeProfile(oldRaw)
				mig.SchemaVersion = SCHEMA_VERSION
				mig.SessionLock = { jobId = CURRENT_JOB_ID, lockedAt = nowSec }
				acquired = mig
				return mig
			end)
		end)
		if ok and acquired ~= nil and not lockBusy then
			loaded = errOrRes
			loadOk = true
			break
		end
		if attempt < MAX_DATASTORE_RETRIES then
			task.wait(0.5 * attempt)
		end
	end

	if player.Parent == nil then
		if loadOk and dataStore then
			local storeRef = dataStore :: DataStore
			local releaseKey = "u_" .. tostring(userId)
			activeSaves += 1
			task.spawn(function()
				pcall(function()
					storeRef:UpdateAsync(releaseKey, function(oldRaw: unknown): unknown
						if type(oldRaw) ~= "table" then
							return nil
						end
						local oldTbl = oldRaw :: { [string]: unknown }
						local oldLock = oldTbl.SessionLock
						if type(oldLock) == "table" then
							local lockTbl = oldLock :: { jobId: unknown, lockedAt: unknown }
							if lockTbl.jobId == CURRENT_JOB_ID then
								local nextTbl = table.clone(oldTbl)
								nextTbl.SessionLock = nil
								return nextTbl
							end
						end
						return nil
					end)
				end)
				activeSaves = math.max(0, activeSaves - 1)
			end)
		end
		profiles[userId] = nil
		loadStateByUser[userId] = nil
		lockOwnedByUser[userId] = nil
		closingByUser[userId] = nil
		pendingCoinDeltaByUser[userId] = nil
		pendingPrefsByUser[userId] = nil
		pendingEquippedSkinByUser[userId] = nil
		dailyCheckedInSession[userId] = nil
		return sessionProfile
	end

	if not loadOk then
		loadStateByUser[userId] = "failed"
		lockOwnedByUser[userId] = false
		pendingCoinDeltaByUser[userId] = nil
		pendingPrefsByUser[userId] = nil
		pendingEquippedSkinByUser[userId] = nil
		return sessionProfile
	end

	local diskProfile = sanitizeProfile(loaded)
	diskProfile.SessionLock = { jobId = CURRENT_JOB_ID, lockedAt = os.time() }
	local cur = profiles[userId]
	local deltaCoins = pendingCoinDeltaByUser[userId] or 0
	local pendingPrefs = pendingPrefsByUser[userId]
	local pendingSkin = pendingEquippedSkinByUser[userId]
	pendingCoinDeltaByUser[userId] = nil
	pendingPrefsByUser[userId] = nil
	pendingEquippedSkinByUser[userId] = nil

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
		for sk, sv in pairs(cur.OwnedDeskSkins) do
			if sv == true and VALID_DESK_SKINS[sk] == true then
				diskProfile.OwnedDeskSkins[sk] = true
			end
		end
		diskProfile.ProcessedReceipts = mergeReceipts(diskProfile.ProcessedReceipts, cur.ProcessedReceipts)
		for rid, pkey in pairs(cur.PendingReceipts) do
			if diskProfile.PendingReceipts[rid] == nil then
				diskProfile.PendingReceipts[rid] = pkey
			end
		end
		if pendingSkin and VALID_DESK_SKINS[pendingSkin] == true and diskProfile.OwnedDeskSkins[pendingSkin] == true then
			diskProfile.EquippedDeskSkin = pendingSkin
		elseif cur.EquippedDeskSkin ~= "classic_wood" and diskProfile.OwnedDeskSkins[cur.EquippedDeskSkin] == true then
			diskProfile.EquippedDeskSkin = cur.EquippedDeskSkin
		end
	elseif pendingSkin and VALID_DESK_SKINS[pendingSkin] == true and diskProfile.OwnedDeskSkins[pendingSkin] == true then
		diskProfile.EquippedDeskSkin = pendingSkin
	end

	-- Giữ nguyên các công tắc Cài Đặt Máy Yếu / Âm Thanh người chơi vừa bấm trong lúc GetAsync đang tải
	if pendingPrefs then
		for pk, pv in pairs(pendingPrefs) do
			if GameConfig.CLIENT_PREF_KEYS[pk] == true then
				diskProfile.ClientPrefs[pk] = pv
			end
		end
		diskProfile.ClientPrefs.potatoMode = (diskProfile.ClientPrefs.disableShadows == true)
			and (diskProfile.ClientPrefs.hideDecorProps == true)
			and (diskProfile.ClientPrefs.disableParticles == true)
			and (diskProfile.ClientPrefs.disableHighlights == true)
			and (diskProfile.ClientPrefs.reduceMotion == true)
	end

	-- Chụp đúng danh sách biên lai pending sót từ đĩa (phiên trước bị sập), tách biệt hoàn toàn với biên lai mới sinh trong phiên hiện tại.
	local loadedPendingIds: { string } = {}
	for rid in pairs(diskProfile.PendingReceipts) do
		table.insert(loadedPendingIds, rid)
	end
	table.sort(loadedPendingIds)
	diskPendingIdsByUser[userId] = loadedPendingIds
	resolvedReceiptsByUser[userId] = {}

	profiles[userId] = diskProfile
	loadStateByUser[userId] = "loaded"
	lockOwnedByUser[userId] = true
	DataProfileService.syncLeaderstats(player)
	return diskProfile
end

function DataProfileService.isLoading(player: Player): boolean
	local st = loadStateByUser[player.UserId]
	return st == "none" or st == "loading"
end

function DataProfileService.isReady(player: Player): boolean
	local uid = player.UserId
	return profiles[uid] ~= nil and not closingByUser[uid] and (lockOwnedByUser[uid] == true or IS_STUDIO)
end

function DataProfileService.canPersist(player: Player): boolean
	local uid = player.UserId
	return dataStore ~= nil
		and profiles[uid] ~= nil
		and loadStateByUser[uid] == "loaded"
		and lockOwnedByUser[uid] == true
		and not closingByUser[uid]
end

function DataProfileService.hasProcessedReceipt(player: Player, purchaseId: string): boolean
	local prof = profiles[player.UserId]
	if not prof or purchaseId == "" then
		return false
	end
	return table.find(prof.ProcessedReceipts, purchaseId) ~= nil
end

function DataProfileService.commitReceipt(player: Player, purchaseId: string, productKey: string?): (boolean, boolean)
	if purchaseId == "" then
		return false, false
	end
	local uid = player.UserId
	local prof = profiles[uid]
	local pendingKey = if type(productKey) == "string" and #productKey > 0 then productKey else "devproduct"
	if prof and table.find(prof.ProcessedReceipts, purchaseId) ~= nil then
		return true, false
	end
	if not dataStore and IS_STUDIO and prof then
		prof.ProcessedReceipts = mergeReceipts(prof.ProcessedReceipts, { purchaseId })
		prof.PendingReceipts[purchaseId] = pendingKey
		return true, true
	end
	if not DataProfileService.canPersist(player) or not prof then
		return false, false
	end

	local waitDeadline = os.clock() + 6.0
	while writingByUser[uid] and os.clock() < waitDeadline do
		task.wait(0.05)
	end
	if writingByUser[uid] or not DataProfileService.canPersist(player) then
		return false, false
	end

	writingByUser[uid] = true
	activeSaves += 1
	local snapshot = cloneProfile(prof)
	local lockStolen = false
	local alreadyOnDisk = false
	local ok, errOrRes = pcall(function()
		return (dataStore :: DataStore):UpdateAsync("u_" .. tostring(uid), function(oldRaw: unknown): PlayerSavedProfile?
			lockStolen = false
			alreadyOnDisk = false
			local nowSec = os.time()
			if type(oldRaw) == "table" then
				local oldTbl = oldRaw :: { [string]: unknown }
				local oldLock = oldTbl.SessionLock
				if type(oldLock) == "table" then
					local lockTbl = oldLock :: { jobId: unknown, lockedAt: unknown }
					local lockJob = if type(lockTbl.jobId) == "string" then lockTbl.jobId :: string else ""
					local lockedAt = if type(lockTbl.lockedAt) == "number" then lockTbl.lockedAt :: number else 0
					if lockJob ~= "" and lockJob ~= CURRENT_JOB_ID and (nowSec - lockedAt) < SESSION_LOCK_TTL_SEC then
						lockStolen = true
						return nil
					end
				end
			end
			local prev = sanitizeProfile(oldRaw)
			if table.find(prev.ProcessedReceipts, purchaseId) ~= nil then
				alreadyOnDisk = true
				return nil
			end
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
			for sk, sv in pairs(prev.OwnedDeskSkins) do
				if sv == true and VALID_DESK_SKINS[sk] == true then
					merged.OwnedDeskSkins[sk] = true
				end
			end
			if prev.LastLoginDay > merged.LastLoginDay then
				merged.LastLoginDay = prev.LastLoginDay
				merged.DailyStreak = prev.DailyStreak
			end
			merged.ProcessedReceipts = mergeReceipts(mergeReceipts(prev.ProcessedReceipts, merged.ProcessedReceipts), { purchaseId })
			merged.PendingReceipts = ReceiptRecovery.sanitizePending(merged.PendingReceipts)
			local resolvedMap = resolvedReceiptsByUser[uid]
			for rid, pkey in pairs(prev.PendingReceipts) do
				if merged.PendingReceipts[rid] == nil and not (resolvedMap and resolvedMap[rid]) then
					merged.PendingReceipts[rid] = pkey
				end
			end
			merged.PendingReceipts[purchaseId] = pendingKey
			merged.SchemaVersion = SCHEMA_VERSION
			merged.SessionLock = { jobId = CURRENT_JOB_ID, lockedAt = nowSec }
			return merged
		end)
	end)
	activeSaves = math.max(0, activeSaves - 1)
	writingByUser[uid] = nil

	if lockStolen then
		lockOwnedByUser[uid] = false
		return false, false
	end
	if alreadyOnDisk then
		prof.ProcessedReceipts = mergeReceipts(prof.ProcessedReceipts, { purchaseId })
		return true, false
	end
	if ok and errOrRes ~= nil then
		prof.ProcessedReceipts = mergeReceipts(prof.ProcessedReceipts, { purchaseId })
		prof.PendingReceipts[purchaseId] = pendingKey
		return true, true
	end
	return false, false
end

-- Chốt biên lai đang chờ: xóa PendingReceipts[purchaseId], cộng xu bù (nếu thất bại, không nhân đôi VIP) và lưu đồng bộ (chờ write đang chạy).
function DataProfileService.resolvePendingReceipt(player: Player, purchaseId: string, refundCoins: number): boolean
	local uid = player.UserId
	local prof = profiles[uid]
	if not prof or purchaseId == "" then
		return false
	end
	local prevKey = prof.PendingReceipts[purchaseId]
	if prevKey == nil then
		return true
	end
	prof.PendingReceipts[purchaseId] = nil
	local resMap = resolvedReceiptsByUser[uid]
	if not resMap then
		resMap = {}
		resolvedReceiptsByUser[uid] = resMap
	end
	resMap[purchaseId] = true
	local cleanRefund = if refundCoins > 0 then math.floor(refundCoins) else 0
	if cleanRefund > 0 then
		prof.PrankCoins += cleanRefund
		DataProfileService.syncLeaderstats(player)
	end
	if not dataStore and IS_STUDIO then
		return true
	end
	local savedOk = DataProfileService.saveProfile(player, false, true)
	if not savedOk and cleanRefund > 0 then
		-- Chưa lưu được hoàn xu -> hoàn nguyên trong RAM và giữ lại PendingReceipts để lần rejoin sau phục hồi đúng 1 lần.
		prof.PrankCoins = math.max(0, prof.PrankCoins - cleanRefund)
		prof.PendingReceipts[purchaseId] = prevKey
		resMap[purchaseId] = nil
		DataProfileService.syncLeaderstats(player)
	end
	return savedOk
end

-- Tự động phục hồi CHỈ các biên lai bị ngắt từ phiên trước (chụp lúc loadProfile), tránh mọi race với ProcessReceipt hiện tại.
function DataProfileService.reconcilePendingReceipts(player: Player): (number, number)
	local uid = player.UserId
	local prof = profiles[uid]
	if not prof or (not DataProfileService.canPersist(player) and not IS_STUDIO) then
		return 0, 0
	end
	local snapshotIds = diskPendingIdsByUser[uid]
	if not snapshotIds or #snapshotIds == 0 then
		return 0, 0
	end
	diskPendingIdsByUser[uid] = nil

	local pendingIds: { string } = {}
	for _, rid in ipairs(snapshotIds) do
		if prof.PendingReceipts[rid] ~= nil then
			table.insert(pendingIds, rid)
		end
	end
	if #pendingIds == 0 then
		return 0, 0
	end

	local resMap = resolvedReceiptsByUser[uid]
	if not resMap then
		resMap = {}
		resolvedReceiptsByUser[uid] = resMap
	end
	local backup: { [string]: string } = {}
	for _, rid in ipairs(pendingIds) do
		backup[rid] = prof.PendingReceipts[rid]
		prof.PendingReceipts[rid] = nil
		resMap[rid] = true
	end
	local totalRefund = #pendingIds * ReceiptRecovery.REFUND_COINS
	prof.PrankCoins += totalRefund
	DataProfileService.syncLeaderstats(player)
	if dataStore then
		local savedOk = DataProfileService.saveProfile(player, false, true)
		if not savedOk then
			prof.PrankCoins = math.max(0, prof.PrankCoins - totalRefund)
			for rid, pkey in pairs(backup) do
				prof.PendingReceipts[rid] = pkey
				resMap[rid] = nil
			end
			diskPendingIdsByUser[uid] = pendingIds
			DataProfileService.syncLeaderstats(player)
			return 0, 0
		end
	end
	return #pendingIds, totalRefund
end

-- Điểm danh hàng ngày (1 lần/ngày UTC, chuỗi 1..7 ngày thưởng 40..130 Xu Quậy Phá)
function DataProfileService.tryClaimDailyLogin(player: Player): (boolean, number, number)
	local uid = player.UserId
	if dailyCheckedInSession[uid] then
		return false, 0, 0
	end
	-- Chờ hồ sơ tải xong (hoặc Studio cục bộ không có DataStore) để tránh cấp trùng ngày
	local st = loadStateByUser[uid]
	if st == "none" or st == "loading" then
		return false, 0, 0
	end

	dailyCheckedInSession[uid] = true
	local prof = DataProfileService.getProfile(player)
	local today = math.floor(os.time() / 86400)
	if prof.LastLoginDay >= today then
		return false, prof.DailyStreak, 0
	end

	if prof.LastLoginDay == (today - 1) then
		prof.DailyStreak = math.min(7, prof.DailyStreak + 1)
	else
		prof.DailyStreak = 1
	end
	prof.LastLoginDay = today

	local bonusCoins = 25 + prof.DailyStreak * 15
	prof.PrankCoins += bonusCoins
	DataProfileService.syncLeaderstats(player)
	return true, prof.DailyStreak, bonusCoins
end

function DataProfileService.setEquippedDeskSkin(player: Player, skinId: string)
	if VALID_DESK_SKINS[skinId] ~= true then
		return
	end
	local uid = player.UserId
	local prof = DataProfileService.getProfile(player)
	prof.EquippedDeskSkin = skinId
	if loadStateByUser[uid] == "loading" then
		pendingEquippedSkinByUser[uid] = skinId
	end
end

function DataProfileService.setClientPref(player: Player, prefKey: string, enabled: boolean)
	if GameConfig.CLIENT_PREF_KEYS[prefKey] ~= true then
		return
	end
	local uid = player.UserId
	local prof = DataProfileService.getProfile(player)
	local trackPending = (loadStateByUser[uid] == "loading")
	local pMap: { [string]: boolean }? = nil
	if trackPending then
		local existing = pendingPrefsByUser[uid]
		if not existing then
			existing = {}
			pendingPrefsByUser[uid] = existing
		end
		pMap = existing
	end

	if prefKey == "potatoMode" then
		prof.ClientPrefs.potatoMode = enabled
		prof.ClientPrefs.disableShadows = enabled
		prof.ClientPrefs.hideDecorProps = enabled
		prof.ClientPrefs.disableParticles = enabled
		prof.ClientPrefs.disableHighlights = enabled
		prof.ClientPrefs.reduceMotion = enabled
		if pMap then
			pMap.potatoMode = enabled
			pMap.disableShadows = enabled
			pMap.hideDecorProps = enabled
			pMap.disableParticles = enabled
			pMap.disableHighlights = enabled
			pMap.reduceMotion = enabled
		end
	else
		prof.ClientPrefs[prefKey] = enabled
		if pMap then
			pMap[prefKey] = enabled
		end
		prof.ClientPrefs.potatoMode = (prof.ClientPrefs.disableShadows == true)
			and (prof.ClientPrefs.hideDecorProps == true)
			and (prof.ClientPrefs.disableParticles == true)
			and (prof.ClientPrefs.disableHighlights == true)
			and (prof.ClientPrefs.reduceMotion == true)
	end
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

local function saveProfileByUserId(userId: number, releaseLock: boolean?, waitForWrite: boolean?): boolean
	if not dataStore or userId <= 0 then
		return false
	end
	if writingByUser[userId] then
		if not releaseLock and not waitForWrite then
			return false
		end
		local waitDeadline = os.clock() + (if releaseLock == true then 12.0 else 6.0)
		while writingByUser[userId] and os.clock() < waitDeadline do
			task.wait(0.05)
		end
		if writingByUser[userId] then
			return false
		end
	end
	local profile = profiles[userId]
	-- Chống ghi đè mất dữ liệu gốc nếu lần UpdateAsync chiếm khóa ban đầu chưa hoàn tất hoặc không giữ khóa
	if not profile or loadStateByUser[userId] ~= "loaded" or lockOwnedByUser[userId] ~= true then
		return false
	end

	writingByUser[userId] = true
	local snapshot = cloneProfile(profile)
	local lockStolen = false
	activeSaves += 1
	local ok = pcall(function()
		(dataStore :: DataStore):UpdateAsync("u_" .. tostring(userId), function(oldRaw: unknown): PlayerSavedProfile?
			lockStolen = false
			local nowSec = os.time()
			if type(oldRaw) == "table" then
				local oldTbl = oldRaw :: { [string]: unknown }
				local prevLock = oldTbl.SessionLock
				if type(prevLock) == "table" then
					local lockTbl = prevLock :: { jobId: unknown, lockedAt: unknown }
					local lockJob = if type(lockTbl.jobId) == "string" then lockTbl.jobId :: string else ""
					local lockedAt = if type(lockTbl.lockedAt) == "number" then lockTbl.lockedAt :: number else 0
					if lockJob ~= "" and lockJob ~= CURRENT_JOB_ID and (nowSec - lockedAt) < SESSION_LOCK_TTL_SEC then
						lockStolen = true
						return nil
					end
				end
			end
			if type(oldRaw) ~= "table" then
				local fresh = cloneProfile(snapshot)
				fresh.SchemaVersion = SCHEMA_VERSION
				fresh.SessionLock = if releaseLock == true then nil else { jobId = CURRENT_JOB_ID, lockedAt = nowSec }
				return fresh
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
			for sk, sv in pairs(prev.OwnedDeskSkins) do
				if sv == true and VALID_DESK_SKINS[sk] == true then
					merged.OwnedDeskSkins[sk] = true
				end
			end
			if prev.LastLoginDay > merged.LastLoginDay then
				merged.LastLoginDay = prev.LastLoginDay
				merged.DailyStreak = prev.DailyStreak
			end
			merged.ProcessedReceipts = mergeReceipts(prev.ProcessedReceipts, merged.ProcessedReceipts)
			merged.PendingReceipts = ReceiptRecovery.sanitizePending(merged.PendingReceipts)
			merged.SchemaVersion = SCHEMA_VERSION
			merged.SessionLock = if releaseLock == true then nil else { jobId = CURRENT_JOB_ID, lockedAt = nowSec }
			return merged
		end)
	end)
	activeSaves = math.max(0, activeSaves - 1)
	writingByUser[userId] = nil
	if lockStolen or (ok and releaseLock == true) then
		lockOwnedByUser[userId] = false
	end
	return ok and not lockStolen
end

function DataProfileService.saveProfile(player: Player, releaseLock: boolean?, waitForWrite: boolean?): boolean
	return saveProfileByUserId(player.UserId, releaseLock, waitForWrite)
end

function DataProfileService.releaseProfile(player: Player)
	local uid = player.UserId
	closingByUser[uid] = true
	DataProfileService.saveProfile(player, true)
	profiles[uid] = nil
	loadStateByUser[uid] = nil
	lockOwnedByUser[uid] = nil
	writingByUser[uid] = nil
	closingByUser[uid] = nil
	diskPendingIdsByUser[uid] = nil
	resolvedReceiptsByUser[uid] = nil
	pendingCoinDeltaByUser[uid] = nil
	pendingPrefsByUser[uid] = nil
	pendingEquippedSkinByUser[uid] = nil
	dailyCheckedInSession[uid] = nil
end

function DataProfileService.init()
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(DataProfileService.loadProfile, player)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(DataProfileService.loadProfile, player)
	end)

	-- Tự động sao lưu định kỳ mỗi 180s (từng người cách 0.25s tránh nghẽn quota DataStore)
	task.spawn(function()
		while true do
			task.wait(180)
			for _, player in ipairs(Players:GetPlayers()) do
				if player.Parent ~= nil and profiles[player.UserId] and loadStateByUser[player.UserId] == "loaded" then
					DataProfileService.saveProfile(player)
					task.wait(0.25)
				end
			end
		end
	end)

	game:BindToClose(function()
		local targetIds: { number } = {}
		local seenIds: { [number]: boolean } = {}
		for _, player in ipairs(Players:GetPlayers()) do
			local uid = player.UserId
			if profiles[uid] and loadStateByUser[uid] == "loaded" and lockOwnedByUser[uid] == true then
				seenIds[uid] = true
				table.insert(targetIds, uid)
			end
		end
		for uid in pairs(profiles) do
			if not seenIds[uid] and loadStateByUser[uid] == "loaded" and lockOwnedByUser[uid] == true then
				seenIds[uid] = true
				table.insert(targetIds, uid)
			end
		end
		local pending = #targetIds
		for _, uid in ipairs(targetIds) do
			task.spawn(function()
				saveProfileByUserId(uid, true)
				pending -= 1
			end)
		end
		local maxWait = if RunService:IsStudio() then 1.5 else 10.0
		local elapsed = 0.0
		while (pending > 0 or activeSaves > 0) and elapsed < maxWait do
			task.wait(0.1)
			elapsed += 0.1
		end
	end)
end

return table.freeze(DataProfileService)
