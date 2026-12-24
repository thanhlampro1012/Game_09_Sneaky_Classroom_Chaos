--!strict
-- src/shared/GameConfig.luau
-- Cấu hình toán học bàn học 4x4, quỹ đạo Ragdoll cửa sổ, 6 trò quậy phá và 4 nâng cấp F2P

local GameTypes = require(script.Parent.GameTypes)

type PrankActionDef = GameTypes.PrankActionDef
type F2PUpgradeDef = GameTypes.F2PUpgradeDef
type DeskSkinDef = GameTypes.DeskSkinDef
type DeskSkinId = GameTypes.DeskSkinId
type ClassroomEventDef = GameTypes.ClassroomEventDef
type ClassroomEventId = GameTypes.ClassroomEventId
type ClassroomEmoteDef = GameTypes.ClassroomEmoteDef
type ClassroomEmoteId = GameTypes.ClassroomEmoteId
type PrankActionId = GameTypes.PrankActionId
type EvidenceId = GameTypes.EvidenceId

local GameConfig = {}

-- Kích thước & Tọa độ chuẩn Phòng Học + Hành Lang Phạt
GameConfig.CLASSROOM_WIDTH_X = 48.0
GameConfig.CLASSROOM_LENGTH_Z = 56.0
GameConfig.CLASSROOM_HEIGHT_Y = 18.0

GameConfig.LEFT_WINDOW_WALL_X = -24.0
GameConfig.WINDOW_SILL_MIN_Y = 3.8
GameConfig.WINDOW_LINTEL_MAX_Y = 13.0
GameConfig.WINDOW_CENTERS_Z = table.freeze({ -18.2, 0.0, 18.2 })

GameConfig.HALLWAY_CENTER_X = -32.5
GameConfig.HALLWAY_WIDTH_X = 17.0
GameConfig.HALLWAY_RAIL_HEIGHT_Y = 5.0

GameConfig.PODIUM_POSITION = Vector3.new(0, 1.2, -18.5)
GameConfig.BLACKBOARD_POSITION = Vector3.new(0, 8.2, -26.9)

-- Lưới 16 Bàn Học Sinh (4 hàng x 4 cột, khoảng cách tâm 8.5 studs)
GameConfig.DESK_ROWS = 4
GameConfig.DESK_COLS = 4
GameConfig.DESK_TOTAL = 16
GameConfig.DESK_SPACING_X = 8.5
GameConfig.DESK_SPACING_Z = 8.5
GameConfig.DESK_ORIGIN_X = -12.75
GameConfig.DESK_ORIGIN_Z = -6.0

-- Bán kính hất Tang Vật Nóng sang bàn bên (bàn kề = 8.5, bàn chéo = 12.02 < 14.5)
GameConfig.MAX_PASS_DISTANCE = 14.5
GameConfig.UPGRADED_PASS_DISTANCE = 20.5
GameConfig.PASS_COOLDOWN_SEC = 0.35
GameConfig.UPGRADED_PASS_COOLDOWN_SEC = 0.22
GameConfig.PASS_RETURN_SHIELD_SEC = 0.45
GameConfig.MAX_PASS_CHAIN_PER_WARNING = 5

-- Thông số Hiệp Đấu & Chu Kỳ Giám Thị
GameConfig.ROUND_DURATION_SEC = 90
GameConfig.INTERMISSION_DURATION_SEC = 4.5
GameConfig.RANDOM_EVENT_TRIGGER_LEFT_SEC = 46
GameConfig.RANDOM_EVENT_DURATION_SEC = 15.0
GameConfig.AI_WRITE_MIN_SEC = 3.20
GameConfig.AI_WRITE_MAX_SEC = 6.50
GameConfig.MAX_WRITING_EXTEND_SEC = 10.0
GameConfig.WARNING_WINDOW_SEC = 0.60
GameConfig.EARLY_MIRROR_BONUS_SEC = 0.45
GameConfig.SCAN_DURATION_SEC = 2.20
GameConfig.TEACHER_SLIP_STUN_SEC = 2.20
GameConfig.TEACHER_PVP_MIN_WRITE_SEC = 2.80

