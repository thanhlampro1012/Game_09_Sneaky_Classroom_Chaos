--!strict
-- src/server/TeacherController.luau
-- Điều phối máy trạng thái Giám Thị (AI & Luân Phiên PvP), cảnh báo 0.60s nháy vàng-đỏ kèm chấm than 3D, bẫy vỏ chuối & xử phạt bắt nhầm

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local GameTypes = require(Shared:WaitForChild("GameTypes"))

type TeacherPhase = GameTypes.TeacherPhase

export type TeacherStepCallbacks = {
	onEnterWarning: () -> (),
	onAiAutoScan: () -> (),
	onPvpStartScan: () -> (),
	onPvpEndScanSweepEvidence: () -> (),
	onEnterStunned: () -> (),
}

local TeacherController = {}

local currentPhase: TeacherPhase = "WRITING_BOARD"
local phaseTimeLeft: number = 4.5
local writeElapsedSec: number = 0.0
local warningFlashAccum: number = 0.0
local warningFlashRed: boolean = false
local currentTeacher: Player? = nil
local bananaTrapArmed: boolean = false

local fairRotationQueue: { number } = {}
local priorityTicketQueue: { number } = {}

local mapFolderRef: Folder? = nil
local aiRig: Model? = nil
local alertLamp: Part? = nil
local warningBillboard: BillboardGui? = nil
local blackboardStatusLabel: TextLabel? = nil
local bananaPropPart: Part? = nil

local function rollAiWriteDuration(): number
	return GameConfig.AI_WRITE_MIN_SEC + math.random() * (GameConfig.AI_WRITE_MAX_SEC - GameConfig.AI_WRITE_MIN_SEC)
end

local function removeUserFromList(list: { number }, userId: number)
	for i = #list, 1, -1 do
		if list[i] == userId then
			table.remove(list, i)
		end
	end
end

local function updateBananaTrapVisual()
	if not bananaTrapArmed then
		if bananaPropPart then
			bananaPropPart:Destroy()
			bananaPropPart = nil
		end
		return
	end

	if not bananaPropPart and mapFolderRef then
		local peel = Instance.new("Part")
		peel.Name = "BananaPeelTrap"
		peel.Size = Vector3.new(1.5, 0.3, 1.5)
		peel.Position = Vector3.new(0, 1.0, -19.8)
		peel.Anchored = true
		peel.CanCollide = false
		peel.Color = Color3.fromRGB(250, 204, 21)
		peel.Material = Enum.Material.SmoothPlastic
		peel.Parent = mapFolderRef

		local bbg = Instance.new("BillboardGui")
		bbg.Size = UDim2.fromOffset(110, 26)
		bbg.StudsOffset = Vector3.new(0, 1.4, 0)
		bbg.AlwaysOnTop = true
		bbg.Parent = peel

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Text = "🍌 Bẫy Chuối!"
		lbl.TextColor3 = Color3.fromRGB(254, 240, 138)
		lbl.TextStrokeTransparency = 0.25
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.Parent = bbg

		bananaPropPart = peel
	end
end

function TeacherController.bindMapObjects(mapFolder: Folder, rig: Model)
	mapFolderRef = mapFolder
	aiRig = rig
	local lamp = mapFolder:FindFirstChild("TeacherAlertLamp")
	if lamp and lamp:IsA("Part") then
		alertLamp = lamp
		local existingSign = lamp:FindFirstChild("WarningExclamationGui")
		if existingSign and existingSign:IsA("BillboardGui") then
			warningBillboard = existingSign
		else
			local bbg = Instance.new("BillboardGui")
			bbg.Name = "WarningExclamationGui"
			bbg.Size = UDim2.fromOffset(110, 56)
			bbg.StudsOffset = Vector3.new(0, 2.4, 0)
			bbg.AlwaysOnTop = true
			bbg.Enabled = false
			bbg.Parent = lamp

			local lbl = Instance.new("TextLabel")
			lbl.Name = "ExclamationText"
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundTransparency = 1
			lbl.Text = "❗ SẮP QUAY!"
			lbl.TextColor3 = Color3.fromRGB(254, 240, 138)
			lbl.TextStrokeColor3 = Color3.fromRGB(185, 28, 28)
			lbl.TextStrokeTransparency = 0
			lbl.Font = Enum.Font.GothamBlack
			lbl.TextScaled = true
			lbl.Parent = bbg

			warningBillboard = bbg
		end
	end

	local board = mapFolder:FindFirstChild("Blackboard")
	local boardGui = if board then board:FindFirstChild("BlackboardDisplayGui") else nil
	local statusLbl = if boardGui then boardGui:FindFirstChild("StatusLabel") else nil
	if statusLbl and statusLbl:IsA("TextLabel") then
		blackboardStatusLabel = statusLbl
	end

	phaseTimeLeft = rollAiWriteDuration()
	TeacherController.syncRigVisuals()
