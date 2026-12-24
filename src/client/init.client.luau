--!strict
-- src/client/init.client.luau
-- Điểm khởi chạy Client: Chờ thư mục RemoteEvents từ Server và kích hoạt Ragdoll Impulse 0ms + HUD Mobile/PC

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RemoteNames = require(Shared:WaitForChild("RemoteNames"))

local ClientImpulseHandler = require(script:WaitForChild("ClientImpulseHandler"))
local ClassroomHudController = require(script:WaitForChild("ClassroomHudController"))

local remotesFolder = ReplicatedStorage:WaitForChild(RemoteNames.FOLDER_NAME)

local function waitRemote(name: string): RemoteEvent
	local inst = remotesFolder:WaitForChild(name)
	return inst :: RemoteEvent
end

local clientImpulseRemote = waitRemote(RemoteNames.CLIENT_IMPULSE)

ClientImpulseHandler.init(clientImpulseRemote)

ClassroomHudController.init({
	prankAction = waitRemote(RemoteNames.PRANK_ACTION),
	passEvidence = waitRemote(RemoteNames.PASS_EVIDENCE),
	hallwayAction = waitRemote(RemoteNames.HALLWAY_ACTION),
	teacherInspect = waitRemote(RemoteNames.TEACHER_INSPECT),
	shopUpgrade = waitRemote(RemoteNames.SHOP_UPGRADE),
	monetizeRequest = waitRemote(RemoteNames.MONETIZATION_REQUEST),
	stateSync = waitRemote(RemoteNames.STATE_SYNC),
	toastNotify = waitRemote(RemoteNames.TOAST_NOTIFY),
	onReduceMotionChanged = function(enabled: boolean)
		ClientImpulseHandler.setReduceMotion(enabled)
	end,
	onMotionStateChanged = function(
		role: string,
		action: string,
		holdingBomb: boolean,
		earlyWarn: boolean,
		teacherPhase: string,
		intermission: boolean
	)
		ClientImpulseHandler.setDeskMotionState(role, action, holdingBomb, earlyWarn, teacherPhase, intermission)
	end,
	onAimPodiumRequested = function()
		ClientImpulseHandler.aimCameraAtPodium(true)
	end,
})
