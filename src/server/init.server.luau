--!strict
-- src/server/init.server.luau
-- Điểm khởi chạy Server: Dựng Map Lớp Học, khởi tạo 9 RemoteEvents, kết nối SecurityGuard, Maid Cleanup và vòng lặp Heartbeat

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameTypes = require(Shared:WaitForChild("GameTypes"))
local RemoteNames = require(Shared:WaitForChild("RemoteNames"))

local ClassroomBuilder = require(script:WaitForChild("ClassroomBuilder"))
local DataProfileService = require(script:WaitForChild("DataProfileService"))
local MonetizationService = require(script:WaitForChild("MonetizationService"))
local RagdollService = require(script:WaitForChild("RagdollService"))
local RoundAndEvidenceService = require(script:WaitForChild("RoundAndEvidenceService"))
local SecurityGuard = require(script:WaitForChild("SecurityGuard"))
local TeacherController = require(script:WaitForChild("TeacherController"))

type PrankActionId = GameTypes.PrankActionId

local remotesFolder = ReplicatedStorage:FindFirstChild(RemoteNames.FOLDER_NAME)
if remotesFolder then
	remotesFolder:Destroy()
end
local newFolder = Instance.new("Folder")
newFolder.Name = RemoteNames.FOLDER_NAME
newFolder.Parent = ReplicatedStorage

local function createRemote(name: string): RemoteEvent
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = newFolder
	return ev
end

local prankActionRemote = createRemote(RemoteNames.PRANK_ACTION)
local passEvidenceRemote = createRemote(RemoteNames.PASS_EVIDENCE)
local hallwayActionRemote = createRemote(RemoteNames.HALLWAY_ACTION)
local teacherInspectRemote = createRemote(RemoteNames.TEACHER_INSPECT)
local shopUpgradeRemote = createRemote(RemoteNames.SHOP_UPGRADE)
local monetizationRemote = createRemote(RemoteNames.MONETIZATION_REQUEST)

local stateSyncRemote = createRemote(RemoteNames.STATE_SYNC)
local clientImpulseRemote = createRemote(RemoteNames.CLIENT_IMPULSE)
local toastNotifyRemote = createRemote(RemoteNames.TOAST_NOTIFY)

local mapFolder = ClassroomBuilder.ensureMapBuilt()
local aiRig = ClassroomBuilder.ensureAiTeacherRig(mapFolder)
TeacherController.bindMapObjects(mapFolder, aiRig)

DataProfileService.init()

MonetizationService.init({
	isPlayerInHallway = function(player: Player): boolean
		return RoundAndEvidenceService.isPlayerInHallway(player)
	end,
	isAlreadyTeacherOrQueuedFirst = function(player: Player): boolean
		return TeacherController.isAlreadyTeacherOrFirstPriority(player.UserId)
	end,
	canSpawnOpponentHotpotBomb = function(player: Player): boolean
		return RoundAndEvidenceService.canSpawnOpponentHotpotBomb(player)
	end,
	grantTeacherTicket = function(player: Player)
		TeacherController.enqueuePriorityTicket(player.UserId)
		RoundAndEvidenceService.fastForwardRoundForStudioTeacherTest()
	end,
	spawnRowHotpotBomb = function(player: Player): boolean
		return RoundAndEvidenceService.spawnRandomOpponentHotpotBomb(player)
	end,
	grantHallwayPardon = function(player: Player)
		RoundAndEvidenceService.grantHallwayPardon(player)
	end,
	refundFailedDevProduct = function(player: Player, coins: number, reasonMsg: string)
		DataProfileService.addCoins(player, coins, false)
		toastNotifyRemote:FireClient(player, reasonMsg)
	end,
	onGamepassUnlocked = function(player: Player, passKey: string)
		if passKey == "vip_backrow" then
			RoundAndEvidenceService.relocateVipToBackRow(player)
		end
	end,
	notifyPlayer = function(player: Player, msg: string)
		toastNotifyRemote:FireClient(player, msg)
	end,
})

RoundAndEvidenceService.init(mapFolder, {
	stateSync = stateSyncRemote,
	clientImpulse = clientImpulseRemote,
	toastNotify = toastNotifyRemote,
})

-- Theo dõi kết nối theo từng UserId để giải phóng sạch khi PlayerRemoving (Maid pattern chống rò rỉ bộ nhớ)
local playerConnections: { [number]: { RBXScriptConnection } } = {}

local function disconnectPlayerConnections(userId: number)
	local conns = playerConnections[userId]
	if conns then
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
		playerConnections[userId] = nil
	end
