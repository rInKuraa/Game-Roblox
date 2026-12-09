--!strict

-- Orkestrator klien untuk Fasilitas Latihan & 5 Core Mini-Games (SRS FR-TRN-01..03 & Backlog M5.2):
--  * Panel pra-latihan saat ProximityPrompt stasiun TrainingZone dipicu (biaya, kondisi, pratinjau Diminishing Returns).
--  * Pemanggilan RequestStartTraining, penahanan input gerak karakter selama mini-game, & pemuatan modul drill.
--  * Tombol Batal dengan konfirmasi bahwa 25 Cash tidak kembali (CancelTraining).
--  * Pengiriman SubmitTrainingResult & kartu ringkasan hasil pasca-latihan sebelum kembali ke HUD ATDC.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local ConditionConfig = require(Shared.Config.ConditionConfig)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local FoodCourtGuiController = require(script.Parent.FoodCourtGuiController)
local HudController = require(script.Parent.HudController)
local InteractionController = require(script.Parent.InteractionController)
local InventoryGuiController = require(script.Parent.InventoryGuiController)
local PostMatchSummaryController = require(script.Parent.PostMatchSummaryController)
local ProfileSyncController = require(script.Parent.ProfileSyncController)

local DrillUiUtil = require(script.Parent.TrainingDrills.DrillUiUtil)
local DualSyncRings = require(script.Parent.TrainingDrills.DualSyncRings)
local Flying30mGates = require(script.Parent.TrainingDrills.Flying30mGates)
local LateralConeWeave = require(script.Parent.TrainingDrills.LateralConeWeave)
local PacedTempoShuttle = require(script.Parent.TrainingDrills.PacedTempoShuttle)
local PowerSledDrive = require(script.Parent.TrainingDrills.PowerSledDrive)

type CleanupScope = CleanupUtil.CleanupScope
type DrillDefinition = TrainingConfig.DrillDefinition
type DrillModule = DrillUiUtil.DrillModule
type DrillStartContext = DrillUiUtil.DrillStartContext
type InteractionContext = InteractionController.InteractionContext
type MainAttributeId = PlayerProfileTypes.MainAttributeId
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type RequestStartTrainingRequest = NetworkTypes.RequestStartTrainingRequest
type RequestStartTrainingResponse = NetworkTypes.RequestStartTrainingResponse
type TrainingTelemetrySummary = NetworkTypes.TrainingTelemetrySummary
type SubmitTrainingResultRequest = NetworkTypes.SubmitTrainingResultRequest
type SubmitTrainingResultResponse = NetworkTypes.SubmitTrainingResultResponse
type CancelTrainingRequest = NetworkTypes.CancelTrainingRequest
type CancelTrainingResponse = NetworkTypes.CancelTrainingResponse

type GuiRefs = {
	screenGui: ScreenGui,
	root: Frame,
	-- Panel Pra-Latihan
	preBackdrop: Frame,
	preCard: Frame,
	preCardStroke: UIStroke,
	preAttrBadge: TextLabel,
	preTitleLabel: TextLabel,
	preMechanicLabel: TextLabel,
	preGuideLabel: TextLabel,
	preCostValue: TextLabel,
	preConditionValue: TextLabel,
	preEfficiencyValue: TextLabel,
	prePreviewGainValue: TextLabel,
	preWarningLabel: TextLabel,
	preStartButton: TextButton,
	preCloseButton: TextButton,
	-- Overlay Sesi Mini-Game Aktif
	sessionBackdrop: Frame,
	sessionStage: Frame,
	sessionStageStroke: UIStroke,
	sessionTitleLabel: TextLabel,
	sessionCancelButton: TextButton,
	drillContainer: Frame,
	-- Modal Konfirmasi Batal
	cancelModal: Frame,
	cancelConfirmYesBtn: TextButton,
	cancelConfirmNoBtn: TextButton,
	-- Kartu Ringkasan Hasil Pasca-Latihan
	resultBackdrop: Frame,
	resultCard: Frame,
	resultCardStroke: UIStroke,
	resultTierBadge: Frame,
	resultTierLabel: TextLabel,
	resultDrillLabel: TextLabel,
	resultScoreLabel: TextLabel,
	resultGainLabel: TextLabel,
	resultNewValueLabel: TextLabel,
	resultCondNoteLabel: TextLabel,
	resultCloseButton: TextButton,
}

local Palette = DrillUiUtil.Palette

local INPUT_SINK_ACTION_NAME = "ProAthlete_TrainingInputSink"
local PRE_PANEL_CLOSE_ACTION_NAME = "ProAthlete_TrainingPrePanelClose"
local SESSION_CANCEL_TOGGLE_ACTION_NAME = "ProAthlete_TrainingSessionCancelToggle"
local RESULT_CARD_CLOSE_ACTION_NAME = "ProAthlete_TrainingResultClose"
local MODAL_SHORTCUT_PRIORITY = Enum.ContextActionPriority.High.Value + 120
local CANCEL_CONFIRM_YES_LABEL = "Ya, Batalkan ($25 Hangus)"
local PRE_PANEL_EXTRA_STUDS = 4
local RESULT_AUTO_CLOSE_SEC = 6.0

local ATTRIBUTE_COLORS: { [string]: Color3 } = table.freeze({
	Strength = Color3.fromRGB(239, 68, 68),
	Speed = Color3.fromRGB(250, 204, 21),
	Stamina = Color3.fromRGB(56, 189, 248),
	Agility = Color3.fromRGB(34, 197, 94),
	Coordination = Color3.fromRGB(168, 85, 247),
})

local TIER_COLORS: { [string]: Color3 } = table.freeze({
	Perfect = Color3.fromRGB(74, 222, 128),
	Excellent = Color3.fromRGB(56, 189, 248),
	Good = Color3.fromRGB(34, 197, 94),
	Average = Color3.fromRGB(251, 191, 36),
	Poor = Color3.fromRGB(249, 115, 22),
})

