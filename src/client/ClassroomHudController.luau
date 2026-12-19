--!strict
-- src/client/ClassroomHudController.luau
-- Giao diện cảm ứng Mobile gọn <= 392px (mọi nút >= 48px), tự đổi theo 3 vai trò, hiệu ứng nảy Xu, nháy cảnh báo đỏ-vàng, viền cam Tang Vật & Bảng Vinh Danh Cuối Tiết

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local GameTypes = require(Shared:WaitForChild("GameTypes"))
local MonetizationConfig = require(Shared:WaitForChild("MonetizationConfig"))

type ClientStatePayload = GameTypes.ClientStatePayload

export type ClientRemotes = {
	prankAction: RemoteEvent,
	passEvidence: RemoteEvent,
	hallwayAction: RemoteEvent,
	teacherInspect: RemoteEvent,
	shopUpgrade: RemoteEvent,
	monetizeRequest: RemoteEvent,
	stateSync: RemoteEvent,
	toastNotify: RemoteEvent,
	onReduceMotionChanged: ((boolean) -> ())?,
}

type PerfSettings = {
	potatoMode: boolean,
	disableShadows: boolean,
	hideDecorProps: boolean,
	disableParticles: boolean,
	disableHighlights: boolean,
	reduceMotion: boolean,
	sfxEnabled: boolean,
	bgmEnabled: boolean,
	showFps: boolean,
}

local ACTION_CLUSTER_MAX_WIDTH = 388 -- Nằm gọn dưới ngưỡng 392px chuẩn Mobile!
local MIN_TOUCH_HEIGHT = 48

local ClassroomHudController = {}

local latestState: ClientStatePayload? = nil

local function styleCornerAndStroke(frame: GuiObject, radius: number, strokeColor: Color3): UIStroke
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = strokeColor
	stroke.Thickness = 1.5
	stroke.Parent = frame
	return stroke
end

local function makeTouchButton(
	name: string,
	text: string,
	size: UDim2,
	pos: UDim2,
	bgColor: Color3,
	parent: Instance
): (TextButton, UIStroke)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = size
	btn.Position = pos
	btn.BackgroundColor3 = bgColor
	btn.TextColor3 = Color3.fromRGB(255, 251, 235)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.TextWrapped = true
	btn.AutoButtonColor = true
	btn.Text = text
	btn.Parent = parent
	local stroke = styleCornerAndStroke(btn, 10, Color3.fromRGB(253, 224, 71))
	return btn, stroke
end

local function resolveDeskIndexFromInstance(inst: Instance, hitPosition: Vector3?): number?
	local cur: Instance? = inst
	while cur and cur ~= Workspace do
		local attr = cur:GetAttribute("DeskIndex")
		if type(attr) == "number" then
			local idx = math.floor(attr)
			if idx >= 1 and idx <= GameConfig.DESK_TOTAL then
				return idx
			end
		end
		if string.sub(cur.Name, 1, 5) == "Desk_" then
			local idxNum = tonumber(string.sub(cur.Name, 6))
			if idxNum and idxNum >= 1 and idxNum <= GameConfig.DESK_TOTAL then
				return math.floor(idxNum)
			end
		end
		cur = cur.Parent
	end
	-- Dự phòng khi chạm trúng phụ kiện/nhân vật đang ngồi tại bàn: tìm bàn gần nhất trong 4.5 studs
	if hitPosition then
		local bestIdx: number? = nil
		local bestDist = 4.5
		for idx = 1, GameConfig.DESK_TOTAL do
			local dPos = GameConfig.getDeskPosition(idx)
			local d = Vector2.new(hitPosition.X - dPos.X, hitPosition.Z - (dPos.Z + 1.0)).Magnitude
			if d < bestDist then
				bestDist = d
				bestIdx = idx
			end
		end
		return bestIdx
	end
	return nil
end

