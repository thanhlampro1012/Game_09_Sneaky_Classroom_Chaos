--!strict
-- src/shared/RemoteNames.luau
-- Tập trung tên thư mục và 9 RemoteEvents giao tiếp Client <-> Server (6 Client->Server + 3 Server->Client)

local RemoteNames = {
	FOLDER_NAME = "SneakyClassroomRemotes",

	-- Client -> Server (6 sự kiện có kiểm định SecurityGuard)
	PRANK_ACTION = "PrankActionEvent",
	PASS_EVIDENCE = "PassEvidenceEvent",
	HALLWAY_ACTION = "HallwayChalkEvent",
	TEACHER_INSPECT = "TeacherInspectEvent",
	SHOP_UPGRADE = "ShopUpgradeEvent",
	MONETIZATION_REQUEST = "MonetizationRequestEvent",

	-- Server -> Client (3 sự kiện đồng bộ & xung lực Ragdoll 0ms)
	STATE_SYNC = "StateSyncEvent",
	CLIENT_IMPULSE = "ClientImpulseEvent",
	TOAST_NOTIFY = "ToastNotifyEvent",
}

return table.freeze(RemoteNames)
