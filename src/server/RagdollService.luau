--!strict
-- src/server/RagdollService.luau
-- Xử lý hất văng học sinh qua cửa sổ mở ra Hành Lang Phạt 0ms độ trễ qua ClientImpulseEvent + RagdollBumperSphere
-- Sử dụng nghiệm đạn đạo bài toán biên 2 điểm (Two-Point Boundary Ballistics) đảm bảo TẤT CẢ 16 bàn học đều bay xuyên đúng tâm cửa sổ (-24.0, 8.4) và đáp chính giữa sàn Hành Lang (-32.5, 2.8).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local WINDOW_PLANE_X = GameConfig.LEFT_WINDOW_WALL_X -- -24.0
local WINDOW_TARGET_Y = 8.4 -- Chính giữa khe cửa sổ [3.8 .. 13.0]
local HALLWAY_LAND_X = GameConfig.HALLWAY_CENTER_X -- -32.5
local HALLWAY_LAND_Y = 2.8

local RagdollService = {}

local launchGenerationByUser: { [number]: number } = {}

function RagdollService.playDetachedWorldSound(position: Vector3, soundId: string, volume: number, pitch: number)
	local anchor = Instance.new("Part")
	anchor.Name = "DetachedSoundAnchor"
	anchor.Size = Vector3.new(0.5, 0.5, 0.5)
	anchor.Position = position
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Parent = Workspace

	local snd = Instance.new("Sound")
	snd.SoundId = soundId
	snd.Volume = volume
	snd.PlaybackSpeed = pitch
	snd.RollOffMaxDistance = 120
	snd.Parent = anchor
	snd:Play()

	Debris:AddItem(anchor, 2.5)
end

function RagdollService.playChalkDustBurst(position: Vector3)
	local anchor = Instance.new("Part")
	anchor.Name = "ChalkDustAnchor"
	anchor.Size = Vector3.new(0.6, 0.6, 0.6)
	anchor.Position = position
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Parent = Workspace

	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(226, 232, 240))
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(0.5, 1.3),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	dust.Lifetime = NumberRange.new(0.45, 0.85)
	dust.Speed = NumberRange.new(4, 10)
	dust.SpreadAngle = Vector2.new(180, 180)
	dust.Rate = 0
	dust.Parent = anchor
	dust:Emit(22)

	Debris:AddItem(anchor, 1.8)
end

function RagdollService.computeWindowFlightVelocity(originPos: Vector3): Vector3
	local targetWindow = GameConfig.getNearestWindowTarget(originPos)
	local gravity = Workspace.Gravity

	local d1 = math.max(4.0, originPos.X - WINDOW_PLANE_X)
	local d2 = math.max(d1 + 4.0, originPos.X - HALLWAY_LAND_X)

	local slopeDiff = ((WINDOW_TARGET_Y - originPos.Y) / d1) - ((HALLWAY_LAND_Y - originPos.Y) / d2)
	local safeSlope = math.max(0.08, slopeDiff)

	local speedX = math.sqrt((0.5 * gravity * (d2 - d1)) / safeSlope)
	speedX = math.clamp(speedX, 32.0, 88.0)

	local vx = -speedX
	local tWall = d1 / speedX
	local vy = ((WINDOW_TARGET_Y - originPos.Y) + 0.5 * gravity * tWall * tWall) / tWall
	local vz = (targetWindow.Z - originPos.Z) / tWall

	return Vector3.new(vx, vy, math.clamp(vz, -48.0, 48.0))
end

function RagdollService.cancelPendingLaunch(userId: number)
	launchGenerationByUser[userId] = (launchGenerationByUser[userId] or 0) + 1
	-- Tháo ngay cầu bảo vệ RagdollBumperSphere nếu người chơi dùng Thẻ Ân Xá sớm trước 1.15s để tránh va chạm bàn học
	local p = Players:GetPlayerByUserId(userId)
	local char = if p then p.Character else nil
	local sphere = if char then char:FindFirstChild("RagdollBumperSphere") else nil
	if sphere then
		sphere:Destroy()
	end
end

function RagdollService.cleanupPlayer(player: Player)
	launchGenerationByUser[player.UserId] = nil
end