function ClassroomHudController.init(remotes: ClientRemotes)
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui")

	local oldGui = playerGui:FindFirstChild("SneakyClassroomHud")
	if oldGui then
		oldGui:Destroy()
	end

	local connections: { RBXScriptConnection } = {}
	local function trackConn(conn: RBXScriptConnection)
		table.insert(connections, conn)
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SneakyClassroomHud"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.Parent = playerGui

	local targetHighlightsByDesk: { [number]: Highlight } = {}
	local hoverHighlight: Highlight? = nil

	-- Tạo thư mục client-only trong CurrentCamera để Highlight luôn render chuẩn 100% trong Roblox Engine và không replicate
	local function getHighlightContainer(): Instance
		local cam = Workspace.CurrentCamera
		if not cam then
			return screenGui
		end
		local existing = cam:FindFirstChild("SneakyClientHighlights")
		if existing then
			return existing
		end
		local folder = Instance.new("Folder")
		folder.Name = "SneakyClientHighlights"
		folder.Parent = cam
		return folder
	end

	local function clearTargetHighlights()
		for k, hl in pairs(targetHighlightsByDesk) do
			hl:Destroy()
			targetHighlightsByDesk[k] = nil
		end
		if hoverHighlight then
			hoverHighlight:Destroy()
			hoverHighlight = nil
		end
		local cam = Workspace.CurrentCamera
		local folder = if cam then cam:FindFirstChild("SneakyClientHighlights") else nil
		if folder then
			folder:Destroy()
		end
	end

	local function getDeskModelByIndex(deskIdx: number): Model?
		local mapFolder = Workspace:FindFirstChild("ClassroomMap")
		local desksFolder = if mapFolder then mapFolder:FindFirstChild("Desks") else nil
		local dm = if desksFolder then desksFolder:FindFirstChild(string.format("Desk_%02d", deskIdx)) else nil
		if dm and dm:IsA("Model") then
			return dm
		end
		return nil
	end

	local settings: PerfSettings = {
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

	local function syncPassTargetHighlights(targetList: { number })
		if settings.disableHighlights then
			for idx, hl in pairs(targetHighlightsByDesk) do
				hl:Destroy()
				targetHighlightsByDesk[idx] = nil
			end
			return
		end
		local wanted: { [number]: boolean } = {}
		for _, idx in ipairs(targetList) do
			wanted[idx] = true
		end
		for idx, hl in pairs(targetHighlightsByDesk) do
			if not wanted[idx] then
				hl:Destroy()
				targetHighlightsByDesk[idx] = nil
			end
		end
		local container = getHighlightContainer()
		for idx, _ in pairs(wanted) do
			if not targetHighlightsByDesk[idx] then
				local dm = getDeskModelByIndex(idx)
				if dm then
					local hl = Instance.new("Highlight")
					hl.Name = "PassTargetHighlight"
					hl.Adornee = dm
					hl.FillColor = Color3.fromRGB(251, 146, 60)
					hl.FillTransparency = 0.62
					hl.OutlineColor = Color3.fromRGB(254, 240, 138)
					hl.OutlineTransparency = 0.0
					hl.Parent = container
					targetHighlightsByDesk[idx] = hl
				end
			end
		end
	end

	-- Hiệu ứng nháy xác nhận chạm bàn 3D (Tap Ripple) giúp Mobile biết chắc cú chạm đã ăn lệnh
	local function flashDeskTapConfirm(deskIdx: number, color: Color3)
		if settings.disableHighlights then
			return
		end
		local dm = getDeskModelByIndex(deskIdx)
		if not dm then
			return
		end
		local hl = Instance.new("Highlight")
		hl.Name = "TapConfirmHighlight"
		hl.Adornee = dm
		hl.FillColor = color
		hl.FillTransparency = 0.45
		hl.OutlineColor = Color3.fromRGB(255, 255, 255)
		hl.Parent = getHighlightContainer()
		task.delay(0.22, function()
			if hl.Parent then
				hl:Destroy()
			end
		end)
	end

	screenGui.Destroying:Connect(function()
		clearTargetHighlights()
		for _, conn in ipairs(connections) do
			conn:Disconnect()
		end
		table.clear(connections)
	end)

	-- Bộ âm thanh UI cục bộ tái sử dụng (zero GC churn, không tạo Part rác trong Workspace)
	local function makeLocalSfx(name: string, soundId: string, volume: number, pitch: number): Sound
		local s = Instance.new("Sound")
		s.Name = name
		s.SoundId = soundId
		s.Volume = volume
		s.PlaybackSpeed = pitch
		s.Parent = screenGui
		return s
	end

	local sfxCoin = makeLocalSfx("SfxCoin", "rbxassetid://12222216", 0.25, 1.65)
	local sfxEarlyWarn = makeLocalSfx("SfxEarlyWarn", "rbxassetid://12222084", 0.48, 1.45)
	local sfxBombReceived = makeLocalSfx("SfxBombReceived", "rbxassetid://12222152", 0.52, 1.25)
	local sfxTapConfirm = makeLocalSfx("SfxTapConfirm", "rbxassetid://12222084", 0.28, 1.85)

	local bgmSound = makeLocalSfx("ClassroomBgm", "rbxassetid://1837879082", 0.14, 1.0)
	bgmSound.Looped = true
	pcall(function()
		bgmSound:Play()
	end)

	local function playSfxIfEnabled(snd: Sound)
		if settings.sfxEnabled then
			SoundService:PlayLocalSound(snd)
		end
	end

	-- Áp dụng tức thì các thiết lập tối ưu GPU/CPU cho máy yếu (0ms độ trễ, không làm lệch vật lý Server)
	local function applyLowEndOptimizations()
		Lighting.GlobalShadows = not settings.disableShadows

		local mapFolder = Workspace:FindFirstChild("ClassroomMap")
		if mapFolder then
			-- Ẩn/hiện đồ trang trí phụ & giảm vật liệu sàn trên máy yếu
			local decorFolder = mapFolder:FindFirstChild("ClassroomDecorProps")
			if decorFolder then
				for _, desc in ipairs(decorFolder:GetDescendants()) do
					if desc:IsA("BasePart") then
						desc.LocalTransparencyModifier = if settings.hideDecorProps then 1 else 0
					elseif desc:IsA("PointLight") then
						desc.Enabled = (not settings.disableShadows) and (not settings.hideDecorProps)
					elseif desc:IsA("SurfaceGui") then
						desc.Enabled = not settings.hideDecorProps
					end
				end
			end

			local floor = mapFolder:FindFirstChild("ClassroomFloor")
			if floor and floor:IsA("BasePart") then
				floor.Material = if settings.hideDecorProps then Enum.Material.SmoothPlastic else Enum.Material.WoodPlanks
			end

			local desksFolder = mapFolder:FindFirstChild("Desks")
			if desksFolder then
				for _, desc in ipairs(desksFolder:GetDescendants()) do
					if desc:IsA("BasePart") and desc:GetAttribute("IsLowEndDecor") == true then
						desc.LocalTransparencyModifier = if settings.hideDecorProps then 1 else 0
					end
				end
			end

			-- Tắt/bật ParticleEmitter & Beam trong bản đồ (ẩn cả burst :Emit bằng Transparency = 1 trên máy yếu)
			for _, desc in ipairs(mapFolder:GetDescendants()) do
				if desc:IsA("ParticleEmitter") then
					desc.Enabled = not settings.disableParticles
					if settings.disableParticles then
						desc.Transparency = NumberSequence.new(1)
					else
						desc.Transparency = NumberSequence.new({
							NumberSequenceKeypoint.new(0, 0.3),
							NumberSequenceKeypoint.new(1, 1.0),
						})
					end
				elseif desc:IsA("Beam") then
					desc.Enabled = not settings.disableParticles
				end
			end
		end

		-- Tắt ngay mọi âm thanh thế giới đang phát nếu người chơi vừa mute SFX
		if not settings.sfxEnabled then
			for _, child in ipairs(Workspace:GetChildren()) do
				if child.Name == "DetachedSoundAnchor" then
					local snd = child:FindFirstChildOfClass("Sound")
					if snd then
						snd.Volume = 0
					end
				end
			end
		end

		if settings.disableHighlights then
			clearTargetHighlights()
		end

		if remotes.onReduceMotionChanged then
			remotes.onReduceMotionChanged(settings.reduceMotion)
		end

		bgmSound.Volume = if settings.bgmEnabled then 0.14 else 0
		if settings.bgmEnabled and not bgmSound.IsPlaying then
			pcall(function()
				bgmSound:Play()
			end)
		elseif not settings.bgmEnabled and bgmSound.IsPlaying then
			bgmSound:Pause()
		end
	end

	-- Tự chặn hạt khói/bụi phấn/beam mới sinh (kể cả burst :Emit), đồ trang trí đến muộn & âm thanh thế giới khi mute
	trackConn(Workspace.DescendantAdded:Connect(function(inst: Instance)
		if settings.disableParticles then
			if inst:IsA("ParticleEmitter") then
				inst.Enabled = false
				inst.Transparency = NumberSequence.new(1)
				return
			elseif inst:IsA("Beam") then
				inst.Enabled = false
				return
			end
		end
		if settings.hideDecorProps and inst:IsA("BasePart") then
			if inst.Name == "FlyingPaperPlaneFX" or inst:GetAttribute("IsLowEndDecor") == true then
				inst.LocalTransparencyModifier = 1
				return
			end
			local p = inst.Parent
			if p and p.Name == "ClassroomDecorProps" then
				inst.LocalTransparencyModifier = 1
				return
			end
		end
		if (settings.disableShadows or settings.hideDecorProps) and inst:IsA("PointLight") then
			if inst.Name == "ClassroomWarmLight" then
				inst.Enabled = false
				return
			end
		end
		if not settings.sfxEnabled and inst:IsA("Sound") then
			local parentInst = inst.Parent
			if parentInst and parentInst.Name == "DetachedSoundAnchor" then
				inst.Volume = 0
			end
		end
	end))

	local isTouchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local function keyTag(k: string): string
		return if isTouchOnly then "" else (" [" .. k .. "]")
	end

	-- 1. Thanh HUD phía trên (Xu Quậy Phá nảy số + Đồng hồ hiệp + Giám Thị hiện tại & kế tiếp + Gương Thần)
	local topBar = Instance.new("Frame")
	topBar.Name = "TopHudBar"
	topBar.Size = UDim2.new(1, -20, 0, 54)
	topBar.Position = UDim2.fromOffset(10, 8)
	topBar.BackgroundColor3 = Color3.fromRGB(24, 24, 37)
	topBar.BackgroundTransparency = 0.12
	topBar.Parent = screenGui
	styleCornerAndStroke(topBar, 12, Color3.fromRGB(245, 158, 11))

	local coinsLabel = Instance.new("TextLabel")
	coinsLabel.Name = "CoinsLabel"
	coinsLabel.Size = UDim2.fromOffset(146, 48)
	coinsLabel.Position = UDim2.fromOffset(10, 3)
	coinsLabel.BackgroundTransparency = 1
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Left
	coinsLabel.Font = Enum.Font.GothamBlack
	coinsLabel.TextSize = 16
	coinsLabel.TextScaled = true
	coinsLabel.TextColor3 = Color3.fromRGB(253, 224, 71)
	coinsLabel.Text = "🪙 50 Xu"
	coinsLabel.Parent = topBar
	local coinsSizeCap = Instance.new("UITextSizeConstraint")
	coinsSizeCap.MinTextSize = 11
	coinsSizeCap.MaxTextSize = 16
	coinsSizeCap.Parent = coinsLabel

	local coinDeltaLabel = Instance.new("TextLabel")
	coinDeltaLabel.Name = "CoinDeltaLabel"
	coinDeltaLabel.Size = UDim2.fromOffset(92, 24)
	coinDeltaLabel.Position = UDim2.fromOffset(22, 46)
	coinDeltaLabel.BackgroundTransparency = 1
	coinDeltaLabel.Font = Enum.Font.GothamBlack
	coinDeltaLabel.TextSize = 15
	coinDeltaLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
	coinDeltaLabel.TextStrokeTransparency = 0.2
	coinDeltaLabel.Visible = false
	coinDeltaLabel.Text = "+10 Xu"
	coinDeltaLabel.Parent = topBar

	local roundInfoLabel = Instance.new("TextLabel")
	roundInfoLabel.Name = "RoundInfoLabel"
	roundInfoLabel.Size = UDim2.new(1, -292, 1, -4)
	roundInfoLabel.Position = UDim2.fromOffset(158, 2)
	roundInfoLabel.BackgroundTransparency = 1
	roundInfoLabel.Font = Enum.Font.GothamBold
	roundInfoLabel.TextSize = 13
	roundInfoLabel.TextWrapped = true
	roundInfoLabel.TextScaled = true
	roundInfoLabel.TextColor3 = Color3.fromRGB(241, 245, 249)
	roundInfoLabel.Text = "⏱️ 90s • Giám Thị: Thầy AI"
	roundInfoLabel.Parent = topBar
	local roundSizeCap = Instance.new("UITextSizeConstraint")
	roundSizeCap.MinTextSize = 10
	roundSizeCap.MaxTextSize = 14
	roundSizeCap.Parent = roundInfoLabel

	local openShopBtn = makeTouchButton(
		"OpenShopBtn",
		"🛒 Đạo Cụ" .. keyTag("B"),
		UDim2.fromOffset(116, MIN_TOUCH_HEIGHT),
		UDim2.new(1, -176, 0, 3),
		Color3.fromRGB(180, 83, 9),
		topBar
	)

	local openSettingsBtn = makeTouchButton(
		"OpenSettingsBtn",
		"⚙️",
		UDim2.fromOffset(48, MIN_TOUCH_HEIGHT),
		UDim2.new(1, -54, 0, 3),
		Color3.fromRGB(51, 65, 85),
		topBar
	)
	openSettingsBtn.TextSize = 18

	-- Chip đếm FPS thực tế (chỉ hiện khi bật trong Cài Đặt Máy Yếu)
	local fpsChip = Instance.new("TextLabel")
	fpsChip.Name = "FpsCounterChip"
	fpsChip.Size = UDim2.fromOffset(96, 28)
	fpsChip.AnchorPoint = Vector2.new(0, 1)
	fpsChip.Position = UDim2.new(0, 10, 1, -18)
	fpsChip.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	fpsChip.BackgroundTransparency = 0.2
	fpsChip.Font = Enum.Font.GothamBlack
	fpsChip.TextSize = 12
	fpsChip.TextColor3 = Color3.fromRGB(74, 222, 128)
	fpsChip.Text = "⚡ 60 FPS"
	fpsChip.Visible = false
	fpsChip.Parent = screenGui
	styleCornerAndStroke(fpsChip, 8, Color3.fromRGB(71, 85, 105))

	-- Chip Top 3 Điểm Quậy trực tiếp góc trên phải (gọn, không che góc nhìn)
	local top3Frame = Instance.new("TextLabel")
	top3Frame.Name = "LiveTop3Label"
	top3Frame.Size = UDim2.fromOffset(196, 62)
	top3Frame.AnchorPoint = Vector2.new(1, 0)
	top3Frame.Position = UDim2.new(1, -10, 0, 68)
	top3Frame.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	top3Frame.BackgroundTransparency = 0.22
	top3Frame.Font = Enum.Font.GothamBold
	top3Frame.TextSize = 11
	top3Frame.TextXAlignment = Enum.TextXAlignment.Left
	top3Frame.TextYAlignment = Enum.TextYAlignment.Top
	top3Frame.TextWrapped = true
	top3Frame.TextColor3 = Color3.fromRGB(226, 232, 240)
	top3Frame.Text = "🏆 TOP QUẬY TIẾT NÀY\nChưa ai dám ăn vụng..."
	top3Frame.Parent = screenGui
	styleCornerAndStroke(top3Frame, 10, Color3.fromRGB(71, 85, 105))
	local top3Pad = Instance.new("UIPadding")
	top3Pad.PaddingLeft = UDim.new(0, 8)
	top3Pad.PaddingTop = UDim.new(0, 4)
	top3Pad.Parent = top3Frame

	-- Huy hiệu đếm ngược cho chủ sở hữu Gamepass Gương Thần Báo Trước
	local mirrorBadge = Instance.new("TextLabel")
	mirrorBadge.Name = "MagicMirrorBadge"
	mirrorBadge.Size = UDim2.fromOffset(220, 30)
	mirrorBadge.Position = UDim2.fromOffset(10, 68)
	mirrorBadge.BackgroundColor3 = Color3.fromRGB(76, 29, 149)
	mirrorBadge.BackgroundTransparency = 0.12
	mirrorBadge.TextColor3 = Color3.fromRGB(233, 213, 255)
	mirrorBadge.Font = Enum.Font.GothamBlack
	mirrorBadge.TextSize = 13
	mirrorBadge.Visible = false
	mirrorBadge.Text = "🔮 Gương Thần: 4.5s"
	mirrorBadge.Parent = screenGui
	styleCornerAndStroke(mirrorBadge, 8, Color3.fromRGB(192, 132, 252))

	-- Thẻ Nhiệm Vụ Nhanh Trong Tiết (tự dịch xuống y=102 khi Gương Thần đang hiện -> 0% chồng chéo)
	local missionChip = Instance.new("TextLabel")
	missionChip.Name = "RoundMissionChip"
	missionChip.Size = UDim2.fromOffset(230, 28)
	missionChip.Position = UDim2.fromOffset(10, 68)
	missionChip.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	missionChip.BackgroundTransparency = 0.2
	missionChip.TextColor3 = Color3.fromRGB(254, 240, 138)
	missionChip.Font = Enum.Font.GothamBold
	missionChip.TextSize = 11
	missionChip.TextXAlignment = Enum.TextXAlignment.Left
	missionChip.Visible = false
	missionChip.Parent = screenGui
	styleCornerAndStroke(missionChip, 8, Color3.fromRGB(234, 179, 8))
	local mPad = Instance.new("UIPadding")
	mPad.PaddingLeft = UDim.new(0, 8)
	mPad.Parent = missionChip

	-- 2. Băng cảnh báo lớn giữa màn hình nháy đỏ-vàng trong cửa sổ 0.60s
	local warningBanner = Instance.new("TextLabel")
	warningBanner.Name = "WarningBanner"
	warningBanner.Size = UDim2.fromOffset(384, 56)
	warningBanner.AnchorPoint = Vector2.new(0.5, 0)
	warningBanner.Position = UDim2.new(0.5, 0, 0, 70)
	warningBanner.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
	warningBanner.TextColor3 = Color3.fromRGB(254, 249, 195)
	warningBanner.Font = Enum.Font.GothamBlack
	warningBanner.TextSize = 14
	warningBanner.TextWrapped = true
	warningBanner.Visible = false
	warningBanner.Text = "⚠️ GIÁM THỊ SẮP QUAY ĐẦU! NGỒI NGOAN [E] HOẶC HẤT TANG VẬT [F]!"
	warningBanner.Parent = screenGui
	local warningStroke = styleCornerAndStroke(warningBanner, 12, Color3.fromRGB(253, 224, 71))

	local toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "ToastLabel"
	toastLabel.Size = UDim2.fromOffset(384, 42)
	toastLabel.AnchorPoint = Vector2.new(0.5, 0)
	toastLabel.Position = UDim2.new(0.5, 0, 0, 132)
	toastLabel.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	toastLabel.BackgroundTransparency = 0.1
	toastLabel.TextColor3 = Color3.fromRGB(254, 243, 199)
	toastLabel.Font = Enum.Font.GothamBold
	toastLabel.TextSize = 13
	toastLabel.TextWrapped = true
	toastLabel.Visible = false
	toastLabel.Parent = screenGui
	styleCornerAndStroke(toastLabel, 10, Color3.fromRGB(56, 189, 248))

	-- 3. Bảng Vinh Danh 3 Danh Hiệu Hài Hước Cuối Tiết Học (Prompt 3.1)
	local summaryCard = Instance.new("Frame")
	summaryCard.Name = "RoundSummaryCard"
	summaryCard.Size = UDim2.fromOffset(368, 162)
	summaryCard.AnchorPoint = Vector2.new(0.5, 0)
	summaryCard.Position = UDim2.new(0.5, 0, 0, 180)
	summaryCard.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	summaryCard.BackgroundTransparency = 0.08
	summaryCard.Visible = false
	summaryCard.Parent = screenGui
	styleCornerAndStroke(summaryCard, 14, Color3.fromRGB(250, 204, 21))

	local summaryTitle = Instance.new("TextLabel")
	summaryTitle.Name = "Title"
	summaryTitle.Size = UDim2.new(1, -16, 0, 32)
	summaryTitle.Position = UDim2.fromOffset(8, 6)
	summaryTitle.BackgroundTransparency = 1
	summaryTitle.Font = Enum.Font.GothamBlack
	summaryTitle.TextSize = 16
	summaryTitle.TextColor3 = Color3.fromRGB(253, 224, 71)
	summaryTitle.Text = "🏁 TỔNG KẾT TIẾT HỌC — VINH DANH LỚP QUẬY"
	summaryTitle.Parent = summaryCard

	local function makeAwardRow(name: string, yOffset: number, color: Color3): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = name
		lbl.Size = UDim2.new(1, -20, 0, 34)
		lbl.Position = UDim2.fromOffset(10, yOffset)
		lbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
		lbl.BackgroundTransparency = 0.2
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 13
		lbl.TextColor3 = color
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Parent = summaryCard
		styleCornerAndStroke(lbl, 8, Color3.fromRGB(71, 85, 105))
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 10)
		pad.Parent = lbl
		return lbl
	end

	local awardScoreLbl = makeAwardRow("AwardScore", 42, Color3.fromRGB(253, 224, 71))
	local awardFrameLbl = makeAwardRow("AwardFrame", 82, Color3.fromRGB(251, 146, 60))
	local awardChalkLbl = makeAwardRow("AwardChalk", 122, Color3.fromRGB(125, 211, 252))

	-- 4. Cụm nút hành động cảm ứng Mobile <= 392px (tự nâng cao khỏi nút Jump mặc định trên Touch)
	local bottomOffset = if UserInputService.TouchEnabled then -108 else -22
	local actionCluster = Instance.new("Frame")
	actionCluster.Name = "MobileActionCluster"
	actionCluster.Size = UDim2.fromOffset(ACTION_CLUSTER_MAX_WIDTH, 166)
	actionCluster.AnchorPoint = Vector2.new(1, 1)
	actionCluster.Position = UDim2.new(1, -10, 1, bottomOffset)
	actionCluster.BackgroundColor3 = Color3.fromRGB(20, 20, 32)
	actionCluster.BackgroundTransparency = 0.18
	actionCluster.Parent = screenGui
	styleCornerAndStroke(actionCluster, 14, Color3.fromRGB(148, 163, 184))

	local clusterScale = Instance.new("UIScale")
	clusterScale.Scale = 1.0
	clusterScale.Parent = actionCluster

	local bannerScale = Instance.new("UIScale")
	bannerScale.Scale = 1.0
	bannerScale.Parent = warningBanner

	local toastScale = Instance.new("UIScale")
	toastScale.Scale = 1.0
	toastScale.Parent = toastLabel

	local summaryScale = Instance.new("UIScale")
	summaryScale.Scale = 1.0
	summaryScale.Parent = summaryCard

	local shopScale = Instance.new("UIScale")
	shopScale.Scale = 1.0

	local settingsScale = Instance.new("UIScale")
	settingsScale.Scale = 1.0

	local function applyResponsiveViewportLayout()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vw = cam.ViewportSize.X
		local scale = if vw < 412 then math.clamp(vw / 412, 0.78, 1.0) else 1.0
		clusterScale.Scale = scale
		bannerScale.Scale = scale
		toastScale.Scale = scale
		summaryScale.Scale = scale
		shopScale.Scale = scale
		settingsScale.Scale = scale

		-- Co gọn TopHudBar trên điện thoại hẹp để giữ cả nút Shop, nút Cài Đặt Máy Yếu & RoundInfoLabel rõ nét
		if vw < 520 then
			coinsLabel.Size = UDim2.fromOffset(92, 48)
			openSettingsBtn.Position = UDim2.new(1, -52, 0, 3)
			openShopBtn.Size = UDim2.fromOffset(52, MIN_TOUCH_HEIGHT)
			openShopBtn.Position = UDim2.new(1, -108, 0, 3)
			openShopBtn.Text = "🛒"
			roundInfoLabel.Position = UDim2.fromOffset(104, 2)
			roundInfoLabel.Size = UDim2.new(1, -216, 1, -4)
			top3Frame.Visible = false
		else
			coinsLabel.Size = UDim2.fromOffset(142, 48)
			openSettingsBtn.Position = UDim2.new(1, -54, 0, 3)
			openShopBtn.Size = UDim2.fromOffset(116, MIN_TOUCH_HEIGHT)
			openShopBtn.Position = UDim2.new(1, -176, 0, 3)
			openShopBtn.Text = "🛒 Đạo Cụ" .. keyTag("B")
			roundInfoLabel.Position = UDim2.fromOffset(154, 2)
			roundInfoLabel.Size = UDim2.new(1, -338, 1, -4)
			top3Frame.Visible = true
		end
	end

	local viewportConn: RBXScriptConnection? = nil
	local function bindCameraViewportSignal()
		if viewportConn then
			viewportConn:Disconnect()
			viewportConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyResponsiveViewportLayout)
		end
		applyResponsiveViewportLayout()
	end

	bindCameraViewportSignal()
	trackConn(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCameraViewportSignal))
	screenGui.Destroying:Connect(function()
		if viewportConn then
			viewportConn:Disconnect()
			viewportConn = nil
		end
	end)

	-- Bộ nút 1: Học Sinh Trong Lớp
	local studentGroup = Instance.new("Frame")
	studentGroup.Name = "StudentControls"
	studentGroup.Size = UDim2.fromScale(1, 1)
	studentGroup.BackgroundTransparency = 1
	studentGroup.Parent = actionCluster

	local btnInnocent = makeTouchButton(
		"BtnActInnocent",
		"📖 NGỒI NGOAN" .. keyTag("E"),
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(8, 8),
		Color3.fromRGB(22, 163, 74),
		studentGroup
	)
	btnInnocent.Activated:Connect(function()
		remotes.prankAction:FireServer("act_innocent")
	end)

	local btnPassEvidence, btnPassStroke = makeTouchButton(
		"BtnPassEvidence",
		"🔥 HẤT ĐỔ TỘI BÀN BÊN" .. keyTag("F"),
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(198, 8),
		Color3.fromRGB(217, 119, 6),
		studentGroup
	)
	btnPassEvidence.Activated:Connect(function()
		remotes.passEvidence:FireServer(0)
	end)

	local prankDefs = {
		{ id = "crispy_drumstick", label = "🍗 Đùi Gà" },
		{ id = "boba_straw", label = "🧋 Trà Sữa" },
		{ id = "paper_plane", label = "✈️ Máy Bay" },
		{ id = "bluetooth_meme", label = "🔊 Loa Meme" },
		{ id = "mini_hotpot", label = "🍲 Lẩu x2 Xu" },
	}
	local prankButtonsById: { [string]: TextButton } = {}
	for idx, pInfo in ipairs(prankDefs) do
		local col = (idx - 1) % 3
		local row = math.floor((idx - 1) / 3)
		local btnW = if row == 1 and idx == 5 then 246 else 120
		local bx = 8 + col * 126
		local by = 62 + row * 52
		local pBtn = makeTouchButton(
			"BtnPrank_" .. pInfo.id,
			pInfo.label,
			UDim2.fromOffset(btnW, MIN_TOUCH_HEIGHT),
			UDim2.fromOffset(bx, by),
			Color3.fromRGB(51, 65, 85),
			studentGroup
		)
		pBtn.Activated:Connect(function()
			remotes.prankAction:FireServer(pInfo.id)
		end)
		prankButtonsById[pInfo.id] = pBtn
	end

	-- Bộ nút 2: Học Sinh Đang Đứng Phạt Hành Lang
	local hallwayGroup = Instance.new("Frame")
	hallwayGroup.Name = "HallwayControls"
	hallwayGroup.Size = UDim2.fromScale(1, 1)
	hallwayGroup.BackgroundTransparency = 1
	hallwayGroup.Visible = false
	hallwayGroup.Parent = actionCluster

	local btnChalk = makeTouchButton(
		"BtnTossChalk",
		"🎯 Ném Phấn Cứu Lớp (+Xu)" .. keyTag("Q"),
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(8, 8),
		Color3.fromRGB(37, 99, 235),
		hallwayGroup
	)
	btnChalk.Activated:Connect(function()
		remotes.hallwayAction:FireServer("toss_chalk")
	end)

	local btnBanana = makeTouchButton(
		"BtnThrowBanana",
		"🍌 Quăng Vỏ Chuối Bục Giảng",
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(198, 8),
		Color3.fromRGB(202, 138, 4),
		hallwayGroup
	)
	btnBanana.Activated:Connect(function()
		remotes.hallwayAction:FireServer("throw_banana")
	end)

	local btnBeg = makeTouchButton(
		"BtnBegPardon",
		"🙏 Xin Vào Sớm (-2.2s)",
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(8, 66),
		Color3.fromRGB(71, 85, 105),
		hallwayGroup
	)
	btnBeg.Activated:Connect(function()
		remotes.hallwayAction:FireServer("beg_pardon")
	end)

	local btnInstantPardon = makeTouchButton(
		"BtnInstantPardon",
		"📜 Thẻ Ân Xá Vào Lớp Ngay",
		UDim2.fromOffset(182, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(198, 66),
		Color3.fromRGB(147, 51, 234),
		hallwayGroup
	)
	btnInstantPardon.Activated:Connect(function()
		remotes.monetizeRequest:FireServer("devproduct", "instant_hallway_pardon")
	end)

	local hallwayHint = Instance.new("TextLabel")
	hallwayHint.Size = UDim2.new(1, -16, 0, 38)
	hallwayHint.Position = UDim2.fromOffset(8, 120)
	hallwayHint.BackgroundTransparency = 1
	hallwayHint.Font = Enum.Font.GothamBold
	hallwayHint.TextSize = 12
	hallwayHint.TextColor3 = Color3.fromRGB(186, 230, 253)
	hallwayHint.Text = "Đang đứng ngoài cửa sổ hành lang — Ném phấn trúng bảng để giảm phạt nhanh!"
	hallwayHint.TextWrapped = true
	hallwayHint.Parent = hallwayGroup

	-- Bộ nút 3: Giám Thị PvP
	local teacherGroup = Instance.new("Frame")
	teacherGroup.Name = "TeacherControls"
	teacherGroup.Size = UDim2.fromScale(1, 1)
	teacherGroup.BackgroundTransparency = 1
	teacherGroup.Visible = false
	teacherGroup.Parent = actionCluster

	local btnTurnScan = makeTouchButton(
		"BtnTeacherTurn",
		"👀 QUAY ĐẦU BẮT QUẢ TANG CẢ LỚP!" .. keyTag("Q"),
		UDim2.fromOffset(372, 56),
		UDim2.fromOffset(8, 10),
		Color3.fromRGB(220, 38, 38),
		teacherGroup
	)
	btnTurnScan.Activated:Connect(function()
		remotes.teacherInspect:FireServer(0)
	end)

	local teacherTip = Instance.new("TextLabel")
	teacherTip.Size = UDim2.fromOffset(372, 84)
	teacherTip.Position = UDim2.fromOffset(8, 74)
	teacherTip.BackgroundTransparency = 1
	teacherTip.Font = Enum.Font.GothamBold
	teacherTip.TextSize = 12
	teacherTip.TextWrapped = true
	teacherTip.TextColor3 = Color3.fromRGB(254, 240, 138)
	teacherTip.Text = "👨‍🏫 Bạn là GIÁM THỊ! Bấm nút trên để quay đầu sau 2.8s viết bảng, rồi chạm thẳng vào bàn hoặc bạn học đang ăn vụng (+35 Xu). Cẩn thận bắt nhầm học sinh ngoan sẽ trượt vỏ chuối!"
	teacherTip.Parent = teacherGroup

	-- 5. Cửa Hàng Đạo Cụ F2P & Gói VIP (tự co giãn chiều cao cuộn)
	local shopModal = Instance.new("ScrollingFrame")
	shopModal.Name = "ShopModal"
	shopModal.Size = UDim2.fromOffset(384, 340)
	shopModal.AnchorPoint = Vector2.new(0.5, 0.5)
	shopModal.Position = UDim2.fromScale(0.5, 0.48)
	shopModal.CanvasSize = UDim2.fromOffset(0, 0)
	shopModal.AutomaticCanvasSize = Enum.AutomaticSize.Y
	shopModal.ScrollBarThickness = 6
	shopModal.BackgroundColor3 = Color3.fromRGB(24, 24, 38)
	shopModal.Visible = false
	shopModal.Parent = screenGui
	shopScale.Parent = shopModal
	styleCornerAndStroke(shopModal, 14, Color3.fromRGB(253, 224, 71))

	local shopPad = Instance.new("UIPadding")
	shopPad.PaddingTop = UDim.new(0, 8)
	shopPad.PaddingBottom = UDim.new(0, 12)
	shopPad.Parent = shopModal

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 6)
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.Parent = shopModal

	local closeShopBtn = makeTouchButton(
		"CloseShopBtn",
		"✕ Đóng Cửa Hàng Đạo Cụ",
		UDim2.fromOffset(352, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(71, 85, 105),
		shopModal
	)
	closeShopBtn.Activated:Connect(function()
		shopModal.Visible = false
	end)

	local upgradeButtonsById: { [string]: TextButton } = {}
	for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
		local uBtn = makeTouchButton(
			"Upgrade_" .. upg.id,
			string.format("%s — %d Xu\n%s", upg.name, upg.costCoins, upg.description),
			UDim2.fromOffset(352, 56),
			UDim2.fromOffset(0, 0),
			Color3.fromRGB(30, 64, 175),
			shopModal
		)
		uBtn.TextSize = 12
		uBtn.Activated:Connect(function()
			remotes.shopUpgrade:FireServer(upg.id)
		end)
		upgradeButtonsById[upg.id] = uBtn
	end

	local gamepassButtonsByKey: { [string]: TextButton } = {}
	for key, gp in pairs(MonetizationConfig.GAMEPASSES) do
		local gpBtn = makeTouchButton(
			"GP_" .. key,
			string.format("%s (%d R$)\n%s", gp.name, gp.priceRobux, gp.description),
			UDim2.fromOffset(352, 56),
			UDim2.fromOffset(0, 0),
			Color3.fromRGB(146, 64, 14),
			shopModal
		)
		gpBtn.TextSize = 12
		gpBtn.Activated:Connect(function()
			remotes.monetizeRequest:FireServer("gamepass", key)
		end)
		gamepassButtonsByKey[key] = gpBtn
	end

	local devProductButtonsByKey: { [string]: TextButton } = {}
	for key, dp in pairs(MonetizationConfig.DEV_PRODUCTS) do
		local dpBtn = makeTouchButton(
			"DP_" .. key,
			string.format("%s (%d R$)\n%s", dp.name, dp.priceRobux, dp.description),
			UDim2.fromOffset(352, 56),
			UDim2.fromOffset(0, 0),
			Color3.fromRGB(109, 40, 217),
			shopModal
		)
		dpBtn.TextSize = 12
		dpBtn.Activated:Connect(function()
			remotes.monetizeRequest:FireServer("devproduct", key)
			shopModal.Visible = false
		end)
		devProductButtonsByKey[key] = dpBtn
	end

	-- 5b. Bảng Cài Đặt & Tối Ưu Cho Máy Yếu (Low-End / Potato Mode + Âm Thanh + FPS)
	local settingsModal = Instance.new("ScrollingFrame")
	settingsModal.Name = "SettingsModal"
	settingsModal.Size = UDim2.fromOffset(384, 360)
	settingsModal.AnchorPoint = Vector2.new(0.5, 0.5)
	settingsModal.Position = UDim2.fromScale(0.5, 0.48)
	settingsModal.CanvasSize = UDim2.fromOffset(0, 0)
	settingsModal.AutomaticCanvasSize = Enum.AutomaticSize.Y
	settingsModal.ScrollBarThickness = 6
	settingsModal.BackgroundColor3 = Color3.fromRGB(20, 24, 38)
	settingsModal.Visible = false
	settingsModal.Parent = screenGui
	settingsScale.Parent = settingsModal
	styleCornerAndStroke(settingsModal, 14, Color3.fromRGB(56, 189, 248))

	local setPad = Instance.new("UIPadding")
	setPad.PaddingTop = UDim.new(0, 8)
	setPad.PaddingBottom = UDim.new(0, 12)
	setPad.Parent = settingsModal

	local setLayout = Instance.new("UIListLayout")
	setLayout.Padding = UDim.new(0, 6)
	setLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	setLayout.Parent = settingsModal

	local closeSettingsBtn = makeTouchButton(
		"CloseSettingsBtn",
		"✕ Đóng Cài Đặt & Tối Ưu Máy Yếu",
		UDim2.fromOffset(352, MIN_TOUCH_HEIGHT),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(71, 85, 105),
		settingsModal
	)
	closeSettingsBtn.Activated:Connect(function()
		settingsModal.Visible = false
	end)
	openSettingsBtn.Activated:Connect(function()
		settingsModal.Visible = not settingsModal.Visible
		if settingsModal.Visible then
			shopModal.Visible = false
		end
	end)
	openShopBtn.Activated:Connect(function()
		shopModal.Visible = not shopModal.Visible
		if shopModal.Visible then
			settingsModal.Visible = false
		end
	end)

	local refreshSettingsButtons: () -> ()

	local function makeSettingToggle(
		name: string,
		getState: () -> boolean,
		onToggle: () -> (),
		labelOn: string,
		labelOff: string,
		activeColor: Color3
	): (TextButton, () -> ())
		local btn = makeTouchButton(
			name,
			"",
			UDim2.fromOffset(352, MIN_TOUCH_HEIGHT),
			UDim2.fromOffset(0, 0),
			Color3.fromRGB(51, 65, 85),
			settingsModal
		)
		btn.TextSize = 12
		local function updateVisual()
			local on = getState()
			btn.BackgroundColor3 = if on then activeColor else Color3.fromRGB(51, 65, 85)
			btn.Text = if on then labelOn else labelOff
		end
		btn.Activated:Connect(function()
			onToggle()
			applyLowEndOptimizations()
			refreshSettingsButtons()
		end)
		return btn, updateVisual
	end

	local updaters: { () -> () } = {}
	local function addToggle(
		name: string,
		getState: () -> boolean,
		onToggle: () -> (),
		labelOn: string,
		labelOff: string,
		activeColor: Color3
	)
		local _btn, upd = makeSettingToggle(name, getState, onToggle, labelOn, labelOff, activeColor)
		table.insert(updaters, upd)
	end

	addToggle(
		"BtnPotatoMode",
		function()
			return settings.potatoMode
		end,
		function()
			local nextVal = not settings.potatoMode
			settings.potatoMode = nextVal
			settings.disableShadows = nextVal
			settings.hideDecorProps = nextVal
			settings.disableParticles = nextVal
			settings.disableHighlights = nextVal
			settings.reduceMotion = nextVal
		end,
		"🚀 Chế Độ Máy Yếu (Potato): [BẬT — Tối ưu tối đa FPS]",
		"🚀 Chế Độ Máy Yếu (Potato): [TẮT — Bấm bật nhanh]",
		Color3.fromRGB(21, 128, 61)
	)
	addToggle(
		"BtnDisableShadows",
		function()
			return settings.disableShadows
		end,
		function()
			settings.disableShadows = not settings.disableShadows
		end,
		"💡 Bóng Đổ Toàn Cục: [TẮT — Nhẹ GPU]",
		"💡 Bóng Đổ Toàn Cục: [BẬT — Đẹp nhất]",
		Color3.fromRGB(14, 116, 144)
	)
	addToggle(
		"BtnHideDecor",
		function()
			return settings.hideDecorProps
		end,
		function()
			settings.hideDecorProps = not settings.hideDecorProps
		end,
		"🪑 Đồ Trang Trí Lớp Học: [ẨN — Nhẹ máy]",
		"🪑 Đồ Trang Trí Lớp Học: [HIỆN — Đầy đủ]",
		Color3.fromRGB(14, 116, 144)
	)
	addToggle(
		"BtnDisableParticles",
		function()
			return settings.disableParticles
		end,
		function()
			settings.disableParticles = not settings.disableParticles
		end,
		"🌫️ Hạt Khói, Bụi Phấn & Beam: [TẮT — Siêu mượt]",
		"🌫️ Hạt Khói, Bụi Phấn & Beam: [BẬT — Đầy đủ]",
		Color3.fromRGB(14, 116, 144)
	)
	addToggle(
		"BtnDisableHighlights",
		function()
			return settings.disableHighlights
		end,
		function()
			settings.disableHighlights = not settings.disableHighlights
		end,
		"✨ Viền Sáng 3D (Highlight): [TẮT — Nhẹ GPU]",
		"✨ Viền Sáng 3D (Highlight): [BẬT — Đầy đủ]",
		Color3.fromRGB(14, 116, 144)
	)
	addToggle(
		"BtnReduceMotion",
		function()
			return settings.reduceMotion
		end,
		function()
			settings.reduceMotion = not settings.reduceMotion
		end,
		"📷 Giảm Chuyển Động (Rung/FOV): [BẬT — Êm mắt]",
		"📷 Giảm Chuyển Động (Rung/FOV): [TẮT — Đầy đủ]",
		Color3.fromRGB(14, 116, 144)
	)
	addToggle(
		"BtnToggleSfx",
		function()
			return settings.sfxEnabled
		end,
		function()
			settings.sfxEnabled = not settings.sfxEnabled
		end,
		"🔊 Hiệu Ứng Âm Thanh (SFX): [BẬT]",
		"🔇 Hiệu Ứng Âm Thanh (SFX): [TẮT]",
		Color3.fromRGB(30, 64, 175)
	)
	addToggle(
		"BtnToggleBgm",
		function()
			return settings.bgmEnabled
		end,
		function()
			settings.bgmEnabled = not settings.bgmEnabled
		end,
		"🎵 Nhạc Nền Lớp Học (BGM): [BẬT]",
		"🔇 Nhạc Nền Lớp Học (BGM): [TẮT]",
		Color3.fromRGB(30, 64, 175)
	)
	addToggle(
		"BtnShowFps",
		function()
			return settings.showFps
		end,
		function()
			settings.showFps = not settings.showFps
			fpsChip.Visible = settings.showFps
		end,
		"📊 Bộ Đếm FPS Góc Trái: [HIỆN]",
		"📊 Bộ Đếm FPS Góc Trái: [ẨN]",
		Color3.fromRGB(109, 40, 217)
	)

	refreshSettingsButtons = function()
		settings.potatoMode = settings.disableShadows
			and settings.hideDecorProps
			and settings.disableParticles
			and settings.disableHighlights
			and settings.reduceMotion
		for _, upd in ipairs(updaters) do
			upd()
		end
	end
	refreshSettingsButtons()

	-- 6. Hỗ trợ chạm trực tiếp lên bàn học 3D, Bot ngồi bàn, Đạo cụ hoặc Tang vật nóng + phản hồi chạm tức thì
	local function raycastDeskAtScreenPos(screenX: number, screenY: number)
		if shopModal.Visible or settingsModal.Visible then
			return
		end
		local cam = Workspace.CurrentCamera
		local st = latestState
		if not cam or not st or st.intermissionLeft > 0 then
			return
		end
		local unitRay = cam:ViewportPointToRay(screenX, screenY)
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		if localPlayer.Character then
			rayParams.FilterDescendantsInstances = { localPlayer.Character }
		end
		local rayResult = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 130, rayParams)
		if rayResult and rayResult.Instance then
			local idxNum = resolveDeskIndexFromInstance(rayResult.Instance, rayResult.Position)
			if idxNum then
				if st.myRole == "TeacherPvP" and st.teacherPhase == "SCANNING_CLASS" then
					flashDeskTapConfirm(idxNum, Color3.fromRGB(239, 68, 68))
					playSfxIfEnabled(sfxTapConfirm)
					remotes.teacherInspect:FireServer(idxNum)
				elseif st.myRole == "StudentInClass" and st.evidenceDeskIndex == st.myDeskIndex then
					flashDeskTapConfirm(idxNum, Color3.fromRGB(251, 146, 60))
					playSfxIfEnabled(sfxTapConfirm)
					remotes.passEvidence:FireServer(idxNum)
				end
			end
		end
	end

	-- Highlight viền đỏ bàn đang trỏ chuột cho Giám Thị PvP trong lúc quét lớp
	trackConn(UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		local st = latestState
		if
			settings.disableHighlights
			or shopModal.Visible
			or settingsModal.Visible
			or not st
			or st.intermissionLeft > 0
			or st.myRole ~= "TeacherPvP"
			or st.teacherPhase ~= "SCANNING_CLASS"
		then
			if hoverHighlight then
				hoverHighlight:Destroy()
				hoverHighlight = nil
			end
			return
		end
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local unitRay = cam:ViewportPointToRay(input.Position.X, input.Position.Y)
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		if localPlayer.Character then
			rayParams.FilterDescendantsInstances = { localPlayer.Character }
		end
		local res = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 130, rayParams)
		local hoveredIdx = if res and res.Instance then resolveDeskIndexFromInstance(res.Instance, res.Position) else nil
		local dm = if hoveredIdx then getDeskModelByIndex(hoveredIdx) else nil
		if dm then
			if not hoverHighlight then
				local hl = Instance.new("Highlight")
				hl.Name = "TeacherInspectHover"
				hl.FillColor = Color3.fromRGB(239, 68, 68)
				hl.FillTransparency = 0.65
				hl.OutlineColor = Color3.fromRGB(254, 240, 138)
				hl.Parent = getHighlightContainer()
				hoverHighlight = hl
			end
			if hoverHighlight then
				hoverHighlight.Adornee = dm
			end
		elseif hoverHighlight then
			hoverHighlight:Destroy()
			hoverHighlight = nil
		end
	end))

	trackConn(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		local st = latestState
		if input.KeyCode == Enum.KeyCode.B then
			shopModal.Visible = not shopModal.Visible
			if shopModal.Visible then
				settingsModal.Visible = false
			end
		elseif input.KeyCode == Enum.KeyCode.E then
			if st and st.intermissionLeft <= 0 and st.myRole == "StudentInClass" then
				remotes.prankAction:FireServer("act_innocent")
			end
		elseif input.KeyCode == Enum.KeyCode.F then
			if st and st.intermissionLeft <= 0 and st.myRole == "StudentInClass" then
				remotes.passEvidence:FireServer(0)
			end
		elseif input.KeyCode == Enum.KeyCode.Q then
			if st and st.intermissionLeft <= 0 then
				if st.myRole == "HallwayPenalty" then
					remotes.hallwayAction:FireServer("toss_chalk")
				elseif st.myRole == "TeacherPvP" then
					remotes.teacherInspect:FireServer(0)
				end
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			raycastDeskAtScreenPos(input.Position.X, input.Position.Y)
		end
	end))

	-- Nhịp nháy đỏ-vàng (dừng chạy khi bật Reduce Motion) + cập nhật FPS mượt mỗi 0.5s
	local pulseAccum = 0.0
	local fpsAccum = 0.0
	local fpsFrames = 0
	local isHoldingBomb = false
	local isWarningFlashing = false

	trackConn(RunService.RenderStepped:Connect(function(dt: number)
		if settings.showFps then
			fpsAccum += dt
			fpsFrames += 1
			if fpsAccum >= 0.5 then
				local fps = math.floor((fpsFrames / fpsAccum) + 0.5)
				fpsAccum = 0.0
				fpsFrames = 0
				if fps >= 50 then
					fpsChip.TextColor3 = Color3.fromRGB(74, 222, 128)
					fpsChip.Text = string.format("⚡ %d FPS", fps)
				elseif fps >= 30 then
					fpsChip.TextColor3 = Color3.fromRGB(253, 224, 71)
					fpsChip.Text = string.format("⚠️ %d FPS", fps)
				else
					fpsChip.TextColor3 = Color3.fromRGB(248, 113, 113)
					fpsChip.Text = string.format("🔴 %d FPS", fps)
				end
			end
		end

		if settings.reduceMotion or (not isHoldingBomb and not isWarningFlashing) then
			return
		end
		pulseAccum += dt
		local wave = 0.5 + 0.5 * math.sin(pulseAccum * 18.0)

		if isWarningFlashing then
			warningBanner.BackgroundColor3 = Color3.fromRGB(220, 38, 38):Lerp(Color3.fromRGB(234, 179, 8), wave)
			warningStroke.Thickness = 2.0 + wave * 2.0
		end

		if isHoldingBomb then
			btnPassStroke.Color = Color3.fromRGB(251, 146, 60):Lerp(Color3.fromRGB(254, 240, 138), wave)
			btnPassStroke.Thickness = 2.2 + wave * 2.6
		end
	end))

	local toastToken = 0
	trackConn(remotes.toastNotify.OnClientEvent:Connect(function(rawMsg: unknown)
		if type(rawMsg) ~= "string" then
			return
		end
		toastToken += 1
		local myToken = toastToken
		toastLabel.Text = rawMsg
		toastLabel.Visible = true
		task.delay(3.2, function()
			if toastToken == myToken and toastLabel.Parent then
				toastLabel.Visible = false
			end
		end)
	end))

	local prevCoins: number? = nil
	local prevEarlyWarning = false
	local prevHoldingBomb = false
	local coinAnimToken = 0
	local activeCoinBounceTween: Tween? = nil
	local activeCoinDeltaTween: Tween? = nil

	trackConn(remotes.stateSync.OnClientEvent:Connect(function(rawPayload: unknown)
		if type(rawPayload) ~= "table" then
			return
		end
		local st = rawPayload :: ClientStatePayload
		latestState = st

		-- Hiệu ứng nảy số Xu Quậy Phá (hủy Tween cũ trước khi chạy mới tránh giật) + âm thanh xu cục bộ
		if prevCoins ~= nil and st.myCoins > prevCoins then
			local delta = st.myCoins - prevCoins
			coinAnimToken += 1
			local myAnim = coinAnimToken

			if activeCoinBounceTween then
				activeCoinBounceTween:Cancel()
			end
			if activeCoinDeltaTween then
				activeCoinDeltaTween:Cancel()
			end

			coinsLabel.TextSize = 20
			activeCoinBounceTween = TweenService:Create(
				coinsLabel,
				TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ TextSize = 16 }
			)
			if activeCoinBounceTween then
				activeCoinBounceTween:Play()
			end

			coinDeltaLabel.Text = "+" .. tostring(delta) .. " Xu"
			coinDeltaLabel.Position = UDim2.fromOffset(22, 42)
			coinDeltaLabel.TextTransparency = 0
			coinDeltaLabel.Visible = true
			activeCoinDeltaTween = TweenService:Create(
				coinDeltaLabel,
				TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = UDim2.fromOffset(22, 22), TextTransparency = 1 }
			)
			if activeCoinDeltaTween then
				activeCoinDeltaTween:Play()
			end

			playSfxIfEnabled(sfxCoin)

			task.delay(0.78, function()
				if coinAnimToken == myAnim and coinDeltaLabel.Parent then
					coinDeltaLabel.Visible = false
				end
			end)
		end
		prevCoins = st.myCoins

		local comboSuffix = if st.myComboMult > 1.0 then string.format(" (x%.2f🔥)", st.myComboMult) else ""
		coinsLabel.Text = string.format("🪙 %d Xu%s", st.myCoins, comboSuffix)
		roundInfoLabel.Text = string.format(
			"⏱️ %ds • Giám Thị: %s | Kế tiếp: %s",
			st.roundTimeLeft,
			st.teacherName,
			st.nextTeacherName
		)

		-- Cập nhật bảng Top 3 Điểm Quậy trực tiếp
		if type(st.topLeaderboard) == "table" and #st.topLeaderboard > 0 then
			local lines: { string } = { "🏆 TOP QUẬY TIẾT NÀY" }
			for rank, entry in ipairs(st.topLeaderboard) do
				table.insert(lines, string.format("%d. %s — %dđ", rank, entry.name, entry.score))
			end
			top3Frame.Text = table.concat(lines, "\n")
		else
			top3Frame.Text = "🏆 TOP QUẬY TIẾT NÀY\nChưa ai dám ăn vụng..."
		end

		-- Đồng bộ trạng thái sáng/mờ cho các nút Developer Product theo chốt chặn chống mua phí
		local pardonBtn = devProductButtonsByKey["instant_hallway_pardon"]
		if pardonBtn then
			local dp = MonetizationConfig.DEV_PRODUCTS["instant_hallway_pardon"]
			if st.myRole == "HallwayPenalty" then
				pardonBtn.BackgroundColor3 = Color3.fromRGB(109, 40, 217)
				pardonBtn.Text = string.format("%s (%d R$)\n%s", dp.name, dp.priceRobux, dp.description)
			else
				pardonBtn.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				pardonBtn.Text = "🛡️ Thẻ Ân Xá (Chỉ dùng khi đang phạt ngoài Hành Lang)"
			end
		end
		local ticketBtn = devProductButtonsByKey["teacher_ticket"]
		if ticketBtn then
			local dp = MonetizationConfig.DEV_PRODUCTS["teacher_ticket"]
			if st.myRole == "TeacherPvP" then
				ticketBtn.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				ticketBtn.Text = "🛡️ Bạn đang làm Giám Thị hiệp này rồi!"
			else
				ticketBtn.BackgroundColor3 = Color3.fromRGB(109, 40, 217)
				ticketBtn.Text = string.format("%s (%d R$)\n%s", dp.name, dp.priceRobux, dp.description)
			end
		end

		-- Hiển thị đồng hồ đếm ngược Gương Thần Báo Trước nếu sở hữu Gamepass
		if st.teacherCountdownSec > 0 then
			mirrorBadge.Visible = true
			mirrorBadge.Text = string.format("🔮 Gương Thần: Quay đầu sau %.1fs", st.teacherCountdownSec)
		else
			mirrorBadge.Visible = false
		end

		-- Hiển thị Nhiệm Vụ Nhanh Trong Tiết (tự ẩn khi có WarningBanner trên màn hình hẹp để tránh đè chữ)
		local camNow = Workspace.CurrentCamera
		local vwNow = if camNow then camNow.ViewportSize.X else 1024
		local bannerActive = (st.intermissionLeft > 0)
			or st.earlyWarningActive
			or st.teacherPhase == "SCANNING_CLASS"
			or st.teacherPhase == "STUNNED_SLIP"
		local narrowWithBanner = (vwNow < 880 and bannerActive)
		if type(st.missionText) == "string" and #st.missionText > 0 and not narrowWithBanner then
			missionChip.Visible = true
			missionChip.Position = UDim2.fromOffset(10, if mirrorBadge.Visible then 102 else 68)
			if st.missionDone then
				missionChip.BackgroundColor3 = Color3.fromRGB(20, 83, 45)
				missionChip.TextColor3 = Color3.fromRGB(134, 239, 172)
				missionChip.Text = "✅ Đã xong nhiệm vụ tiết!"
			else
				missionChip.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
				missionChip.TextColor3 = Color3.fromRGB(254, 240, 138)
				missionChip.Text = "⭐ " .. st.missionText
			end
		else
			missionChip.Visible = false
		end
		if narrowWithBanner then
			mirrorBadge.Visible = false
			top3Frame.Visible = false
		elseif vwNow >= 520 then
			top3Frame.Visible = true
		end

		-- Hiển thị Bảng Vinh Danh Cuối Tiết Học
		if st.roundSummary ~= nil then
			local sum = st.roundSummary
			summaryCard.Visible = true
			summaryTitle.Text = string.format("🏁 TỔNG KẾT TIẾT %d — VINH DANH LỚP QUẬY", sum.roundNumber)
			awardScoreLbl.Text = string.format("🏆 Trùm Quậy Đỉnh Nhất: %s (%d điểm)", sum.topScoreName, sum.topScore)
			awardFrameLbl.Text = string.format("😈 Thánh Đổ Tội Bạn Thân: %s (%d pha)", sum.topFrameName, sum.topFrames)
			awardChalkLbl.Text = string.format("🎯 Xạ Thủ Hành Lang: %s (%d lần cứu lớp)", sum.topChalkName, sum.topChalk)
		else
			summaryCard.Visible = false
		end

		studentGroup.Visible = (st.myRole == "StudentInClass")
		hallwayGroup.Visible = (st.myRole == "HallwayPenalty")
		teacherGroup.Visible = (st.myRole == "TeacherPvP")

		for pid, pBtn in pairs(prankButtonsById) do
			pBtn.BackgroundColor3 = if st.myAction == pid
				then Color3.fromRGB(180, 83, 9)
				else Color3.fromRGB(51, 65, 85)
		end

		for _, upg in ipairs(GameConfig.F2P_UPGRADES) do
			local uBtn = upgradeButtonsById[upg.id]
			if uBtn then
				if st.ownedUpgrades[upg.id] == true then
					uBtn.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
					uBtn.Text = "✅ ĐÃ SỞ HỮU: " .. upg.name
				end
			end
		end

		for key, gp in pairs(MonetizationConfig.GAMEPASSES) do
			local gpBtn = gamepassButtonsByKey[key]
			if gpBtn and st.ownedGamepasses[key] == true then
				gpBtn.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
				gpBtn.Text = "✅ ĐÃ MỞ KHÓA: " .. gp.name
			end
		end

		if st.myRole == "TeacherPvP" then
			if st.intermissionLeft > 0 then
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(30, 64, 175)
				btnTurnScan.Text = string.format("🔔 Đang giờ ra chơi (%ds)...", st.intermissionLeft)
			elseif st.teacherPhase == "SCANNING_CLASS" then
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
				btnTurnScan.Text = "👀 ĐANG SOI LỚP! CHẠM BÀN VI PHẠM ĐỂ PHẠT (+35 Xu)!"
			elseif st.teacherPhase == "WARNING_06S" then
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
				btnTurnScan.Text = "⏳ ĐANG QUAY ĐẦU (0.60s)..."
			elseif st.teacherPhase == "STUNNED_SLIP" then
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(2, 132, 199)
				btnTurnScan.Text = "🍌 TRƯỢT VỎ CHUỐI! ĐANG CHOÁNG..."
			elseif st.canTeacherTurn then
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
				btnTurnScan.Text = "👀 QUAY ĐẦU BẮT QUẢ TANG CẢ LỚP!" .. keyTag("Q")
			else
				btnTurnScan.BackgroundColor3 = Color3.fromRGB(100, 116, 139)
				btnTurnScan.Text = "✍️ Đang viết bảng... (Chờ hồi 2.8s)"
			end
		end

		if st.myRole == "HallwayPenalty" then
			hallwayHint.Text = string.format(
				"🚪 Đứng phạt hành lang còn %ds — Ném phấn trúng bảng để cứu lớp & giảm phạt!",
				st.myPenaltyLeft
			)
			local hc = st.hallwayCooldowns
			if hc and hc.chalk > 0.05 then
				btnChalk.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				btnChalk.Text = string.format("⏳ Nhặt phấn... (%.1fs)", hc.chalk)
			else
				btnChalk.BackgroundColor3 = Color3.fromRGB(37, 99, 235)
				btnChalk.Text = "🎯 Ném Phấn Cứu Lớp (+Xu)" .. keyTag("Q")
			end

			if st.bananaTrapArmed then
				btnBanana.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				btnBanana.Text = "🍌 Bẫy Chuối Đã Đặt Sẵn!"
			elseif hc and hc.banana > 0.05 then
				btnBanana.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				btnBanana.Text = string.format("⏳ Vỏ chuối... (%.1fs)", hc.banana)
			else
				btnBanana.BackgroundColor3 = Color3.fromRGB(202, 138, 4)
				btnBanana.Text = "🍌 Quăng Vỏ Chuối Bục Giảng"
			end

			if hc and hc.beg > 0.05 then
				btnBeg.BackgroundColor3 = Color3.fromRGB(51, 65, 85)
				btnBeg.Text = string.format("⏳ Xin vào... (%.1fs)", hc.beg)
			else
				btnBeg.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
				btnBeg.Text = "🙏 Xin Vào Sớm (-2.2s)"
			end
		end

		local holdingBomb = (st.myDeskIndex > 0 and st.evidenceDeskIndex == st.myDeskIndex and st.myRole == "StudentInClass")
		if holdingBomb and not prevHoldingBomb then
			playSfxIfEnabled(sfxBombReceived)
		end
		prevHoldingBomb = holdingBomb
		isHoldingBomb = holdingBomb
		if holdingBomb and type(st.passableDeskIndices) == "table" then
			syncPassTargetHighlights(st.passableDeskIndices)
		else
			syncPassTargetHighlights({})
		end
		if st.myRole ~= "TeacherPvP" or st.teacherPhase ~= "SCANNING_CLASS" then
			if hoverHighlight then
				hoverHighlight:Destroy()
				hoverHighlight = nil
			end
		end
		if holdingBomb then
			btnPassEvidence.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
			btnPassEvidence.Text = string.format("🔥 DÍNH TANG VẬT! HẤT ĐI%s (%d lượt)", keyTag("F"), st.passChainLeft)
		else
			btnPassEvidence.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
			btnPassEvidence.Text = "🔥 HẤT ĐỔ TỘI BÀN BÊN" .. keyTag("F")
			btnPassStroke.Color = Color3.fromRGB(253, 224, 71)
			btnPassStroke.Thickness = 1.5
		end

		if st.earlyWarningActive and not prevEarlyWarning and st.myRole == "StudentInClass" then
			playSfxIfEnabled(sfxEarlyWarn)
		end
		prevEarlyWarning = st.earlyWarningActive
		isWarningFlashing = st.earlyWarningActive and (st.intermissionLeft <= 0)
		if st.intermissionLeft > 0 then
			warningBanner.Visible = true
			warningBanner.BackgroundColor3 = Color3.fromRGB(30, 64, 175)
			warningStroke.Thickness = 2.0
			warningBanner.Text = string.format(
				"🔔 GIỜ RA CHƠI! Tiết mới bắt đầu sau %ds — Tranh thủ mua nâng cấp & xem Vinh Danh!",
				st.intermissionLeft
			)
		elseif st.earlyWarningActive then
			warningBanner.Visible = true
			warningBanner.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
			warningBanner.Text = "⚠️ GIÁM THỊ SẮP QUAY ĐẦU! NGỒI NGOAN"
				.. keyTag("E")
				.. " HOẶC HẤT TANG VẬT"
				.. keyTag("F")
				.. " NGAY!"
		elseif st.teacherPhase == "SCANNING_CLASS" then
			warningBanner.Visible = true
			warningBanner.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
			warningStroke.Thickness = 1.8
			warningBanner.Text = "👀 GIÁM THỊ ĐANG SOI CẢ LỚP! GIỮ NGUYÊN TƯ THẾ NGỒI NGOAN!"
		elseif st.teacherPhase == "STUNNED_SLIP" then
			warningBanner.Visible = true
			warningBanner.BackgroundColor3 = Color3.fromRGB(2, 132, 199)
			warningStroke.Thickness = 1.8
			warningBanner.Text = "🍌 GIÁM THỊ TRƯỢT VỎ CHUỐI NGÃ NGỬA! CẢ LỚP QUẬY XẢ LÁNG ĐI!"
		else
			warningBanner.Visible = false
		end
	end))
end

return table.freeze(ClassroomHudController)