end

local function onPlayerSetup(player: Player)
	disconnectPlayerConnections(player.UserId)
	TeacherController.enqueuePlayer(player)
	MonetizationService.preloadPlayerPasses(player)
	task.spawn(MonetizationService.reconcilePlayerReceipts, player)

	local conns: { RBXScriptConnection } = {}
	playerConnections[player.UserId] = conns

	local charConn = player.CharacterAdded:Connect(function()
		task.wait(0.25)
		if player.Parent == nil then
			return
		end
		RoundAndEvidenceService.assignPlayerToDesk(player)
	end)
	table.insert(conns, charConn)

	if player.Character then
		task.spawn(function()
			task.wait(0.25)
			if player.Parent == nil then
				return
			end
			RoundAndEvidenceService.assignPlayerToDesk(player)
		end)
	end
end

for _, p in ipairs(Players:GetPlayers()) do
	onPlayerSetup(p)
end
Players.PlayerAdded:Connect(onPlayerSetup)

Players.PlayerRemoving:Connect(function(player: Player)
	disconnectPlayerConnections(player.UserId)
	TeacherController.handlePlayerRemoving(player)
	RoundAndEvidenceService.handlePlayerRemoving(player)
	RagdollService.cleanupPlayer(player)
	SecurityGuard.cleanupPlayer(player)
	MonetizationService.cleanupPlayer(player)
	DataProfileService.releaseProfile(player)
end)

prankActionRemote.OnServerEvent:Connect(function(player: Player, rawActionId: unknown)
	if not SecurityGuard.checkRateLimit(player, "prank", 0.12, 8) then
		return
	end
	if not SecurityGuard.isValidPrankId(rawActionId) then
		return
	end
	RoundAndEvidenceService.setPlayerPrankAction(player, rawActionId :: PrankActionId)
end)

passEvidenceRemote.OnServerEvent:Connect(function(player: Player, rawTargetDesk: unknown)
	if not SecurityGuard.checkRateLimit(player, "pass", 0.18, 6) then
		return
	end
	local preferredDesk = 0
	if rawTargetDesk ~= nil then
		if not SecurityGuard.isValidTeacherInspectTarget(rawTargetDesk) then
			return
		end
		preferredDesk = math.floor(rawTargetDesk :: number)
	end
	RoundAndEvidenceService.tryPassHotEvidence(player, preferredDesk)
end)

hallwayActionRemote.OnServerEvent:Connect(function(player: Player, rawAction: unknown)
	if not SecurityGuard.checkRateLimit(player, "hallway", 0.45, 4) then
		return
	end
	if not SecurityGuard.isValidHallwayAction(rawAction) then
		return
	end
	RoundAndEvidenceService.handleHallwayAction(player, rawAction :: string)
end)

teacherInspectRemote.OnServerEvent:Connect(function(player: Player, rawDeskIdx: unknown)
	if not SecurityGuard.checkRateLimit(player, "inspect", 0.25, 5) then
		return
	end
	if not SecurityGuard.isValidTeacherInspectTarget(rawDeskIdx) then
		return
	end
	RoundAndEvidenceService.handleTeacherPvPInspectDesk(player, math.floor(rawDeskIdx :: number))
end)

shopUpgradeRemote.OnServerEvent:Connect(function(player: Player, rawUpgradeId: unknown)
	if not SecurityGuard.checkRateLimit(player, "shop", 0.06, 8) then
		return
	end
	if not SecurityGuard.isValidShopOrPrefCommand(rawUpgradeId) then
		return
	end
	local cmd = rawUpgradeId :: string
	if string.sub(cmd, 1, 5) ~= "pref:" and string.sub(cmd, 1, 6) ~= "emote:" and not DataProfileService.isReady(player) then
		return
	end
	RoundAndEvidenceService.handleBuyF2PUpgrade(player, cmd)
end)

monetizationRemote.OnServerEvent:Connect(function(player: Player, rawKind: unknown, rawKey: unknown)
	if not SecurityGuard.checkRateLimit(player, "monetize", 0.35, 4) then
		return
	end
	if not SecurityGuard.isValidMonetizationRequest(rawKind, rawKey) then
		return
	end
	if not DataProfileService.isReady(player) then
		return
	end
	MonetizationService.handleClientPurchaseRequest(player, rawKind, rawKey)
end)

RunService.Heartbeat:Connect(function(dt: number)
	RoundAndEvidenceService.step(dt)
end)