-- Thông số Phạt Hành Lang & Ném Phấn Cứu Lớp
GameConfig.BASE_HALLWAY_PENALTY_SEC = 14.0
GameConfig.UPGRADED_HALLWAY_PENALTY_SEC = 9.0
GameConfig.CHALK_DISTRACT_BONUS_SEC = 2.50
GameConfig.CHALK_BASE_REWARD_COINS = 18
GameConfig.CHALK_UPGRADED_REWARD_COINS = 28
GameConfig.CHALK_ACTION_COOLDOWN_SEC = 3.20
GameConfig.BANANA_ACTION_COOLDOWN_SEC = 4.00
GameConfig.BEG_ACTION_COOLDOWN_SEC = 2.80
GameConfig.FRAME_SUCCESS_BONUS_COINS = 30
GameConfig.CLUTCH_PASS_BONUS_COINS = 10
GameConfig.INNOCENT_ACCUSED_COMPENSATION = 25
GameConfig.STREAK_TIER1_TICKS = 5
GameConfig.STREAK_TIER2_TICKS = 10

-- Tối thiểu 8 bàn có người (tự lấp Bot bạn học để 1 người bấm F5 vẫn chơi đổ tội cực vui)
GameConfig.MIN_ACTIVE_CLASS_SEATS = 8

-- 6 Hành Động Trong Lớp Học
GameConfig.PRANK_ACTIONS = table.freeze({
	act_innocent = table.freeze({
		id = "act_innocent" :: PrankActionId,
		name = "📖 Ngồi Ngoan Đọc Sách",
		coinsPerTick = 0,
		scorePerTick = 0,
		hotEvidenceChance = 0.0,
		isSafeWhenScanned = true,
		propColor = Color3.fromRGB(147, 197, 253),
	}),
	crispy_drumstick = table.freeze({
		id = "crispy_drumstick" :: PrankActionId,
		name = "🍗 Ăn Vụng Đùi Gà",
		coinsPerTick = 4,
		scorePerTick = 10,
		hotEvidenceChance = 0.08,
		isSafeWhenScanned = false,
		propColor = Color3.fromRGB(245, 158, 11),
	}),
	boba_straw = table.freeze({
		id = "boba_straw" :: PrankActionId,
		name = "🧋 Hút Trộm Trà Sữa",
		coinsPerTick = 5,
		scorePerTick = 12,
		hotEvidenceChance = 0.10,
		isSafeWhenScanned = false,
		propColor = Color3.fromRGB(244, 114, 182),
	}),
	paper_plane = table.freeze({
		id = "paper_plane" :: PrankActionId,
		name = "✈️ Phóng Máy Bay Giấy",
		coinsPerTick = 6,
		scorePerTick = 15,
		hotEvidenceChance = 0.12,
		isSafeWhenScanned = false,
		propColor = Color3.fromRGB(248, 250, 252),
	}),
	bluetooth_meme = table.freeze({
		id = "bluetooth_meme" :: PrankActionId,
		name = "🔊 Bật Loa Nhảy Meme",
		coinsPerTick = 8,
		scorePerTick = 20,
		hotEvidenceChance = 0.22,
		isSafeWhenScanned = false,
		propColor = Color3.fromRGB(168, 85, 247),
	}),
	mini_hotpot = table.freeze({
		id = "mini_hotpot" :: PrankActionId,
		name = "🍲 Đun Nồi Lẩu Mini (x2 Xu!)",
		coinsPerTick = 11,
		scorePerTick = 28,
		hotEvidenceChance = 0.34,
		isSafeWhenScanned = false,
		propColor = Color3.fromRGB(239, 68, 68),
	}),
} :: { [string]: PrankActionDef })