local DRILL_GUIDES: { [string]: string } = table.freeze({
	PowerSledDrive = "PC: Space / Klik  ·  Mobile: Tombol PUSH!\nLuncurkan kereta beban di zona hijau lalu jaga ritme dorongan hingga 20m.",
	Flying30mGates = "PC: Space / Klik  ·  Mobile: Tombol GO! & STEP!\nBereaksi saat lampu hijau menyala, lalu ketuk presisi di 5 gerbang laser optik.",
	PacedTempoShuttle = "PC: Tahan Space  ·  Mobile: Tahan HOLD PACE\nTahan untuk menaikkan pace dan lepas untuk menurunkan agar tetap di pita hijau.",
	LateralConeWeave = "PC: W/A/S/D atau Panah  ·  Mobile: 4 Tombol Arah\nIkuti urutan panah kerucut secepat dan setepat mungkin untuk membangun combo.",
	DualSyncRings = "PC: A/Left & D/Right  ·  Mobile: Tombol LEFT & RIGHT\nKetuk sinkron saat cincin luar menyatu dengan cincin target (tunggal & serentak).",
})

local START_ERROR_MESSAGES: { [string]: string } = table.freeze({
	RateLimited = "Terlalu cepat. Tunggu sebentar sebelum memulai latihan.",
	InvalidPayload = "Permintaan latihan tidak valid.",
	InvalidAttribute = "Atribut latihan tidak dikenali.",
	InvalidDrill = "Modul latihan belum tersedia.",
	ProfileNotReady = "Profil atlet belum selesai dimuat. Coba sesaat lagi.",
	AlreadyInTraining = "Sesi latihan sedang berlangsung.",
	InvalidState = "Selesaikan aktivitas yang sedang berjalan terlebih dahulu.",
	TooFar = "Anda terlalu jauh dari stasiun latihan. Mendekatlah ke alat.",
	NoCharacter = "Karakter belum siap untuk memulai latihan.",
	UnknownAnchor = "Stasiun latihan tidak ditemukan.",
	Injured = "Anda sedang mengalami Cedera! Pulihkan diri di Medical Zone terlebih dahulu.",
	InsufficientEnergy = "Energy tidak cukup (butuh minimal 12 Energy). Istirahat di Dorm atau makan dulu.",
	InsufficientCash = "Saldo Cash tidak cukup (butuh $25 Cash). Ikuti lomba di Stadium untuk hadiah Cash!",
})

local SUBMIT_ERROR_MESSAGES: { [string]: string } = table.freeze({
	SessionExpired = "Sesi latihan telah kedaluwarsa (melebihi batas waktu 45 detik).",
	DurationTooShort = "Durasi sesi terlalu singkat dan ditolak oleh validasi server.",
	InvalidScore = "Skor latihan tidak valid.",
	InvalidTelemetry = "Data aktivitas latihan tidak lolos verifikasi server.",
	RateLimited = "Pengiriman skor terlalu cepat.",
})

local DRILL_MODULES: { [string]: DrillModule } = table.freeze({
	PowerSledDrive = PowerSledDrive,
	Flying30mGates = Flying30mGates,
	PacedTempoShuttle = PacedTempoShuttle,
	LateralConeWeave = LateralConeWeave,
	DualSyncRings = DualSyncRings,
})

local localPlayer = Players.LocalPlayer

local refs: GuiRefs? = nil
local prePanelScope: CleanupScope = CleanupUtil.New()
local sessionScope: CleanupScope = CleanupUtil.New()
local drillScope: CleanupScope = CleanupUtil.New()
local resultScope: CleanupScope = CleanupUtil.New()

local pendingPreContext: InteractionContext? = nil
local activeSessionId: string? = nil
local activeAttributeId: MainAttributeId? = nil
local activeDrillId: string? = nil
local preSessionAttrValue: number? = nil

local isStartRequestInFlight = false
local isSubmittingResult = false
local isCancellingSession = false
local isSessionPaused = false
local isInitialized = false
local isStarted = false

local function getPlayerPosition(): Vector3?
	local character = localPlayer.Character
	if character == nil then
		return nil
	end
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end
	return rootPart.Position
end

local function isEverydayState(): boolean
	local state = localPlayer:GetAttribute("ActivityState")
	return state == nil or state == "EverydayATDC"
end

local function getEffectiveStreak(profile: PlayerProfile, attributeId: MainAttributeId): number
	if profile.trainingTracker.lastResetDay ~= profile.clock.careerDaysElapsed then
		return 0
	end
	return profile.trainingTracker.dailyStreakByAttr[attributeId] or 0
end

