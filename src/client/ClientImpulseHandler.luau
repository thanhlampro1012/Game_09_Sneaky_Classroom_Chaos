--!strict
-- src/client/ClientImpulseHandler.luau
-- Nhận xung lực từ Server qua ClientImpulseEvent để hất văng Ragdoll qua cửa sổ tức thì 0ms + Camera Shake & FOV Roblox Moments

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ClientImpulseHandler = {}

local ragdollToken = 0
local activeFovTween: Tween? = nil
local reduceMotionEnabled = false

function ClientImpulseHandler.setReduceMotion(enabled: boolean)
	reduceMotionEnabled = enabled
	if enabled then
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

	-- Đảm bảo FOV camera luôn trở về 70 nếu nhân vật hồi sinh giữa lúc Ragdoll đang bay
	localPlayer.CharacterAdded:Connect(function()
		ragdollToken += 1
		local cam = Workspace.CurrentCamera
		if cam and math.abs(cam.FieldOfView - 70) > 0.5 then
			if reduceMotionEnabled then
				cam.FieldOfView = 70
			else
				playCameraFovTween(cam, 70, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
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
	end)
end

return table.freeze(ClientImpulseHandler)
