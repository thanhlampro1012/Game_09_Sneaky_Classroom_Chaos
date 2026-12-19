--!strict
-- STUDIO_COMMAND_BAR_BUILD_MAP.luau
-- Dán toàn bộ tệp này vào Command Bar của Roblox Studio để dựng lại Map 3D Lớp Học 16 Bàn + Hành Lang Phạt từ đầu (Idempotent).
-- Ghi chú: Bản Game_09_Sneaky_Classroom_Chaos_MVP.rbxlx đã dựng sẵn Map này trong Workspace!

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local existing = Workspace:FindFirstChild("ClassroomMap")
if existing then
	existing:Destroy()
end

local mapFolder = Instance.new("Folder")
mapFolder.Name = "ClassroomMap"
mapFolder.Parent = Workspace

local function makePart(
	name: string,
	size: Vector3,
	pos: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Position = pos
	p.Anchored = true
	p.CanCollide = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Color = color
	p.Material = material
	p.Parent = parent
	return p
end

-- 1. Sàn gỗ lớp học ấm cúng & Sàn hành lang phạt
makePart("ClassroomFloor", Vector3.new(48, 1, 56), Vector3.new(0, -0.5, 0), Color3.fromRGB(168, 118, 76), Enum.Material.WoodPlanks, mapFolder)
makePart("HallwayFloor", Vector3.new(17, 1, 56), Vector3.new(-32.5, -0.5, 0), Color3.fromRGB(148, 163, 184), Enum.Material.SmoothPlastic, mapFolder)

-- Lan can hành lang cao 5 studs chống văng khỏi bản đồ
makePart("HallwayOuterRail", Vector3.new(1, 5, 56), Vector3.new(-40.5, 2.5, 0), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, mapFolder)
makePart("HallwayNorthCap", Vector3.new(17, 8, 1), Vector3.new(-32.5, 4.0, -27.5), Color3.fromRGB(100, 116, 139), Enum.Material.Concrete, mapFolder)
makePart("HallwaySouthCap", Vector3.new(17, 8, 1), Vector3.new(-32.5, 4.0, 27.5), Color3.fromRGB(100, 116, 139), Enum.Material.Concrete, mapFolder)

-- 2. Bốn bức tường lớp học (Tường trái X = -24 để mở 3 khung cửa sổ rộng cho Ragdoll bay qua!)
makePart("FrontWall", Vector3.new(48, 18, 1), Vector3.new(0, 9, -27.5), Color3.fromRGB(245, 235, 215), Enum.Material.SmoothPlastic, mapFolder)
makePart("BackWall", Vector3.new(48, 18, 1), Vector3.new(0, 9, 27.5), Color3.fromRGB(245, 235, 215), Enum.Material.SmoothPlastic, mapFolder)
makePart("RightWall", Vector3.new(1, 18, 56), Vector3.new(24, 9, 0), Color3.fromRGB(238, 226, 205), Enum.Material.SmoothPlastic, mapFolder)

-- Tường cửa sổ trái (Bệ dưới cao 3.8 studs, dầm trên từ 13.0..18.0 -> khe cửa sổ mở thoáng 9.2 studs!)
makePart("LeftWindowSillWall", Vector3.new(1, 3.8, 56), Vector3.new(-24, 1.9, 0), Color3.fromRGB(226, 212, 188), Enum.Material.SmoothPlastic, mapFolder)
makePart("LeftWindowTopLintel", Vector3.new(1, 5.0, 56), Vector3.new(-24, 15.5, 0), Color3.fromRGB(226, 212, 188), Enum.Material.SmoothPlastic, mapFolder)
for idx, pz in ipairs({ -27.0, -9.2, 9.2, 27.0 }) do
	makePart("WindowPillar_" .. tostring(idx), Vector3.new(1.2, 9.2, 2.0), Vector3.new(-24, 8.4, pz), Color3.fromRGB(120, 78, 46), Enum.Material.Wood, mapFolder)
end

-- 3. Bục Giảng, Bảng Đen & Đèn Cảnh Báo Giám Thị
makePart("TeacherPodium", Vector3.new(10, 0.8, 6), Vector3.new(0, 0.4, -19.0), Color3.fromRGB(115, 72, 42), Enum.Material.Wood, mapFolder)
makePart("TeacherDesk", Vector3.new(6.5, 3.0, 3.0), Vector3.new(0, 2.3, -17.5), Color3.fromRGB(92, 56, 32), Enum.Material.Wood, mapFolder)
local board = makePart("Blackboard", Vector3.new(22, 7.5, 0.6), Vector3.new(0, 8.2, -26.9), Color3.fromRGB(22, 62, 46), Enum.Material.SmoothPlastic, mapFolder)
local bGui = Instance.new("SurfaceGui")
bGui.Name = "BlackboardDisplayGui"
bGui.Face = Enum.NormalId.Back
bGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
bGui.PixelsPerStud = 36
bGui.Parent = board

local bTitle = Instance.new("TextLabel")
bTitle.Name = "HeaderLabel"
bTitle.Size = UDim2.new(1, -24, 0.36, 0)
bTitle.Position = UDim2.fromOffset(12, 10)
bTitle.BackgroundTransparency = 1
bTitle.Font = Enum.Font.GothamBlack
bTitle.TextScaled = true
bTitle.TextColor3 = Color3.fromRGB(248, 250, 252)
bTitle.Text = "📚 LỚP HỌC NHẤT QUỶ NHÌ MA — NỘI QUY: CẤM ĂN VỤNG!"
bTitle.Parent = bGui

local bStatus = Instance.new("TextLabel")
bStatus.Name = "StatusLabel"
bStatus.Size = UDim2.new(1, -24, 0.48, 0)
bStatus.Position = UDim2.new(0, 12, 0.42, 0)
bStatus.BackgroundTransparency = 1
bStatus.Font = Enum.Font.GothamBold
bStatus.TextScaled = true
bStatus.TextColor3 = Color3.fromRGB(134, 239, 172)
bStatus.Text = "✍️ Giám Thị đang quay lên viết bài... Tranh thủ quậy lén!"
bStatus.Parent = bGui
local alertLamp = makePart("TeacherAlertLamp", Vector3.new(4.5, 1.0, 0.8), Vector3.new(0, 12.8, -26.8), Color3.fromRGB(34, 197, 94), Enum.Material.Neon, mapFolder)
alertLamp.CanCollide = false

-- SpawnLocation mặc định an toàn cuối lớp
local spawnLoc = Instance.new("SpawnLocation")
spawnLoc.Name = "ClassroomSpawn"
spawnLoc.Size = Vector3.new(8, 1, 6)
spawnLoc.Position = Vector3.new(0, 0.05, 24.5)
spawnLoc.Anchored = true
spawnLoc.CanCollide = false
spawnLoc.Transparency = 1
spawnLoc.Parent = mapFolder

-- 4. Dựng 16 Bàn Học Sinh (4 hàng x 4 cột, khoảng cách tâm 8.5 studs)
local desksFolder = Instance.new("Folder")
desksFolder.Name = "Desks"
desksFolder.Parent = mapFolder

for idx = 1, 16 do
	local zIdx = idx - 1
	local row = math.floor(zIdx / 4)
	local col = zIdx % 4
	local dx = -12.75 + col * 8.5
	local dz = -6.0 + row * 8.5

	local deskModel = Instance.new("Model")
	deskModel.Name = string.format("Desk_%02d", idx)
	deskModel:SetAttribute("DeskIndex", idx)
	deskModel.Parent = desksFolder

	local top = makePart("DeskTop", Vector3.new(4.2, 0.4, 2.6), Vector3.new(dx, 2.6, dz), Color3.fromRGB(196, 142, 92), Enum.Material.Wood, deskModel)
	local shelf = makePart("DeskShelf", Vector3.new(3.4, 0.16, 1.8), Vector3.new(dx, 1.9, dz), Color3.fromRGB(168, 118, 72), Enum.Material.Wood, deskModel)
	shelf.CanCollide = false
	shelf:SetAttribute("IsLowEndDecor", true)
	local back = makePart("SeatBackrest", Vector3.new(2.2, 1.6, 0.25), Vector3.new(dx, 2.55, dz + 3.05), Color3.fromRGB(128, 84, 48), Enum.Material.Wood, deskModel)
	back.CanCollide = false
	back:SetAttribute("IsLowEndDecor", true)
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
	makePart("LegLeft", Vector3.new(0.4, 2.4, 2.2), Vector3.new(dx - 1.8, 1.2, dz), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, deskModel)
	makePart("LegRight", Vector3.new(0.4, 2.4, 2.2), Vector3.new(dx + 1.8, 1.2, dz), Color3.fromRGB(71, 85, 105), Enum.Material.Metal, deskModel)

	local seat = Instance.new("Seat")
	seat.Name = "StudentSeat"
	seat.Size = Vector3.new(2.2, 0.5, 2.0)
	seat.CFrame = CFrame.new(dx, 1.6, dz + 2.1) * CFrame.Angles(0, 0, 0)
	seat.Anchored = true
	seat.CanTouch = false
	seat.Color = Color3.fromRGB(146, 98, 57)
	seat.Material = Enum.Material.Wood
	seat.Parent = deskModel

	local evidenceSpot = makePart("EvidenceAnchor", Vector3.new(1.4, 0.2, 1.4), Vector3.new(dx, 2.9, dz), Color3.fromRGB(254, 240, 138), Enum.Material.SmoothPlastic, deskModel)
	evidenceSpot.Transparency = 1
	evidenceSpot.CanCollide = false

	deskModel.PrimaryPart = top
end

-- 4b. Thư mục trang trí thẩm mỹ (phi va chạm, hỗ trợ ẩn trên máy yếu)
local decor = Instance.new("Folder")
decor.Name = "ClassroomDecorProps"
decor.Parent = mapFolder
local function makeDecor(name: string, size: Vector3, pos: Vector3, color: Color3, mat: Enum.Material): Part
	local p = makePart(name, size, pos, color, mat, decor)
	p.CanCollide = false
	return p
end
makeDecor("BlackboardFrameTop", Vector3.new(22.8, 0.5, 0.8), Vector3.new(0, 12.15, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
makeDecor("BlackboardFrameBottom", Vector3.new(22.8, 0.6, 1.1), Vector3.new(0, 4.25, -26.65), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
makeDecor("BlackboardFrameLeft", Vector3.new(0.5, 8.2, 0.8), Vector3.new(-11.2, 8.2, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
makeDecor("BlackboardFrameRight", Vector3.new(0.5, 8.2, 0.8), Vector3.new(11.2, 8.2, -26.8), Color3.fromRGB(120, 72, 38), Enum.Material.Wood)
local clockRim = makeDecor("WallClockRim", Vector3.new(0.35, 2.8, 2.8), Vector3.new(15.5, 12.2, -26.85), Color3.fromRGB(51, 65, 85), Enum.Material.Metal)
clockRim.Shape = Enum.PartType.Cylinder
clockRim.CFrame = CFrame.new(15.5, 12.2, -26.85) * CFrame.Angles(0, math.pi * 0.5, 0)
local clockFace = makeDecor("WallClockFace", Vector3.new(0.25, 2.35, 2.35), Vector3.new(15.5, 12.2, -26.75), Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic)
clockFace.Shape = Enum.PartType.Cylinder
clockFace.CFrame = CFrame.new(15.5, 12.2, -26.75) * CFrame.Angles(0, math.pi * 0.5, 0)
makeDecor("ClassroomDoor", Vector3.new(0.4, 9.2, 5.2), Vector3.new(23.35, 4.6, -15.5), Color3.fromRGB(138, 86, 48), Enum.Material.Wood)
makeDecor("HonorBoard", Vector3.new(0.35, 5.4, 11.0), Vector3.new(23.35, 8.2, 4.0), Color3.fromRGB(30, 58, 138), Enum.Material.SmoothPlastic)
makeDecor("BackBookshelf", Vector3.new(6.8, 6.2, 1.5), Vector3.new(15.5, 3.1, 26.1), Color3.fromRGB(120, 74, 42), Enum.Material.Wood)
makeDecor("CornerPlantPot", Vector3.new(2.0, 2.0, 2.0), Vector3.new(21.4, 1.0, -24.8), Color3.fromRGB(180, 83, 9), Enum.Material.SmoothPlastic)
makeDecor("WindowSillTrim", Vector3.new(1.5, 0.28, 55.6), Vector3.new(-24.0, 3.65, 0), Color3.fromRGB(146, 98, 57), Enum.Material.Wood)
makeDecor("HallwayHandrailCap", Vector3.new(1.4, 0.35, 56.0), Vector3.new(-40.5, 5.15, 0), Color3.fromRGB(146, 98, 57), Enum.Material.Wood)
for i, bz in ipairs({ -16.0, 0.0, 16.0 }) do
	makeDecor("CeilingBeam_" .. tostring(i), Vector3.new(47.2, 0.7, 1.0), Vector3.new(0, 17.5, bz), Color3.fromRGB(134, 88, 52), Enum.Material.Wood)
end
for i, lp in ipairs({ Vector3.new(-10, 17.0, -9.0), Vector3.new(10, 17.0, -9.0), Vector3.new(-10, 17.0, 9.0), Vector3.new(10, 17.0, 9.0) }) do
	makeDecor("CeilingLight_" .. tostring(i), Vector3.new(5.5, 0.25, 1.1), lp, Color3.fromRGB(255, 251, 235), Enum.Material.Neon)
end

-- 5. Thiết lập Ánh Sáng Lớp Học Tươi Sáng Vui Nhộn
Lighting.Brightness = 2.4
Lighting.ClockTime = 14.5
Lighting.Ambient = Color3.fromRGB(135, 128, 118)
Lighting.OutdoorAmbient = Color3.fromRGB(165, 175, 190)

print("[Game 09] Đã dựng thành công Map 3D Lớp Học Nhất Quỷ Nhì Ma (16 bàn + Cửa sổ Ragdoll + Hành lang phạt)!")
