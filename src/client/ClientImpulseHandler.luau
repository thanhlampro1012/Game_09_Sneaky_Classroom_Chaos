--!strict
-- src/client/ClientImpulseHandler.luau
-- Nhận xung lực từ Server qua ClientImpulseEvent để hất văng Ragdoll qua cửa sổ tức thì 0ms + Camera Shake & FOV Roblox Moments

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local ClientImpulseHandler = {}

local ragdollToken = 0
local cameraAimToken = 0
local activeFovTween: Tween? = nil
local reduceMotionEnabled = false

-- Trạng thái chuyển động ngồi bàn theo hành động (R15 & R6, tự tắt ở Reduce Motion / Potato Mode)
local motionRole: string = "StudentInClass"
local motionAction: string = "act_innocent"
local motionHoldingBomb: boolean = false
local motionEarlyWarn: boolean = false
local motionTeacherPhase: string = "WRITING_BOARD"
local motionIntermission: boolean = false
local motionElapsed: number = 0.0
local prevMotionRole: string = "StudentInClass"
local lastImpulseClock: number = -10.0

local cachedChar: Model? = nil
local cachedHum: Humanoid? = nil
local cachedIsR15: boolean = true
local cachedNeck: Motor6D? = nil
local cachedWaist: Motor6D? = nil
local cachedRightShoulder: Motor6D? = nil
local cachedLeftShoulder: Motor6D? = nil
local lastRigScanClock: number = 0.0

local function clearCachedRig()
	cachedChar = nil
	cachedHum = nil
	cachedNeck = nil
	cachedWaist = nil
	cachedRightShoulder = nil
	cachedLeftShoulder = nil
end

local function refreshCachedRig(char: Model)
	clearCachedRig()
	lastRigScanClock = os.clock()
	cachedChar = char
	local hum = char:FindFirstChildOfClass("Humanoid")
	cachedHum = hum
	if not hum then
		return
	end
	cachedIsR15 = (hum.RigType == Enum.HumanoidRigType.R15)
	if cachedIsR15 then
		local head = char:FindFirstChild("Head")
		local upperTorso = char:FindFirstChild("UpperTorso")
		local rightUpper = char:FindFirstChild("RightUpperArm")
		local leftUpper = char:FindFirstChild("LeftUpperArm")
		local neck = if head then head:FindFirstChild("Neck") else nil
		local waist = if upperTorso then upperTorso:FindFirstChild("Waist") else nil
		local rSh = if rightUpper then rightUpper:FindFirstChild("RightShoulder") else nil
		local lSh = if leftUpper then leftUpper:FindFirstChild("LeftShoulder") else nil
		cachedNeck = if neck and neck:IsA("Motor6D") then neck else nil
		cachedWaist = if waist and waist:IsA("Motor6D") then waist else nil
		cachedRightShoulder = if rSh and rSh:IsA("Motor6D") then rSh else nil
		cachedLeftShoulder = if lSh and lSh:IsA("Motor6D") then lSh else nil
	else
		local torso = char:FindFirstChild("Torso")
		if torso then
			local neck = torso:FindFirstChild("Neck")
			local rSh = torso:FindFirstChild("Right Shoulder")
			local lSh = torso:FindFirstChild("Left Shoulder")
			cachedNeck = if neck and neck:IsA("Motor6D") then neck else nil
			cachedRightShoulder = if rSh and rSh:IsA("Motor6D") then rSh else nil
			cachedLeftShoulder = if lSh and lSh:IsA("Motor6D") then lSh else nil
		end
	end
end

function ClientImpulseHandler.cancelRagdollRecovery()
	ragdollToken += 1
	cameraAimToken += 1
	if activeFovTween then
		activeFovTween:Cancel()
		activeFovTween = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		cam.FieldOfView = 70
	end
	local char = Players.LocalPlayer.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hum and hum.Parent and hum.Health > 0 then
		hum.CameraOffset = Vector3.zero
		hum.PlatformStand = false
	end
	if root and root:IsA("BasePart") then
		root.AssemblyAngularVelocity = Vector3.zero
	end
end