end

function TeacherController.getPhase(): TeacherPhase
	return currentPhase
end

function TeacherController.getPhaseTimeLeft(): number
	return phaseTimeLeft
end

function TeacherController.getCurrentTeacher(): Player?
	return currentTeacher
end

function TeacherController.canPvPTriggerTurn(): boolean
	return currentTeacher ~= nil
		and currentPhase == "WRITING_BOARD"
		and writeElapsedSec >= GameConfig.TEACHER_PVP_MIN_WRITE_SEC
end

function TeacherController.armBananaTrap(): boolean
	if bananaTrapArmed then
		return false
	end
	bananaTrapArmed = true
	updateBananaTrapVisual()
	return true
end

function TeacherController.isBananaTrapArmed(): boolean
	return bananaTrapArmed
end

function TeacherController.enqueuePlayer(player: Player)
	removeUserFromList(fairRotationQueue, player.UserId)
	table.insert(fairRotationQueue, player.UserId)
end

function TeacherController.enqueuePriorityTicket(userId: number)
	removeUserFromList(priorityTicketQueue, userId)
	table.insert(priorityTicketQueue, userId)
end

function TeacherController.isAlreadyTeacherOrFirstPriority(userId: number): boolean
	if currentTeacher and currentTeacher.UserId == userId then
		return true
	end
	-- Chặn mua trùng Vé Giám Thị nếu người chơi đã nằm sẵn trong hàng đợi ưu tiên (tránh mất Robux oan)
	for _, queuedUid in ipairs(priorityTicketQueue) do
		if queuedUid == userId then
			return true
		end
	end
	return false
end

function TeacherController.peekNextTeacherName(): string
	for _, uid in ipairs(priorityTicketQueue) do
		local p = Players:GetPlayerByUserId(uid)
		if p then
			return p.DisplayName .. " (Vé VIP)"
		end
	end
	if #Players:GetPlayers() < 2 then
		return "Thầy Giám Thị AI"
	end
	for _, uid in ipairs(fairRotationQueue) do
		local p = Players:GetPlayerByUserId(uid)
		if p and (not currentTeacher or p.UserId ~= currentTeacher.UserId) then
			return p.DisplayName
		end
	end
	return "Thầy Giám Thị AI"
end

function TeacherController.selectTeacherForNewRound(): Player?
	currentPhase = "WRITING_BOARD"
	phaseTimeLeft = rollAiWriteDuration()
	writeElapsedSec = 0.0
	warningFlashAccum = 0.0
	bananaTrapArmed = false
	updateBananaTrapVisual()

	while #priorityTicketQueue > 0 do
		local nextUid = table.remove(priorityTicketQueue, 1)
		if nextUid then
			local p = Players:GetPlayerByUserId(nextUid)
			if p then
				currentTeacher = p
				removeUserFromList(fairRotationQueue, nextUid)
				table.insert(fairRotationQueue, nextUid)
				TeacherController.syncRigVisuals()
				return p
			end
		end
	end

	local prevTeacherUid = if currentTeacher then currentTeacher.UserId else 0
	local activePlayers = Players:GetPlayers()
	if #activePlayers < 2 then
		currentTeacher = nil
		TeacherController.syncRigVisuals()
		return nil
	end

	-- Lượt 1: Ưu tiên chọn người chơi kế tiếp KHÁC Giám Thị vừa kết thúc (khớp 100% với peekNextTeacherName)
	local fallbackCandidate: Player? = nil
	for _ = 1, #fairRotationQueue do
		local uid = table.remove(fairRotationQueue, 1)
		if uid then
			local p = Players:GetPlayerByUserId(uid)
			if p then
				table.insert(fairRotationQueue, uid)
				if uid ~= prevTeacherUid then
					currentTeacher = p
					TeacherController.syncRigVisuals()
					return p
				elseif fallbackCandidate == nil then
					fallbackCandidate = p
				end
			end
		end
	end

	currentTeacher = fallbackCandidate
	TeacherController.syncRigVisuals()
	return fallbackCandidate
end