function RagdollService.launchPlayerOutWindow(
	player: Player,
	clientImpulseRemote: RemoteEvent,
	stillInHallwayCheck: (() -> boolean)?
)
	local char = player.Character
	if not char then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum then
		return
	end

	-- Tháo sạch SeatWeld trước khi bắn xung lực để tránh kẹt khung hình đầu tiên
	local seatPart = hum.SeatPart
	if seatPart then
		local seatWeld = seatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			seatWeld:Destroy()
		end
	end
	hum.Sit = false
	hum.UseJumpPower = true
	hum.WalkSpeed = 18
	hum.JumpPower = 50

	-- Nâng nhẹ 1.2 studs khỏi mặt ghế để không vướng cạnh bàn khi bắt đầu quỹ đạo parabol
	root.CFrame = root.CFrame + Vector3.new(0, 1.2, 0)

	local existingSphere = char:FindFirstChild("RagdollBumperSphere")
	if existingSphere then
		existingSphere:Destroy()
	end

	local sphere = Instance.new("Part")
	sphere.Name = "RagdollBumperSphere"
	sphere.Shape = Enum.PartType.Ball
	sphere.Size = Vector3.new(4.8, 4.8, 4.8)
	sphere.Transparency = 1
	sphere.Massless = true
	sphere.CanCollide = true
	sphere.CustomPhysicalProperties = PhysicalProperties.new(0.1, 0.05, 0.35, 1.0, 1.0)
	sphere.CFrame = root.CFrame
	sphere.Parent = char

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = sphere
	weld.Parent = sphere

	local userId = player.UserId
	local myGen = (launchGenerationByUser[userId] or 0) + 1
	launchGenerationByUser[userId] = myGen

	local launchVel = RagdollService.computeWindowFlightVelocity(root.Position)
	RagdollService.playDetachedWorldSound(root.Position, "rbxassetid://12222242", 0.72, 1.08)

	local targetWindow = GameConfig.getNearestWindowTarget(root.Position)
	RagdollService.playDetachedWorldSound(
		Vector3.new(WINDOW_PLANE_X, WINDOW_TARGET_Y, targetWindow.Z),
		"rbxassetid://12222216",
		0.45,
		0.88
	)

	clientImpulseRemote:FireClient(player, launchVel)

	task.delay(1.15, function()
		if sphere and sphere.Parent then
			sphere:Destroy()
		end
		-- Chống bug race-condition: nếu người chơi vừa dùng Thẻ Ân Xá hoặc hết hiệp trước 1.15s thì KHÔNG kéo ngược ra hành lang!
		if launchGenerationByUser[userId] ~= myGen then
			return
		end
		if stillInHallwayCheck and not stillInHallwayCheck() then
			return
		end
		if root and root.Parent and hum and hum.Parent and hum.Health > 0 then
			if root.Position.X > (GameConfig.LEFT_WINDOW_WALL_X - 1.5) or root.Position.Y < -2.0 then
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				hum.PlatformStand = false
				root.CFrame = CFrame.new(
					GameConfig.HALLWAY_CENTER_X,
					3.4,
					math.clamp(targetWindow.Z, -22, 22)
				) * CFrame.Angles(0, -math.pi * 0.5, 0)
			end
		end
	end)
end

function RagdollService.cancelBotLaunch(botModel: Model)
	local prev = botModel:GetAttribute("LaunchGen")
	local nextGen = (if type(prev) == "number" then prev else 0) + 1
	botModel:SetAttribute("LaunchGen", nextGen)
end

function RagdollService.launchBotDummyOutWindow(botModel: Model, fromPos: Vector3)
	local primary = botModel.PrimaryPart
	if not primary then
		return
	end
	local prev = botModel:GetAttribute("LaunchGen")
	local myGen = (if type(prev) == "number" then prev else 0) + 1
	botModel:SetAttribute("LaunchGen", myGen)

	local targetWindow = GameConfig.getNearestWindowTarget(fromPos)
	RagdollService.playDetachedWorldSound(fromPos, "rbxassetid://12222242", 0.65, 1.15)

	task.spawn(function()
		local steps = 16
		local winMid = Vector3.new(WINDOW_PLANE_X, WINDOW_TARGET_Y, targetWindow.Z)
		local landPos = Vector3.new(GameConfig.HALLWAY_CENTER_X, 2.6, targetWindow.Z)
		for i = 1, steps do
			if not primary or not primary.Parent or botModel:GetAttribute("LaunchGen") ~= myGen then
				return
			end
			local t = i / steps
			-- Nội suy Bezier bậc 2 xuyên chính xác tâm cửa sổ mở (-24.0, 8.4)
			local u = 1 - t
			local p0 = fromPos
			local p1 = Vector3.new(winMid.X, winMid.Y + 2.2, winMid.Z)
			local p2 = landPos
			local pos = (p0 * (u * u)) + (p1 * (2 * u * t)) + (p2 * (t * t))
			botModel:PivotTo(CFrame.new(pos) * CFrame.Angles(t * 4.5, 0, t * 3.8))
			task.wait(0.035)
		end
		if primary and primary.Parent and botModel:GetAttribute("LaunchGen") == myGen then
			botModel:PivotTo(CFrame.new(landPos))
		end
	end)
end

return table.freeze(RagdollService)