function ClientImpulseHandler.setDeskMotionState(
	role: string,
	action: string,
	holdingBomb: boolean,
	earlyWarn: boolean,
	teacherPhase: string,
	intermission: boolean
)
	local leftHallway = (prevMotionRole == "HallwayPenalty" and role ~= "HallwayPenalty")
	local intermissionCancelledFlight = intermission and (os.clock() - lastImpulseClock) < 1.5
	if leftHallway or intermissionCancelledFlight then
		ClientImpulseHandler.cancelRagdollRecovery()
	end
	prevMotionRole = role
	motionRole = role
	motionAction = action
	motionHoldingBomb = holdingBomb
	motionEarlyWarn = earlyWarn
	motionTeacherPhase = teacherPhase
	motionIntermission = intermission
end

-- Xoay góc nhìn mượt hướng thẳng qua cửa sổ về phía Bục Giảng (giữ nguyên CameraType.Custom để tự do điều khiển tiếp)
function ClientImpulseHandler.aimCameraAtPodium(smooth: boolean)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local focusPos = cam.Focus.Position
	local podiumTarget = GameConfig.PODIUM_POSITION + Vector3.new(0, 3.0, 0)
	local offset = podiumTarget - focusPos
	if offset.Magnitude < 1.0 then
		return
	end

	local dir = offset.Unit
	local curZoom = math.clamp((cam.CFrame.Position - focusPos).Magnitude, 8.0, 18.0)
	local goalPos = focusPos - dir * curZoom + Vector3.new(0, 2.2, 0)
	local goalCf = CFrame.lookAt(goalPos, podiumTarget)

	cameraAimToken += 1
	local myAim = cameraAimToken

	if not smooth or reduceMotionEnabled then
		cam.CFrame = goalCf
		return
	end

	task.spawn(function()
		local elapsed = 0.0
		local duration = 0.22
		while elapsed < duration do
			if cameraAimToken ~= myAim or reduceMotionEnabled then
				return
			end
			local dt = RunService.RenderStepped:Wait()
			local curCam = Workspace.CurrentCamera
			if not curCam then
				return
			end
			elapsed += dt
			local alpha = math.clamp(elapsed / duration, 0, 1)
			local eased = 1 - (1 - alpha) * (1 - alpha)
			local curFocus = curCam.Focus.Position
			local curDir = (podiumTarget - curFocus)
			if curDir.Magnitude < 1.0 then
				return
			end
			local zDist = math.clamp((curCam.CFrame.Position - curFocus).Magnitude, 8.0, 18.0)
			local targetCf = CFrame.lookAt(curFocus - curDir.Unit * zDist + Vector3.new(0, 2.2, 0), podiumTarget)
			curCam.CFrame = curCam.CFrame:Lerp(targetCf, math.min(1, eased * 0.45 + 0.15))
		end
	end)
end

function ClientImpulseHandler.setReduceMotion(enabled: boolean)
	reduceMotionEnabled = enabled
	if enabled then
		cameraAimToken += 1
		if activeFovTween then
			activeFovTween:Cancel()
			activeFovTween = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			cam.FieldOfView = 70
		end
		local char = Players.LocalPlayer.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if hum then
			hum.CameraOffset = Vector3.zero
		end
	end
end

function ClientImpulseHandler.isReduceMotion(): boolean
	return reduceMotionEnabled
end

local function playCameraFovTween(cam: Camera, targetFov: number, duration: number, style: Enum.EasingStyle, dir: Enum.EasingDirection)
	if activeFovTween then
		activeFovTween:Cancel()
		activeFovTween = nil
	end
	local tw = TweenService:Create(cam, TweenInfo.new(duration, style, dir), { FieldOfView = targetFov })
	activeFovTween = tw
	tw:Play()
end

local function triggerCameraShake(hum: Humanoid, myToken: number)
	task.spawn(function()
		local elapsed = 0.0
		local duration = 0.30
		while elapsed < duration do
			if ragdollToken ~= myToken or reduceMotionEnabled or not hum.Parent or hum.Health <= 0 then
				break
			end
			local dt = RunService.RenderStepped:Wait()
			elapsed += dt
			local decay = math.max(0, 1 - (elapsed / duration))
			local amp = 0.55 * decay
			hum.CameraOffset = Vector3.new(
				(math.random() * 2 - 1) * amp,
				(math.random() * 2 - 1) * amp,
				0
			)
		end
		if hum.Parent then
			hum.CameraOffset = Vector3.zero
		end
	end)
end

