--!strict
-- src/shared/MonetizationConfig.luau
-- Cấu hình 3 Gamepass + 3 Developer Products kèm cờ test miễn phí trong Studio

export type ProductItem = {
	key: string,
	assetId: number,
	name: string,
	priceRobux: number,
	description: string,
}

local MonetizationConfig = {}

-- Giữ = true để test miễn phí toàn bộ gói trong Roblox Studio;
-- Đổi = false và điền ID thật từ Creator Hub trước khi Publish LIVE!
MonetizationConfig.DEV_FREE_TEST_IN_STUDIO = true

MonetizationConfig.GAMEPASSES = table.freeze({
	vip_backrow = table.freeze({
		key = "vip_backrow",
		assetId = 0, -- Điền Gamepass ID thật khi LIVE
		name = "👑 Bàn VIP Cuối Lớp",
		priceRobux = 79,
		description = "Ưu tiên xếp bàn cuối lớp góc khuất & +20% Xu Quậy Phá trọn đời.",
	}),
	magic_mirror = table.freeze({
		key = "magic_mirror",
		assetId = 0, -- Điền Gamepass ID thật khi LIVE
		name = "🔮 Gương Thần Báo Trước",
		priceRobux = 99,
		description = "Luôn thấy đồng hồ đếm ngược chính xác từng giây Giám Thị sắp quay đầu.",
	}),
	royal_snack_pack = table.freeze({
		key = "royal_snack_pack",
		assetId = 0, -- Điền Gamepass ID thật khi LIVE
		name = "🍱 Kho Ăn Vụng Hoàng Gia (x2 Xu)",
		priceRobux = 149,
		description = "Nhân đôi toàn bộ Xu Quậy Phá kiếm được từ mọi trò ăn vụng & đổ tội.",
	}),
} :: { [string]: ProductItem })

MonetizationConfig.DEV_PRODUCTS = table.freeze({
	teacher_ticket = table.freeze({
		key = "teacher_ticket",
		assetId = 0, -- Điền Developer Product ID thật khi LIVE
		name = "🎟️ Vé Làm Giám Thị Hiệp Kế",
		priceRobux = 25,
		description = "Lên thẳng đầu danh sách làm Giám Thị PvP ở hiệp tiếp theo!",
	}),
	row_hotpot_bomb = table.freeze({
		key = "row_hotpot_bomb",
		assetId = 0, -- Điền Developer Product ID thật khi LIVE
		name = "🌶️ Lẩu Siêu Cay Đổ Tội Bàn Bên",
		priceRobux = 19,
		description = "Thả ngay 1 Nồi Lẩu Tang Vật sang bàn đối thủ ngẫu nhiên trong lớp!",
	}),
	instant_hallway_pardon = table.freeze({
		key = "instant_hallway_pardon",
		assetId = 0, -- Điền Developer Product ID thật khi LIVE
		name = "📜 Thẻ Ân Xá Vào Lớp Ngay",
		priceRobux = 15,
		description = "Xóa ngay án phạt đứng hành lang để bay trở lại bàn học tức thì!",
	}),
} :: { [string]: ProductItem })

function MonetizationConfig.validateLiveReadiness(): (boolean, { string })
	local warnings: { string } = {}
	if MonetizationConfig.DEV_FREE_TEST_IN_STUDIO then
		table.insert(warnings, "DEV_FREE_TEST_IN_STUDIO đang bật true (hãy đổi thành false trước khi Publish LIVE).")
	end
	for key, gp in pairs(MonetizationConfig.GAMEPASSES) do
		if gp.assetId <= 0 then
			table.insert(warnings, "Gamepass '" .. key .. "' chưa điền assetId thật (> 0).")
		end
	end
	for key, dp in pairs(MonetizationConfig.DEV_PRODUCTS) do
		if dp.assetId <= 0 then
			table.insert(warnings, "Developer Product '" .. key .. "' chưa điền assetId thật (> 0).")
		end
	end
	return #warnings == 0, warnings
end

return table.freeze(MonetizationConfig)