local function buildInfoRow(parent: Instance, name: string, posY: number, labelText: string): TextLabel
	local row = DrillUiUtil.newFrame(
		parent,
		name,
		UDim2.fromScale(0.90, 0.09),
		UDim2.fromScale(0.05, posY),
		Palette.BgTrack,
		0.25
	)
	DrillUiUtil.addCorner(row, 0.25, 0)

	DrillUiUtil.newLabel(
		row,
		"Key",
		labelText,
		UDim2.fromScale(0.42, 0.84),
		UDim2.fromScale(0.03, 0.08),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		10,
		16
	)

	return DrillUiUtil.newLabel(
		row,
		"Value",
		"-",
		UDim2.fromScale(0.52, 0.84),
		UDim2.fromScale(0.45, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right,
		10,
		16
	)
end

local function buildGui(): GuiRefs
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("TrainingMiniGameGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "TrainingMiniGameGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 18

	local root =
		DrillUiUtil.newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 1)

	-- =========================================================================
	-- 1. Panel Ringkas Pra-Latihan (Pre-Training Station Modal)
	-- =========================================================================
	local preBackdrop = DrillUiUtil.newFrame(
		root,
		"PreTrainingBackdrop",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		Palette.BgDark,
		0.45
	)
	preBackdrop.Active = true
	preBackdrop.Visible = false
	preBackdrop.ZIndex = 5

	local preCard = DrillUiUtil.newFrame(
		preBackdrop,
		"PreTrainingCard",
		UDim2.fromScale(0.90, 0.94),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.03
	)
	preCard.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addSizeConstraint(preCard, Vector2.new(300, 260), Vector2.new(660, 520))
	DrillUiUtil.addCorner(preCard, 0.04, 0)
	local preCardStroke = DrillUiUtil.addStroke(preCard, Palette.Cyan, 2, 0.25)

	local preAttrBadge = DrillUiUtil.newLabel(
		preCard,
		"AttrBadge",
		"STRENGTH · 10.00",
		UDim2.fromScale(0.90, 0.07),
		UDim2.fromScale(0.05, 0.04),
		Palette.Cyan,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		11,
		18
	)

	local preTitleLabel = DrillUiUtil.newLabel(
		preCard,
		"TitleLabel",
		"Power Sled Drive",
		UDim2.fromScale(0.90, 0.09),
		UDim2.fromScale(0.05, 0.11),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		15,
		26
	)

	local preMechanicLabel = DrillUiUtil.newLabel(
		preCard,
		"MechanicLabel",
		"Tipe Mekanik: Timing + Control  ·  Durasi ~22 detik",
		UDim2.fromScale(0.90, 0.06),
		UDim2.fromScale(0.05, 0.20),
		Palette.TextMuted,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		15
	)

	local guideBox = DrillUiUtil.newFrame(
		preCard,
		"GuideBox",
		UDim2.fromScale(0.90, 0.14),
		UDim2.fromScale(0.05, 0.27),
		Palette.BgCard,
		0.1
	)
	DrillUiUtil.addCorner(guideBox, 0.18, 0)
	DrillUiUtil.addStroke(guideBox, Palette.TextMuted, 1, 0.65)

	local preGuideLabel = DrillUiUtil.newLabel(
		guideBox,
		"GuideText",
		"",
		UDim2.fromScale(0.94, 0.86),
		UDim2.fromScale(0.03, 0.07),
		Palette.TextPrimary,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		15
	)

	local preCostValue = buildInfoRow(preCard, "CostRow", 0.42, "Biaya Latihan")
	local preConditionValue = buildInfoRow(preCard, "CondRow", 0.515, "Dampak Kondisi")
	local preEfficiencyValue = buildInfoRow(preCard, "EfficiencyRow", 0.61, "Efisiensi Harian")
	local prePreviewGainValue = buildInfoRow(preCard, "PreviewRow", 0.705, "Estimasi StatGain")

	local preWarningLabel = DrillUiUtil.newLabel(
		preCard,
		"WarningLabel",
		"",
		UDim2.fromScale(0.90, 0.05),
		UDim2.fromScale(0.05, 0.795),
		Palette.Amber,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		9,
		14
	)

	local preCloseButton = DrillUiUtil.newActionButton(
		preCard,
		"ClosePreButton",
		"Tutup",
		UDim2.fromScale(0.32, 0.13),
		UDim2.fromScale(0.22, 0.915),
		Palette.BgTrack,
		Palette.TextMuted
	)
	DrillUiUtil.addSizeConstraint(preCloseButton, Vector2.new(96, 48))

	local preStartButton = DrillUiUtil.newActionButton(
		preCard,
		"StartTrainingButton",
		"Mulai Latihan ($25 Cash)",
		UDim2.fromScale(0.54, 0.13),
		UDim2.fromScale(0.68, 0.915),
		Color3.fromRGB(22, 163, 74),
		Palette.GreenBright
	)
	DrillUiUtil.addSizeConstraint(preStartButton, Vector2.new(160, 48))

	-- =========================================================================
	-- 2. Overlay Sesi Mini-Game Aktif + Konfirmasi Batal
	-- =========================================================================
	local sessionBackdrop = DrillUiUtil.newFrame(
		root,
		"SessionBackdrop",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		Palette.BgDark,
		0.18
	)
	sessionBackdrop.Active = true
	sessionBackdrop.Visible = false
	sessionBackdrop.ZIndex = 10

	local sessionStage = DrillUiUtil.newFrame(
		sessionBackdrop,
		"SessionStage",
		UDim2.fromScale(0.98, 0.96),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.02
	)
	sessionStage.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addSizeConstraint(sessionStage, Vector2.new(300, 260), Vector2.new(1180, 720))
	DrillUiUtil.addCorner(sessionStage, 0.035, 0)
	local sessionStageStroke = DrillUiUtil.addStroke(sessionStage, Palette.Cyan, 2, 0.25)

	local topBar = DrillUiUtil.newFrame(
		sessionStage,
		"SessionTopBar",
		UDim2.fromScale(0.98, 0.16),
		UDim2.fromScale(0.01, 0.015),
		Palette.BgCard,
		0.15
	)
	DrillUiUtil.addSizeConstraint(topBar, Vector2.new(0, 48), Vector2.new(math.huge, 64))
	DrillUiUtil.addCorner(topBar, 0.22, 0)

	local sessionTitleLabel = DrillUiUtil.newLabel(
		topBar,
		"SessionTitle",
		"POWER SLED DRIVE · STRENGTH",
		UDim2.fromScale(0.70, 0.80),
		UDim2.fromScale(0.03, 0.10),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		12,
		22
	)

	local sessionCancelButton = DrillUiUtil.newActionButton(
		topBar,
		"CancelSessionButton",
		"Batal",
		UDim2.fromScale(0.20, 0.88),
		UDim2.fromScale(0.88, 0.50),
		Color3.fromRGB(127, 29, 29),
		Palette.Red
	)
	DrillUiUtil.addSizeConstraint(sessionCancelButton, Vector2.new(96, 48))

	local drillContainer = DrillUiUtil.newFrame(
		sessionStage,
		"DrillContainer",
		UDim2.fromScale(0.98, 0.80),
		UDim2.fromScale(0.01, 0.185),
		Palette.BgDark,
		1
	)

	-- Modal konfirmasi pembatalan (25 Cash hangus)
	local cancelModal = DrillUiUtil.newFrame(
		sessionStage,
		"CancelConfirmModal",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		Palette.BgDark,
		0.25
	)
	cancelModal.Active = true
	cancelModal.Visible = false
	cancelModal.ZIndex = 20
	DrillUiUtil.addCorner(cancelModal, 0.035, 0)

	local cancelDialog = DrillUiUtil.newFrame(
		cancelModal,
		"Dialog",
		UDim2.fromScale(0.80, 0.74),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgCard,
		0.02
	)
	cancelDialog.AnchorPoint = Vector2.new(0.5, 0.5)
	cancelDialog.ZIndex = 21
	DrillUiUtil.addSizeConstraint(cancelDialog, Vector2.new(280, 200), Vector2.new(560, 340))
	DrillUiUtil.addCorner(cancelDialog, 0.06, 0)
	DrillUiUtil.addStroke(cancelDialog, Palette.Red, 2, 0.2)

	local cancelHeader = DrillUiUtil.newLabel(
		cancelDialog,
		"Header",
		"Batalkan Sesi Latihan?",
		UDim2.fromScale(0.90, 0.22),
		UDim2.fromScale(0.05, 0.08),
		Palette.Red,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		14,
		24
	)
	cancelHeader.ZIndex = 22

	local cancelBody = DrillUiUtil.newLabel(
		cancelDialog,
		"Body",
		"Biaya $25 Cash yang sudah dibayarkan TIDAK kembali.\nEnergy, Fatigue, dan jatah efisiensi harian Anda tetap aman.",
		UDim2.fromScale(0.88, 0.34),
		UDim2.fromScale(0.06, 0.31),
		Palette.TextPrimary,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Center,
		11,
		17
	)
	cancelBody.ZIndex = 22

	local cancelConfirmNoBtn = DrillUiUtil.newActionButton(
		cancelDialog,
		"ResumeBtn",
		"Lanjut Latihan",
		UDim2.fromScale(0.42, 0.24),
		UDim2.fromScale(0.27, 0.81),
		Palette.BgTrack,
		Palette.Cyan
	)
	cancelConfirmNoBtn.ZIndex = 22
	DrillUiUtil.addSizeConstraint(cancelConfirmNoBtn, Vector2.new(110, 48))

	local cancelConfirmYesBtn = DrillUiUtil.newActionButton(
		cancelDialog,
		"ConfirmCancelBtn",
		"Ya, Batalkan ($25 Hangus)",
		UDim2.fromScale(0.44, 0.24),
		UDim2.fromScale(0.73, 0.81),
		Color3.fromRGB(153, 27, 27),
		Palette.Red
	)
	cancelConfirmYesBtn.ZIndex = 22
	DrillUiUtil.addSizeConstraint(cancelConfirmYesBtn, Vector2.new(110, 48))

	-- =========================================================================
	-- 3. Kartu Ringkasan Hasil Pasca-Latihan
	-- =========================================================================
	local resultBackdrop =
		DrillUiUtil.newFrame(root, "ResultBackdrop", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 0.45)
	resultBackdrop.Active = true
	resultBackdrop.Visible = false
	resultBackdrop.ZIndex = 15

	local resultCard = DrillUiUtil.newFrame(
		resultBackdrop,
		"ResultCard",
		UDim2.fromScale(0.84, 0.92),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.03
	)
	resultCard.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addSizeConstraint(resultCard, Vector2.new(300, 250), Vector2.new(580, 460))
	DrillUiUtil.addCorner(resultCard, 0.05, 0)
	local resultCardStroke = DrillUiUtil.addStroke(resultCard, Palette.GreenBright, 2, 0.2)

	local resultTierBadge = DrillUiUtil.newFrame(
		resultCard,
		"TierBadge",
		UDim2.fromScale(0.44, 0.12),
		UDim2.fromScale(0.5, 0.11),
		Palette.Green,
		0.15
	)
	resultTierBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addCorner(resultTierBadge, 0.5, 0)
	DrillUiUtil.addStroke(resultTierBadge, Palette.TextPrimary, 1.2, 0.4)

	local resultTierLabel = DrillUiUtil.newLabel(
		resultTierBadge,
		"TierLabel",
		"PERFECT",
		UDim2.fromScale(0.90, 0.80),
		UDim2.fromScale(0.05, 0.10),
		Palette.BgDark,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		13,
		22
	)

	local resultDrillLabel = DrillUiUtil.newLabel(
		resultCard,
		"DrillLabel",
		"Power Sled Drive · Strength",
		UDim2.fromScale(0.90, 0.08),
		UDim2.fromScale(0.05, 0.20),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		11,
		17
	)

	local resultScoreLabel = DrillUiUtil.newLabel(
		resultCard,
		"ScoreLabel",
		"Skor Akhir: 950 / 1000",
		UDim2.fromScale(0.90, 0.10),
		UDim2.fromScale(0.05, 0.30),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		14,
		24
	)

	local gainBanner = DrillUiUtil.newFrame(
		resultCard,
		"GainBanner",
		UDim2.fromScale(0.86, 0.22),
		UDim2.fromScale(0.07, 0.43),
		Palette.BgCard,
		0.08
	)
	DrillUiUtil.addCorner(gainBanner, 0.22, 0)
	DrillUiUtil.addStroke(gainBanner, Palette.GreenBright, 1.2, 0.45)

	local resultGainLabel = DrillUiUtil.newLabel(
		gainBanner,
		"GainValue",
		"+0.48 Strength",
		UDim2.fromScale(0.92, 0.54),
		UDim2.fromScale(0.04, 0.06),
		Palette.GreenBright,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		16,
		30
	)

	local resultNewValueLabel = DrillUiUtil.newLabel(
		gainBanner,
		"NewAttrValue",
		"Nilai Atribut Baru: 10.48",
		UDim2.fromScale(0.92, 0.34),
		UDim2.fromScale(0.04, 0.60),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		11,
		18
	)

	local resultCondNoteLabel = DrillUiUtil.newLabel(
		resultCard,
		"CondNote",
		"Kondisi: -12 Energy  ·  +10 Fatigue  ·  +0.5 Fitness",
		UDim2.fromScale(0.90, 0.09),
		UDim2.fromScale(0.05, 0.69),
		Palette.TextMuted,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Center,
		10,
		15
	)

	local resultCloseButton = DrillUiUtil.newActionButton(
		resultCard,
		"CloseResultButton",
		"Tutup",
		UDim2.fromScale(0.48, 0.16),
		UDim2.fromScale(0.5, 0.88),
		Color3.fromRGB(2, 132, 199),
		Palette.Cyan
	)
	DrillUiUtil.addSizeConstraint(resultCloseButton, Vector2.new(140, 48))

	screenGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		preBackdrop = preBackdrop,
		preCard = preCard,
		preCardStroke = preCardStroke,
		preAttrBadge = preAttrBadge,
		preTitleLabel = preTitleLabel,
		preMechanicLabel = preMechanicLabel,
		preGuideLabel = preGuideLabel,
		preCostValue = preCostValue,
		preConditionValue = preConditionValue,
		preEfficiencyValue = preEfficiencyValue,
		prePreviewGainValue = prePreviewGainValue,
		preWarningLabel = preWarningLabel,
		preStartButton = preStartButton,
		preCloseButton = preCloseButton,
		sessionBackdrop = sessionBackdrop,
		sessionStage = sessionStage,
		sessionStageStroke = sessionStageStroke,
		sessionTitleLabel = sessionTitleLabel,
		sessionCancelButton = sessionCancelButton,
		drillContainer = drillContainer,
		cancelModal = cancelModal,
		cancelConfirmYesBtn = cancelConfirmYesBtn,
		cancelConfirmNoBtn = cancelConfirmNoBtn,
		resultBackdrop = resultBackdrop,
		resultCard = resultCard,
		resultCardStroke = resultCardStroke,
		resultTierBadge = resultTierBadge,
		resultTierLabel = resultTierLabel,
		resultDrillLabel = resultDrillLabel,
		resultScoreLabel = resultScoreLabel,
		resultGainLabel = resultGainLabel,
		resultNewValueLabel = resultNewValueLabel,
		resultCondNoteLabel = resultCondNoteLabel,
		resultCloseButton = resultCloseButton,
	}