GameConfig.EVIDENCE_NAMES = table.freeze({
	boiling_hotpot = "🍲 Nồi Lẩu Tôm Bốc Khói",
	max_speaker = "🔊 Loa Kẹo Kéo Max Volume",
	fried_chicken_box = "🍗 Xô Gà Rán Thơm Nức",
	confetti_popper = "🎉 Ống Pháo Kim Tuyến",
} :: { [EvidenceId]: string })

GameConfig.F2P_UPGRADES = table.freeze({
	table.freeze({
		id = "rearview_mirror",
		name = "🪞 Gương Chiếu Hậu Gắn Bàn",
		costCoins = 120,
		description = "Báo động sớm thêm +0.45 giây trước khi Giám Thị quay đầu!",
	}),
	table.freeze({
		id = "long_arm_toss",
		name = "🤾 Tay Hất Tang Vật Siêu Tốc",
		costCoins = 180,
		description = "Tăng tầm hất tang vật đổ tội lên 20.5 studs (ném vượt 2 dãy bàn!).",
	}),
	table.freeze({
		id = "sniper_chalk",
		name = "🎯 Phấn Bắn Tỉa Hành Lang",
		costCoins = 220,
		description = "Ném phấn từ cửa sổ trúng Giám Thị nhận +28 Xu và trừ nhanh 4.5s phạt.",
	}),
	table.freeze({
		id = "backpack_pad",
		name = "🎒 Đệm Cặp Sách Chống Phạt",
		costCoins = 260,
		description = "Giảm thời gian đứng phạt ngoài hành lang từ 14s xuống còn 9s.",
	}),
} :: { F2PUpgradeDef })

-- 4 Skin Bàn Học 3D mở khóa bằng Xu Quậy Phá (Retention dài hạn)
GameConfig.DESK_SKINS = table.freeze({
	table.freeze({
		id = "classic_wood" :: DeskSkinId,
		name = "🪵 Bàn Gỗ Cổ Điển",
		costCoins = 0,
		description = "Mặt bàn gỗ học đường chuẩn mực miễn phí.",
		topColor = Color3.fromRGB(196, 142, 92),
		legColor = Color3.fromRGB(71, 85, 105),
		topMaterial = Enum.Material.Wood,
		accentColor = nil,
	}),
	table.freeze({
		id = "pastel_candy" :: DeskSkinId,
		name = "🌸 Bàn Kẹo Ngọt Pastel",
		costCoins = 150,
		description = "Mặt bàn hồng phấn siêu nổi bật giữa lớp học!",
		topColor = Color3.fromRGB(249, 168, 212),
		legColor = Color3.fromRGB(241, 245, 249),
		topMaterial = Enum.Material.SmoothPlastic,
		accentColor = Color3.fromRGB(244, 114, 182),
	}),
	table.freeze({
		id = "neon_gaming" :: DeskSkinId,
		name = "🎮 Bàn Neon Gaming RGB",
		costCoins = 320,
		description = "Mặt bàn đen nhám kèm dải đèn LED Neon Cyan cực chất!",
		topColor = Color3.fromRGB(15, 23, 42),
		legColor = Color3.fromRGB(88, 28, 135),
		topMaterial = Enum.Material.SmoothPlastic,
		accentColor = Color3.fromRGB(34, 211, 238),
	}),
	table.freeze({
		id = "golden_boss" :: DeskSkinId,
		name = "👑 Bàn Vàng Trùm Quậy",
		costCoins = 550,
		description = "Mặt bàn vàng kim loại lấp lánh khẳng định đẳng cấp Trùm Quậy!",
		topColor = Color3.fromRGB(250, 204, 21),
		legColor = Color3.fromRGB(180, 83, 9),
		topMaterial = Enum.Material.Metal,
		accentColor = Color3.fromRGB(254, 240, 138),
	}),
} :: { DeskSkinDef })

