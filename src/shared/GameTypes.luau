--!strict
-- src/shared/GameTypes.luau
-- Khai báo toàn bộ kiểu dữ liệu nghiêm ngặt cho Game 09: Lớp Học Nhất Quỷ Nhì Ma

export type PlayerRole = "StudentInClass" | "HallwayPenalty" | "TeacherPvP"

export type TeacherPhase = "WRITING_BOARD" | "WARNING_06S" | "SCANNING_CLASS" | "STUNNED_SLIP"

export type PrankActionId =
	"act_innocent"
	| "crispy_drumstick"
	| "boba_straw"
	| "mini_hotpot"
	| "bluetooth_meme"
	| "paper_plane"

export type EvidenceId = "boiling_hotpot" | "max_speaker" | "fried_chicken_box" | "confetti_popper"

export type HallwayActionId = "toss_chalk" | "throw_banana" | "beg_pardon"

export type F2PUpgradeId = "rearview_mirror" | "long_arm_toss" | "sniper_chalk" | "backpack_pad"

export type PrankActionDef = {
	id: PrankActionId,
	name: string,
	coinsPerTick: number,
	scorePerTick: number,
	hotEvidenceChance: number,
	isSafeWhenScanned: boolean,
	propColor: Color3,
}

export type F2PUpgradeDef = {
	id: F2PUpgradeId,
	name: string,
	costCoins: number,
	description: string,
}

export type DeskSkinId = "classic_wood" | "pastel_candy" | "neon_gaming" | "golden_boss"

export type DeskSkinDef = {
	id: DeskSkinId,
	name: string,
	costCoins: number,
	description: string,
	topColor: Color3,
	legColor: Color3,
	topMaterial: Enum.Material,
	accentColor: Color3?,
}

export type ActiveEvidenceState = {
	evidenceId: EvidenceId,
	deskIndex: number,
	lastPasserUserId: number,
	lastPassTime: number,
	passChainCount: number,
	spawnTime: number,
}

export type DeskOccupantState = {
	deskIndex: number,
	position: Vector3,
	occupantUserId: number, -- > 0 cho người chơi thật, < 0 cho Bot bạn cùng lớp, 0 là trống
	occupantName: string,
	isBot: boolean,
	currentAction: PrankActionId,
	inHallwayUntil: number,
	roundScore: number,
	roundFrames: number,
	roundChalkSaves: number,
}

export type SessionLock = {
	jobId: string,
	lockedAt: number,
}

export type PlayerSavedProfile = {
	SchemaVersion: number,
	SessionLock: SessionLock?,
	ProcessedReceipts: { string },
	PendingReceipts: { [string]: string },
	PrankCoins: number,
	TotalScore: number,
	FriendsFramed: number,
	TeacherCatches: number,
	HallwaySaves: number,
	OwnedUpgrades: { [string]: boolean },
	OwnedDeskSkins: { [string]: boolean },
	EquippedDeskSkin: string,
	ClientPrefs: { [string]: boolean },
	DailyStreak: number,
	LastLoginDay: number,
}

export type LeaderboardEntry = {
	name: string,
	score: number,
}

export type HallwayCooldownsPayload = {
	chalk: number,
	banana: number,
	beg: number,
}

export type RoundSummaryPayload = {
	roundNumber: number,
	topScoreName: string,
	topScore: number,
	topFrameName: string,
	topFrames: number,
	topChalkName: string,
	topChalk: number,
}

export type ReceiptInfo = {
	PurchaseId: string,
	PlayerId: number,
	ProductId: number,
	PlaceIdWherePurchased: number,
	CurrencySpent: number,
	CurrencyType: Enum.CurrencyType,
}

export type ClassroomEventId = "none" | "double_coins" | "spicy_hotpot_rush" | "chalk_frenzy"

export type ClassroomEventDef = {
	id: ClassroomEventId,
	name: string,
	banner: string,
}

export type ClassroomEmoteId = "emote_haha" | "emote_help" | "emote_shh"

export type ClassroomEmoteDef = {
	id: ClassroomEmoteId,
	buttonLabel: string,
	calloutText: string,
	color: Color3,
}

export type ClientStatePayload = {
	roundTimeLeft: number,
	intermissionLeft: number,
	activeEventId: ClassroomEventId,
	activeEventName: string,
	activeEventLeft: number,
	isNewPlayer: boolean,
	teacherPhase: TeacherPhase,
	teacherName: string,
	isAiTeacher: boolean,
	nextTeacherName: string,
	hasTeacherTicket: boolean,
	myRole: PlayerRole,
	myDeskIndex: number,
	myAction: PrankActionId,
	myCoins: number,
	myRoundScore: number,
	myComboMult: number,
	myPenaltyLeft: number,
	evidenceDeskIndex: number,
	evidenceName: string,
	passChainLeft: number,
	passableDeskIndices: { number },
	ownedUpgrades: { [string]: boolean },
	ownedGamepasses: { [string]: boolean },
	ownedDeskSkins: { [string]: boolean },
	equippedDeskSkin: string,
	savedPrefs: { [string]: boolean },
	dailyStreak: number,
	earlyWarningActive: boolean,
	teacherCountdownSec: number,
	canTeacherTurn: boolean,
	bananaTrapArmed: boolean,
	hallwayCooldowns: HallwayCooldownsPayload,
	missionText: string,
	missionDone: boolean,
	topLeaderboard: { LeaderboardEntry },
	roundSummary: RoundSummaryPayload?,
}

return nil