end

local function closePrePanel()
	prePanelScope:Clean()
	pendingPreContext = nil
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.preBackdrop.Visible = false
	end
end

local function closeResultCard()
	resultScope:Clean()
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.resultBackdrop.Visible = false
	end
end

local function setCancelModalVisible(visible: boolean)
	isSessionPaused = visible
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.cancelModal.Visible = visible
		if not visible then
			guiRefs.cancelConfirmYesBtn.Text = CANCEL_CONFIRM_YES_LABEL
		end
	end
end

local function teardownActiveSessionUi()
	drillScope:Clean()
	sessionScope:Clean()
	activeSessionId = nil
	activeAttributeId = nil
	activeDrillId = nil
	isSubmittingResult = false
	isCancellingSession = false
	isSessionPaused = false

	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.cancelModal.Visible = false
		guiRefs.cancelConfirmYesBtn.Text = CANCEL_CONFIRM_YES_LABEL
		guiRefs.sessionBackdrop.Visible = false
		for _, child in guiRefs.drillContainer:GetChildren() do
			child:Destroy()
		end
	end
end

local function refreshPrePanelContent()
	local guiRefs = refs
	local context = pendingPreContext
	if guiRefs == nil or context == nil or context.attributeId == nil then
		return
	end

	local attributeId = context.attributeId
	local drillId = context.drillId or TrainingConfig.CoreDrillByAttribute[attributeId]
	local drillDef: DrillDefinition? = if drillId ~= nil then TrainingConfig.Drills[drillId] else nil
	if drillDef == nil then
		return
	end

	local accent = ATTRIBUTE_COLORS[attributeId] or Palette.Cyan
	guiRefs.preCardStroke.Color = accent
	guiRefs.preAttrBadge.TextColor3 = accent
	guiRefs.preTitleLabel.Text = drillDef.displayName
	guiRefs.preMechanicLabel.Text = string.format("Mekanik: %s  ·  Durasi Sesi ~22 detik", drillDef.mechanicType)
	guiRefs.preGuideLabel.Text = DRILL_GUIDES[drillDef.id] or ""

	local profile = ProfileSyncController:GetProfile()
	if profile == nil then
		guiRefs.preAttrBadge.Text = string.upper(attributeId)
		guiRefs.preCostValue.Text = string.format("$%d Cash", TrainingConfig.SessionFeeCash)
		guiRefs.preConditionValue.Text = string.format(
			"-%d Energy  ·  +%d Fatigue  ·  +%.1f Fitness",
			TrainingConfig.EnergyCost,
			TrainingConfig.FatigueCost,
			TrainingConfig.FitnessGain
		)
		guiRefs.preEfficiencyValue.Text = "Memuat profil..."
		guiRefs.prePreviewGainValue.Text = "-"
		guiRefs.preWarningLabel.Text = "Menunggu sinkronisasi profil dari server..."
		guiRefs.preStartButton.BackgroundColor3 = Palette.BgTrack
		return
	end

	local currentAttrVal = profile.attributes[attributeId]
	guiRefs.preAttrBadge.Text = string.format("%s  ·  SAAT INI %.2f", string.upper(attributeId), currentAttrVal)

	local cash = profile.wallet.cash
	local canAfford = cash >= TrainingConfig.SessionFeeCash
	guiRefs.preCostValue.Text = string.format("$%d Cash  (Saldo: $%d)", TrainingConfig.SessionFeeCash, cash)
	guiRefs.preCostValue.TextColor3 = if canAfford then Palette.Amber else Palette.Red

	local cond = profile.condition
	local hasEnergy = cond.energy >= TrainingConfig.EnergyCost
	guiRefs.preConditionValue.Text = string.format(
		"-%d Energy (Sisa %d) · +%d Fatigue · +%.1f Fitness",
		TrainingConfig.EnergyCost,
		math.floor(cond.energy + 0.5),
		TrainingConfig.FatigueCost,
		TrainingConfig.FitnessGain
	)
	guiRefs.preConditionValue.TextColor3 = if hasEnergy then Palette.TextPrimary else Palette.Red

	local streak = getEffectiveStreak(profile, attributeId)
	local dimMult = FormulaPreviewUtil.getDiminishingMultiplier(streak)
	local dimPct = math.floor(dimMult * 100 + 0.5)
	local condTier = FormulaPreviewUtil.evaluateConditionTier(cond)
	local hungerSuffix = if cond.hunger < ConditionConfig.LowHungerThreshold then " · Lapar (-8%)" else ""

	guiRefs.preEfficiencyValue.Text =
		string.format("%d%% (Sesi ke-%d hari ini · %s%s)", dimPct, streak + 1, condTier, hungerSuffix)
	guiRefs.preEfficiencyValue.TextColor3 = if dimPct >= 80
		then Palette.GreenBright
		elseif dimPct >= 60 then Palette.Amber
		else Palette.Orange

	local goodGain = FormulaPreviewUtil.previewTrainingStatGain(650, cond, streak, TrainingConfig.DefaultFacilityMod)
	local perfectGain =
		FormulaPreviewUtil.previewTrainingStatGain(1000, cond, streak, TrainingConfig.DefaultFacilityMod)
	guiRefs.prePreviewGainValue.Text = string.format("+%.2f (Good)  s.d.  +%.2f (Perfect)", goodGain, perfectGain)
	guiRefs.prePreviewGainValue.TextColor3 = Palette.Cyan

	-- Peringatan prasyarat sebelum mulai
	if cond.activeInjury ~= nil then
		guiRefs.preWarningLabel.Text = "TERKUNCI: Atlet sedang Cedera — pulihkan di Medical Zone!"
		guiRefs.preWarningLabel.TextColor3 = Palette.Red
		guiRefs.preStartButton.BackgroundColor3 = Palette.BgTrack
		guiRefs.preStartButton.Text = "Terkunci (Cedera)"
	elseif not hasEnergy then
		guiRefs.preWarningLabel.Text = "TERKUNCI: Energy kurang dari 12 — istirahat di Dorm / makan dulu!"
		guiRefs.preWarningLabel.TextColor3 = Palette.Red
		guiRefs.preStartButton.BackgroundColor3 = Palette.BgTrack
		guiRefs.preStartButton.Text = "Energy Tidak Cukup"
	elseif not canAfford then
		guiRefs.preWarningLabel.Text = "TERKUNCI: Saldo Cash kurang dari $25 — ikuti lomba gratis di Stadium!"
		guiRefs.preWarningLabel.TextColor3 = Palette.Red
		guiRefs.preStartButton.BackgroundColor3 = Palette.BgTrack
		guiRefs.preStartButton.Text = "Saldo Cash Kurang"
	elseif isStartRequestInFlight then
		guiRefs.preWarningLabel.Text = "Menghubungi server..."
		guiRefs.preWarningLabel.TextColor3 = Palette.Cyan
		guiRefs.preStartButton.BackgroundColor3 = Palette.BgTrack
		guiRefs.preStartButton.Text = "Memulai..."
	else
		if streak >= 2 then
			guiRefs.preWarningLabel.Text =
				"Tips: Efisiensi menurun karena latihan berulang; rotasi atribut atau tidur di Dorm untuk reset!"
			guiRefs.preWarningLabel.TextColor3 = Palette.Amber
		else
			guiRefs.preWarningLabel.Text = "Biaya $25 Cash dipotong saat sesi dimulai (tidak kembali bila dibatalkan)."
			guiRefs.preWarningLabel.TextColor3 = Palette.TextMuted
		end
		guiRefs.preStartButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
		guiRefs.preStartButton.Text = string.format("Mulai Latihan ($%d Cash)", TrainingConfig.SessionFeeCash)
	end