function TeacherController.handlePlayerRemoving(player: Player)
	removeUserFromList(fairRotationQueue, player.UserId)
	removeUserFromList(priorityTicketQueue, player.UserId)
	if currentTeacher and currentTeacher.UserId == player.UserId then
		currentTeacher = nil
		currentPhase = "WRITING_BOARD"
		phaseTimeLeft = rollAiWriteDuration()
		writeElapsedSec = 0.0
		warningFlashAccum = 0.0
		warningFlashRed = false
		TeacherController.syncRigVisuals()
	end
end

function TeacherController.triggerPvPTurnAround(player: Player): (boolean, string)
	if not currentTeacher or currentTeacher.UserId ~= player.UserId then
		return false, "Bạn không phải Giám Thị ở hiệp này!"
	end
	if currentPhase ~= "WRITING_BOARD" then
		return false, "Đang trong lượt quan sát — Hãy chạm vào bàn có đồ ăn vụng để bắt!"
	end
	if writeElapsedSec < GameConfig.TEACHER_PVP_MIN_WRITE_SEC then
		local remain = math.max(0.1, GameConfig.TEACHER_PVP_MIN_WRITE_SEC - writeElapsedSec)
		return false, string.format("Chờ viết bảng thêm %.1fs trước khi quay đầu bắt lỗi!", remain)
	end
	currentPhase = "WARNING_06S"
	phaseTimeLeft = GameConfig.WARNING_WINDOW_SEC
	warningFlashAccum = 0.0
	warningFlashRed = false
	TeacherController.syncRigVisuals()
	return true, "Đang quay đầu (0.60s cảnh báo)! Chạm nhanh vào bàn còn đồ ăn vụng / nồi lẩu!"
end

function TeacherController.applyChalkDistract(): boolean
	if currentPhase == "SCANNING_CLASS" or currentPhase == "WARNING_06S" then
		currentPhase = "WRITING_BOARD"
		phaseTimeLeft = math.min(GameConfig.MAX_WRITING_EXTEND_SEC, 4.2 + GameConfig.CHALK_DISTRACT_BONUS_SEC)
		writeElapsedSec = 0.0
		warningFlashAccum = 0.0
		TeacherController.syncRigVisuals()
		return true
	end
	if currentPhase == "WRITING_BOARD" then
		phaseTimeLeft = math.min(GameConfig.MAX_WRITING_EXTEND_SEC, phaseTimeLeft + GameConfig.CHALK_DISTRACT_BONUS_SEC)
		if currentTeacher ~= nil then
			writeElapsedSec = math.max(0.0, writeElapsedSec - 1.2)
		end
	end
	return false
end

function TeacherController.applySlipStun()
	currentPhase = "STUNNED_SLIP"
	phaseTimeLeft = GameConfig.TEACHER_SLIP_STUN_SEC
	warningFlashAccum = 0.0
	bananaTrapArmed = false
	updateBananaTrapVisual()
	TeacherController.syncRigVisuals()
end

function TeacherController.setIntermissionVisual(secondsLeft: number)
	if alertLamp then
		alertLamp.Color = Color3.fromRGB(59, 130, 246)
	end
	if warningBillboard then
		warningBillboard.Enabled = false
	end
	if blackboardStatusLabel then
		blackboardStatusLabel.TextColor3 = Color3.fromRGB(253, 224, 71)
		blackboardStatusLabel.Text = string.format("🔔 GIỜ RA CHƠI! Tiết mới bắt đầu sau %ds — Xem Vinh Danh & Mua Đạo Cụ!", secondsLeft)
	end
end

