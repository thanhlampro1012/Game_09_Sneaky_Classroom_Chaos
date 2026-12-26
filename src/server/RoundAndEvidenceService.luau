--!strict
-- src/server/RoundAndEvidenceService.luau
-- Điều phối 16 Bàn Học (Người chơi + Bot bạn học lân cận), 6 Đạo Cụ 3D, Chuyền Bom Parabol 0.18s, Bay Ragdoll Hành Lang, Ném Phấn Bụi Trắng & Bảng Vinh Danh Cuối Tiết

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local GameTypes = require(Shared:WaitForChild("GameTypes"))

local DataProfileService = require(script.Parent.DataProfileService)
local MonetizationService = require(script.Parent.MonetizationService)
local RagdollService = require(script.Parent.RagdollService)
local TeacherController = require(script.Parent.TeacherController)

type DeskOccupantState = GameTypes.DeskOccupantState
type ActiveEvidenceState = GameTypes.ActiveEvidenceState
type PrankActionId = GameTypes.PrankActionId
type EvidenceId = GameTypes.EvidenceId
type ClientStatePayload = GameTypes.ClientStatePayload
type HallwayCooldownsPayload = GameTypes.HallwayCooldownsPayload
type LeaderboardEntry = GameTypes.LeaderboardEntry
type RoundSummaryPayload = GameTypes.RoundSummaryPayload
type PlayerRole = GameTypes.PlayerRole

export type RemotesBundle = {
	stateSync: RemoteEvent,
	clientImpulse: RemoteEvent,
	toastNotify: RemoteEvent,
}

local BOT_NAMES = table.freeze({
	"Tèo Ngủ Gật",
	"Tí Ăn Vụng",
	"Na Trà Sữa",
	"Bốp Máy Bay",
	"Mập Nồi Lẩu",
	"Bi Hay Mách",
	"Bo Cuối Lớp",
	"Miu Trốn Tiết",
})

local EVIDENCE_KEYS: { EvidenceId } = {
	"boiling_hotpot",
	"max_speaker",
	"fried_chicken_box",
	"confetti_popper",
}

local RoundAndEvidenceService = {}

local desks: { DeskOccupantState } = {}
local deskIndexByUserId: { [number]: number } = {}
local botModelsByDesk: { [number]: Model } = {}
local deskPropModelByDesk: { [number]: Model } = {}
local deskPropActionByDesk: { [number]: string } = {}
local appliedDeskSkinByDesk: { [number]: string } = {}
local activeEvidence: ActiveEvidenceState? = nil
local evidenceVisualPart: Part? = nil
local evidenceFlightToken: number = 0

local lastPassClockByUser: { [number]: number } = {}
local lastEmoteClockByUser: { [number]: number } = {}
local returnShieldUntilByDesk: { [number]: number } = {}
local hallwayLaunchTimeByDesk: { [number]: number } = {}
local hallwayCooldownByUserKey: { [string]: number } = {}
local streakTicksByUser: { [number]: number } = {}
local clutchRewardedInCycle: { [number]: boolean } = {}

type RoundMission = {
	id: string,
	label: string,
	reward: number,
	done: boolean,
}

local MISSION_POOL: { { id: string, label: string, reward: number } } = {
	{ id = "frame_one", label = "😈 Đổ tội bạn học 1 lần (+40 Xu)", reward = 40 },
	{ id = "reach_combo", label = "🔥 Đạt Combo x1.50 (+35 Xu)", reward = 35 },
	{ id = "chalk_hit", label = "🎯 Ném phấn trúng bảng 1 lần (+35 Xu)", reward = 35 },
	{ id = "score_180", label = "🍲 Đạt 180 điểm quậy tiết này (+40 Xu)", reward = 40 },
}
for _, missionEntry in ipairs(MISSION_POOL) do
	table.freeze(missionEntry)
end
table.freeze(MISSION_POOL)

local missionByUser: { [number]: RoundMission } = {}
local teacherRoundCatchesByUser: { [number]: number } = {}
local falseReportCompByPair: { [string]: { round: number, lastAt: number } } = {}

local roundNumber: number = 1
local roundTimeLeft: number = GameConfig.ROUND_DURATION_SEC
local lastClockRoundedSec: number = -1
local intermissionLeft: number = 0.0
local eventTriggeredThisRound: boolean = false
local activeEventId: GameTypes.ClassroomEventId = "none"
local activeEventName: string = ""
local activeEventLeft: number = 0.0
local prankTickAccum: number = 0.0
local botTickAccum: number = 0.0
local spatialTickAccum: number = 0.0
local syncTickAccum: number = 0.0
local activeRoundSummary: RoundSummaryPayload? = nil
local roundSummaryUntil: number = 0.0

local mapFolderRef: Folder? = nil
local remotesRef: RemotesBundle? = nil

local function notifyPlayer(player: Player, message: string)
	if remotesRef then
		remotesRef.toastNotify:FireClient(player, message)
	end
end

local function broadcastToast(message: string)
	if remotesRef then
		remotesRef.toastNotify:FireAllClients(message)
	end
end