-- 3 Sự Kiện Đột Biến Ngẫu Nhiên Giữa Tiết (15 giây tạo cao trào Roblox Moments)
GameConfig.CLASSROOM_EVENTS = table.freeze({
	table.freeze({
		id = "double_coins" :: ClassroomEventId,
		name = "⚡ Giờ Thầy Đau Lưng (x2 Xu!)",
		banner = "⚡ SỰ KIỆN GIỮA TIẾT: GIỜ THẦY ĐAU LƯNG — x2 TOÀN BỘ XU QUẬY TRONG 15 GIÂY!",
	}),
	table.freeze({
		id = "spicy_hotpot_rush" :: ClassroomEventId,
		name = "🌶️ Mưa Lẩu Siêu Cay (+15 Xu Đổ Tội!)",
		banner = "🌶️ SỰ KIỆN GIỮA TIẾT: MƯA LẨU SIÊU CAY — BOM NỒI LẨU DỒN DẬP, ĐỔ TỘI +45 XU!",
	}),
	table.freeze({
		id = "chalk_frenzy" :: ClassroomEventId,
		name = "🎯 Đại Chiến Phấn (-50% Hồi Chiêu Hành Lang!)",
		banner = "🎯 SỰ KIỆN GIỮA TIẾT: ĐẠI CHIẾN PHẤN — GIẢM 50% HỒI CHIÊU HÀNH LANG & +10 XU PHẤN!",
	}),
} :: { ClassroomEventDef })

-- 3 Biểu Cảm / Quick-Chat 1 chạm vui nhộn hiện bóng nổi 3D trên đầu (cooldown 2.0s chống spam)
GameConfig.EMOTE_COOLDOWN_SEC = 2.0
GameConfig.CLASSROOM_EMOTES = table.freeze({
	table.freeze({
		id = "emote_haha" :: ClassroomEmoteId,
		buttonLabel = "😂 Hất kịp",
		calloutText = "😂 Hất kịp nha bạn hiền!",
		color = Color3.fromRGB(253, 224, 71),
	}),
	table.freeze({
		id = "emote_help" :: ClassroomEmoteId,
		buttonLabel = "😱 Cứu tui",
		calloutText = "😱 Cứu tui với cả lớp ơi!",
		color = Color3.fromRGB(251, 146, 60),
	}),
	table.freeze({
		id = "emote_shh" :: ClassroomEmoteId,
		buttonLabel = "🤫 Suỵt!",
		calloutText = "🤫 Suỵt! Thầy sắp quay!",
		color = Color3.fromRGB(125, 211, 252),
	}),
} :: { ClassroomEmoteDef })

-- Danh sách trắng 9 khóa Cài Đặt Máy Yếu & Âm Thanh được phép lưu qua DataStore
GameConfig.CLIENT_PREF_KEYS = table.freeze({
	potatoMode = true,
	disableShadows = true,
	hideDecorProps = true,
	disableParticles = true,
	disableHighlights = true,
	reduceMotion = true,
	sfxEnabled = true,
	bgmEnabled = true,
	showFps = true,
} :: { [string]: boolean })

function GameConfig.getDeskPosition(deskIndex: number): Vector3
	local clamped = math.clamp(math.floor(deskIndex), 1, GameConfig.DESK_TOTAL)
	local zeroIdx = clamped - 1
	local row = math.floor(zeroIdx / GameConfig.DESK_COLS)
	local col = zeroIdx % GameConfig.DESK_COLS
	local x = GameConfig.DESK_ORIGIN_X + col * GameConfig.DESK_SPACING_X
	local z = GameConfig.DESK_ORIGIN_Z + row * GameConfig.DESK_SPACING_Z
	return Vector3.new(x, 0, z)
end

function GameConfig.getNearestWindowTarget(fromPos: Vector3): Vector3
	local bestZ = 0.0
	local bestDist = math.huge
	for _, wz in ipairs(GameConfig.WINDOW_CENTERS_Z) do
		local d = math.abs(fromPos.Z - wz)
		if d < bestDist then
			bestDist = d
			bestZ = wz
		end
	end
	return Vector3.new(GameConfig.HALLWAY_CENTER_X, 6.8, bestZ)
end

return table.freeze(GameConfig)