function TeacherController.syncRigVisuals()
	if alertLamp then
		if currentPhase == "WRITING_BOARD" then
			alertLamp.Color = Color3.fromRGB(34, 197, 94)
		elseif currentPhase == "WARNING_06S" then
			alertLamp.Color = if warningFlashRed then Color3.fromRGB(239, 68, 68) else Color3.fromRGB(250, 204, 21)
		elseif currentPhase == "SCANNING_CLASS" then
			alertLamp.Color = Color3.fromRGB(239, 68, 68)
		else
			alertLamp.Color = Color3.fromRGB(56, 189, 248)
		end
	end

	if warningBillboard then
		warningBillboard.Enabled = (currentPhase == "WARNING_06S")
	end

	if blackboardStatusLabel then
		local tName = if currentTeacher then currentTeacher.DisplayName else "Thầy Giám Thị AI"
		if currentPhase == "WRITING_BOARD" then
			blackboardStatusLabel.TextColor3 = Color3.fromRGB(134, 239, 172)
			blackboardStatusLabel.Text = "✍️ " .. tName .. " đang quay lên bảng... Cả lớp tranh thủ ăn vụng!"
		elseif currentPhase == "WARNING_06S" then
			blackboardStatusLabel.TextColor3 = Color3.fromRGB(253, 224, 71)
			blackboardStatusLabel.Text = "⚠️ CẠCH PHẤN! " .. tName .. " SẮP QUAY ĐẦU — NGỒI NGOAN / HẤT BOM NGAY!"
		elseif currentPhase == "SCANNING_CLASS" then
			blackboardStatusLabel.TextColor3 = Color3.fromRGB(252, 165, 165)
			blackboardStatusLabel.Text = "👀 " .. tName .. " ĐANG SOI CẢ LỚP! AI QUẬY SẼ BAY QUA CỬA SỔ!"
		else
			blackboardStatusLabel.TextColor3 = Color3.fromRGB(125, 211, 252)
			blackboardStatusLabel.Text = "🍌 " .. tName .. " TRƯỢT VỎ CHUỐI NGÃ NGỬA! QUẬY TỚI BẾN ĐI!"
		end
	end

	if aiRig and aiRig.PrimaryPart then
		if currentTeacher ~= nil then
			aiRig:PivotTo(CFrame.new(0, -30, -22))
		else
			if currentPhase == "WRITING_BOARD" or currentPhase == "WARNING_06S" then
				aiRig:PivotTo(CFrame.new(0, 4.0, -22.0))
			elseif currentPhase == "SCANNING_CLASS" then
				aiRig:PivotTo(CFrame.new(0, 4.0, -21.2) * CFrame.Angles(0, math.pi, 0))
			else
				-- Ngã ngửa gọn trên bục giảng phía sau TeacherDesk (0% xuyên bàn giáo viên)
				aiRig:PivotTo(CFrame.new(0, 2.0, -22.2) * CFrame.Angles(-math.pi * 0.42, math.pi, 0.2))
			end
		end
	end
end

-- Ở chế độ AI Giám Thị: quét tự động ngay khi bước vào SCANNING_CLASS.
-- Ở chế độ PvP Giám Thị: dành trọn cửa sổ SCANNING_CLASS (2.8s) cho người chơi tự tay chỉ điểm bắt tận tay (+35 Xu), cuối pha tự thu dọn nồi lẩu bốc khói lộ liễu.
function TeacherController.step(dt: number, callbacks: TeacherStepCallbacks)
	local safeDt = math.clamp(dt, 0, 0.2)
	phaseTimeLeft -= safeDt

	if currentPhase == "WRITING_BOARD" then
		writeElapsedSec += safeDt
		local shouldAutoWarn = (currentTeacher == nil and phaseTimeLeft <= 0)
			or (currentTeacher ~= nil and phaseTimeLeft <= -8.0)
		if shouldAutoWarn then
			currentPhase = "WARNING_06S"
			phaseTimeLeft = GameConfig.WARNING_WINDOW_SEC
			warningFlashAccum = 0.0
			warningFlashRed = false
			TeacherController.syncRigVisuals()
			callbacks.onEnterWarning()
		end
	elseif currentPhase == "WARNING_06S" then
		warningFlashAccum += safeDt
		if warningFlashAccum >= 0.12 then
			warningFlashAccum = 0.0
			warningFlashRed = not warningFlashRed
			if alertLamp then
				alertLamp.Color = if warningFlashRed then Color3.fromRGB(239, 68, 68) else Color3.fromRGB(250, 204, 21)
			end
		end
		if phaseTimeLeft <= 0 then
			if bananaTrapArmed then
				TeacherController.applySlipStun()
				callbacks.onEnterStunned()
			else
				currentPhase = "SCANNING_CLASS"
				phaseTimeLeft = if currentTeacher ~= nil then (GameConfig.SCAN_DURATION_SEC + 0.6) else GameConfig.SCAN_DURATION_SEC
				TeacherController.syncRigVisuals()
				if currentTeacher == nil then
					callbacks.onAiAutoScan()
				else
					callbacks.onPvpStartScan()
				end
			end
		end
	elseif currentPhase == "SCANNING_CLASS" then
		if phaseTimeLeft <= 0 then
			if currentTeacher ~= nil then
				callbacks.onPvpEndScanSweepEvidence()
			end
			currentPhase = "WRITING_BOARD"
			phaseTimeLeft = rollAiWriteDuration()
			writeElapsedSec = 0.0
			TeacherController.syncRigVisuals()
		end
	elseif currentPhase == "STUNNED_SLIP" then
		if phaseTimeLeft <= 0 then
			currentPhase = "WRITING_BOARD"
			phaseTimeLeft = rollAiWriteDuration()
			writeElapsedSec = 0.0
			TeacherController.syncRigVisuals()
		end
	end
end

return table.freeze(TeacherController)
