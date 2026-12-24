--!strict
-- src/client/WaypointController.luau
-- Điểm đánh dấu 3D (BillboardGui kèm khoảng cách) cho Bục Giảng, Bàn Của Bạn & Tang Vật Nóng

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameTypes = require(Shared:WaitForChild("GameTypes"))

type ClientStatePayload = GameTypes.ClientStatePayload

local WaypointController = {}

local cachedMap: Instance? = nil
local podiumLabel: TextLabel? = nil
local myDeskLabel: TextLabel? = nil
local myDeskIndexAttached = 0
local evidenceLabel: TextLabel? = nil
local evidenceDeskAttached = 0

local function makeBeacon(part: BasePart, name: string, offsetY: number, width: number, col: Color3): TextLabel
	local old = part:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = name
	bb.Size = UDim2.new(0, width, 0, 28)
	bb.StudsOffset = Vector3.new(0, offsetY, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 120
	bb.Enabled = false
	bb.Parent = part

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	lbl.BackgroundTransparency = 0.2
	lbl.TextColor3 = col
	lbl.Font = Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.Text = ""
	lbl.Parent = bb

	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 6)
	c.Parent = lbl

	local s = Instance.new("UIStroke")
	s.Color = col
	s.Thickness = 1.5
	s.Parent = lbl

	local cap = Instance.new("UITextSizeConstraint")
	cap.MinTextSize = 9
	cap.MaxTextSize = 13
	cap.Parent = lbl

	return lbl
end

local function destroyBeacon(lbl: TextLabel?)
	if lbl and lbl.Parent then
		lbl.Parent:Destroy()
	end
end

local function setBeaconState(lbl: TextLabel?, visible: boolean, text: string?, color: Color3?)
	if not lbl or not lbl.Parent then
		return
	end
	local bb = lbl.Parent
	if bb and bb:IsA("BillboardGui") then
		bb.Enabled = visible
	end
	if visible and text then
		lbl.Text = text
	end
	if color then
		lbl.TextColor3 = color
		local st = lbl:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = color
		end
	end
end

local function getDeskPart(map: Instance, deskIdx: number, partName: string): BasePart?
	if deskIdx <= 0 then
		return nil
	end
	local desks = map:FindFirstChild("Desks")
	local dm = nil
	if desks then
		dm = desks:FindFirstChild(string.format("Desk_%02d", deskIdx))
	end
	local part = nil
	if dm then
		part = dm:FindFirstChild(partName)
	end
	if part and part:IsA("BasePart") then
		return part
	end
	return nil
end

local function getPlayerPos(): Vector3?
	local char = Players.LocalPlayer.Character
	local hrp = nil
	if char then
		hrp = char:FindFirstChild("HumanoidRootPart")
	end
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	return nil
end

local function withDist(lbl: TextLabel?, text: string, myPos: Vector3?): string
	if not lbl or not myPos then
		return text
	end
	local bb = lbl.Parent
	local part = nil
	if bb then
		part = bb.Parent
	end
	if part and part:IsA("BasePart") then
		local dist = math.floor((part.Position - myPos).Magnitude + 0.5)
		return text .. " · " .. tostring(dist) .. "m"
	end
	return text
end

function WaypointController.cleanup()
	destroyBeacon(podiumLabel)
	destroyBeacon(myDeskLabel)
	destroyBeacon(evidenceLabel)
	podiumLabel = nil
	myDeskLabel = nil
	evidenceLabel = nil
	myDeskIndexAttached = 0
	evidenceDeskAttached = 0
	cachedMap = nil
end

function WaypointController.update(st: ClientStatePayload, hidden: boolean)
	if hidden then
		setBeaconState(podiumLabel, false, nil, nil)
		setBeaconState(myDeskLabel, false, nil, nil)
		setBeaconState(evidenceLabel, false, nil, nil)
		return
	end

	local map = Workspace:FindFirstChild("ClassroomMap")
	if not map then
		return
	end
	if cachedMap ~= map then
		WaypointController.cleanup()
		cachedMap = map
	end

	local myPos = getPlayerPos()

	if not podiumLabel or not podiumLabel.Parent then
		local podium = map:FindFirstChild("TeacherPodium")
		if podium and podium:IsA("BasePart") then
			podiumLabel = makeBeacon(podium, "WpPodium", 6.2, 148, Color3.fromRGB(56, 189, 248))
		end
	end

	local showPodium = (st.myRole == "HallwayPenalty")
		or (st.myRole == "StudentInClass" and (st.earlyWarningActive or st.teacherPhase == "SCANNING_CLASS"))
	if st.myRole == "HallwayPenalty" then
		setBeaconState(podiumLabel, showPodium, withDist(podiumLabel, "🎯 Bục Giảng (Ném Phấn)", myPos), Color3.fromRGB(56, 189, 248))
	elseif st.teacherPhase == "SCANNING_CLASS" then
		setBeaconState(podiumLabel, showPodium, withDist(podiumLabel, "👀 ĐANG SOI LỚP!", myPos), Color3.fromRGB(248, 113, 113))
	else
		setBeaconState(podiumLabel, showPodium, withDist(podiumLabel, "⚠️ Sắp quay đầu!", myPos), Color3.fromRGB(251, 191, 36))
	end

	if st.myDeskIndex ~= myDeskIndexAttached or not myDeskLabel or not myDeskLabel.Parent then
		destroyBeacon(myDeskLabel)
		myDeskLabel = nil
		myDeskIndexAttached = st.myDeskIndex
		local deskTop = getDeskPart(map, st.myDeskIndex, "DeskTop")
		if deskTop then
			myDeskLabel = makeBeacon(deskTop, "WpMyDesk", 3.6, 118, Color3.fromRGB(74, 222, 128))
		end
	end
	local showMyDesk = (st.myRole == "StudentInClass") and (st.intermissionLeft > 0) and (st.evidenceDeskIndex ~= st.myDeskIndex)
	setBeaconState(myDeskLabel, showMyDesk, withDist(myDeskLabel, "🪑 Bàn Của Bạn", myPos), Color3.fromRGB(74, 222, 128))

	if st.evidenceDeskIndex ~= evidenceDeskAttached or not evidenceLabel or not evidenceLabel.Parent then
		destroyBeacon(evidenceLabel)
		evidenceLabel = nil
		evidenceDeskAttached = st.evidenceDeskIndex
		local anchor = getDeskPart(map, st.evidenceDeskIndex, "EvidenceAnchor")
		if anchor then
			evidenceLabel = makeBeacon(anchor, "WpEvidence", 4.6, 140, Color3.fromRGB(251, 146, 60))
		end
	end
	local showEvidence = (st.intermissionLeft <= 0) and (st.evidenceDeskIndex > 0)
	if st.evidenceDeskIndex == st.myDeskIndex and st.myRole == "StudentInClass" then
		setBeaconState(evidenceLabel, showEvidence, withDist(evidenceLabel, "🔥 HẤT TANG VẬT!", myPos), Color3.fromRGB(239, 68, 68))
	else
		setBeaconState(evidenceLabel, showEvidence, withDist(evidenceLabel, "🔥 Tang Vật Nóng", myPos), Color3.fromRGB(251, 146, 60))
	end
end

return WaypointController