local function assignRandomMission(userId: number, isTeacher: boolean?)
	if isTeacher == true then
		teacherRoundCatchesByUser[userId] = 0
		missionByUser[userId] = {
			id = "teacher_catch_2",
			label = "👨‍🏫 Bắt quả tang 2 học sinh (+45 Xu)",
			reward = 45,
			done = false,
		}
		return
	end
	local picked = MISSION_POOL[math.random(1, #MISSION_POOL)]
	missionByUser[userId] = {
		id = picked.id,
		label = picked.label,
		reward = picked.reward,
		done = false,
	}
end

local function tryCompleteMission(player: Player, missionId: string)
	local m = missionByUser[player.UserId]
	if not m or m.done or m.id ~= missionId then
		return
	end
	m.done = true
	local has2x = MonetizationService.hasGamepass(player, "royal_snack_pack")
	local eventMult = if activeEventId == "double_coins" then 2 else 1
	local baseReward = m.reward * eventMult
	local shownReward = if has2x then baseReward * 2 else baseReward
	DataProfileService.addCoins(player, baseReward, has2x)
	local prof = DataProfileService.getProfile(player)
	prof.TotalScore += 30
	local dIdx = deskIndexByUserId[player.UserId] or 0
	if dIdx > 0 then
		desks[dIdx].roundScore += 30
	end
	notifyPlayer(player, string.format("⭐ HOÀN THÀNH NHIỆM VỤ TIẾT! (+%d Xu Quậy Phá)", shownReward))
end

local function setDeskOccupant(slot: DeskOccupantState, newUserId: number, newName: string, isBot: boolean)
	if slot.occupantUserId ~= 0 and deskIndexByUserId[slot.occupantUserId] == slot.deskIndex then
		deskIndexByUserId[slot.occupantUserId] = nil
	end
	slot.occupantUserId = newUserId
	slot.occupantName = newName
	slot.isBot = isBot
	if newUserId ~= 0 then
		deskIndexByUserId[newUserId] = slot.deskIndex
	end
end

local function destroyBotModel(deskIdx: number)
	local m = botModelsByDesk[deskIdx]
	if m then
		m:Destroy()
		botModelsByDesk[deskIdx] = nil
	end
end

local function spawnBotModelAtDesk(deskIdx: number, botName: string)
	destroyBotModel(deskIdx)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end
	local pos = GameConfig.getDeskPosition(deskIdx)
	local bot = Instance.new("Model")
	bot.Name = "BotClassmate_" .. tostring(deskIdx)
	bot:SetAttribute("DeskIndex", deskIdx)

	local body = Instance.new("Part")
	body.Name = "Torso"
	body.Size = Vector3.new(1.9, 2.2, 1.0)
	body.Position = Vector3.new(pos.X, 2.8, pos.Z + 2.0)
	body.Anchored = true
	body.CanCollide = false
	body.Color = Color3.fromHSV(((deskIdx * 37) % 360) / 360, 0.55, 0.88)
	body.Material = Enum.Material.SmoothPlastic
	body.Parent = bot

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.3, 1.3, 1.3)
	head.Position = Vector3.new(pos.X, 4.5, pos.Z + 2.0)
	head.Anchored = true
	head.CanCollide = false
	head.Color = Color3.fromRGB(253, 224, 186)
	head.Material = Enum.Material.SmoothPlastic
	head.Parent = bot

	-- Bổ sung tóc, cổ áo đồng phục & 2 tay ngồi bàn cho Bot sinh động hơn
	local hair = Instance.new("Part")
	hair.Name = "Hair"
	hair.Size = Vector3.new(1.38, 0.38, 1.38)
	hair.Position = Vector3.new(pos.X, 5.18, pos.Z + 2.04)
	hair.Anchored = true
	hair.CanCollide = false
	hair.Color = Color3.fromRGB(30, 41, 59)
	hair.Material = Enum.Material.SmoothPlastic
	hair.Parent = bot

	local scarf = Instance.new("Part")
	scarf.Name = "RedScarf"
	scarf.Size = Vector3.new(0.55, 0.65, 1.06)
	scarf.Position = Vector3.new(pos.X, 3.65, pos.Z + 2.0)
	scarf.Anchored = true
	scarf.CanCollide = false
	scarf.Color = Color3.fromRGB(239, 68, 68)
	scarf.Material = Enum.Material.SmoothPlastic
	scarf.Parent = bot

	local leftArm = Instance.new("Part")
	leftArm.Name = "LeftArm"
	leftArm.Size = Vector3.new(0.45, 0.45, 1.45)
	leftArm.Position = Vector3.new(pos.X - 1.05, 3.05, pos.Z + 1.35)
	leftArm.Anchored = true
	leftArm.CanCollide = false
	leftArm.Color = body.Color
	leftArm.Material = Enum.Material.SmoothPlastic
	leftArm.Parent = bot

	local rightArm = Instance.new("Part")
	rightArm.Name = "RightArm"
	rightArm.Size = Vector3.new(0.45, 0.45, 1.45)
	rightArm.Position = Vector3.new(pos.X + 1.05, 3.05, pos.Z + 1.35)
	rightArm.Anchored = true
	rightArm.CanCollide = false
	rightArm.Color = body.Color
	rightArm.Material = Enum.Material.SmoothPlastic
	rightArm.Parent = bot

	for _, part in ipairs({ head, hair, scarf, leftArm, rightArm }) do
		local w = Instance.new("WeldConstraint")
		w.Part0 = body
		w.Part1 = part
		w.Parent = body
	end

	local bbg = Instance.new("BillboardGui")
	bbg.Name = "BotTagGui"
	bbg.Size = UDim2.fromOffset(145, 30)
	bbg.StudsOffset = Vector3.new(0, 1.7, 0)
	bbg.AlwaysOnTop = false
	bbg.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Name = "NameLabel"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = "📖 " .. botName
	lbl.TextColor3 = Color3.fromRGB(254, 249, 195)
	lbl.TextStrokeTransparency = 0.35
	lbl.Font = Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.Parent = bbg

	bot.PrimaryPart = body
	bot.Parent = mapFolder
	botModelsByDesk[deskIdx] = bot
end

local BOT_ACTION_ICONS: { [string]: string } = {
	act_innocent = "📖",
	crispy_drumstick = "🍗",
	boba_straw = "🧋",
	paper_plane = "✈️",
	bluetooth_meme = "🔊",
	mini_hotpot = "🍲",
}

local function updateBotExpressiveVisual(slot: DeskOccupantState, animPulse: number)
	if not slot.isBot then
		return
	end
	local bm = botModelsByDesk[slot.deskIndex]
	if not bm or not bm.PrimaryPart then
		return
	end
	local head = bm:FindFirstChild("Head")
	local gui = if head then head:FindFirstChild("BotTagGui") else nil
	local lbl = if gui then gui:FindFirstChild("NameLabel") else nil

	local inHallway = (slot.inHallwayUntil > os.clock())
	local hasBomb = (activeEvidence ~= nil and activeEvidence.deskIndex == slot.deskIndex and not inHallway)

	if lbl and lbl:IsA("TextLabel") then
		if inHallway then
			lbl.TextColor3 = Color3.fromRGB(186, 230, 253)
			lbl.Text = "🚪 " .. slot.occupantName .. " (Phạt)"
		elseif hasBomb then
			lbl.TextColor3 = Color3.fromRGB(252, 165, 165)
			lbl.Text = "😱 " .. slot.occupantName .. " (BOM!)"
		else
			local icon = BOT_ACTION_ICONS[slot.currentAction] or "📖"
			lbl.TextColor3 = if slot.currentAction == "act_innocent"
				then Color3.fromRGB(254, 249, 195)
				else Color3.fromRGB(253, 186, 116)
			lbl.Text = icon .. " " .. slot.occupantName
		end
	end

	-- Hoạt ảnh biểu cảm nhẹ tại chỗ (không can thiệp khi Bot đang bay hoặc đứng phạt hành lang)
	if not inHallway then
		local baseX = slot.position.X
		local baseZ = slot.position.Z + 2.0
		if hasBomb then
			local shakeX = math.sin(animPulse * 24.0 + slot.deskIndex) * 0.22
			local tiltZ = math.sin(animPulse * 24.0 + slot.deskIndex) * math.rad(9)
			bm:PivotTo(CFrame.new(baseX + shakeX, 2.95, baseZ) * CFrame.Angles(0, 0, tiltZ))
		elseif slot.currentAction ~= "act_innocent" then
			local bobY = math.abs(math.sin(animPulse * 7.0 + slot.deskIndex)) * 0.16
			bm:PivotTo(CFrame.new(baseX, 2.8 + bobY, baseZ) * CFrame.Angles(math.rad(-7), 0, 0))
		else
			bm:PivotTo(CFrame.new(baseX, 2.8, baseZ))
		end
	end
end

local function makePropPiece(
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.Color = color
	p.Material = material
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function destroyDeskPropVisual(deskIdx: number)
	local existing = deskPropModelByDesk[deskIdx]
	if existing then
		existing:Destroy()
		deskPropModelByDesk[deskIdx] = nil
	end
	deskPropActionByDesk[deskIdx] = ""
end

local function findDeskSkinDef(skinId: string): GameTypes.DeskSkinDef
	for _, skin in ipairs(GameConfig.DESK_SKINS) do
		if skin.id == skinId then
			return skin
		end
	end
	return GameConfig.DESK_SKINS[1]
end

-- Áp dụng Skin Bàn Học 3D (gỗ / pastel / neon RGB / vàng trùm quậy) trực tiếp lên Desk_XX
local function applyDeskSkinVisual(deskIdx: number, skinId: string)
	if appliedDeskSkinByDesk[deskIdx] == skinId then
		return
	end
	local mapFolder = mapFolderRef
	local desksFolder = if mapFolder then mapFolder:FindFirstChild("Desks") else nil
	local deskModel = if desksFolder then desksFolder:FindFirstChild(string.format("Desk_%02d", deskIdx)) else nil
	if not deskModel then
		return
	end

	local skin = findDeskSkinDef(skinId)
	local top = deskModel:FindFirstChild("DeskTop")
	if top and top:IsA("BasePart") then
		top.Color = skin.topColor
		top.Material = skin.topMaterial
	end
	local legL = deskModel:FindFirstChild("LegLeft")
	if legL and legL:IsA("BasePart") then
		legL.Color = skin.legColor
	end
	local legR = deskModel:FindFirstChild("LegRight")
	if legR and legR:IsA("BasePart") then
		legR.Color = skin.legColor
	end

	local oldTrim = deskModel:FindFirstChild("SkinNeonTrim")
	if oldTrim then
		oldTrim:Destroy()
	end

	if skin.accentColor ~= nil and top and top:IsA("BasePart") then
		local trim = Instance.new("Part")
		trim.Name = "SkinNeonTrim"
		trim.Size = Vector3.new(4.26, 0.14, 0.14)
		trim.Position = top.Position + Vector3.new(0, 0.02, -1.32)
		trim.Anchored = true
		trim.CanCollide = false
		trim.Color = skin.accentColor
		trim.Material = Enum.Material.Neon
		trim:SetAttribute("IsLowEndDecor", true)
		trim.Parent = deskModel
	end

	appliedDeskSkinByDesk[deskIdx] = skin.id
end

-- Dựng đạo cụ 3D trực quan riêng biệt cho đủ 6 trạng thái bàn học (bao gồm Sách Giáo Khoa & Nồi Lẩu Mini bốc khói)
local function updateDeskPropVisual(deskIdx: number)
	local slot = desks[deskIdx]
	if not slot or slot.occupantUserId == 0 or slot.inHallwayUntil > os.clock() then
		destroyDeskPropVisual(deskIdx)
		return
	end

	local actionId = slot.currentAction
	if deskPropActionByDesk[deskIdx] == actionId and deskPropModelByDesk[deskIdx] ~= nil then
		return
	end

	destroyDeskPropVisual(deskIdx)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end

	local propModel = Instance.new("Model")
	propModel.Name = "PrankProp_" .. tostring(deskIdx)
	propModel:SetAttribute("DeskIndex", deskIdx)

	local basePos = slot.position + Vector3.new(0, 2.85, 0)

	if actionId == "act_innocent" then
		-- Sách giáo khoa mở phẳng màu xanh-trắng
		local leftPage = makePropPiece(
			"BookLeft",
			Vector3.new(0.85, 0.12, 1.15),
			CFrame.new(basePos + Vector3.new(-0.42, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(10)),
			Color3.fromRGB(241, 245, 249),
			Enum.Material.SmoothPlastic,
			propModel
		)
		makePropPiece(
			"BookRight",
			Vector3.new(0.85, 0.12, 1.15),
			CFrame.new(basePos + Vector3.new(0.42, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(-10)),
			Color3.fromRGB(241, 245, 249),
			Enum.Material.SmoothPlastic,
			propModel
		)
		makePropPiece(
			"BookCover",
			Vector3.new(1.75, 0.08, 1.2),
			CFrame.new(basePos + Vector3.new(0, 0.02, 0)),
			Color3.fromRGB(59, 130, 246),
			Enum.Material.SmoothPlastic,
			propModel
		)
		propModel.PrimaryPart = leftPage
	elseif actionId == "crispy_drumstick" then
		local meat = makePropPiece(
			"DrumstickMeat",
			Vector3.new(1.0, 0.65, 0.65),
			CFrame.new(basePos + Vector3.new(-0.15, 0.35, 0)) * CFrame.Angles(0, math.rad(20), 0),
			Color3.fromRGB(217, 119, 6),
			Enum.Material.SmoothPlastic,
			propModel,
			Enum.PartType.Ball
		)
		makePropPiece(
			"DrumstickBone",
			Vector3.new(0.75, 0.22, 0.22),
			CFrame.new(basePos + Vector3.new(0.45, 0.32, 0.12)) * CFrame.Angles(0, math.rad(20), 0),
			Color3.fromRGB(248, 250, 252),
			Enum.Material.SmoothPlastic,
			propModel
		)
		propModel.PrimaryPart = meat
	elseif actionId == "boba_straw" then
		local cup = makePropPiece(
			"BobaCup",
			Vector3.new(0.95, 0.72, 0.72),
			CFrame.new(basePos + Vector3.new(0, 0.48, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(244, 114, 182),
			Enum.Material.SmoothPlastic,
			propModel,
			Enum.PartType.Cylinder
		)
		makePropPiece(
			"BobaLid",
			Vector3.new(0.14, 0.8, 0.8),
			CFrame.new(basePos + Vector3.new(0, 0.98, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(253, 224, 71),
			Enum.Material.SmoothPlastic,
			propModel,
			Enum.PartType.Cylinder
		)
		makePropPiece(
			"BobaStraw",
			Vector3.new(0.12, 0.75, 0.12),
			CFrame.new(basePos + Vector3.new(0.1, 1.25, 0)) * CFrame.Angles(0, 0, math.rad(-14)),
			Color3.fromRGB(255, 255, 255),
			Enum.Material.SmoothPlastic,
			propModel
		)
		makePropPiece(
			"BobaPearls",
			Vector3.new(0.24, 0.74, 0.74),
			CFrame.new(basePos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(30, 27, 75),
			Enum.Material.SmoothPlastic,
			propModel,
			Enum.PartType.Cylinder
		)
		propModel.PrimaryPart = cup
	elseif actionId == "paper_plane" then
		local body = makePropPiece(
			"PlaneBody",
			Vector3.new(0.25, 0.2, 1.35),
			CFrame.new(basePos + Vector3.new(0, 0.36, 0)) * CFrame.Angles(math.rad(12), 0, 0),
			Color3.fromRGB(248, 250, 252),
			Enum.Material.SmoothPlastic,
			propModel
		)
		makePropPiece(
			"PlaneWings",
			Vector3.new(1.3, 0.08, 0.85),
			CFrame.new(basePos + Vector3.new(0, 0.38, 0.1)) * CFrame.Angles(math.rad(12), 0, 0),
			Color3.fromRGB(226, 232, 240),
			Enum.Material.SmoothPlastic,
			propModel
		)
		propModel.PrimaryPart = body
	elseif actionId == "bluetooth_meme" then
		local speaker = makePropPiece(
			"SpeakerBox",
			Vector3.new(1.45, 0.75, 0.65),
			CFrame.new(basePos + Vector3.new(0, 0.4, 0)),
			Color3.fromRGB(30, 41, 59),
			Enum.Material.Metal,
			propModel
		)
		makePropPiece(
			"SpeakerGlow",
			Vector3.new(1.25, 0.45, 0.12),
			CFrame.new(basePos + Vector3.new(0, 0.4, -0.34)),
			Color3.fromRGB(168, 85, 247),
			Enum.Material.Neon,
			propModel
		)
		propModel.PrimaryPart = speaker
	else
		-- mini_hotpot: Nồi lẩu mini đỏ kèm khói thơm bốc lên giúp cả lớp & Giám Thị dễ nhận diện
		local pot = makePropPiece(
			"MiniHotpotBase",
			Vector3.new(0.7, 1.35, 1.35),
			CFrame.new(basePos + Vector3.new(0, 0.38, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(220, 38, 38),
			Enum.Material.Metal,
			propModel,
			Enum.PartType.Cylinder
		)
		local broth = makePropPiece(
			"MiniHotpotBroth",
			Vector3.new(0.12, 1.15, 1.15),
			CFrame.new(basePos + Vector3.new(0, 0.74, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(251, 146, 60),
			Enum.Material.Neon,
			propModel,
			Enum.PartType.Cylinder
		)
		makePropPiece(
			"HotpotHandleL",
			Vector3.new(0.22, 0.16, 0.42),
			CFrame.new(basePos + Vector3.new(-0.74, 0.55, 0)),
			Color3.fromRGB(30, 41, 59),
			Enum.Material.Metal,
			propModel
		)
		makePropPiece(
			"HotpotHandleR",
			Vector3.new(0.22, 0.16, 0.42),
			CFrame.new(basePos + Vector3.new(0.74, 0.55, 0)),
			Color3.fromRGB(30, 41, 59),
			Enum.Material.Metal,
			propModel
		)
		makePropPiece(
			"HotpotGarnish",
			Vector3.new(0.32, 0.16, 0.32),
			CFrame.new(basePos + Vector3.new(0.2, 0.82, -0.15)),
			Color3.fromRGB(34, 197, 94),
			Enum.Material.SmoothPlastic,
			propModel
		)
		local steam = Instance.new("ParticleEmitter")
		steam.Texture = "rbxasset://textures/particles/smoke_main.dds"
		steam.Color = ColorSequence.new(Color3.fromRGB(255, 247, 237), Color3.fromRGB(254, 215, 170))
		steam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 0.95),
		})
		steam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		steam.Rate = 8
		steam.Lifetime = NumberRange.new(0.7, 1.2)
		steam.Speed = NumberRange.new(2.0, 4.0)
		steam.Parent = broth
		propModel.PrimaryPart = pot
	end

	propModel.Parent = mapFolder
	deskPropModelByDesk[deskIdx] = propModel
	deskPropActionByDesk[deskIdx] = actionId
end

local function updateEvidenceVisual(skipPositionSnap: boolean?)
	if not activeEvidence then
		evidenceFlightToken += 1
		if evidenceVisualPart then
			evidenceVisualPart:Destroy()
			evidenceVisualPart = nil
		end
		return
	end

	local slot = desks[activeEvidence.deskIndex]
	if not slot or not mapFolderRef then
		return
	end

	if not evidenceVisualPart then
		local p = Instance.new("Part")
		p.Name = "HotPotatoEvidencePart"
		p.Size = Vector3.new(1.7, 1.3, 1.7)
		p.Anchored = true
		p.CanCollide = false
		p.Color = Color3.fromRGB(239, 68, 68)
		p.Material = Enum.Material.Neon
		p.Parent = mapFolderRef

		local smoke = Instance.new("ParticleEmitter")
		smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
		smoke.Rate = 18
		smoke.Lifetime = NumberRange.new(0.6, 1.1)
		smoke.Speed = NumberRange.new(3, 6)
		smoke.Size = NumberSequence.new(0.5, 1.4)
		smoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		smoke.Color = ColorSequence.new(Color3.fromRGB(254, 240, 138), Color3.fromRGB(239, 68, 68))
		smoke.Parent = p

		local bbg = Instance.new("BillboardGui")
		bbg.Name = "EvidenceTag"
		bbg.Size = UDim2.fromOffset(180, 38)
		bbg.StudsOffset = Vector3.new(0, 2.2, 0)
		bbg.AlwaysOnTop = true
		bbg.Parent = p

		local txt = Instance.new("TextLabel")
		txt.Name = "Label"
		txt.Size = UDim2.fromScale(1, 1)
		txt.BackgroundColor3 = Color3.fromRGB(153, 27, 27)
		txt.BackgroundTransparency = 0.15
		txt.TextColor3 = Color3.fromRGB(254, 249, 195)
		txt.Font = Enum.Font.GothamBlack
		txt.TextScaled = true
		txt.Parent = bbg

		evidenceVisualPart = p
	end

	if evidenceVisualPart then
		evidenceVisualPart:SetAttribute("DeskIndex", activeEvidence.deskIndex)
		if skipPositionSnap ~= true then
			evidenceFlightToken += 1
			evidenceVisualPart.CFrame = CFrame.new(slot.position + Vector3.new(0, 3.55, 0))
		end
		local tag = evidenceVisualPart:FindFirstChild("EvidenceTag")
		local lbl = if tag then tag:FindFirstChild("Label") else nil
		if lbl and lbl:IsA("TextLabel") then
			local evName = GameConfig.EVIDENCE_NAMES[activeEvidence.evidenceId] or "Tang Vật Nóng!"
			lbl.Text = "🔥 " .. evName .. " (HẤT ĐI!)"
		end
	end
end

-- Hoạt ảnh vật thể Tang Vật Nóng bay vòng cung parabol giữa 2 bàn trong đúng 0.18 giây
local function animateEvidenceParabolicFlight(fromPos: Vector3, toPos: Vector3)
	updateEvidenceVisual(true)
	local partRef = evidenceVisualPart
	if not partRef then
		return
	end

	evidenceFlightToken += 1
	local myToken = evidenceFlightToken
	local startP = fromPos + Vector3.new(0, 3.55, 0)
	local endP = toPos + Vector3.new(0, 3.55, 0)
	local duration = 0.18
	local arcHeight = 4.2

	task.spawn(function()
		local elapsed = 0.0
		while elapsed < duration do
			if evidenceFlightToken ~= myToken or not partRef.Parent then
				return
			end
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local t = math.clamp(elapsed / duration, 0, 1)
			local linear = startP:Lerp(endP, t)
			local yOffset = 4 * arcHeight * t * (1 - t)
			partRef.CFrame = CFrame.new(linear.X, linear.Y + yOffset, linear.Z)
				* CFrame.Angles(t * math.pi * 2, t * math.pi * 1.5, 0)
		end
		if evidenceFlightToken == myToken and partRef.Parent then
			partRef.CFrame = CFrame.new(endP)
		end
	end)
end

local function spawnArcBeamEffect(fromPos: Vector3, toPos: Vector3, beamColor: Color3)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end
	local holder = Instance.new("Part")
	holder.Name = "TossArcFX"
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.Transparency = 1
	holder.Position = fromPos
	holder.Parent = mapFolder

	local a0 = Instance.new("Attachment")
	a0.WorldPosition = fromPos + Vector3.new(0, 3.4, 0)
	a0.Parent = holder

	local a1 = Instance.new("Attachment")
	a1.WorldPosition = toPos + Vector3.new(0, 3.4, 0)
	a1.Parent = holder

	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.CurveSize0 = 4.5
	beam.CurveSize1 = -4.5
	beam.Width0 = 0.55
	beam.Width1 = 0.25
	beam.FaceCamera = true
	beam.Color = ColorSequence.new(beamColor)
	beam.Parent = holder

	Debris:AddItem(holder, 0.35)
end

local function spawnFlyingChalkVisual(fromPos: Vector3, toPos: Vector3)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end
	local chalk = Instance.new("Part")
	chalk.Name = "FlyingChalkFX"
	chalk.Size = Vector3.new(0.25, 0.25, 0.7)
	chalk.Anchored = true
	chalk.CanCollide = false
	chalk.CanQuery = false
	chalk.Color = Color3.fromRGB(248, 250, 252)
	chalk.Material = Enum.Material.SmoothPlastic
	chalk.CFrame = CFrame.new(fromPos)
	chalk.Parent = mapFolder

	Debris:AddItem(chalk, 0.45)

	task.spawn(function()
		local duration = 0.22
		local elapsed = 0.0
		while elapsed < duration do
			if not chalk.Parent then
				return
			end
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local t = math.clamp(elapsed / duration, 0, 1)
			local pos = fromPos:Lerp(toPos, t) + Vector3.new(0, 4 * 3.0 * t * (1 - t), 0)
			chalk.CFrame = CFrame.new(pos) * CFrame.Angles(t * 10, t * 6, 0)
		end
		if chalk.Parent then
			chalk:Destroy()
		end
	end)
end

-- Nhãn chữ nổi 3D bay nhẹ tại hiện trường sự kiện (tự dọn bằng Debris, tăng hiệu ứng Roblox Moments)
local function spawnWorldCallout(worldPos: Vector3, text: string, textColor: Color3)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "WorldCalloutFX"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Position = worldPos
	anchor.Parent = mapFolder

	local bbg = Instance.new("BillboardGui")
	bbg.Size = UDim2.fromOffset(180, 36)
	bbg.StudsOffset = Vector3.new(0, 0.6, 0)
	bbg.AlwaysOnTop = true
	bbg.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextColor3 = textColor
	lbl.TextStrokeColor3 = Color3.fromRGB(15, 23, 42)
	lbl.TextStrokeTransparency = 0.1
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextScaled = true
	lbl.Parent = bbg

	Debris:AddItem(anchor, 1.35)

	task.spawn(function()
		local elapsed = 0.0
		local duration = 1.1
		while elapsed < duration do
			if not anchor.Parent then
				return
			end
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local t = math.clamp(elapsed / duration, 0, 1)
			anchor.Position = worldPos + Vector3.new(0, t * 2.8, 0)
			if t > 0.65 then
				lbl.TextTransparency = (t - 0.65) / 0.35
			end
		end
	end)
end

-- Phóng máy bay giấy 3D lượn vòng cung từ bàn học sinh lên phía Bảng Đen
local function spawnFlyingPaperPlaneVisual(fromDeskPos: Vector3)
	local mapFolder = mapFolderRef
	if not mapFolder then
		return
	end
	local startP = fromDeskPos + Vector3.new(0, 3.6, -0.5)
	local targetX = math.clamp(fromDeskPos.X * 0.45 + (math.random() * 8 - 4), -10, 10)
	local endP = Vector3.new(targetX, 7.2 + math.random() * 3.0, -25.8)

	local plane = Instance.new("Part")
	plane.Name = "FlyingPaperPlaneFX"
	plane.Size = Vector3.new(1.1, 0.12, 1.3)
	plane.Anchored = true
	plane.CanCollide = false
	plane.CanQuery = false
	plane.Color = Color3.fromRGB(248, 250, 252)
	plane.Material = Enum.Material.SmoothPlastic
	plane.CFrame = CFrame.lookAt(startP, endP)
	plane.Parent = mapFolder

	Debris:AddItem(plane, 1.05)

	task.spawn(function()
		local duration = 0.85
		local elapsed = 0.0
		local swaySign = if math.random() < 0.5 then -1 else 1
		while elapsed < duration do
			if not plane.Parent then
				return
			end
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local t = math.clamp(elapsed / duration, 0, 1)
			local nextT = math.min(1, t + 0.05)
			local pos = startP:Lerp(endP, t)
				+ Vector3.new(math.sin(t * math.pi * 2) * 1.4 * swaySign, math.sin(t * math.pi) * 3.2, 0)
			local lookTarget = startP:Lerp(endP, nextT)
				+ Vector3.new(math.sin(nextT * math.pi * 2) * 1.4 * swaySign, math.sin(nextT * math.pi) * 3.2, 0)
			if (lookTarget - pos).Magnitude > 0.01 then
				plane.CFrame = CFrame.lookAt(pos, lookTarget) * CFrame.Angles(0, 0, math.sin(t * math.pi * 2) * 0.35 * swaySign)
			end
		end
		if plane.Parent then
			plane:Destroy()
		end
	end)
end

local function detachSeatWeld(hum: Humanoid)
	local seatPart = hum.SeatPart
	if seatPart then
		local sw = seatPart:FindFirstChild("SeatWeld")
		if sw then
			sw:Destroy()
		end
	end
	hum.Sit = false
end

local function placePlayerInHallwayDirect(player: Player, zPos: number)
	local char = player.Character
	if not char then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum then
		return
	end
	detachSeatWeld(hum)
	char:SetAttribute("DeskIndex", nil)
	hum.PlatformStand = false
	hum.UseJumpPower = true
	hum.WalkSpeed = 18
	hum.JumpPower = 50
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = CFrame.new(GameConfig.HALLWAY_CENTER_X, 3.4, math.clamp(zPos, -22, 22)) * CFrame.Angles(0, -math.pi * 0.5, 0)
end

local function positionPlayerCharacterForRole(player: Player, deskIndex: number, isTeacher: boolean)
	local char = player.Character
	if not char then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum then
		return
	end

	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	hum.PlatformStand = false
	hum.UseJumpPower = true

	if isTeacher then
		detachSeatWeld(hum)
		char:SetAttribute("DeskIndex", nil)
		local phase = TeacherController.getPhase()
		if phase == "STUNNED_SLIP" then
			hum.WalkSpeed = 0
			hum.JumpPower = 0
			hum.PlatformStand = true
			root.CFrame = CFrame.new(0, 3.0, -21.8) * CFrame.Angles(math.rad(-75), math.pi, math.rad(14))
		elseif phase == "SCANNING_CLASS" then
			hum.WalkSpeed = 20
			hum.JumpPower = 50
			-- Z = -21.2 nằm gọn sau TeacherDesk (-19.0..-16.0), 0% kẹt bàn giáo viên
			root.CFrame = CFrame.new(0, 3.8, -21.2) * CFrame.Angles(0, math.pi, 0)
		else
			-- Pha WRITING_BOARD / WARNING_06S: đứng trên bục giảng quay mặt lên Bảng Đen (-Z)
			hum.WalkSpeed = 14
			hum.JumpPower = 0
			root.CFrame = CFrame.new(0, 3.8, -21.2)
		end
		return
	end

	if deskIndex >= 1 and deskIndex <= GameConfig.DESK_TOTAL then
		detachSeatWeld(hum)
		char:SetAttribute("DeskIndex", deskIndex)
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		local dPos = GameConfig.getDeskPosition(deskIndex)
		root.CFrame = CFrame.new(dPos.X, 3.2, dPos.Z + 2.1)
		local mapFolder = mapFolderRef
		local desksFolder = if mapFolder then mapFolder:FindFirstChild("Desks") else nil
		local deskModel = if desksFolder then desksFolder:FindFirstChild(string.format("Desk_%02d", deskIndex)) else nil
		local seat = if deskModel then deskModel:FindFirstChild("StudentSeat") else nil
		if seat and seat:IsA("Seat") and seat.Occupant == nil then
			seat:Sit(hum)
		end
	end
end

-- Đồng bộ tư thế & vận tốc vật lý cho Giám Thị PvP khi chuyển pha (viết bảng / xoay 180° quét lớp / ngã trượt vỏ chuối)
local function applyTeacherPvPPhasePose(phase: GameTypes.TeacherPhase)
	local curTeacher = TeacherController.getCurrentTeacher()
	if not curTeacher or not curTeacher.Character then
		return
	end
	local char = curTeacher.Character
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return
	end

	if phase == "STUNNED_SLIP" then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.PlatformStand = true
		root.AssemblyLinearVelocity = Vector3.zero
		local safeX = math.clamp(root.Position.X, -20.0, 20.0)
		local safeZ = math.clamp(root.Position.Z, -22.2, 22.0)
		root.CFrame = CFrame.new(safeX, math.max(2.6, root.Position.Y), safeZ)
			* CFrame.Angles(math.rad(-75), math.pi, math.rad(14))
	elseif phase == "SCANNING_CLASS" then
		hum.PlatformStand = false
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		hum.WalkSpeed = 20
		hum.JumpPower = 50
		root.AssemblyAngularVelocity = Vector3.zero
		local pos = root.Position
		-- Tránh đặt trùng hộp va chạm TeacherDesk (X trong [-3.25, 3.25], Z trong [-19.0, -16.0]) và kẹp biên phòng
		local safeX = math.clamp(pos.X, -20.0, 20.0)
		local rawZ = if math.abs(safeX) <= 4.0 and pos.Z > -19.8 and pos.Z < -15.0 then -21.2 else math.min(pos.Z, -14.5)
		local safeZ = math.clamp(rawZ, -23.5, -14.5)
		root.CFrame = CFrame.new(safeX, math.max(3.8, pos.Y), safeZ) * CFrame.Angles(0, math.pi, 0)
	elseif phase == "WRITING_BOARD" then
		hum.PlatformStand = false
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		hum.WalkSpeed = 14
		hum.JumpPower = 0
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.CFrame = CFrame.new(0, 3.8, -21.2)
	end
end

local function countActiveSeats(): number
	local activeSeats = 0
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 then
			activeSeats += 1
		end
	end
	return activeSeats
end

local function isAdjacentToAnyHuman(deskIdx: number): boolean
	local candidatePos = desks[deskIdx].position
	for _, slot in ipairs(desks) do
		if slot.occupantUserId > 0 and not slot.isBot then
			if (slot.position - candidatePos).Magnitude <= GameConfig.MAX_PASS_DISTANCE then
				return true
			end
		end
	end
	return false
end

local function spawnBotInSlot(slot: DeskOccupantState)
	local botId = -(100 + slot.deskIndex)
	local bName = BOT_NAMES[((slot.deskIndex - 1) % #BOT_NAMES) + 1] or ("Bot_" .. tostring(slot.deskIndex))
	setDeskOccupant(slot, botId, bName, true)
	slot.currentAction = "act_innocent"
	slot.inHallwayUntil = 0
	slot.roundScore = 0
	slot.roundFrames = 0
	slot.roundChalkSaves = 0
	spawnBotModelAtDesk(slot.deskIndex, bName)
	applyDeskSkinVisual(slot.deskIndex, "classic_wood")
	updateDeskPropVisual(slot.deskIndex)
end

-- Ưu tiên lấp Bot ngay quanh bàn người chơi thật (kể cả bàn VIP cuối lớp Desk_16!) trước rồi mới lấp đủ tối thiểu 8 bàn
local function rebalanceBots()
	local activeSeats = countActiveSeats()

	-- Bước 1: Bảo đảm mọi người chơi thật đều có bạn Bot ngồi kề trong bán kính hất 14.5 studs
	for _, slot in ipairs(desks) do
		if activeSeats >= GameConfig.MIN_ACTIVE_CLASS_SEATS then
			break
		end
		if slot.occupantUserId == 0 and isAdjacentToAnyHuman(slot.deskIndex) then
			spawnBotInSlot(slot)
			activeSeats += 1
		end
	end

	-- Bước 2: Lấp thêm cho đủ MIN_ACTIVE_CLASS_SEATS (8 bàn)
	for _, slot in ipairs(desks) do
		if activeSeats >= GameConfig.MIN_ACTIVE_CLASS_SEATS then
			break
		end
		if slot.occupantUserId == 0 then
			spawnBotInSlot(slot)
			activeSeats += 1
		end
	end

	-- Bước 3: Ngay cả khi đã đủ 8 bàn, nếu có người chơi thật (vd VIP bàn 16) chưa có ít nhất 2 bàn lân cận, thêm Bot kề cạnh
	for _, humanSlot in ipairs(desks) do
		if humanSlot.occupantUserId > 0 and not humanSlot.isBot then
			local neighborCount = 0
			for _, other in ipairs(desks) do
				if other.deskIndex ~= humanSlot.deskIndex and other.occupantUserId ~= 0 then
					if (other.position - humanSlot.position).Magnitude <= GameConfig.MAX_PASS_DISTANCE then
						neighborCount += 1
					end
				end
			end
			if neighborCount < 2 then
				for _, emptySlot in ipairs(desks) do
					if neighborCount >= 2 then
						break
					end
					if
						emptySlot.occupantUserId == 0
						and (emptySlot.position - humanSlot.position).Magnitude <= GameConfig.MAX_PASS_DISTANCE
					then
						spawnBotInSlot(emptySlot)
						neighborCount += 1
					end
				end
			end
		end
	end
end

function RoundAndEvidenceService.findDeskIndexByUserId(userId: number): number
	return deskIndexByUserId[userId] or 0
end

function RoundAndEvidenceService.isPlayerInHallway(player: Player): boolean
	local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if dIdx == 0 then
		return false
	end
	return desks[dIdx].inHallwayUntil > os.clock()
end

function RoundAndEvidenceService.fastForwardRoundForStudioTeacherTest()
	if RunService:IsStudio() and #Players:GetPlayers() == 1 then
		roundTimeLeft = math.min(roundTimeLeft, 2.5)
	end
end

local function reclaimOneFarthestBot(excludeDeskIdx: number)
	local bestBotDesk = 0
	local bestMinDistToHuman = -1.0
	for _, slot in ipairs(desks) do
		if slot.isBot and slot.deskIndex ~= excludeDeskIdx then
			local ev = activeEvidence
			local holdingEv = (ev ~= nil and ev.deskIndex == slot.deskIndex)
			if not holdingEv then
				local minHumanDist = math.huge
				for _, other in ipairs(desks) do
					if other.occupantUserId > 0 and not other.isBot then
						local d = (other.position - slot.position).Magnitude
						if d < minHumanDist then
							minHumanDist = d
						end
					end
				end
				if minHumanDist > bestMinDistToHuman then
					bestMinDistToHuman = minHumanDist
					bestBotDesk = slot.deskIndex
				end
			end
		end
	end
	if bestBotDesk > 0 then
		destroyBotModel(bestBotDesk)
		destroyDeskPropVisual(bestBotDesk)
		local s = desks[bestBotDesk]
		setDeskOccupant(s, 0, "", false)
		s.currentAction = "act_innocent"
		s.inHallwayUntil = 0
	end
end

function RoundAndEvidenceService.assignPlayerToDesk(player: Player)
	local teacher = TeacherController.getCurrentTeacher()
	local isTeacher = (teacher ~= nil and teacher.UserId == player.UserId)
	if not missionByUser[player.UserId] then
		assignRandomMission(player.UserId, isTeacher)
	end
	if isTeacher then
		positionPlayerCharacterForRole(player, 0, true)
		return
	end

	local existingIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if existingIdx > 0 then
		local slot = desks[existingIdx]
		if slot.inHallwayUntil <= os.clock() then
			positionPlayerCharacterForRole(player, existingIdx, false)
		else
			-- Chống gian lận bấm Reset Character để trốn phạt hành lang về lại lớp!
			placePlayerInHallwayDirect(player, slot.position.Z)
		end
		return
	end

	local prefersBackRow = MonetizationService.hasGamepass(player, "vip_backrow")
	local startIdx = if prefersBackRow then 16 else 1
	local endIdx = if prefersBackRow then 1 else 16
	local stepDir = if prefersBackRow then -1 else 1

	-- Chọn bàn ưu tiên hàng đầu (trống HOẶC có Bot) đúng theo hướng VIP (16..1) hoặc thường (1..16)
	local chosenIdx = 0
	local replacedBot = false
	for idx = startIdx, endIdx, stepDir do
		if desks[idx].occupantUserId == 0 or desks[idx].isBot then
			if desks[idx].isBot then
				replacedBot = true
				local ev = activeEvidence
				if ev and ev.deskIndex == idx then
					activeEvidence = nil
					updateEvidenceVisual()
				end
				destroyBotModel(idx)
				destroyDeskPropVisual(idx)
			end
			chosenIdx = idx
			break
		end
	end

	if chosenIdx > 0 then
		local slot = desks[chosenIdx]
		hallwayLaunchTimeByDesk[chosenIdx] = nil
		returnShieldUntilByDesk[chosenIdx] = nil
		setDeskOccupant(slot, player.UserId, player.DisplayName, false)
		slot.currentAction = "act_innocent"
		slot.inHallwayUntil = 0
		slot.roundScore = 0
		slot.roundFrames = 0
		slot.roundChalkSaves = 0
		updateDeskPropVisual(chosenIdx)
		local prof = DataProfileService.getProfile(player)
		applyDeskSkinVisual(chosenIdx, prof.EquippedDeskSkin)
		positionPlayerCharacterForRole(player, chosenIdx, false)

		-- Nếu ngồi vào ghế trống mà tổng số bàn đang vượt ngưỡng tối thiểu và vẫn còn Bot, thu hồi 1 Bot xa nhất
		if not replacedBot and countActiveSeats() > GameConfig.MIN_ACTIVE_CLASS_SEATS then
			reclaimOneFarthestBot(chosenIdx)
		end
		rebalanceBots()
	end
end

function RoundAndEvidenceService.relocateVipToBackRow(player: Player)
	local teacher = TeacherController.getCurrentTeacher()
	if teacher and teacher.UserId == player.UserId then
		return
	end
	local curIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if curIdx == 0 or curIdx >= 13 or desks[curIdx].inHallwayUntil > os.clock() then
		return
	end
	for idx = 16, 13, -1 do
		local ev = activeEvidence
		local botHoldsEvidence = (ev ~= nil and ev.deskIndex == idx)
		if (desks[idx].occupantUserId == 0 or desks[idx].isBot) and not botHoldsEvidence then
			local oldSlot = desks[curIdx]
			if desks[idx].isBot then
				destroyBotModel(idx)
				destroyDeskPropVisual(idx)
			end
			local newSlot = desks[idx]
			local prevScore = oldSlot.roundScore
			local prevFrames = oldSlot.roundFrames
			local prevSaves = oldSlot.roundChalkSaves
			local prevAct = oldSlot.currentAction
			local curEv = activeEvidence
			if curEv and curEv.deskIndex == curIdx then
				curEv.deskIndex = idx
				updateEvidenceVisual()
			end
			hallwayLaunchTimeByDesk[curIdx] = nil
			returnShieldUntilByDesk[curIdx] = nil
			hallwayLaunchTimeByDesk[idx] = nil
			returnShieldUntilByDesk[idx] = nil
			setDeskOccupant(oldSlot, 0, "", false)
			oldSlot.currentAction = "act_innocent"
			destroyDeskPropVisual(curIdx)
			applyDeskSkinVisual(curIdx, "classic_wood")

			setDeskOccupant(newSlot, player.UserId, player.DisplayName, false)
			newSlot.currentAction = prevAct
			newSlot.inHallwayUntil = 0
			newSlot.roundScore = prevScore
			newSlot.roundFrames = prevFrames
			newSlot.roundChalkSaves = prevSaves
			updateDeskPropVisual(idx)
			applyDeskSkinVisual(idx, DataProfileService.getProfile(player).EquippedDeskSkin)
			positionPlayerCharacterForRole(player, idx, false)
			rebalanceBots()
			notifyPlayer(player, string.format("👑 Đã chuyển bạn lên Bàn VIP Cuối Lớp (Bàn %02d)!", idx))
			return
		end
	end
end

function RoundAndEvidenceService.setPlayerPrankAction(player: Player, actionId: PrankActionId)
	if intermissionLeft > 0 then
		return
	end
	local teacher = TeacherController.getCurrentTeacher()
	if teacher and teacher.UserId == player.UserId then
		return
	end
	local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if dIdx == 0 then
		return
	end
	local slot = desks[dIdx]
	if slot.inHallwayUntil > os.clock() then
		notifyPlayer(player, "🚪 Bạn đang đứng phạt ngoài Hành Lang! Hãy ném phấn trêu Giám Thị!")
		return
	end

	slot.currentAction = actionId
	updateDeskPropVisual(dIdx)

	if actionId == "act_innocent" and activeEvidence and activeEvidence.deskIndex == dIdx then
		notifyPlayer(player, "⚠️ Tang Vật Nóng vẫn còn trên mặt bàn! Bấm HẤT ĐỔ TỘI BÀN BÊN ngay!")
	end
end

function RoundAndEvidenceService.spawnHotEvidenceOnDesk(targetDeskIdx: number, initiatorUserId: number): boolean
	local slot = desks[targetDeskIdx]
	if not slot or slot.occupantUserId == 0 or slot.inHallwayUntil > os.clock() then
		return false
	end
	local evId = EVIDENCE_KEYS[math.random(1, #EVIDENCE_KEYS)]
	activeEvidence = {
		evidenceId = evId,
		deskIndex = targetDeskIdx,
		lastPasserUserId = initiatorUserId,
		lastPassTime = os.clock(),
		passChainCount = 0,
		spawnTime = os.clock(),
	}
	RagdollService.playDetachedWorldSound(slot.position + Vector3.new(0, 3.2, 0), "rbxassetid://12222152", 0.55, 1.15)
	updateEvidenceVisual()
	return true
end

function RoundAndEvidenceService.canSpawnOpponentHotpotBomb(buyer: Player): boolean
	-- Không cho thả Lẩu Siêu Cay trong giờ ra chơi hoặc giữa pha SCANNING_CLASS để đảm bảo công bằng 0.60s
	if intermissionLeft > 0 or TeacherController.getPhase() == "SCANNING_CLASS" then
		return false
	end
	local now = os.clock()
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.occupantUserId ~= buyer.UserId and slot.inHallwayUntil <= now then
			return true
		end
	end
	return false
end

function RoundAndEvidenceService.spawnRandomOpponentHotpotBomb(buyer: Player): boolean
	if intermissionLeft > 0 or TeacherController.getPhase() == "SCANNING_CLASS" then
		return false
	end
	local candidates: { number } = {}
	local now = os.clock()
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.occupantUserId ~= buyer.UserId and slot.inHallwayUntil <= now then
			table.insert(candidates, slot.deskIndex)
		end
	end
	if #candidates == 0 then
		notifyPlayer(buyer, "Chưa có đối thủ nào đang ngồi trong lớp để thả Lẩu Siêu Cay!")
		return false
	end
	local pickedDesk = candidates[math.random(1, #candidates)]
	activeEvidence = {
		evidenceId = "boiling_hotpot",
		deskIndex = pickedDesk,
		lastPasserUserId = buyer.UserId,
		lastPassTime = now,
		passChainCount = 0,
		spawnTime = now,
	}
	RagdollService.playDetachedWorldSound(desks[pickedDesk].position + Vector3.new(0, 3.2, 0), "rbxassetid://12222152", 0.65, 1.0)
	updateEvidenceVisual()
	return true
end

local function executeEvidencePassFromDesk(
	fromDeskIdx: number,
	passerUserId: number,
	passerName: string,
	maxDist: number,
	preferredTargetDesk: number
): (boolean, string)
	local now = os.clock()
	if not activeEvidence or activeEvidence.deskIndex ~= fromDeskIdx then
		return false, "Bàn không có Tang Vật Nóng!"
	end
	if activeEvidence.passChainCount >= GameConfig.MAX_PASS_CHAIN_PER_WARNING then
		return false, "Tang vật đã quá nóng (đạt trần 5 lần chuyền lượt này)!"
	end

	local myPos = desks[fromDeskIdx].position
	local chosenTarget = 0
	local bestDist = math.huge

	-- Kiểm tra trực tiếp bàn đích người chơi chủ động chạm vào trước
	if preferredTargetDesk >= 1 and preferredTargetDesk <= GameConfig.DESK_TOTAL and preferredTargetDesk ~= fromDeskIdx then
		local prefSlot = desks[preferredTargetDesk]
		if prefSlot and prefSlot.occupantUserId ~= 0 and prefSlot.inHallwayUntil <= now then
			local prefDist = (prefSlot.position - myPos).Magnitude
			local prefShield = returnShieldUntilByDesk[preferredTargetDesk] or 0
			if prefDist > maxDist then
				return false, string.format("Bàn %02d nằm ngoài tầm hất (%.1f/%.1f studs)!", preferredTargetDesk, prefDist, maxDist)
			end
			if now < prefShield then
				return false, "🛡️ Bàn đó vừa hất xong, đang có khiên chống trả ngược 0.45s!"
			end
			chosenTarget = preferredTargetDesk
		end
	end

	-- Tự chọn bàn láng giềng hợp lệ gần nhất KHÔNG vi phạm khiên chống Ping-Pong 0.45s
	if chosenTarget == 0 then
		for _, slot in ipairs(desks) do
			if slot.deskIndex ~= fromDeskIdx and slot.occupantUserId ~= 0 and slot.inHallwayUntil <= now then
				local shieldUntil = returnShieldUntilByDesk[slot.deskIndex] or 0
				local dist = (slot.position - myPos).Magnitude
				if dist <= maxDist and now >= shieldUntil and dist < bestDist then
					bestDist = dist
					chosenTarget = slot.deskIndex
				end
			end
		end
	end

	if chosenTarget == 0 then
		return false, "🛡️ Các bạn ngồi cạnh đang có khiên chống trả ngược hoặc không có ai trong tầm hất!"
	end

	returnShieldUntilByDesk[fromDeskIdx] = now + GameConfig.PASS_RETURN_SHIELD_SEC
	activeEvidence.deskIndex = chosenTarget
	activeEvidence.lastPasserUserId = passerUserId
	activeEvidence.lastPassTime = now
	activeEvidence.passChainCount += 1

	local targetPos = desks[chosenTarget].position
	spawnArcBeamEffect(myPos, targetPos, Color3.fromRGB(249, 115, 22))
	RagdollService.playDetachedWorldSound(myPos, "rbxassetid://12222216", 0.55, 1.25)
	animateEvidenceParabolicFlight(myPos, targetPos)

	local victimSlot = desks[chosenTarget]
	if not victimSlot.isBot then
		local victimPlayer = Players:GetPlayerByUserId(victimSlot.occupantUserId)
		if victimPlayer then
			notifyPlayer(victimPlayer, "😱 " .. passerName .. " vừa ném Tang Vật Nóng sang bàn bạn! HẤT ĐỔ TỘI NGAY!")
		end
	end
	return true, victimSlot.occupantName
end

function RoundAndEvidenceService.tryPassHotEvidence(player: Player, preferredTargetDesk: number): (boolean, string)
	if intermissionLeft > 0 then
		return false, "🔔 Đang giờ ra chơi chuyển tiết!"
	end
	local now = os.clock()
	local myDeskIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if myDeskIdx == 0 or desks[myDeskIdx].inHallwayUntil > now then
		return false, "Bạn không ngồi tại bàn để hất tang vật!"
	end

	local profile = DataProfileService.getProfile(player)
	local hasLongArm = (profile.OwnedUpgrades["long_arm_toss"] == true)
	local passCooldown = if hasLongArm then GameConfig.UPGRADED_PASS_COOLDOWN_SEC else GameConfig.PASS_COOLDOWN_SEC

	local prevPass = lastPassClockByUser[player.UserId] or 0
	if (now - prevPass) < passCooldown then
		return false, string.format("Tay đang lấy đà hất tiếp (%.2fs)!", passCooldown)
	end

	local maxDist = if hasLongArm then GameConfig.UPGRADED_PASS_DISTANCE else GameConfig.MAX_PASS_DISTANCE

	local ok, targetOrReason = executeEvidencePassFromDesk(
		myDeskIdx,
		player.UserId,
		player.DisplayName,
		maxDist,
		preferredTargetDesk
	)
	if ok then
		lastPassClockByUser[player.UserId] = now
		local isClutchWindow = (TeacherController.getPhase() == "WARNING_06S")
		if isClutchWindow and not clutchRewardedInCycle[player.UserId] then
			clutchRewardedInCycle[player.UserId] = true
			local has2x = MonetizationService.hasGamepass(player, "royal_snack_pack")
			local clutchMult = if activeEventId == "double_coins" then 2 else 1
			local clutchCoins = GameConfig.CLUTCH_PASS_BONUS_COINS * clutchMult
			DataProfileService.addCoins(player, clutchCoins, has2x)
			desks[myDeskIdx].roundScore += 20
			notifyPlayer(
				player,
				"⚡ CLUTCH PASS PHÚT CHÓT! Hất sang bàn "
					.. targetOrReason
					.. " (+"
					.. tostring(clutchCoins)
					.. " Xu)!"
			)
		else
			notifyPlayer(player, "🔥 Đã hất tang vật đổ tội sang bàn của " .. targetOrReason .. "!")
		end
	else
		notifyPlayer(player, targetOrReason)
	end
	return ok, targetOrReason
end

local function punishSlotToHallway(slot: DeskOccupantState, reasonLabel: string, framerUserId: number, teacherBonusCoins: number)
	local now = os.clock()
	local penaltySec = GameConfig.BASE_HALLWAY_PENALTY_SEC

	if not slot.isBot then
		local p = Players:GetPlayerByUserId(slot.occupantUserId)
		if p then
			local prof = DataProfileService.getProfile(p)
			if prof.OwnedUpgrades["backpack_pad"] == true then
				penaltySec = GameConfig.UPGRADED_HALLWAY_PENALTY_SEC
			end
		end
	end

	-- Cập nhật trạng thái phạt hành lang TRƯỚC khi phóng Ragdoll để kiểm tra race-condition luôn chính xác
	hallwayLaunchTimeByDesk[slot.deskIndex] = now
	slot.inHallwayUntil = now + penaltySec
	slot.currentAction = "act_innocent"
	if not slot.isBot and slot.occupantUserId > 0 then
		streakTicksByUser[slot.occupantUserId] = 0
	end
	updateDeskPropVisual(slot.deskIndex)
	spawnWorldCallout(slot.position + Vector3.new(0, 5.2, 0), "💥 BỊ BẮT!", Color3.fromRGB(252, 165, 165))

	if not slot.isBot then
		local p = Players:GetPlayerByUserId(slot.occupantUserId)
		if p then
			if p.Character then
				p.Character:SetAttribute("DeskIndex", nil)
			end
			if remotesRef then
				local targetUid = p.UserId
				local targetDeskIdx = slot.deskIndex
				RagdollService.launchPlayerOutWindow(p, remotesRef.clientImpulse, function(): boolean
					local s = desks[targetDeskIdx]
					return s ~= nil and s.occupantUserId == targetUid and s.inHallwayUntil > os.clock()
				end)
			end
			notifyPlayer(p, "💥 BỊ BẮT QUẢ TANG (" .. reasonLabel .. ")! Bay ra hành lang " .. tostring(penaltySec) .. "s — Ném phấn trả đũa đi!")
		end
	else
		local botModel = botModelsByDesk[slot.deskIndex]
		if botModel then
			updateBotExpressiveVisual(slot, os.clock())
			RagdollService.launchBotDummyOutWindow(botModel, slot.position + Vector3.new(0, 2.8, 2.0))
		end
	end

	if framerUserId > 0 and framerUserId ~= slot.occupantUserId then
		local framer = Players:GetPlayerByUserId(framerUserId)
		if framer then
			local has2x = MonetizationService.hasGamepass(framer, "royal_snack_pack")
			local eventExtra = if activeEventId == "spicy_hotpot_rush" then 15 else 0
			local eventMult = if activeEventId == "double_coins" then 2 else 1
			local frameCoins = (GameConfig.FRAME_SUCCESS_BONUS_COINS + eventExtra) * eventMult
			DataProfileService.addCoins(framer, frameCoins, has2x)
			local fProf = DataProfileService.getProfile(framer)
			fProf.FriendsFramed += 1
			DataProfileService.syncLeaderstats(framer)
			tryCompleteMission(framer, "frame_one")
			local fDesk = RoundAndEvidenceService.findDeskIndexByUserId(framerUserId)
			if fDesk > 0 then
				desks[fDesk].roundFrames += 1
				desks[fDesk].roundScore += 45
				spawnWorldCallout(
					desks[fDesk].position + Vector3.new(0, 5.4, 0),
					string.format("😈 ĐỔ TỘI +%d XU!", frameCoins),
					Color3.fromRGB(253, 224, 71)
				)
			end
			notifyPlayer(framer, string.format("😈 ĐỔ TỘI ĐỈNH CAO! %s bay qua cửa sổ thay bạn (+%d Xu)!", slot.occupantName, frameCoins))
		end
	end

	local teacher = TeacherController.getCurrentTeacher()
	if teacher and teacherBonusCoins > 0 then
		local has2x = MonetizationService.hasGamepass(teacher, "royal_snack_pack")
		local eventMult = if activeEventId == "double_coins" then 2 else 1
		local finalTeacherBonus = teacherBonusCoins * eventMult
		DataProfileService.addCoins(teacher, finalTeacherBonus, has2x)
		local tProf = DataProfileService.getProfile(teacher)
		tProf.TeacherCatches += 1
		local tCatches = (teacherRoundCatchesByUser[teacher.UserId] or 0) + 1
		teacherRoundCatchesByUser[teacher.UserId] = tCatches
		if tCatches >= 2 then
			tryCompleteMission(teacher, "teacher_catch_2")
		end
		notifyPlayer(teacher, "👨‍🏫 Bắt trúng " .. slot.occupantName .. "! (+" .. tostring(finalTeacherBonus) .. " Xu Giám Thị)")
	end
end

function RoundAndEvidenceService.scanAndCatchViolators()
	local now = os.clock()
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.inHallwayUntil <= now then
			local ev = activeEvidence
			local hasEvidenceHere = (ev ~= nil and ev.deskIndex == slot.deskIndex)
			local actDef = GameConfig.PRANK_ACTIONS[slot.currentAction]
			local caughtDoingPrank = (actDef ~= nil and not actDef.isSafeWhenScanned)

			if hasEvidenceHere and ev then
				local evName = GameConfig.EVIDENCE_NAMES[ev.evidenceId] or "Tang vật"
				local framerId = ev.lastPasserUserId
				activeEvidence = nil
				updateEvidenceVisual()
				punishSlotToHallway(slot, evName, framerId, 18)
			elseif caughtDoingPrank and actDef then
				punishSlotToHallway(slot, actDef.name, 0, 18)
			end
		end
	end
end

function RoundAndEvidenceService.sweepBlatantEvidenceAtEndOfPvpScan()
	if not activeEvidence then
		return
	end
	local slot = desks[activeEvidence.deskIndex]
	if slot and slot.occupantUserId ~= 0 and slot.inHallwayUntil <= os.clock() then
		local evName = GameConfig.EVIDENCE_NAMES[activeEvidence.evidenceId] or "Tang vật"
		local framerId = activeEvidence.lastPasserUserId
		activeEvidence = nil
		updateEvidenceVisual()
		punishSlotToHallway(slot, evName .. " bốc khói giữa lớp", framerId, 15)
	else
		activeEvidence = nil
		updateEvidenceVisual()
	end
end

function RoundAndEvidenceService.handleTeacherPvPInspectDesk(teacherPlayer: Player, targetDeskIdx: number)
	if intermissionLeft > 0 then
		notifyPlayer(teacherPlayer, "🔔 Đang giờ ra chơi chuyển tiết — Chờ hết đếm ngược để bắt đầu!")
		return
	end
	local curTeacher = TeacherController.getCurrentTeacher()
	if not curTeacher or curTeacher.UserId ~= teacherPlayer.UserId then
		return
	end

	if targetDeskIdx == 0 or TeacherController.getPhase() == "WRITING_BOARD" then
		local ok, msg = TeacherController.triggerPvPTurnAround(teacherPlayer)
		if ok then
			RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12222084", 0.72, 1.55)
		end
		notifyPlayer(teacherPlayer, msg)
		return
	end

	if TeacherController.getPhase() ~= "SCANNING_CLASS" then
		return
	end

	local slot = desks[targetDeskIdx]
	if not slot or slot.occupantUserId == 0 or slot.inHallwayUntil > os.clock() then
		return
	end

	local hasEvidenceHere = (activeEvidence ~= nil and activeEvidence.deskIndex == targetDeskIdx)
	local actDef = GameConfig.PRANK_ACTIONS[slot.currentAction]
	local isGuilty = hasEvidenceHere or (actDef ~= nil and not actDef.isSafeWhenScanned)

	if isGuilty then
		local framerId = if hasEvidenceHere and activeEvidence then activeEvidence.lastPasserUserId else 0
		if hasEvidenceHere then
			activeEvidence = nil
			updateEvidenceVisual()
		end
		punishSlotToHallway(slot, "Giám Thị PvP bắt tận tay", framerId, 35)
	else
		TeacherController.applySlipStun()
		applyTeacherPvPPhasePose("STUNNED_SLIP")
		spawnWorldCallout(GameConfig.PODIUM_POSITION + Vector3.new(0, 5.0, 0), "🍌 BẮT NHẦM! TRƯỢT CHUỐI!", Color3.fromRGB(253, 224, 71))
		RagdollService.playDetachedWorldSound(GameConfig.PODIUM_POSITION, "rbxassetid://12222124", 0.75, 0.95)
		notifyPlayer(teacherPlayer, "🍌 BẮT NHẦM HỌC SINH NGOAN! Bạn bị trượt vỏ chuối choáng 2.2 giây!")
		if not slot.isBot then
			local innocent = Players:GetPlayerByUserId(slot.occupantUserId)
			if innocent then
				-- Chống 2 người thông đồng bắt oan farm Xu vô hạn: tối đa 1 lần đền bù / cặp / tiết (và cách ít nhất 20s)
				local pairKey = tostring(teacherPlayer.UserId) .. ":" .. tostring(innocent.UserId)
				local nowClock = os.clock()
				local rec = falseReportCompByPair[pairKey]
				if rec and (rec.round == roundNumber or (nowClock - rec.lastAt) < 20.0) then
					notifyPlayer(innocent, "😇 Giám Thị bắt nhầm bạn! (Đã nhận đền bù bắt oan ở tiết này rồi)")
				else
					falseReportCompByPair[pairKey] = { round = roundNumber, lastAt = nowClock }
					local has2x = MonetizationService.hasGamepass(innocent, "royal_snack_pack")
					DataProfileService.addCoins(innocent, GameConfig.INNOCENT_ACCUSED_COMPENSATION, has2x)
					notifyPlayer(innocent, "😇 Giám Thị bắt oan bạn! Nhận đền bù +25 Xu Quậy Phá!")
				end
			end
		end
	end
end

local function checkHallwayActionCooldown(userId: number, actionId: string, cooldownSec: number): (boolean, number)
	local now = os.clock()
	local key = tostring(userId) .. ":" .. actionId
	local readyAt = hallwayCooldownByUserKey[key] or 0
	if now < readyAt then
		return false, readyAt - now
	end
	hallwayCooldownByUserKey[key] = now + cooldownSec
	return true, 0
end

function RoundAndEvidenceService.handleHallwayAction(player: Player, actionId: string)
	if intermissionLeft > 0 then
		notifyPlayer(player, "🔔 Đang giờ ra chơi chuyển tiết!")
		return
	end
	local now = os.clock()
	local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if dIdx == 0 or desks[dIdx].inHallwayUntil <= now then
		notifyPlayer(player, "Chiêu này chỉ dùng khi đang đứng phạt ngoài Hành Lang!")
		return
	end

	local slot = desks[dIdx]
	local prof = DataProfileService.getProfile(player)
	local has2x = MonetizationService.hasGamepass(player, "royal_snack_pack")
	local cdScale = if activeEventId == "chalk_frenzy" then 0.5 else 1.0

	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local originZ = if root and root:IsA("BasePart") then root.Position.Z else slot.position.Z
	local windowOrigin = Vector3.new(GameConfig.LEFT_WINDOW_WALL_X - 1.5, 6.2, math.clamp(originZ, -20, 20))
	local podiumTarget = GameConfig.PODIUM_POSITION + Vector3.new(0, 3.0, 0)

	if actionId == "toss_chalk" then
		local okCd, remain = checkHallwayActionCooldown(player.UserId, "toss_chalk", GameConfig.CHALK_ACTION_COOLDOWN_SEC * cdScale)
		if not okCd then
			notifyPlayer(player, string.format("⏳ Đang nhặt viên phấn mới (%.1fs)!", remain))
			return
		end

		spawnArcBeamEffect(windowOrigin, GameConfig.PODIUM_POSITION, Color3.fromRGB(248, 250, 252))
		spawnFlyingChalkVisual(windowOrigin, podiumTarget)
		RagdollService.playDetachedWorldSound(podiumTarget, "rbxassetid://12222084", 0.65, 1.3)
		RagdollService.playChalkDustBurst(podiumTarget)

		local savedClass = TeacherController.applyChalkDistract()
		local upgraded = prof.OwnedUpgrades["sniper_chalk"] == true
		local baseReward = if upgraded then GameConfig.CHALK_UPGRADED_REWARD_COINS else GameConfig.CHALK_BASE_REWARD_COINS
		local frenzyBonus = if activeEventId == "chalk_frenzy" then 10 else 0
		local eventMult = if activeEventId == "double_coins" then 2 else 1
		local reward = (baseReward + frenzyBonus) * eventMult
		local shaveSec = if upgraded then 4.5 else 3.0

		DataProfileService.addCoins(player, reward, has2x)
		tryCompleteMission(player, "chalk_hit")
		slot.inHallwayUntil = math.max(now + 0.3, slot.inHallwayUntil - shaveSec)

		if savedClass then
			table.clear(clutchRewardedInCycle)
			if activeEvidence then
				activeEvidence.passChainCount = 0
			end
			prof.HallwaySaves += 1
			slot.roundChalkSaves += 1
			slot.roundScore += 35
			applyTeacherPvPPhasePose("WRITING_BOARD")
			spawnWorldCallout(podiumTarget + Vector3.new(0, 2.2, 0), "🎯 CỨU CẢ LỚP!", Color3.fromRGB(125, 211, 252))
			broadcastToast("🎯 " .. player.DisplayName .. " ném phấn từ ngoài cửa sổ đánh lạc hướng Giám Thị, cứu cả lớp!")
		else
			slot.roundScore += 15
			notifyPlayer(player, "🎯 Ném phấn trúng bảng! +" .. tostring(reward) .. " Xu & giảm " .. tostring(shaveSec) .. "s phạt!")
		end
	elseif actionId == "throw_banana" then
		if TeacherController.isBananaTrapArmed() then
			notifyPlayer(player, "🍌 Trên bục giảng đã có sẵn bẫy vỏ chuối rồi!")
			return
		end
		local okCd, remain = checkHallwayActionCooldown(player.UserId, "throw_banana", GameConfig.BANANA_ACTION_COOLDOWN_SEC * cdScale)
		if not okCd then
			notifyPlayer(player, string.format("⏳ Chờ %.1fs mới bóc xong vỏ chuối mới!", remain))
			return
		end
		if TeacherController.armBananaTrap() then
			spawnArcBeamEffect(windowOrigin, GameConfig.PODIUM_POSITION, Color3.fromRGB(250, 204, 21))
			RagdollService.playDetachedWorldSound(GameConfig.PODIUM_POSITION, "rbxassetid://12222216", 0.55, 1.1)
			local eventMult = if activeEventId == "double_coins" then 2 else 1
			local bananaCoins = 12 * eventMult
			DataProfileService.addCoins(player, bananaCoins, has2x)
			notifyPlayer(player, string.format("🍌 Đã quăng vỏ chuối lên bục giảng (+%d Xu)! Lượt quay đầu tới Giám Thị sẽ trượt ngã!", bananaCoins))
		end
	elseif actionId == "beg_pardon" then
		local okCd, remain = checkHallwayActionCooldown(player.UserId, "beg_pardon", GameConfig.BEG_ACTION_COOLDOWN_SEC * cdScale)
		if not okCd then
			notifyPlayer(player, string.format("🙏 Đừng năn nỉ dồn dập quá, chờ %.1fs!", remain))
			return
		end
		slot.inHallwayUntil = math.max(now + 0.2, slot.inHallwayUntil - 2.2)
		notifyPlayer(player, "🙏 Năn nỉ thành công! Giảm thêm 2.2 giây đứng hành lang.")
	end
end

function RoundAndEvidenceService.grantHallwayPardon(player: Player)
	local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
	if dIdx == 0 then
		return
	end
	local slot = desks[dIdx]
	if slot.inHallwayUntil <= os.clock() then
		-- Hoàn thưởng công bằng nếu người chơi hết phạt ngay trong lúc xác nhận thanh toán Robux
		local has2x = MonetizationService.hasGamepass(player, "royal_snack_pack")
		DataProfileService.addCoins(player, 60, has2x)
		notifyPlayer(player, "📜 Bạn vừa tự vào lớp xong! Đã hoàn thưởng +60 Xu Quậy Phá thay thế!")
		return
	end
	RagdollService.cancelPendingLaunch(player.UserId)
	slot.inHallwayUntil = 0
	updateDeskPropVisual(dIdx)
	positionPlayerCharacterForRole(player, dIdx, false)
end

function RoundAndEvidenceService.handleBuyF2PUpgrade(player: Player, commandId: string)
	local prof = DataProfileService.getProfile(player)

	-- 1. Lưu cài đặt máy yếu & âm thanh bền vững (`pref:<key>:<0|1>`)
	if string.sub(commandId, 1, 5) == "pref:" then
		local rest = string.sub(commandId, 6)
		local colonPos = string.find(rest, ":", 1, true)
		if colonPos then
			local prefKey = string.sub(rest, 1, colonPos - 1)
			local prefVal = string.sub(rest, colonPos + 1)
			DataProfileService.setClientPref(player, prefKey, prefVal == "1")
		end
		return
	end

	-- 1b. Biểu cảm / Quick-Chat 1 chạm (`emote:<id>`) hiện bóng nổi 3D trên đầu (cooldown 2.0s chống spam)
	if string.sub(commandId, 1, 6) == "emote:" then
		local emoteId = string.sub(commandId, 7)
		local now = os.clock()
		local prevEmote = lastEmoteClockByUser[player.UserId] or 0
		if (now - prevEmote) < GameConfig.EMOTE_COOLDOWN_SEC then
			return
		end
		local emDef: GameTypes.ClassroomEmoteDef? = nil
		for _, item in ipairs(GameConfig.CLASSROOM_EMOTES) do
			if item.id == emoteId then
				emDef = item
				break
			end
		end
		if not emDef then
			return
		end
		lastEmoteClockByUser[player.UserId] = now
		local char = player.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local origin: Vector3
		if root and root:IsA("BasePart") then
			origin = root.Position + Vector3.new(0, 3.4, 0)
		else
			local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
			origin = if dIdx > 0
				then (desks[dIdx].position + Vector3.new(0, 4.8, 0))
				else (GameConfig.PODIUM_POSITION + Vector3.new(0, 5.2, 0))
		end
		spawnWorldCallout(origin, player.DisplayName .. ": " .. emDef.calloutText, emDef.color)
		RagdollService.playDetachedWorldSound(origin, "rbxassetid://12222084", 0.35, 1.45)
		return
	end

	-- 2. Mua hoặc trang bị Skin Bàn Học 3D (`skin:<skinId>`)
	if string.sub(commandId, 1, 5) == "skin:" then
		local skinId = string.sub(commandId, 6)
		local skinDef = findDeskSkinDef(skinId)
		if skinDef.id ~= skinId then
			return
		end
		if prof.OwnedDeskSkins[skinId] ~= true then
			if not DataProfileService.spendCoins(player, skinDef.costCoins) then
				notifyPlayer(player, "🪙 Chưa đủ Xu mở khóa skin (" .. tostring(prof.PrankCoins) .. "/" .. tostring(skinDef.costCoins) .. " Xu)!")
				return
			end
			prof.OwnedDeskSkins[skinId] = true
			notifyPlayer(player, "✨ Đã mở khóa & trang bị " .. skinDef.name .. "!")
		else
			notifyPlayer(player, "🪑 Đã trang bị " .. skinDef.name .. "!")
		end
		DataProfileService.setEquippedDeskSkin(player, skinId)
		local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
		if dIdx > 0 then
			applyDeskSkinVisual(dIdx, skinId)
		end
		return
	end

	-- 3. Mua 4 nâng cấp gameplay F2P
	if prof.OwnedUpgrades[commandId] == true then
		notifyPlayer(player, "✅ Bạn đã nâng cấp món này rồi!")
		return
	end

	for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
		if upg.id == commandId then
			if not DataProfileService.spendCoins(player, upg.costCoins) then
				notifyPlayer(player, "🪙 Chưa đủ Xu Quậy Phá (" .. tostring(prof.PrankCoins) .. "/" .. tostring(upg.costCoins) .. " Xu)!")
				return
			end
			prof.OwnedUpgrades[commandId] = true
			notifyPlayer(player, "🎉 Đã sắm thành công " .. upg.name .. "!")
			return
		end
	end
end

local function stepHallwayRecovery()
	local now = os.clock()
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.inHallwayUntil > 0 and now >= slot.inHallwayUntil then
			slot.inHallwayUntil = 0
			updateDeskPropVisual(slot.deskIndex)
			if slot.isBot then
				local bm = botModelsByDesk[slot.deskIndex]
				if bm then
					RagdollService.cancelBotLaunch(bm)
					bm:PivotTo(CFrame.new(slot.position.X, 2.8, slot.position.Z + 2.0))
					updateBotExpressiveVisual(slot, now)
				end
			else
				local p = Players:GetPlayerByUserId(slot.occupantUserId)
				if p then
					RagdollService.cancelPendingLaunch(p.UserId)
					positionPlayerCharacterForRole(p, slot.deskIndex, false)
					notifyPlayer(p, "🏃 Hết giờ phạt hành lang! Quay lại bàn quậy tiếp thôi!")
				end
			end
		end
	end
end

-- Bảo vệ biên tọa độ chống exploit dịch chuyển/vượt cửa sổ/rơi vực cho đủ cả 3 vai trò (chạy nhẹ 4Hz)
local function stepSpatialSecurityGuards()
	local now = os.clock()
	local curTeacher = TeacherController.getCurrentTeacher()
	if curTeacher and curTeacher.Character then
		local tRoot = curTeacher.Character:FindFirstChild("HumanoidRootPart")
		if tRoot and tRoot:IsA("BasePart") then
			local tp = tRoot.Position
			local phase = TeacherController.getPhase()
			local outOfMap = tp.X < (GameConfig.LEFT_WINDOW_WALL_X + 0.5)
				or tp.X > 24.5
				or tp.Y < -2.0
				or math.abs(tp.Z) > 27.5
			-- Chống Giám Thị PvP đi xuống dãy bàn soi trộm học sinh trong lúc đang phải viết bảng (WRITING_BOARD / WARNING_06S)
			local leftPodiumEarly = (phase == "WRITING_BOARD" or phase == "WARNING_06S")
				and (tp.Z > -14.5 or math.abs(tp.X) > 11.5)
			if outOfMap or leftPodiumEarly then
				positionPlayerCharacterForRole(curTeacher, 0, true)
			end
		end
	end

	for _, slot in ipairs(desks) do
		if slot.occupantUserId > 0 and not slot.isBot then
			local p = Players:GetPlayerByUserId(slot.occupantUserId)
			local root = if p and p.Character then p.Character:FindFirstChild("HumanoidRootPart") else nil
			if p and root and root:IsA("BasePart") then
				local rp = root.Position
				if slot.inHallwayUntil > now then
					local launchedAt = hallwayLaunchTimeByDesk[slot.deskIndex] or 0
					if (now - launchedAt) > 1.25 then
						if
							rp.X > (GameConfig.LEFT_WINDOW_WALL_X - 0.8)
							or rp.X < -40.5
							or rp.Y < -2.0
							or math.abs(rp.Z) > 27.5
						then
							placePlayerInHallwayDirect(p, rp.Z)
						end
					end
				else
					local expectedSeatPos = Vector3.new(slot.position.X, 3.2, slot.position.Z + 2.1)
					if (rp - expectedSeatPos).Magnitude > 6.5 or rp.Y < -2.0 then
						positionPlayerCharacterForRole(p, slot.deskIndex, false)
					end
				end
			end
		end
	end
end

-- AI Bot bạn cùng lớp chạy theo chu kỳ cố định 0.15s (độc lập FPS, phản xạ tự nhiên và có lúc hốt hoảng chậm nhịp)
local function stepBotAiTick()
	local now = os.clock()
	local phase = TeacherController.getPhase()

	for _, slot in ipairs(desks) do
		if slot.isBot and slot.occupantUserId ~= 0 and slot.inHallwayUntil <= now then
			if phase == "WRITING_BOARD" then
				if slot.currentAction == "act_innocent" and math.random() < 0.14 then
					local botPranks: { PrankActionId } = { "crispy_drumstick", "boba_straw", "paper_plane", "bluetooth_meme", "mini_hotpot" }
					slot.currentAction = botPranks[math.random(1, #botPranks)]
					updateDeskPropVisual(slot.deskIndex)
				end
			elseif phase == "WARNING_06S" then
				if slot.currentAction ~= "act_innocent" and math.random() < 0.28 then
					slot.currentAction = "act_innocent"
					updateDeskPropVisual(slot.deskIndex)
				end
				local ev = activeEvidence
				if
					ev
					and ev.deskIndex == slot.deskIndex
					and (now - ev.lastPassTime) >= 0.32
					and math.random() < 0.35
				then
					executeEvidencePassFromDesk(
						slot.deskIndex,
						slot.occupantUserId,
						slot.occupantName,
						GameConfig.MAX_PASS_DISTANCE,
						0
					)
				end
			elseif phase == "STUNNED_SLIP" then
				if slot.currentAction == "act_innocent" and math.random() < 0.22 then
					slot.currentAction = "mini_hotpot"
					updateDeskPropVisual(slot.deskIndex)
				end
			end
			updateBotExpressiveVisual(slot, now)
		end
	end
end

local function getComboMultiplierForUser(userId: number): number
	local ticks = streakTicksByUser[userId] or 0
	if ticks >= GameConfig.STREAK_TIER2_TICKS then
		return 1.5
	elseif ticks >= GameConfig.STREAK_TIER1_TICKS then
		return 1.25
	end
	return 1.0
end

local function stepPrankRewardsTick()
	local now = os.clock()
	local phase = TeacherController.getPhase()
	if phase ~= "WRITING_BOARD" and phase ~= "STUNNED_SLIP" then
		return
	end

	local speakerColors = {
		Color3.fromRGB(168, 85, 247),
		Color3.fromRGB(56, 189, 248),
		Color3.fromRGB(244, 114, 182),
		Color3.fromRGB(74, 222, 128),
	}
	local planesLaunchedThisTick = 0

	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.inHallwayUntil <= now then
			local actDef = GameConfig.PRANK_ACTIONS[slot.currentAction]
			if actDef and actDef.coinsPerTick > 0 then
				-- Hiệu ứng 3D sống động cho Máy Bay Giấy (bay lên bảng) & Loa Meme (nhấp nháy LED neon)
				if slot.currentAction == "paper_plane" and planesLaunchedThisTick < 4 and math.random() < 0.65 then
					planesLaunchedThisTick += 1
					spawnFlyingPaperPlaneVisual(slot.position)
				elseif slot.currentAction == "bluetooth_meme" then
					local pm = deskPropModelByDesk[slot.deskIndex]
					local glow = if pm then pm:FindFirstChild("SpeakerGlow") else nil
					if glow and glow:IsA("BasePart") then
						glow.Color = speakerColors[math.random(1, #speakerColors)]
					end
				end
				local comboMult = 1.0
				if not slot.isBot then
					local prevTicks = streakTicksByUser[slot.occupantUserId] or 0
					local newTicks = math.min(15, prevTicks + 1)
					streakTicksByUser[slot.occupantUserId] = newTicks
					comboMult = getComboMultiplierForUser(slot.occupantUserId)
					if newTicks == GameConfig.STREAK_TIER1_TICKS or newTicks == GameConfig.STREAK_TIER2_TICKS then
						local p = Players:GetPlayerByUserId(slot.occupantUserId)
						if p then
							notifyPlayer(p, string.format("🔥 CHUỖI QUẬY LIÊN HOÀN! Kích hoạt nhân x%.2f Xu & Điểm!", comboMult))
							if comboMult >= 1.5 then
								tryCompleteMission(p, "reach_combo")
							end
						end
					end
				end

				local scaledScore = math.floor(actDef.scorePerTick * comboMult)
				slot.roundScore += scaledScore
				if not slot.isBot then
					local p = Players:GetPlayerByUserId(slot.occupantUserId)
					if p then
						local has2x = MonetizationService.hasGamepass(p, "royal_snack_pack")
						local vipMult = if MonetizationService.hasGamepass(p, "vip_backrow") then 1.2 else 1.0
						local eventCoinMult = if activeEventId == "double_coins" then 2.0 else 1.0
						DataProfileService.addCoins(p, math.ceil(actDef.coinsPerTick * vipMult * comboMult * eventCoinMult), has2x)
						local prof = DataProfileService.getProfile(p)
						prof.TotalScore += scaledScore
						if slot.roundScore >= 180 then
							tryCompleteMission(p, "score_180")
						end
					end
				end

				local evChance = if activeEventId == "spicy_hotpot_rush"
					then math.min(0.85, actDef.hotEvidenceChance * 2.0)
					else actDef.hotEvidenceChance
				if activeEvidence == nil and math.random() < evChance then
					RoundAndEvidenceService.spawnHotEvidenceOnDesk(slot.deskIndex, slot.occupantUserId)
					if not slot.isBot then
						local p = Players:GetPlayerByUserId(slot.occupantUserId)
						if p then
							notifyPlayer(p, "🍲 Tang Vật Nóng xuất hiện trên bàn! Nhớ HẤT ĐỔ TỘI BÀN BÊN trước khi thầy quay lại!")
						end
					end
				end
			end
		end
	end
end

local function finishRoundAndRotateTeacher()
	local topScoreName, topScore = "Chưa có", 0
	local topFrameName, topFrames = "Chưa có", 0
	local topChalkName, topChalk = "Chưa có", 0

	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 then
			if slot.roundScore > topScore then
				topScore = slot.roundScore
				topScoreName = slot.occupantName
			end
			if slot.roundFrames > topFrames then
				topFrames = slot.roundFrames
				topFrameName = slot.occupantName
			end
			if slot.roundChalkSaves > topChalk then
				topChalk = slot.roundChalkSaves
				topChalkName = slot.occupantName
			end
			if not slot.isBot then
				RagdollService.cancelPendingLaunch(slot.occupantUserId)
			end
			slot.roundScore = 0
			slot.roundFrames = 0
			slot.roundChalkSaves = 0
			slot.inHallwayUntil = 0
			slot.currentAction = "act_innocent"
			if slot.isBot then
				local bm = botModelsByDesk[slot.deskIndex]
				if bm then
					RagdollService.cancelBotLaunch(bm)
					bm:PivotTo(CFrame.new(slot.position.X, 2.8, slot.position.Z + 2.0))
					updateBotExpressiveVisual(slot, os.clock())
				end
			end
			updateDeskPropVisual(slot.deskIndex)
		end
	end

	table.clear(streakTicksByUser)
	table.clear(clutchRewardedInCycle)
	table.clear(teacherRoundCatchesByUser)
	table.clear(returnShieldUntilByDesk)
	table.clear(hallwayLaunchTimeByDesk)
	table.clear(hallwayCooldownByUserKey)
	eventTriggeredThisRound = false
	activeEventId = "none"
	activeEventName = ""
	activeEventLeft = 0.0
	lastClockRoundedSec = -1
	TeacherController.setActiveEventVisual("none", "")
	TeacherController.updateWallClockHand(0)
	activeEvidence = nil
	updateEvidenceVisual()
	RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12221967", 0.75, 0.92)

	activeRoundSummary = {
		roundNumber = roundNumber,
		topScoreName = topScoreName,
		topScore = topScore,
		topFrameName = topFrameName,
		topFrames = topFrames,
		topChalkName = topChalkName,
		topChalk = topChalk,
	}
	roundSummaryUntil = os.clock() + GameConfig.INTERMISSION_DURATION_SEC
	roundNumber += 1
	table.clear(falseReportCompByPair)

	broadcastToast(
		string.format(
			"🏁 HẾT TIẾT %d! 🏆Trùm Quậy: %s (%dđ) | 😈Thánh Đổ Tội: %s (%d) | 🎯Xạ Thủ: %s (%d)",
			roundNumber - 1,
			topScoreName,
			topScore,
			topFrameName,
			topFrames,
			topChalkName,
			topChalk
		)
	)

	local prevTeacher = TeacherController.getCurrentTeacher()
	local newTeacher = TeacherController.selectTeacherForNewRound()

	if prevTeacher and (not newTeacher or prevTeacher.UserId ~= newTeacher.UserId) then
		RoundAndEvidenceService.assignPlayerToDesk(prevTeacher)
	end

	if newTeacher then
		local oldDesk = RoundAndEvidenceService.findDeskIndexByUserId(newTeacher.UserId)
		if oldDesk > 0 then
			hallwayLaunchTimeByDesk[oldDesk] = nil
			returnShieldUntilByDesk[oldDesk] = nil
			setDeskOccupant(desks[oldDesk], 0, "", false)
			desks[oldDesk].currentAction = "act_innocent"
			destroyDeskPropVisual(oldDesk)
			applyDeskSkinVisual(oldDesk, "classic_wood")
		end
		positionPlayerCharacterForRole(newTeacher, 0, true)
		broadcastToast("👨‍🏫 HIỆP MỚI: " .. newTeacher.DisplayName .. " lên bục giảng làm GIÁM THỊ!")
	else
		broadcastToast("👨‍🏫 HIỆP MỚI: Thầy Giám Thị AI đang đứng lớp — Coi chừng bị bế qua cửa sổ!")
	end

	rebalanceBots()
	for _, p in ipairs(Players:GetPlayers()) do
		local isNewTeacher = (newTeacher ~= nil and p.UserId == newTeacher.UserId)
		assignRandomMission(p.UserId, isNewTeacher)
		if not isNewTeacher then
			RoundAndEvidenceService.assignPlayerToDesk(p)
		end
	end

	roundTimeLeft = GameConfig.ROUND_DURATION_SEC
	intermissionLeft = GameConfig.INTERMISSION_DURATION_SEC
	TeacherController.setIntermissionVisual(math.ceil(intermissionLeft))
end

local function broadcastClientStates()
	local remotes = remotesRef
	if not remotes then
		return
	end

	local now = os.clock()
	if activeRoundSummary and now > roundSummaryUntil then
		activeRoundSummary = nil
	end

	local phase = TeacherController.getPhase()
	local phaseLeft = TeacherController.getPhaseTimeLeft()
	local curTeacher = TeacherController.getCurrentTeacher()
	local teacherName = if curTeacher then curTeacher.DisplayName else "Thầy Giám Thị AI"
	local nextName = TeacherController.peekNextTeacherName()
	local evDesk = if activeEvidence then activeEvidence.deskIndex else 0
	local evName = if activeEvidence then (GameConfig.EVIDENCE_NAMES[activeEvidence.evidenceId] or "Tang Vật Nóng") else ""
	local passChainLeft = if activeEvidence then math.max(0, GameConfig.MAX_PASS_CHAIN_PER_WARNING - activeEvidence.passChainCount) else 0
	local canTeacherTurn = TeacherController.canPvPTriggerTurn()
	local bananaArmed = TeacherController.isBananaTrapArmed()

	-- Tính nhanh Top 3 điểm quậy phá trong tiết hiện tại (tối đa 16 bàn -> siêu nhẹ)
	local ranked: { LeaderboardEntry } = {}
	for _, slot in ipairs(desks) do
		if slot.occupantUserId ~= 0 and slot.roundScore > 0 then
			table.insert(ranked, { name = slot.occupantName, score = slot.roundScore })
		end
	end
	table.sort(ranked, function(a: LeaderboardEntry, b: LeaderboardEntry): boolean
		return a.score > b.score
	end)
	local top3: { LeaderboardEntry } = {}
	for i = 1, math.min(3, #ranked) do
		table.insert(top3, ranked[i])
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local prof = DataProfileService.getProfile(player)
		local claimedDaily, streakDay, dailyBonus = DataProfileService.tryClaimDailyLogin(player)
		if claimedDaily and dailyBonus > 0 then
			notifyPlayer(player, string.format("📅 ĐIỂM DANH NGÀY %d! Nhận nóng +%d Xu Quậy Phá!", streakDay, dailyBonus))
		end

		local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(player.UserId)
		if dIdx > 0 and appliedDeskSkinByDesk[dIdx] ~= prof.EquippedDeskSkin then
			applyDeskSkinVisual(dIdx, prof.EquippedDeskSkin)
		end
		local role: PlayerRole = "StudentInClass"
		local myAct: PrankActionId = "act_innocent"
		local myScore = 0
		local penLeft = 0

		if curTeacher and curTeacher.UserId == player.UserId then
			role = "TeacherPvP"
		elseif dIdx > 0 then
			local slot = desks[dIdx]
			myAct = slot.currentAction
			myScore = slot.roundScore
			if slot.inHallwayUntil > now then
				role = "HallwayPenalty"
				penLeft = math.ceil(slot.inHallwayUntil - now)
			end
		end

		local ownsMagicMirror = MonetizationService.hasGamepass(player, "magic_mirror")
		local hasMirror = (prof.OwnedUpgrades["rearview_mirror"] == true) or ownsMagicMirror
		local aiAboutToWarn = (phase == "WRITING_BOARD" and curTeacher == nil and phaseLeft <= GameConfig.EARLY_MIRROR_BONUS_SEC)
		local pvpAboutToAutoWarn = (phase == "WRITING_BOARD" and curTeacher ~= nil and phaseLeft <= (-8.0 + GameConfig.EARLY_MIRROR_BONUS_SEC))
		local earlyWarn = (phase == "WARNING_06S") or (hasMirror and (aiAboutToWarn or pvpAboutToAutoWarn))

		local countdownSec = 0.0
		if ownsMagicMirror and phase == "WRITING_BOARD" then
			if curTeacher == nil then
				countdownSec = math.max(0, phaseLeft)
			else
				countdownSec = math.max(0, phaseLeft + 8.0)
			end
		end

		local passableTargets: { number } = {}
		if role == "StudentInClass" and dIdx > 0 and evDesk == dIdx and passChainLeft > 0 then
			local myPos = desks[dIdx].position
			local maxDist = if prof.OwnedUpgrades["long_arm_toss"] == true
				then GameConfig.UPGRADED_PASS_DISTANCE
				else GameConfig.MAX_PASS_DISTANCE
			for _, other in ipairs(desks) do
				if other.deskIndex ~= dIdx and other.occupantUserId ~= 0 and other.inHallwayUntil <= now then
					local shieldUntil = returnShieldUntilByDesk[other.deskIndex] or 0
					if now >= shieldUntil and (other.position - myPos).Magnitude <= maxDist then
						table.insert(passableTargets, other.deskIndex)
					end
				end
			end
		end

		local hCooldowns: HallwayCooldownsPayload = { chalk = 0, banana = 0, beg = 0 }
		if role == "HallwayPenalty" then
			local uidStr = tostring(player.UserId)
			local cReady = hallwayCooldownByUserKey[uidStr .. ":toss_chalk"] or 0
			local bReady = hallwayCooldownByUserKey[uidStr .. ":throw_banana"] or 0
			local pReady = hallwayCooldownByUserKey[uidStr .. ":beg_pardon"] or 0
			hCooldowns.chalk = math.max(0, cReady - now)
			hCooldowns.banana = math.max(0, bReady - now)
			hCooldowns.beg = math.max(0, pReady - now)
		end

		local curMission = missionByUser[player.UserId]
		local mText = if curMission then curMission.label else ""
		local mDone = if curMission then curMission.done else false

		local payload: ClientStatePayload = {
			roundTimeLeft = math.max(0, math.ceil(roundTimeLeft)),
			intermissionLeft = math.max(0, math.ceil(intermissionLeft)),
			activeEventId = activeEventId,
			activeEventName = activeEventName,
			activeEventLeft = math.max(0, math.ceil(activeEventLeft)),
			isNewPlayer = (prof.TotalScore < 180 and prof.FriendsFramed == 0),
			teacherPhase = phase,
			teacherName = teacherName,
			isAiTeacher = (curTeacher == nil),
			nextTeacherName = nextName,
			hasTeacherTicket = TeacherController.hasPriorityTicket(player.UserId),
			myRole = role,
			myDeskIndex = dIdx,
			myAction = myAct,
			myCoins = prof.PrankCoins,
			myRoundScore = myScore,
			myComboMult = if role == "StudentInClass" then getComboMultiplierForUser(player.UserId) else 1.0,
			myPenaltyLeft = penLeft,
			evidenceDeskIndex = evDesk,
			evidenceName = evName,
			passChainLeft = passChainLeft,
			passableDeskIndices = passableTargets,
			ownedUpgrades = prof.OwnedUpgrades,
			ownedGamepasses = MonetizationService.getOwnedGamepassesMap(player),
			ownedDeskSkins = prof.OwnedDeskSkins,
			equippedDeskSkin = prof.EquippedDeskSkin,
			savedPrefs = prof.ClientPrefs,
			dailyStreak = prof.DailyStreak,
			earlyWarningActive = earlyWarn,
			teacherCountdownSec = countdownSec,
			canTeacherTurn = canTeacherTurn,
			bananaTrapArmed = bananaArmed,
			hallwayCooldowns = hCooldowns,
			missionText = mText,
			missionDone = mDone,
			topLeaderboard = top3,
			roundSummary = activeRoundSummary,
		}

		remotes.stateSync:FireClient(player, payload)
	end
end

function RoundAndEvidenceService.handlePlayerRemoving(player: Player)
	local uid = player.UserId
	lastPassClockByUser[uid] = nil
	lastEmoteClockByUser[uid] = nil
	streakTicksByUser[uid] = nil
	clutchRewardedInCycle[uid] = nil
	missionByUser[uid] = nil
	teacherRoundCatchesByUser[uid] = nil

	local prefix = tostring(uid) .. ":"
	for k, _ in pairs(hallwayCooldownByUserKey) do
		if string.sub(k, 1, #prefix) == prefix then
			hallwayCooldownByUserKey[k] = nil
		end
	end

	local dIdx = RoundAndEvidenceService.findDeskIndexByUserId(uid)
	if dIdx > 0 then
		hallwayLaunchTimeByDesk[dIdx] = nil
		returnShieldUntilByDesk[dIdx] = nil
		if activeEvidence and activeEvidence.deskIndex == dIdx then
			activeEvidence = nil
			updateEvidenceVisual()
		end
		local slot = desks[dIdx]
		setDeskOccupant(slot, 0, "", false)
		slot.currentAction = "act_innocent"
		slot.inHallwayUntil = 0
		slot.roundScore = 0
		slot.roundFrames = 0
		slot.roundChalkSaves = 0
		destroyDeskPropVisual(dIdx)
		applyDeskSkinVisual(dIdx, "classic_wood")
	end
	rebalanceBots()
end

function RoundAndEvidenceService.init(mapFolder: Folder, remotes: RemotesBundle)
	mapFolderRef = mapFolder
	remotesRef = remotes

	table.clear(desks)
	table.clear(deskIndexByUserId)
	for idx = 1, GameConfig.DESK_TOTAL do
		table.insert(desks, {
			deskIndex = idx,
			position = GameConfig.getDeskPosition(idx),
			occupantUserId = 0,
			occupantName = "",
			isBot = false,
			currentAction = "act_innocent" :: PrankActionId,
			inHallwayUntil = 0,
			roundScore = 0,
			roundFrames = 0,
			roundChalkSaves = 0,
		})
	end

	-- Bảo vệ chống Giám Thị PvP hoặc học sinh hành lang ngồi nhầm vào ghế StudentSeat
	local desksFolder = mapFolder:FindFirstChild("Desks")
	if desksFolder then
		for idx = 1, GameConfig.DESK_TOTAL do
			local dm = desksFolder:FindFirstChild(string.format("Desk_%02d", idx))
			local seat = if dm then dm:FindFirstChild("StudentSeat") else nil
			if seat and seat:IsA("Seat") then
				seat.CanTouch = false
				local boundDeskIdx = idx
				seat:GetPropertyChangedSignal("Occupant"):Connect(function()
					local occ = seat.Occupant
					if not occ then
						return
					end
					local char = occ.Parent
					local plr = if char and char:IsA("Model") then Players:GetPlayerFromCharacter(char) else nil
					if not plr then
						return
					end
					local slot = desks[boundDeskIdx]
					local curTeacher = TeacherController.getCurrentTeacher()
					local isTeacher = (curTeacher ~= nil and curTeacher.UserId == plr.UserId)
					if isTeacher or slot.occupantUserId ~= plr.UserId or slot.inHallwayUntil > os.clock() then
						detachSeatWeld(occ)
					end
				end)
			end
		end
	end

	rebalanceBots()
end

function RoundAndEvidenceService.step(dt: number)
	local safeDt = math.clamp(dt, 0, 0.2)
	spatialTickAccum += safeDt
	syncTickAccum += safeDt

	-- Pha Giờ Ra Chơi ngắn (4.5s) giữa các tiết học: bảo hộ không quét lỗi, cho cả lớp xem Bảng Vinh Danh & mua nâng cấp
	if intermissionLeft > 0 then
		local prevCeil = math.ceil(intermissionLeft)
		intermissionLeft = math.max(0, intermissionLeft - safeDt)
		local newCeil = math.ceil(intermissionLeft)
		if newCeil ~= prevCeil and newCeil >= 1 then
			TeacherController.setIntermissionVisual(newCeil)
			if newCeil <= 3 then
				RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12222084", 0.5, 1.2 + (3 - newCeil) * 0.15)
			end
		elseif intermissionLeft <= 0 then
			TeacherController.syncRigVisuals()
			RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12221967", 0.72, 1.12)
			broadcastToast("🔔 VÀO TIẾT MỚI! Cẩn thận Giám Thị quay đầu nhé!")
		end

		if spatialTickAccum >= 0.25 then
			spatialTickAccum = 0.0
			stepSpatialSecurityGuards()
		end
		if syncTickAccum >= 0.20 then
			syncTickAccum = 0.0
			broadcastClientStates()
		end
		return
	end

	roundTimeLeft -= safeDt
	local clockSec = math.max(0, math.ceil(roundTimeLeft))
	if clockSec ~= lastClockRoundedSec then
		lastClockRoundedSec = clockSec
		TeacherController.updateWallClockHand(1 - (roundTimeLeft / GameConfig.ROUND_DURATION_SEC))
	end
	prankTickAccum += safeDt
	botTickAccum += safeDt

	-- Kích hoạt 1 Sự Kiện Đột Biến Ngẫu Nhiên Giữa Tiết (15s) tại mốc ~46s còn lại
	if not eventTriggeredThisRound and roundTimeLeft <= GameConfig.RANDOM_EVENT_TRIGGER_LEFT_SEC and roundTimeLeft > 20 then
		eventTriggeredThisRound = true
		local pickedEv = GameConfig.CLASSROOM_EVENTS[math.random(1, #GameConfig.CLASSROOM_EVENTS)]
		activeEventId = pickedEv.id
		activeEventName = pickedEv.name
		activeEventLeft = GameConfig.RANDOM_EVENT_DURATION_SEC
		TeacherController.setActiveEventVisual(pickedEv.id, pickedEv.name)
		RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12221967", 0.72, 1.25)
		spawnWorldCallout(GameConfig.PODIUM_POSITION + Vector3.new(0, 6.2, 0), pickedEv.name, Color3.fromRGB(253, 224, 71))
		broadcastToast(pickedEv.banner)
	elseif activeEventLeft > 0 then
		activeEventLeft = math.max(0, activeEventLeft - safeDt)
		if activeEventLeft <= 0 then
			activeEventId = "none"
			activeEventName = ""
			TeacherController.setActiveEventVisual("none", "")
			broadcastToast("⏱️ Hết sự kiện giữa tiết! Trở lại nhịp lớp học bình thường!")
		end
	end

	local prevPhase = TeacherController.getPhase()

	TeacherController.step(safeDt, {
		onEnterWarning = function()
			RagdollService.playDetachedWorldSound(GameConfig.BLACKBOARD_POSITION, "rbxassetid://12222084", 0.72, 1.55)
		end,
		onAiAutoScan = function()
			RagdollService.playDetachedWorldSound(GameConfig.PODIUM_POSITION, "rbxassetid://12221967", 0.65, 1.18)
			RoundAndEvidenceService.scanAndCatchViolators()
		end,
		onPvpStartScan = function()
			RagdollService.playDetachedWorldSound(GameConfig.PODIUM_POSITION, "rbxassetid://12221967", 0.65, 1.18)
			applyTeacherPvPPhasePose("SCANNING_CLASS")
		end,
		onPvpEndScanSweepEvidence = function()
			RoundAndEvidenceService.sweepBlatantEvidenceAtEndOfPvpScan()
		end,
		onEnterStunned = function()
			RagdollService.playDetachedWorldSound(GameConfig.PODIUM_POSITION, "rbxassetid://12222124", 0.75, 0.95)
			applyTeacherPvPPhasePose("STUNNED_SLIP")
			spawnWorldCallout(GameConfig.PODIUM_POSITION + Vector3.new(0, 5.0, 0), "🍌 TRƯỢT VỎ CHUỐI!", Color3.fromRGB(253, 224, 71))
			broadcastToast("🍌 GIÁM THỊ TRƯỢT VỎ CHUỐI NGÃ NGỬA! Cả lớp tranh thủ quậy xả láng 2.2s!")
		end,
	})

	-- Khi bước sang chu kỳ WRITING_BOARD mới, mở lại bộ đếm chuyền tang vật, reset cờ Clutch Pass & đưa Giám Thị PvP quay về bục giảng
	if prevPhase ~= "WRITING_BOARD" and TeacherController.getPhase() == "WRITING_BOARD" then
		table.clear(clutchRewardedInCycle)
		applyTeacherPvPPhasePose("WRITING_BOARD")
		if activeEvidence then
			activeEvidence.passChainCount = 0
		end
	end

	stepHallwayRecovery()

	if spatialTickAccum >= 0.25 then
		spatialTickAccum = 0.0
		stepSpatialSecurityGuards()
	end

	if botTickAccum >= 0.15 then
		botTickAccum = 0.0
		stepBotAiTick()
	end

	if prankTickAccum >= 1.0 then
		prankTickAccum = 0.0
		stepPrankRewardsTick()
	end

	if roundTimeLeft <= 0 then
		finishRoundAndRotateTeacher()
	end

	if syncTickAccum >= 0.20 then
		syncTickAccum = 0.0
		broadcastClientStates()
	end
end

return table.freeze(RoundAndEvidenceService)
