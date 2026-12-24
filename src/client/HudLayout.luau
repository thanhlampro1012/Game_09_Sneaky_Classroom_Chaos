--!strict
-- src/client/HudLayout.luau
-- Bố cục HUD thuần theo kích thước màn hình (mọi nút bấm trên topBar >= 44px, actionCluster <= 388px)

export type Rect = { x: number, y: number, w: number, h: number }

export type Layout = {
	narrow: boolean,
	topBar: Rect,
	topButtons: { Rect },
	warningBanner: Rect,
	toast: Rect,
	actionCluster: Rect,
	shopModal: Rect,
	settingsModal: Rect,
	summaryCard: Rect,
	titleCard: Rect,
	minTap: number,
}

local HudLayout = {}

local MARGIN = 8
HudLayout.MIN_TAP = 44

local function rect(x: number, y: number, w: number, h: number): Rect
	return {
		x = math.floor(x + 0.5),
		y = math.floor(y + 0.5),
		w = math.floor(w + 0.5),
		h = math.floor(h + 0.5),
	}
end

local function centerModal(vw: number, vh: number, insetTop: number, maxW: number, maxH: number): Rect
	local minY = insetTop + 4
	local availH = math.max(180, vh - minY - 8)
	local w = math.min(vw - 16, maxW)
	local h = math.min(availH, maxH)
	local y = minY + math.floor((availH - h) / 2)
	return rect((vw - w) / 2, y, w, h)
end

function HudLayout.overlaps(a: Rect, b: Rect): boolean
	return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

function HudLayout.compute(vw: number, vh: number, _touch: boolean, insetTop: number): Layout
	local narrow = vw < 520
	local topY = insetTop + 6
	local barW = math.max(200, vw - 20)
	local barH = 54
	local topBar = rect(10, topY, barW, barH)

	local topButtons: { Rect } = {}
	if narrow then
		table.insert(topButtons, rect(barW - 108, 3, 52, 48))
		table.insert(topButtons, rect(barW - 52, 3, 48, 48))
	else
		table.insert(topButtons, rect(barW - 176, 3, 116, 48))
		table.insert(topButtons, rect(barW - 54, 3, 48, 48))
	end

	local y = topY + barH + 6
	local bannerW = math.min(vw - MARGIN * 2, 420)
	local warningBanner = rect((vw - bannerW) / 2, y, bannerW, 38)
	y += 42
	local toastW = math.min(vw - MARGIN * 2, 420)
	local toast = rect((vw - toastW) / 2, y, toastW, 34)

	local availBottom = math.max(120, vh - (y + 34 + 6) - MARGIN)
	local clusterW = math.min(vw - MARGIN * 2, 388)
	local clusterH = math.min(176, availBottom)
	local actionCluster = rect(vw - clusterW - MARGIN, vh - clusterH - MARGIN, clusterW, clusterH)

	local shopModal = centerModal(vw, vh, insetTop, 384, 360)
	local settingsModal = centerModal(vw, vh, insetTop, 384, 360)
	local summaryCard = centerModal(vw, vh, insetTop, 384, 210)
	local titleCard = centerModal(vw, vh, insetTop, 420, 250)

	return {
		narrow = narrow,
		topBar = topBar,
		topButtons = topButtons,
		warningBanner = warningBanner,
		toast = toast,
		actionCluster = actionCluster,
		shopModal = shopModal,
		settingsModal = settingsModal,
		summaryCard = summaryCard,
		titleCard = titleCard,
		minTap = HudLayout.MIN_TAP,
	}
end

return HudLayout