end

local function showResultSummaryCard(
	attributeId: MainAttributeId,
	drillId: string,
	rawScore: number,
	tierName: string,
	statGain: number,
	newValue: number,
	oldValue: number?
)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	resultScope:Clean()

	local drillDef = TrainingConfig.Drills[drillId]
	local drillName = if drillDef ~= nil then drillDef.displayName else drillId
	local tierColor = TIER_COLORS[tierName] or Palette.Cyan

	guiRefs.resultCardStroke.Color = tierColor
	guiRefs.resultTierBadge.BackgroundColor3 = tierColor
	guiRefs.resultTierLabel.Text = string.upper(tierName)
	guiRefs.resultDrillLabel.Text = string.format("%s  ·  %s", drillName, attributeId)
	guiRefs.resultScoreLabel.Text = string.format("Skor Akhir: %d / 1000", rawScore)
	guiRefs.resultGainLabel.Text = string.format("+%.2f %s", statGain, attributeId)
	guiRefs.resultGainLabel.TextColor3 = tierColor

	if oldValue ~= nil then
		guiRefs.resultNewValueLabel.Text = string.format("Nilai Atribut: %.2f  →  %.2f", oldValue, newValue)
	else
		guiRefs.resultNewValueLabel.Text = string.format("Nilai Atribut Baru: %.2f", newValue)
	end

	guiRefs.resultCondNoteLabel.Text = string.format(
		"Kondisi: -%d Energy  ·  +%d Fatigue  ·  +%.1f Fitness",
		TrainingConfig.EnergyCost,
		TrainingConfig.FatigueCost,
		TrainingConfig.FitnessGain
	)

	guiRefs.resultBackdrop.Visible = true
	FeedbackController:Play("TrainingComplete")

	local remainingSec = RESULT_AUTO_CLOSE_SEC
	guiRefs.resultCloseButton.Text = string.format("Tutup (%ds)", math.ceil(remainingSec))

	resultScope:Connect(RunService.Heartbeat, function(dt: number)
		remainingSec -= dt
		if remainingSec <= 0 then
			closeResultCard()
			return
		end
		guiRefs.resultCloseButton.Text = string.format("Tutup (%ds)", math.max(1, math.ceil(remainingSec)))
	end)

	resultScope:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or not guiRefs.resultBackdrop.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			closeResultCard()
			return
		end
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Return then
			closeResultCard()
		end
	end)

	ContextActionService:BindActionAtPriority(
		RESULT_CARD_CLOSE_ACTION_NAME,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not guiRefs.resultBackdrop.Visible then
				return Enum.ContextActionResult.Pass
			end
			closeResultCard()
			return Enum.ContextActionResult.Sink
		end,
		false,
		MODAL_SHORTCUT_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	resultScope:AddCallback(function()
		ContextActionService:UnbindAction(RESULT_CARD_CLOSE_ACTION_NAME)
	end)
end

local function invokeRemoteSafe(remoteName: Remotes.RemoteFunctionName, payload: any): (boolean, any)
	return pcall(function()
		local remoteFn = Remotes.GetFunction(remoteName)
		return remoteFn:InvokeServer(payload)
	end)
end

local function submitDrillCompletion(rawScore: number, telemetry: TrainingTelemetrySummary)
	if isSubmittingResult or isCancellingSession then
		return
	end
	local sessionId = activeSessionId
	local attributeId = activeAttributeId
	local drillId = activeDrillId
	if sessionId == nil or attributeId == nil or drillId == nil then
		return
	end

	isSubmittingResult = true
	isSessionPaused = false
	local oldVal = preSessionAttrValue
	local clampedIntScore =
		math.clamp(math.floor(rawScore + 0.5), TrainingConfig.MinRawScore, TrainingConfig.MaxRawScore)

	-- Hentikan seluruh event & elemen mini-game segera
	drillScope:Clean()
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.cancelModal.Visible = false
		guiRefs.sessionTitleLabel.Text = "MENGIRIM HASIL LATIHAN KE SERVER..."
	end

	task.spawn(function()
		local payload: SubmitTrainingResultRequest = {
			sessionId = sessionId,
			rawScore = clampedIntScore,
			telemetry = telemetry,
		}

		local ok, rawResponse = invokeRemoteSafe("SubmitTrainingResult", payload)

		teardownActiveSessionUi()

		if not ok or type(rawResponse) ~= "table" then
			HudController:ShowNotification(
				"Gagal Mengirim Hasil",
				"Terjadi kendala jaringan saat mengirim skor latihan.",
				"Error"
			)
			return
		end

		local response = rawResponse :: SubmitTrainingResultResponse
		if not response.ok then
			local reasonKey = response.reason or "Unknown"
			local friendly = SUBMIT_ERROR_MESSAGES[reasonKey] or "Hasil sesi latihan tidak dapat diverifikasi server."
			HudController:ShowNotification("Latihan Tidak Tercatat", friendly, "Warning")
			return
		end

		local tierName = response.tier or "Good"
		local statGain = response.statGain or 0
		local newVal = response.newValue or 0
		showResultSummaryCard(attributeId, drillId, clampedIntScore, tierName, statGain, newVal, oldVal)
	end)
end

local function confirmCancelActiveSession()
	if isCancellingSession or isSubmittingResult then
		return
	end
	local sessionId = activeSessionId
	if sessionId == nil then
		teardownActiveSessionUi()
		return
	end

	isCancellingSession = true
	isSessionPaused = true
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.cancelConfirmYesBtn.Text = "Membatalkan..."
	end

	task.spawn(function()
		local payload: CancelTrainingRequest = {
			sessionId = sessionId,
		}

		local ok, rawResponse = invokeRemoteSafe("CancelTraining", payload)

		if activeSessionId ~= sessionId then
			return
		end

		if ok and type(rawResponse) == "table" then
			local response = rawResponse :: CancelTrainingResponse
			if response.ok then
				teardownActiveSessionUi()
				HudController:ShowNotification(
					"Latihan Dibatalkan",
					"Sesi dihentikan. Biaya $25 Cash tidak kembali; Energy & Fatigue tetap aman.",
					"Info"
				)
				return
			end
		end

		local currentState = localPlayer:GetAttribute("ActivityState")
		if currentState == "InTrainingMiniGame" then
			isCancellingSession = false
			isSessionPaused = true
			local currentGui = refs
			if currentGui ~= nil then
				currentGui.cancelConfirmYesBtn.Text = CANCEL_CONFIRM_YES_LABEL
				currentGui.cancelModal.Visible = true
			end
			local reasonMsg = if ok and type(rawResponse) == "table" and rawResponse.reason == "RateLimited"
				then "Terlalu cepat. Tunggu sebentar lalu coba batalkan lagi."
				else "Gagal membatalkan sesi di server. Coba lagi atau lanjutkan latihan."
			HudController:ShowNotification("Pembatalan Gagal", reasonMsg, "Error")
			return
		end

		teardownActiveSessionUi()
		HudController:ShowNotification(
			"Sesi Latihan Berakhir",
			"Sesi latihan sudah ditutup oleh server.",
			"Warning"
		)
	end)
end

local function mountMiniGameSession(sessionId: string, attributeId: MainAttributeId, drillId: string)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local drillModule = DRILL_MODULES[drillId]
	local drillDef = TrainingConfig.Drills[drillId]
	if drillModule == nil or drillDef == nil then
		HudController:ShowNotification("Modul Tidak Ditemukan", "Mini-game belum terdaftar di klien.", "Error")
		return
	end

	closePrePanel()
	closeResultCard()
	teardownActiveSessionUi()

	local profile = ProfileSyncController:GetProfile()
	preSessionAttrValue = if profile ~= nil then profile.attributes[attributeId] else nil

	activeSessionId = sessionId
	activeAttributeId = attributeId
	activeDrillId = drillId

	-- Sembunyikan HUD eksplorasi selama sesi berlangsung & pastikan pulih saat sessionScope dibersihkan
	HudController:CloseProfileDrawer()
	FoodCourtGuiController:Close()
	InventoryGuiController:Close()
	PostMatchSummaryController:Close()
	HudController:SetVisible(false)
	sessionScope:AddCallback(function()
		HudController:SetVisible(true)
	end)

	-- Sembunyikan TouchGui bawaan Mobile (thumbstick & tombol lompat) agar tidak tumpang tindih dengan tombol drill
	pcall(function()
		UserInputService.ModalEnabled = true
	end)
	sessionScope:AddCallback(function()
		pcall(function()
			UserInputService.ModalEnabled = false
		end)
	end)

	-- Tahan tombol gerak/lompat/kamera bawaan Roblox agar WASD/Arrow/Space fokus ke mini-game
	ContextActionService:BindActionAtPriority(
		INPUT_SINK_ACTION_NAME,
		function()
			return Enum.ContextActionResult.Sink
		end,
		false,
		Enum.ContextActionPriority.High.Value + 100,
		Enum.KeyCode.W,
		Enum.KeyCode.A,
		Enum.KeyCode.S,
		Enum.KeyCode.D,
		Enum.KeyCode.Up,
		Enum.KeyCode.Down,
		Enum.KeyCode.Left,
		Enum.KeyCode.Right,
		Enum.KeyCode.Space
	)
	sessionScope:AddCallback(function()
		ContextActionService:UnbindAction(INPUT_SINK_ACTION_NAME)
	end)

	local accent = ATTRIBUTE_COLORS[attributeId] or Palette.Cyan
	guiRefs.sessionStageStroke.Color = accent
	guiRefs.sessionTitleLabel.Text =
		string.format("%s  ·  %s", string.upper(drillDef.displayName), string.upper(attributeId))
	isSessionPaused = false
	guiRefs.cancelModal.Visible = false
	guiRefs.cancelConfirmYesBtn.Text = CANCEL_CONFIRM_YES_LABEL
	guiRefs.sessionBackdrop.Visible = true

	local function toggleCancelModal()
		if activeSessionId == nil or isSubmittingResult or isCancellingSession then
			return
		end
		setCancelModalVisible(not isSessionPaused)
	end

	sessionScope:Connect(UserInputService.InputBegan, function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or not guiRefs.sessionBackdrop.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			toggleCancelModal()
		end
	end)

	ContextActionService:BindActionAtPriority(
		SESSION_CANCEL_TOGGLE_ACTION_NAME,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not guiRefs.sessionBackdrop.Visible then
				return Enum.ContextActionResult.Pass
			end
			toggleCancelModal()
			return Enum.ContextActionResult.Sink
		end,
		false,
		MODAL_SHORTCUT_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	sessionScope:AddCallback(function()
		ContextActionService:UnbindAction(SESSION_CANCEL_TOGGLE_ACTION_NAME)
	end)

	for _, child in guiRefs.drillContainer:GetChildren() do
		child:Destroy()
	end

	local drillContext: DrillStartContext = {
		isPaused = function(): boolean
			return isSessionPaused
		end,
	}
	drillModule.Start(guiRefs.drillContainer, drillScope, submitDrillCompletion, drillContext)
end

local function requestStartTrainingFromPanel()
	if isStartRequestInFlight or activeSessionId ~= nil then
		return
	end
	local context = pendingPreContext
	if context == nil or context.attributeId == nil then
		return
	end

	local attributeId = context.attributeId
	local drillId = context.drillId or TrainingConfig.CoreDrillByAttribute[attributeId]

	-- Validasi cepat UX klien (validasi otoritatif tetap penuh di server)
	local profile = ProfileSyncController:GetProfile()
	if profile ~= nil then
		if profile.condition.activeInjury ~= nil then
			HudController:ShowNotification("Atlet Sedang Cedera", START_ERROR_MESSAGES.Injured, "Warning")
			return
		end
		if profile.condition.energy < TrainingConfig.EnergyCost then
			HudController:ShowNotification("Energy Tidak Cukup", START_ERROR_MESSAGES.InsufficientEnergy, "Warning")
			return
		end
		if profile.wallet.cash < TrainingConfig.SessionFeeCash then
			HudController:ShowNotification("Saldo Cash Tidak Cukup", START_ERROR_MESSAGES.InsufficientCash, "Warning")
			return
		end
	end

	isStartRequestInFlight = true
	refreshPrePanelContent()

	task.spawn(function()
		local payload: RequestStartTrainingRequest = {
			attributeId = attributeId,
			drillId = drillId,
		}

		local ok, rawResponse = invokeRemoteSafe("RequestStartTraining", payload)

		isStartRequestInFlight = false

		if not ok or type(rawResponse) ~= "table" then
			refreshPrePanelContent()
			HudController:ShowNotification(
				"Gagal Memulai Latihan",
				"Terjadi gangguan komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: RequestStartTrainingResponse
		if not response.ok or response.sessionId == nil then
			refreshPrePanelContent()
			local reasonKey = response.reason or "Unknown"
			local friendly = START_ERROR_MESSAGES[reasonKey] or "Latihan tidak dapat dimulai saat ini."
			HudController:ShowNotification("Latihan Tidak Tersedia", friendly, "Warning")
			return
		end

		local resolvedDrillId = response.drillId or drillId
		FeedbackController:Play("CashTransaction")
		mountMiniGameSession(response.sessionId, attributeId, resolvedDrillId)
	end)
end

local function openPrePanel(context: InteractionContext)
	if activeSessionId ~= nil or isStartRequestInFlight then
		return
	end
	if context.attributeId == nil then
		return
	end

	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	closeResultCard()
	prePanelScope:Clean()

	HudController:CloseProfileDrawer()
	FoodCourtGuiController:Close()
	InventoryGuiController:Close()
	PostMatchSummaryController:Close()

	pendingPreContext = context
	refreshPrePanelContent()
	guiRefs.preBackdrop.Visible = true

	-- Perbarui angka pratinjau secara reaktif bila profil berubah
	local unsubscribe = ProfileSyncController:Subscribe(function(_profile: PlayerProfile, _kind: any)
		refreshPrePanelContent()
	end)
	prePanelScope:AddCallback(unsubscribe)

	-- Tutup panel pra-latihan otomatis bila pemain menjauh dari stasiun atau keluar dari EverydayATDC
	local maxRange = TrainingConfig.MaxStationDistanceStuds + PRE_PANEL_EXTRA_STUDS
	prePanelScope:Connect(RunService.Heartbeat, function()
		local currentCtx = pendingPreContext
		if currentCtx == nil then
			return
		end
		if not isEverydayState() and activeSessionId == nil and not isStartRequestInFlight then
			closePrePanel()
			return
		end
		local pos = getPlayerPosition()
		if pos == nil or currentCtx.anchorPart.Parent == nil then
			closePrePanel()
			return
		end
		if (currentCtx.anchorPart.Position - pos).Magnitude > maxRange then
			closePrePanel()
		end
	end)

	prePanelScope:Connect(UserInputService.InputBegan, function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or not guiRefs.preBackdrop.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and not isStartRequestInFlight then
			closePrePanel()
		end
	end)

	ContextActionService:BindActionAtPriority(
		PRE_PANEL_CLOSE_ACTION_NAME,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not guiRefs.preBackdrop.Visible or isStartRequestInFlight then
				return Enum.ContextActionResult.Pass
			end
			closePrePanel()
			return Enum.ContextActionResult.Sink
		end,
		false,
		MODAL_SHORTCUT_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	prePanelScope:AddCallback(function()
		ContextActionService:UnbindAction(PRE_PANEL_CLOSE_ACTION_NAME)
	end)
end

local TrainingMiniGameController = {
	Name = "TrainingMiniGameController",
}

function TrainingMiniGameController:IsInSession(): boolean
	return activeSessionId ~= nil
end

function TrainingMiniGameController:ClosePrePanel()
	closePrePanel()
end

function TrainingMiniGameController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local guiRefs = buildGui()
	refs = guiRefs

	guiRefs.preCloseButton.Activated:Connect(function()
		if not isStartRequestInFlight then
			closePrePanel()
		end
	end)

	guiRefs.preStartButton.Activated:Connect(requestStartTrainingFromPanel)

	guiRefs.sessionCancelButton.Activated:Connect(function()
		if activeSessionId ~= nil and not isSubmittingResult and not isCancellingSession then
			setCancelModalVisible(true)
		end
	end)

	guiRefs.cancelConfirmNoBtn.Activated:Connect(function()
		if not isCancellingSession then
			setCancelModalVisible(false)
		end
	end)

	guiRefs.cancelConfirmYesBtn.Activated:Connect(confirmCancelActiveSession)

	guiRefs.resultCloseButton.Activated:Connect(closeResultCard)

	-- Pengaman sinkronisasi: jika server memutus sesi karena timeout 47s, bersihkan UI klien otomatis
	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		local state = localPlayer:GetAttribute("ActivityState")
		if
			state ~= "InTrainingMiniGame"
			and activeSessionId ~= nil
			and not isSubmittingResult
			and not isCancellingSession
		then
			teardownActiveSessionUi()
			HudController:ShowNotification(
				"Waktu Latihan Habis",
				"Sesi latihan berakhir karena melewati batas waktu maksimum server.",
				"Warning"
			)
		end
	end)
end

function TrainingMiniGameController:Start()
	if isStarted then
		return
	end
	isStarted = true

	InteractionController:RegisterHandler("Training", openPrePanel)
end

return TrainingMiniGameController