function ClientImpulseHandler.init(clientImpulseRemote: RemoteEvent)
	local localPlayer = Players.LocalPlayer

	-- Tối ưu tầm camera mặc định để luôn bao quát bàn học & khung cửa sổ (chuẩn quay clip ngắn Roblox Moments)
	localPlayer.CameraMinZoomDistance = 6
	localPlayer.CameraMaxZoomDistance = 34

	-- Đảm bảo FOV camera luôn trở về 70 & làm mới bộ nhớ khớp R15/R6 nếu nhân vật hồi sinh
	localPlayer.CharacterAdded:Connect(function(newChar: Model)
		ragdollToken += 1
		cameraAimToken += 1
		refreshCachedRig(newChar)
		local cam = Workspace.CurrentCamera
		if cam and math.abs(cam.FieldOfView - 70) > 0.5 then
			if reduceMotionEnabled then
				cam.FieldOfView = 70
			else
				playCameraFovTween(cam, 70, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			end
		end
	end)

	-- Chuyển động nhẹ theo hành động ngồi bàn (ăn vụng, nhún loa meme, run cầm Tang Vật Nóng, cúi ngoan đọc sách)
	RunService.Stepped:Connect(function(_time: number, dt: number)
		if reduceMotionEnabled or motionIntermission or motionRole ~= "StudentInClass" then
			return
		end
		local char = localPlayer.Character
		if not char then
			return
		end
		if char ~= cachedChar or (cachedNeck == nil and cachedRightShoulder == nil and (os.clock() - lastRigScanClock) >= 0.5) then
			refreshCachedRig(char)
		end
		local hum = cachedHum
		if not hum or not hum.Parent or hum.Health <= 0 or hum.PlatformStand then
			return
		end
		if hum:GetState() == Enum.HumanoidStateType.Physics then
			return
		end

		motionElapsed += math.clamp(dt, 0, 0.1)
		local t = motionElapsed

		if motionHoldingBomb then
			-- Run vai & ngoái đầu hoảng loạn khi đang dính Tang Vật Nóng
			local panicYaw = math.sin(t * 24.0) * 0.22
			local panicTwitch = math.sin(t * 30.0) * 0.14
			if cachedNeck then
				cachedNeck.Transform = cachedNeck.Transform * CFrame.Angles(0.06, panicYaw, panicTwitch * 0.35)
			end
			if cachedRightShoulder then
				cachedRightShoulder.Transform = cachedRightShoulder.Transform * (if cachedIsR15 then CFrame.Angles(0.45 + panicTwitch, 0, 0.12) else CFrame.Angles(0, 0, 0.45 + panicTwitch))
			end
			if cachedLeftShoulder then
				cachedLeftShoulder.Transform = cachedLeftShoulder.Transform * (if cachedIsR15 then CFrame.Angles(0.45 - panicTwitch, 0, -0.12) else CFrame.Angles(0, 0, -0.45 + panicTwitch))
			end
		elseif motionAction == "crispy_drumstick" or motionAction == "boba_straw" or motionAction == "mini_hotpot" then
			-- Cúi nhai/hút trộm & đưa tay phải lên xuống nhịp nhàng
			local munch = 0.5 + 0.5 * math.sin(t * 7.2)
			if cachedNeck then
				cachedNeck.Transform = cachedNeck.Transform * CFrame.Angles(-0.14 - munch * 0.12, math.sin(t * 2.1) * 0.08, 0)
			end
			if cachedRightShoulder then
				local armLift = 0.55 + munch * 0.35
				cachedRightShoulder.Transform = cachedRightShoulder.Transform * (if cachedIsR15 then CFrame.Angles(armLift, 0, -0.18) else CFrame.Angles(0, 0, armLift))
			end
		elseif motionAction == "paper_plane" then
			-- Đưa tay phải căn góc phóng máy bay giấy lên bục giảng
			local aimWave = math.sin(t * 5.2)
			if cachedNeck then
				cachedNeck.Transform = cachedNeck.Transform * CFrame.Angles(0.08, aimWave * 0.10, -0.06)
			end
			if cachedRightShoulder then
				local pitch = 0.72 + aimWave * 0.26
				cachedRightShoulder.Transform = cachedRightShoulder.Transform * (if cachedIsR15 then CFrame.Angles(pitch, 0, 0.08) else CFrame.Angles(0, 0, pitch))
			end
		elseif motionAction == "bluetooth_meme" then
			-- Lắc đầu & nhún người theo điệu loa Bluetooth Meme
			local beat = math.sin(t * 9.5)
			if cachedNeck then
				cachedNeck.Transform = cachedNeck.Transform * CFrame.Angles(beat * 0.14, 0, beat * 0.16)
			end
			if cachedWaist then
				cachedWaist.Transform = cachedWaist.Transform * CFrame.Angles(0, beat * 0.09, beat * 0.08)
			end
			if cachedRightShoulder then
				cachedRightShoulder.Transform = cachedRightShoulder.Transform * (if cachedIsR15 then CFrame.Angles(0.32 + beat * 0.22, 0, 0.15) else CFrame.Angles(0, 0, 0.32 + beat * 0.22))
			end
			if cachedLeftShoulder then
				cachedLeftShoulder.Transform = cachedLeftShoulder.Transform * (if cachedIsR15 then CFrame.Angles(0.32 - beat * 0.22, 0, -0.15) else CFrame.Angles(0, 0, -0.32 + beat * 0.22))
			end
		elseif motionEarlyWarn or motionTeacherPhase == "SCANNING_CLASS" then
			-- Giả vờ chăm chú cúi đầu đọc sách giáo khoa khi Thầy sắp quay / đang soi lớp
			if cachedNeck then
				cachedNeck.Transform = cachedNeck.Transform * CFrame.Angles(-0.22, 0, 0)
			end
		end
	end)

	clientImpulseRemote.OnClientEvent:Connect(function(rawVelocity: unknown)
		if typeof(rawVelocity) ~= "Vector3" then
			return
		end
		local launchVel = rawVelocity :: Vector3
		if launchVel ~= launchVel or launchVel.Magnitude > 300 then
			return
		end

		local char = localPlayer.Character
		if not char then
			return
		end

		local root = char:FindFirstChild("HumanoidRootPart")
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not root or not root:IsA("BasePart") or not hum then
			return
		end

		ragdollToken += 1
		local myToken = ragdollToken
		lastImpulseClock = os.clock()

		hum.Sit = false
		hum.PlatformStand = true
		hum:ChangeState(Enum.HumanoidStateType.Physics)
		root.AssemblyLinearVelocity = launchVel
		root.AssemblyAngularVelocity = Vector3.new(3.5, 7.0, -5.5)

		if not reduceMotionEnabled then
			triggerCameraShake(hum, myToken)
		end

		-- Bảo hiểm khung hình tiếp theo nếu SeatWeld mới vừa tách trên mạng Client
		task.spawn(function()
			RunService.Heartbeat:Wait()
			if ragdollToken == myToken and root.Parent and hum.Parent and hum.Health > 0 then
				if root.AssemblyLinearVelocity.Magnitude < (launchVel.Magnitude * 0.5) then
					hum.Sit = false
					hum:ChangeState(Enum.HumanoidStateType.Physics)
					root.AssemblyLinearVelocity = launchVel
				end
			end
		end)

		-- Hiệu ứng mở rộng góc nhìn FOV mượt (70 -> 82 -> 70), tắt khi bật Giảm Chuyển Động / Máy Yếu
		local cam = Workspace.CurrentCamera
		if cam and not reduceMotionEnabled then
			playCameraFovTween(cam, 82, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			task.delay(0.55, function()
				if ragdollToken == myToken and not reduceMotionEnabled and Workspace.CurrentCamera then
					playCameraFovTween(Workspace.CurrentCamera, 70, 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
				end
			end)
		end

		task.delay(1.05, function()
			if ragdollToken ~= myToken then
				return
			end
			if hum and hum.Parent and hum.Health > 0 then
				root.AssemblyAngularVelocity = Vector3.zero
				hum.CameraOffset = Vector3.zero
				hum.PlatformStand = false
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end)

		-- Ngay sau khi đáp đất ngoài hành lang, tự xoay góc nhìn mượt hướng thẳng về Bục Giảng để tiện ném phấn
		task.delay(1.22, function()
			if ragdollToken ~= myToken then
				return
			end
			if root and root.Parent and root.Position.X < GameConfig.LEFT_WINDOW_WALL_X then
				ClientImpulseHandler.aimCameraAtPodium(not reduceMotionEnabled)
			end
		end)
	end)
end

return table.freeze(ClientImpulseHandler)
