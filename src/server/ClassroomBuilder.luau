--!strict
-- src/server/ClassroomBuilder.luau
-- Dựng Map 3D Lớp Học 16 Bàn + Cửa Sổ Ragdoll + Hành Lang Phạt + Chi tiết thẩm mỹ ClassroomDecorProps (tối ưu ẩn trên máy yếu) & AI Giám Thị chi tiết

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local ClassroomBuilder = {}

local function makePart(
	name: string,
	size: Vector3,
	pos: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	canCollide: boolean?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Position = pos
	p.Anchored = true
	p.CanCollide = if canCollide == nil then true else canCollide
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Color = color
	p.Material = material
	p.Parent = parent
	return p
end

local function ensureDecorProps(mapFolder: Folder)
	local existingDecor = mapFolder:FindFirstChild("ClassroomDecorProps")
	local decor: Folder
	if existingDecor and existingDecor:IsA("Folder") then
		decor = existingDecor
	else
		local newDecor = Instance.new("Folder")
		newDecor.Name = "ClassroomDecorProps"
		newDecor.Parent = mapFolder
		decor = newDecor
	end

	local function ensureDecorPart(
		name: string,
		size: Vector3,
		pos: Vector3,
		color: Color3,
		material: Enum.Material
	): Part
		local found = decor:FindFirstChild(name)
		if found and found:IsA("Part") then
			return found
		end
		return makePart(name, size, pos, color, material, decor, false)
	end

	-- 1. Khung gỗ Bảng Đen + Khay phấn + 3 viên phấn màu
	ensureDecorPart("BlackboardFrameTop", Vector3.new(22.8, 0.5, 0.8), Vector3.new(0, 12.15, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
	ensureDecorPart("BlackboardFrameBottom", Vector3.new(22.8, 0.6, 1.1), Vector3.new(0, 4.25, -26.65), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
	ensureDecorPart("BlackboardFrameLeft", Vector3.new(0.5, 8.2, 0.8), Vector3.new(-11.2, 8.2, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
	ensureDecorPart("BlackboardFrameRight", Vector3.new(0.5, 8.2, 0.8), Vector3.new(11.2, 8.2, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
	ensureDecorPart("ChalkStick_1", Vector3.new(0.6, 0.14, 0.14), Vector3.new(-3.2, 4.62, -26.35), Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic)
	ensureDecorPart("ChalkStick_2", Vector3.new(0.6, 0.14, 0.14), Vector3.new(-2.1, 4.62, -26.35), Color3.fromRGB(253, 224, 71), Enum.Material.SmoothPlastic)
	ensureDecorPart("ChalkStick_3", Vector3.new(0.6, 0.14, 0.14), Vector3.new(-1.0, 4.62, -26.35), Color3.fromRGB(244, 114, 182), Enum.Material.SmoothPlastic)

	-- 2. Đồng hồ treo tường 3D góc trên bảng
	local clockRim = ensureDecorPart("WallClockRim", Vector3.new(0.35, 2.8, 2.8), Vector3.new(15.5, 12.2, -26.85), Color3.fromRGB(51, 65, 85), Enum.Material.Metal)
	clockRim.Shape = Enum.PartType.Cylinder
	clockRim.Size = Vector3.new(0.35, 2.8, 2.8)
	clockRim.CFrame = CFrame.new(15.5, 12.2, -26.85) * CFrame.Angles(0, math.pi * 0.5, 0)
	local clockFace = ensureDecorPart("WallClockFace", Vector3.new(0.25, 2.35, 2.35), Vector3.new(15.5, 12.2, -26.75), Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic)
	clockFace.Shape = Enum.PartType.Cylinder
	clockFace.CFrame = CFrame.new(15.5, 12.2, -26.75) * CFrame.Angles(0, math.pi * 0.5, 0)
	ensureDecorPart("WallClockHandHour", Vector3.new(0.14, 0.75, 0.1), Vector3.new(15.5, 12.5, -26.6), Color3.fromRGB(15, 23, 42), Enum.Material.SmoothPlastic)
	ensureDecorPart("WallClockHandMin", Vector3.new(0.95, 0.12, 0.1), Vector3.new(15.9, 12.2, -26.6), Color3.fromRGB(220, 38, 38), Enum.Material.SmoothPlastic)

	-- 3. Dầm trần & 4 Đèn LED trần ấm áp (có PointLight dịu mắt, tắt tự động trên máy yếu)
	for i, bz in ipairs({ -16.0, 0.0, 16.0 }) do
		ensureDecorPart("CeilingBeam_" .. tostring(i), Vector3.new(47.2, 0.7, 1.0), Vector3.new(0, 17.5, bz), Color3.fromRGB(134, 88, 52), Enum.Material.Wood)
	end
	local lightCoords = {
		Vector3.new(-10, 17.0, -9.0),
		Vector3.new(10, 17.0, -9.0),
		Vector3.new(-10, 17.0, 9.0),
		Vector3.new(10, 17.0, 9.0),
	}
	for i, lp in ipairs(lightCoords) do
		local fixture = ensureDecorPart("CeilingLight_" .. tostring(i), Vector3.new(5.5, 0.25, 1.1), lp, Color3.fromRGB(255, 251, 235), Enum.Material.Neon)
		if not fixture:FindFirstChild("ClassroomWarmLight") then
			local pl = Instance.new("PointLight")
			pl.Name = "ClassroomWarmLight"
			pl.Brightness = 0.65
			pl.Range = 28
			pl.Color = Color3.fromRGB(255, 244, 214)
			pl.Shadows = false
			pl.Parent = fixture
		end
	end

	-- 4. Cửa lớp & Bảng Thi Đua trên tường phải (X = 23.3)
	ensureDecorPart("ClassroomDoor", Vector3.new(0.4, 9.2, 5.2), Vector3.new(23.35, 4.6, -15.5), Color3.fromRGB(138, 86, 48), Enum.Material.Wood)
	ensureDecorPart("ClassroomDoorHandle", Vector3.new(0.35, 0.35, 0.8), Vector3.new(23.0, 4.2, -13.6), Color3.fromRGB(250, 204, 21), Enum.Material.Metal)

	local honorBoard = ensureDecorPart("HonorBoard", Vector3.new(0.35, 5.4, 11.0), Vector3.new(23.35, 8.2, 4.0), Color3.fromRGB(30, 58, 138), Enum.Material.SmoothPlastic)
	if not honorBoard:FindFirstChild("HonorBoardGui") then
		local hGui = Instance.new("SurfaceGui")
		hGui.Name = "HonorBoardGui"
		hGui.Face = Enum.NormalId.Left
		hGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		hGui.PixelsPerStud = 32
		hGui.Parent = honorBoard

		local hTxt = Instance.new("TextLabel")
		hTxt.Size = UDim2.new(1, -16, 1, -16)
		hTxt.Position = UDim2.fromOffset(8, 8)
		hTxt.BackgroundTransparency = 1
		hTxt.Font = Enum.Font.GothamBlack
		hTxt.TextScaled = true
		hTxt.TextWrapped = true
		hTxt.TextColor3 = Color3.fromRGB(254, 240, 138)
		hTxt.Text = "🌟 BẢNG THI ĐUA LỚP 9A\n1. Cấm đun lẩu trong giờ!\n2. Cấm đổ tội bạn ngồi cạnh!\n3. Ra hành lang cấm ném phấn!"
		hTxt.Parent = hGui
	end

	-- 5. Tủ sách cuối lớp + Chậu cây xanh góc phòng + Nẹp chân tường ấm áp
	ensureDecorPart("BackBookshelf", Vector3.new(6.8, 6.2, 1.5), Vector3.new(15.5, 3.1, 26.1), Color3.fromRGB(120, 74, 42), Enum.Material.Wood)
	ensureDecorPart("ShelfBooksRow1", Vector3.new(5.8, 1.0, 1.1), Vector3.new(15.5, 2.2, 26.0), Color3.fromRGB(59, 130, 246), Enum.Material.SmoothPlastic)
	ensureDecorPart("ShelfBooksRow2", Vector3.new(5.8, 1.0, 1.1), Vector3.new(15.5, 4.2, 26.0), Color3.fromRGB(239, 68, 68), Enum.Material.SmoothPlastic)

	ensureDecorPart("CornerPlantPot", Vector3.new(2.0, 2.0, 2.0), Vector3.new(21.4, 1.0, -24.8), Color3.fromRGB(180, 83, 9), Enum.Material.SmoothPlastic)
	local leaves = ensureDecorPart("CornerPlantLeaves", Vector3.new(3.2, 3.2, 3.2), Vector3.new(21.4, 3.3, -24.8), Color3.fromRGB(34, 197, 94), Enum.Material.SmoothPlastic)
	leaves.Shape = Enum.PartType.Ball

	-- Nẹp gỗ bậu cửa sổ dưới Y = 3.7 (không chạm vùng bay [3.8..13.0]) và tay vịn gỗ lan can hành lang
	ensureDecorPart("WindowSillTrim", Vector3.new(1.5, 0.28, 55.6), Vector3.new(-24.0, 3.65, 0), Color3.fromRGB(146, 98, 57), Enum.Material.Wood)
	ensureDecorPart("HallwayHandrailCap", Vector3.new(1.4, 0.35, 56.0), Vector3.new(-40.5, 5.15, 0), Color3.fromRGB(146, 98, 57), Enum.Material.Wood)
end

local function ensureClassroomDecorations(mapFolder: Folder)
	ensureDecorProps(mapFolder)

	-- 1. Nhãn số bàn (01..16), khóa CanTouch trên StudentSeat & bổ sung tựa lưng ghế / ngăn bàn thẩm mỹ
	local desksFolder = mapFolder:FindFirstChild("Desks")
	if desksFolder then
		for idx = 1, GameConfig.DESK_TOTAL do
			local dm = desksFolder:FindFirstChild(string.format("Desk_%02d", idx))
			if dm then
				dm:SetAttribute("DeskIndex", idx)
				local seat = dm:FindFirstChild("StudentSeat")
				if seat and seat:IsA("Seat") then
					seat.CanTouch = false
				end
				local top = dm:FindFirstChild("DeskTop")
				if top and top:IsA("BasePart") then
					local basePos = GameConfig.getDeskPosition(idx)
					local existingShelf = dm:FindFirstChild("DeskShelf")
					if existingShelf then
						existingShelf:SetAttribute("IsLowEndDecor", true)
					else
						local shelf = makePart(
							"DeskShelf",
							Vector3.new(3.4, 0.16, 1.8),
							Vector3.new(basePos.X, 1.9, basePos.Z),
							Color3.fromRGB(168, 118, 72),
							Enum.Material.Wood,
							dm,
							false
						)
						shelf:SetAttribute("IsLowEndDecor", true)
					end
					local existingBack = dm:FindFirstChild("SeatBackrest")
					if existingBack then
						existingBack:SetAttribute("IsLowEndDecor", true)
					else
						local back = makePart(
							"SeatBackrest",
							Vector3.new(2.2, 1.6, 0.25),
							Vector3.new(basePos.X, 2.55, basePos.Z + 3.05),
							Color3.fromRGB(128, 84, 48),
							Enum.Material.Wood,
							dm,
							false
						)
						back:SetAttribute("IsLowEndDecor", true)
					end
					if not top:FindFirstChild("DeskNumberGui") then
						local sGui = Instance.new("SurfaceGui")
						sGui.Name = "DeskNumberGui"
						sGui.Face = Enum.NormalId.Top
						sGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
						sGui.PixelsPerStud = 40
						sGui.Parent = top

						local numLbl = Instance.new("TextLabel")
						numLbl.Name = "NumberLabel"
						numLbl.Size = UDim2.fromOffset(52, 26)
						numLbl.Position = UDim2.fromOffset(6, 4)
						numLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
						numLbl.BackgroundTransparency = 0.25
						numLbl.TextColor3 = Color3.fromRGB(254, 240, 138)
						numLbl.Font = Enum.Font.GothamBlack
						numLbl.TextSize = 18
						numLbl.Text = string.format("#%02d", idx)
						numLbl.Parent = sGui
					end
				end
			end
		end
	end

	-- 2. SurfaceGui sống động trên Bảng Đen (mặt +Z = Enum.NormalId.Back hướng về phía cả lớp)
	local board = mapFolder:FindFirstChild("Blackboard")
	if board and board:IsA("BasePart") and not board:FindFirstChild("BlackboardDisplayGui") then
		local bGui = Instance.new("SurfaceGui")
		bGui.Name = "BlackboardDisplayGui"
		bGui.Face = Enum.NormalId.Back
		bGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		bGui.PixelsPerStud = 36
		bGui.Parent = board

		local title = Instance.new("TextLabel")
		title.Name = "HeaderLabel"
		title.Size = UDim2.new(1, -24, 0.36, 0)
		title.Position = UDim2.fromOffset(12, 10)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextScaled = true
		title.TextColor3 = Color3.fromRGB(248, 250, 252)
		title.Text = "📚 LỚP HỌC NHẤT QUỶ NHÌ MA — NỘI QUY: CẤM ĂN VỤNG!"
		title.Parent = bGui

		local status = Instance.new("TextLabel")
		status.Name = "StatusLabel"
		status.Size = UDim2.new(1, -24, 0.48, 0)
		status.Position = UDim2.new(0, 12, 0.42, 0)
		status.BackgroundTransparency = 1
		status.Font = Enum.Font.GothamBold
		status.TextScaled = true
		status.TextColor3 = Color3.fromRGB(134, 239, 172)
		status.Text = "✍️ Giám Thị đang quay lên viết bài... Tranh thủ quậy lén!"
		status.Parent = bGui
	end
end

function ClassroomBuilder.ensureMapBuilt(): Folder
	Lighting.Brightness = 2.4
	Lighting.ClockTime = 14.5
	Lighting.Ambient = Color3.fromRGB(135, 128, 118)
	Lighting.OutdoorAmbient = Color3.fromRGB(165, 175, 190)

	local existing = Workspace:FindFirstChild("ClassroomMap")
	if
		existing
		and existing:IsA("Folder")
		and existing:FindFirstChild("Desks")
		and existing:FindFirstChild("TeacherAlertLamp")
	then
		ensureClassroomDecorations(existing)
		return existing
	end
	if existing then
		existing:Destroy()
	end

	local mapFolder = Instance.new("Folder")
	mapFolder.Name = "ClassroomMap"
	mapFolder.Parent = Workspace

	makePart("ClassroomFloor", Vector3.new(48, 1, 56), Vector3.new(0, -0.5, 0), Color3.fromRGB(168, 118, 76), Enum.Material.WoodPlanks, mapFolder)
	makePart("HallwayFloor", Vector3.new(17, 1, 56), Vector3.new(-32.5, -0.5, 0), Color3.fromRGB(148, 163, 184), Enum.Material.SmoothPlastic, mapFolder)

	makePart("HallwayOuterRail", Vector3.new(1, 5, 56), Vector3.new(-40.5, 2.5, 0), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, mapFolder)
	makePart("HallwayNorthCap", Vector3.new(17, 8, 1), Vector3.new(-32.5, 4.0, -27.5), Color3.fromRGB(100, 116, 139), Enum.Material.Concrete, mapFolder)
	makePart("HallwaySouthCap", Vector3.new(17, 8, 1), Vector3.new(-32.5, 4.0, 27.5), Color3.fromRGB(100, 116, 139), Enum.Material.Concrete, mapFolder)

	makePart("FrontWall", Vector3.new(48, 18, 1), Vector3.new(0, 9, -27.5), Color3.fromRGB(245, 235, 215), Enum.Material.SmoothPlastic, mapFolder)
	makePart("BackWall", Vector3.new(48, 18, 1), Vector3.new(0, 9, 27.5), Color3.fromRGB(245, 235, 215), Enum.Material.SmoothPlastic, mapFolder)
	makePart("RightWall", Vector3.new(1, 18, 56), Vector3.new(24, 9, 0), Color3.fromRGB(238, 226, 205), Enum.Material.SmoothPlastic, mapFolder)

	makePart("LeftWindowSillWall", Vector3.new(1, 3.8, 56), Vector3.new(-24, 1.9, 0), Color3.fromRGB(226, 212, 188), Enum.Material.SmoothPlastic, mapFolder)
	makePart("LeftWindowTopLintel", Vector3.new(1, 5.0, 56), Vector3.new(-24, 15.5, 0), Color3.fromRGB(226, 212, 188), Enum.Material.SmoothPlastic, mapFolder)
	for idx, pz in ipairs({ -27.0, -9.2, 9.2, 27.0 }) do
		makePart("WindowPillar_" .. tostring(idx), Vector3.new(1.2, 9.2, 2.0), Vector3.new(-24, 8.4, pz), Color3.fromRGB(120, 78, 46), Enum.Material.Wood, mapFolder)
	end

	makePart("TeacherPodium", Vector3.new(10, 0.8, 6), Vector3.new(0, 0.4, -19.0), Color3.fromRGB(115, 72, 42), Enum.Material.Wood, mapFolder)
	makePart("TeacherDesk", Vector3.new(6.5, 3.0, 3.0), Vector3.new(0, 2.3, -17.5), Color3.fromRGB(92, 56, 32), Enum.Material.Wood, mapFolder)
	makePart("Blackboard", Vector3.new(22, 7.5, 0.6), Vector3.new(0, 8.2, -26.9), Color3.fromRGB(22, 62, 46), Enum.Material.SmoothPlastic, mapFolder)
	makePart("TeacherAlertLamp", Vector3.new(4.5, 1.0, 0.8), Vector3.new(0, 12.8, -26.8), Color3.fromRGB(34, 197, 94), Enum.Material.Neon, mapFolder, false)

	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "ClassroomSpawn"
	spawnLoc.Size = Vector3.new(8, 1, 6)
	spawnLoc.Position = Vector3.new(0, 0.05, 24.5)
	spawnLoc.Anchored = true
	spawnLoc.CanCollide = false
	spawnLoc.Transparency = 1
	spawnLoc.Parent = mapFolder

	local desksFolder = Instance.new("Folder")
	desksFolder.Name = "Desks"
	desksFolder.Parent = mapFolder

	for idx = 1, GameConfig.DESK_TOTAL do
		local basePos = GameConfig.getDeskPosition(idx)
		local dx = basePos.X
		local dz = basePos.Z

		local deskModel = Instance.new("Model")
		deskModel.Name = string.format("Desk_%02d", idx)
		deskModel:SetAttribute("DeskIndex", idx)
		deskModel.Parent = desksFolder

		local top = makePart("DeskTop", Vector3.new(4.2, 0.4, 2.6), Vector3.new(dx, 2.6, dz), Color3.fromRGB(196, 142, 92), Enum.Material.Wood, deskModel)
		makePart("LegLeft", Vector3.new(0.4, 2.4, 2.2), Vector3.new(dx - 1.8, 1.2, dz), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, deskModel)
		makePart("LegRight", Vector3.new(0.4, 2.4, 2.2), Vector3.new(dx + 1.8, 1.2, dz), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, deskModel)

		local seat = Instance.new("Seat")
		seat.Name = "StudentSeat"
		seat.Size = Vector3.new(2.2, 0.5, 2.0)
		seat.CFrame = CFrame.new(dx, 1.6, dz + 2.1)
		seat.Anchored = true
		seat.CanTouch = false
		seat.Color = Color3.fromRGB(146, 98, 57)
		seat.Material = Enum.Material.Wood
		seat.Parent = deskModel

		local evidenceSpot = makePart("EvidenceAnchor", Vector3.new(1.4, 0.2, 1.4), Vector3.new(dx, 2.9, dz), Color3.fromRGB(254, 240, 138), Enum.Material.SmoothPlastic, deskModel, false)
		evidenceSpot.Transparency = 1

		deskModel.PrimaryPart = top
	end

	ensureClassroomDecorations(mapFolder)
	return mapFolder
end

function ClassroomBuilder.ensureAiTeacherRig(mapFolder: Folder): Model
	local existing = mapFolder:FindFirstChild("AiTeacherRig")
	if existing and existing:IsA("Model") then
		return existing
	end

	local rig = Instance.new("Model")
	rig.Name = "AiTeacherRig"
	rig.Parent = mapFolder

	-- Mô hình Thầy Giám Thị AI đứng gọn trên mặt bục giảng (Y = 0.8): chân đáy đúng 0.8, 0% chìm bục
	local torso = makePart("Torso", Vector3.new(2.4, 2.6, 1.2), Vector3.new(0, 4.0, -22.0), Color3.fromRGB(30, 41, 59), Enum.Material.SmoothPlastic, rig, false)
	makePart("ShirtCollar", Vector3.new(0.85, 0.7, 1.24), Vector3.new(0, 4.95, -22.0), Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic, rig, false)
	makePart("RedTie", Vector3.new(0.32, 1.5, 0.14), Vector3.new(0, 4.2, -22.64), Color3.fromRGB(220, 38, 38), Enum.Material.SmoothPlastic, rig, false)
	makePart("LeftLeg", Vector3.new(0.95, 2.0, 1.0), Vector3.new(-0.55, 1.8, -22.0), Color3.fromRGB(15, 23, 42), Enum.Material.SmoothPlastic, rig, false)
	makePart("RightLeg", Vector3.new(0.95, 2.0, 1.0), Vector3.new(0.55, 1.8, -22.0), Color3.fromRGB(15, 23, 42), Enum.Material.SmoothPlastic, rig, false)
	makePart("LeftArm", Vector3.new(0.65, 2.2, 0.75), Vector3.new(-1.55, 4.0, -22.0), Color3.fromRGB(30, 41, 59), Enum.Material.SmoothPlastic, rig, false)
	makePart("RightArm", Vector3.new(0.65, 2.2, 0.75), Vector3.new(1.55, 4.0, -22.0), Color3.fromRGB(30, 41, 59), Enum.Material.SmoothPlastic, rig, false)

	local head = makePart("Head", Vector3.new(1.65, 1.65, 1.65), Vector3.new(0, 6.15, -22.0), Color3.fromRGB(253, 224, 186), Enum.Material.SmoothPlastic, rig, false)
	makePart("HairCap", Vector3.new(1.75, 0.5, 1.75), Vector3.new(0, 6.95, -21.95), Color3.fromRGB(51, 65, 85), Enum.Material.SmoothPlastic, rig, false)
	makePart("Glasses", Vector3.new(1.55, 0.38, 0.22), Vector3.new(0, 6.25, -22.86), Color3.fromRGB(15, 23, 42), Enum.Material.Metal, rig, false)
	makePart("RulerStick", Vector3.new(0.22, 2.8, 0.22), Vector3.new(1.65, 4.5, -22.45), Color3.fromRGB(234, 179, 8), Enum.Material.Wood, rig, false)

	local nameTag = Instance.new("BillboardGui")
	nameTag.Name = "AiTeacherNameTag"
	nameTag.Size = UDim2.fromOffset(170, 32)
	nameTag.StudsOffset = Vector3.new(0, 2.1, 0)
	nameTag.AlwaysOnTop = false
	nameTag.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = "👨‍🏫 Thầy Giám Thị AI"
	lbl.TextColor3 = Color3.fromRGB(254, 240, 138)
	lbl.TextStrokeTransparency = 0.25
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextScaled = true
	lbl.Parent = nameTag

	rig.PrimaryPart = torso
	return rig
end

return table.freeze(ClassroomBuilder)
