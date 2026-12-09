--!strict

-- Kontroler klien untuk pertandingan lari 100m & 400m (SRS FR-RACE-01..07, GDD §11, Backlog M6.4):
--  * Modal registrasi StadiumZone (100m / 400m) + banner antrean Waiting Lobby (10s / Mulai Langsung Solo).
--  * HUD Lomba 3-Tombol (Slow [1/Q], Run [2/W], Sprint [3/E]) + tombol kontekstual START! / LEAN! [Space]
--    yang ramah jempol Mobile & instan pada sentuhan/klik.
--  * 3 indikator fisiologi real-time: RaceStamina, StrideMomentum (kilau >= 85 Slingshot), LacticStrain (Tie-Up).
--  * Interpolasi visual seluruh pelari 60 FPS via TrackSplineUtil, animasi langkah, & kamera dinamis lintasan.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local AudioVisualConfig = require(Shared.Config.AudioVisualConfig)
local EconomyConfig = require(Shared.Config.EconomyConfig)
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)
local RaceSnapshotCodec = require(Shared.Util.RaceSnapshotCodec)
local TrackSplineUtil = require(Shared.Util.TrackSplineUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local FoodCourtGuiController = require(script.Parent.FoodCourtGuiController)
local HudController = require(script.Parent.HudController)
local InteractionController = require(script.Parent.InteractionController)
local InventoryGuiController = require(script.Parent.InventoryGuiController)
local PostMatchSummaryController = require(script.Parent.PostMatchSummaryController)
local ProfileSyncController = require(script.Parent.ProfileSyncController)
local TrainingMiniGameController = require(script.Parent.TrainingMiniGameController)
local DrillUiUtil = require(script.Parent.TrainingDrills.DrillUiUtil)

type CleanupScope = CleanupUtil.CleanupScope
type InteractionContext = InteractionController.InteractionContext
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ActiveRunMode = RunningMatchTypes.ActiveRunMode
type EventType = RunningMatchTypes.EventType
type LaneAssignment = RunningMatchTypes.LaneAssignment
type MatchPhase = RunningMatchTypes.MatchPhase
type RaceStandingEntry = RunningMatchTypes.RaceStandingEntry
type RunMode = RunningMatchTypes.RunMode
type RunnerSnapshot = RunningMatchTypes.RunnerSnapshot
type JoinRaceQueueRequest = NetworkTypes.JoinRaceQueueRequest
type JoinRaceQueueResponse = NetworkTypes.JoinRaceQueueResponse
type LeaveRaceQueueResponse = NetworkTypes.LeaveRaceQueueResponse
type MatchStateChangedPayload = NetworkTypes.MatchStateChangedPayload
type RaceLobbyUpdatedPayload = NetworkTypes.RaceLobbyUpdatedPayload
type RaceSnapshotPayload = NetworkTypes.RaceSnapshotPayload
type RaceStartReactionPayload = NetworkTypes.RaceStartReactionPayload
type SetRunModePayload = NetworkTypes.SetRunModePayload
type TriggerChestLeanPayload = NetworkTypes.TriggerChestLeanPayload

export type CustomFinishHandler = (payload: MatchStateChangedPayload) -> ()

type ModeButtonRefs = {
	button: TextButton,
	stroke: UIStroke,
	titleLabel: TextLabel,
	subLabel: TextLabel,
	baseColor: Color3,
	accentColor: Color3,
}

type RunnerVisualState = {
	lane: number,
	isBot: boolean,
	userId: number?,
	displayName: string,
	targetDist: number,
	displayDist: number,
	speed: number,
	mode: RunMode,
	stamina: number,
	momentum: number,
	lactic: number,
	tiedUp: boolean,
	finished: boolean,
	finishTimeSec: number?,
	lastSnapshotClock: number,
	cachedAnimator: Animator?,
	runTrack: AnimationTrack?,
	idleTrack: AnimationTrack?,
	preferredRunAnimId: string?,
	preferredIdleAnimId: string?,
	animLoadAttempted: boolean,
	animLoadFailed: boolean,
	animRetryCount: number,
	animRetryAtClock: number,
	trackedCharacter: Model?,
	currentPitchDeg: number,
}

type GuiRefs = {
	screenGui: ScreenGui,
	root: Frame,
	-- 1. Modal Registrasi Stadium
	regBackdrop: Frame,
	regCard: Frame,
	regCardStroke: UIStroke,
	regBadge: TextLabel,
	regTitle: TextLabel,
	regSubtitle: TextLabel,
	regPrizeValue: TextLabel,
	regCondValue: TextLabel,
	regWarningLabel: TextLabel,
	regCloseBtn: TextButton,
	regQueueBtn: TextButton,
	regSoloBtn: TextButton,
	-- 2. Banner Waiting Lobby
	lobbyCard: Frame,
	lobbyTitle: TextLabel,
	lobbyStatus: TextLabel,
	lobbyStartNowBtn: TextButton,
	lobbyLeaveBtn: TextButton,
	-- 3. HUD Pertandingan Lari Aktif
	raceLayer: Frame,
	topTelemetry: Frame,
	topTelemetryConstraint: UISizeConstraint,
	placementLabel: TextLabel,
	laneLabel: TextLabel,
	remainingLabel: TextLabel,
	timerLabel: TextLabel,
	progressFill: Frame,
	speedLabel: TextLabel,
	sectorPill: Frame,
	sectorLabel: TextLabel,
	calloutLabel: TextLabel,
	feedbackPill: Frame,
	feedbackPillConstraint: UISizeConstraint,
	feedbackStroke: UIStroke,
	feedbackLabel: TextLabel,
	-- 3 Bar Fisiologi
	physCard: Frame,
	physCardConstraint: UISizeConstraint,
	staminaFill: Frame,
	staminaValue: TextLabel,
	momentumFill: Frame,
	momentumShimmer: UIGradient,
	momentumStroke: UIStroke,
	momentumValue: TextLabel,
	momentumTag: TextLabel,
	lacticFill: Frame,
	lacticStroke: UIStroke,
	lacticValue: TextLabel,
	lacticTag: TextLabel,
	-- Efek Polish Visual (M8.3): Slingshot speed lines, Tie-Up vignette + banner, Finish flash
	speedLinesLayer: Frame,
	speedLineBars: { Frame },
	tieUpVignette: Frame,
	tieUpEdges: { Frame },
	tieUpBanner: Frame,
	tieUpBannerConstraint: UISizeConstraint,
	tieUpBannerStroke: UIStroke,
	finishFlashOverlay: Frame,
	-- Kontrol 3-Tombol + Aksi Kontekstual
	controlsPanel: Frame,
	controlsPanelConstraint: UISizeConstraint,
	actionButton: TextButton,
	actionStroke: UIStroke,
	modeButtons: { [ActiveRunMode]: ModeButtonRefs },
	-- 4. Ringkasan Finis Sementara M6 (bisa diambil alih PostMatchSummaryController pada M7)
	finishBackdrop: Frame,
	finishTitle: TextLabel,
	finishList: ScrollingFrame,
	finishFooter: TextLabel,
}

local Palette = DrillUiUtil.Palette

local COLOR_GOLD = Color3.fromRGB(250, 204, 21)
local COLOR_SLOW_BG = Color3.fromRGB(14, 116, 144)
local COLOR_RUN_BG = Color3.fromRGB(21, 128, 61)
local COLOR_SPRINT_BG = Color3.fromRGB(194, 65, 12)
local COLOR_DISABLED = Color3.fromRGB(51, 65, 85)

local RENDER_INTERP_NAME = "ProAthlete_RaceRunnerInterp"
local RENDER_CAMERA_NAME = "ProAthlete_RaceChaseCamera"
local INPUT_ACTION_MODE_SLOW = "ProAthlete_RaceModeSlow"
local INPUT_ACTION_MODE_RUN = "ProAthlete_RaceModeRun"
local INPUT_ACTION_MODE_SPRINT = "ProAthlete_RaceModeSprint"
local INPUT_ACTION_CONTEXT = "ProAthlete_RaceStartOrLean"
local INPUT_ACTION_SINK = "ProAthlete_RaceMovementSink"
local INPUT_ACTION_REG_CLOSE = "ProAthlete_RaceRegModalClose"
local REG_CLOSE_SHORTCUT_PRIORITY = Enum.ContextActionPriority.High.Value + 120
local PORTRAIT_WIDTH_THRESHOLD_PX = 410

local REG_AUTO_CLOSE_EXTRA_STUDS = 4
local MODE_SEND_MIN_INTERVAL_SEC = 0.105
local FEEDBACK_DURATION_SEC = 2.4
local DEFAULT_HIP_OFFSET_STUDS = 3.0
local R6_LEG_HEIGHT_STUDS = 2.0

local JOIN_ERROR_MESSAGES: { [string]: string } = table.freeze({
	RateLimited = "Terlalu cepat. Tunggu sebentar sebelum mendaftar lagi.",
	InvalidPayload = "Permintaan pendaftaran lomba tidak valid.",
	InvalidEventType = "Nomor lomba tidak dikenali.",
	AlreadyInLobby = "Anda sudah berada di antrean lomba.",
	AlreadyInMatch = "Anda sedang berada di dalam pertandingan.",
	ProfileNotReady = "Profil atlet belum selesai dimuat. Coba sesaat lagi.",
	Injured = "Atlet sedang mengalami Cedera! Pulihkan diri terlebih dahulu di Medical Zone.",
	InvalidState = "Selesaikan aktivitas yang sedang berjalan sebelum mendaftar lomba.",
	TooFar = "Anda terlalu jauh dari papan pendaftaran stadion. Mendekatlah kembali.",
	NoCharacter = "Karakter belum siap untuk mendaftar lomba.",
	UnknownAnchor = "Kios pendaftaran stadion tidak ditemukan.",
	LobbyFull = "Antrean heat penuh (8/8). Coba beberapa saat lagi.",
})

local localPlayer = Players.LocalPlayer

local refs: GuiRefs? = nil
local regScope: CleanupScope = CleanupUtil.New()
local matchScope: CleanupScope = CleanupUtil.New()
local cameraViewportScope: CleanupScope = CleanupUtil.New()
local customFinishHandler: CustomFinishHandler? = nil

local pendingRegContext: InteractionContext? = nil
local isQueueRequestInFlight = false
local isLeaveRequestInFlight = false

local activeLobbyId: string? = nil
local activeLobbyEvent: EventType? = nil
local activeMatchId: string? = nil
local activeMatchEvent: EventType? = nil
local activeMatchPhase: MatchPhase = "Waiting"
local localLane: number? = nil
local gunFiredLocalClock: number? = nil
local lastSnapshotSeq = -1
local lastSnapshotElapsedSec = -1
local runnersByLane: { [number]: RunnerVisualState } = {}

local hasSentStartReaction = false
local hasSentChestLean = false
local localLeanAnimTimer = 0
local localSlingshotVisualTimer = 0
local wasSlingshotActive = false
local wasLocalTiedUp = false
local hasTriggeredLocalFinishFx = false

local slingshotFovValue: NumberValue? = nil
local activeFovTween: Tween? = nil
local localSlingshotTrail: Trail? = nil
local finishTapeLeft: Part? = nil
local finishTapeRight: Part? = nil
local finishTapeSnapped = false

local lastSentMode: ActiveRunMode? = nil
local lastModeSendClock = 0
local pendingModeToSend: ActiveRunMode? = nil
local optimisticMode: RunMode = "Idle"

local lastProcessedFeedback = ""
local feedbackToken = 0
local calloutToken = 0
local smoothedCameraCFrame: CFrame? = nil

local isInitialized = false
local isStarted = false

local function getLocalPlayerPosition(): Vector3?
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

local function computeCharacterHipOffset(character: Model): number
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or rootPart == nil or not rootPart:IsA("BasePart") then
		return DEFAULT_HIP_OFFSET_STUDS
	end
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return math.max(1.5, humanoid.HipHeight + R6_LEG_HEIGHT_STUDS + rootPart.Size.Y * 0.5)
	end
	if humanoid.HipHeight > 0 then
		return humanoid.HipHeight + rootPart.Size.Y * 0.5
	end
	return DEFAULT_HIP_OFFSET_STUDS
end

local DEFAULT_R15_RUN_ANIM_ID = "rbxassetid://507767714"
local DEFAULT_R15_IDLE_ANIM_ID = "rbxassetid://507766388"
local DEFAULT_R6_RUN_ANIM_ID = "rbxassetid://180426354"
local DEFAULT_R6_IDLE_ANIM_ID = "rbxassetid://180435571"
local ANIM_RETRY_INTERVAL_SEC = 0.05
local ANIM_MAX_RETRIES = 20

local function findRunnerCharacter(visual: RunnerVisualState): Model?
	if not visual.isBot and visual.userId ~= nil then
		local player = Players:GetPlayerByUserId(visual.userId)
		if player ~= nil then
			return player.Character
		end
		return nil
	end

	-- Gunakan referensi rig Bot yang sudah di-cache agar tidak mencari di Workspace setiap frame
	if visual.trackedCharacter ~= nil and visual.trackedCharacter.Parent ~= nil then
		return visual.trackedCharacter
	end

	-- Dukungan model rig NPC Bot Milestone 7 (Workspace.ActiveRaceBots)
	if activeMatchId ~= nil then
		local botFolder = Workspace:FindFirstChild("ActiveRaceBots")
		if botFolder ~= nil then
			local botModel = botFolder:FindFirstChild(string.format("Bot_%s_%d", activeMatchId, visual.lane))
			if botModel ~= nil and botModel:IsA("Model") then
				return botModel
			end
		end
	end
	return nil
end

local function clearVisualAnimationCache(visual: RunnerVisualState)
	if visual.runTrack ~= nil then
		local track = visual.runTrack
		pcall(function()
			track:Stop(0.15)
			track:Destroy()
		end)
		visual.runTrack = nil
	end
	if visual.idleTrack ~= nil then
		local track = visual.idleTrack
		pcall(function()
			track:Stop(0.15)
			track:Destroy()
		end)
		visual.idleTrack = nil
	end
	visual.cachedAnimator = nil
	visual.animLoadAttempted = false
	visual.animLoadFailed = false
	visual.animRetryCount = 0
	visual.animRetryAtClock = 0
	visual.trackedCharacter = nil
end

local function resolveRunnerAnimationIds(
	visual: RunnerVisualState,
	character: Model,
	humanoid: Humanoid
): (string, string)
	local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
	local fallbackRunId = if isR6 then DEFAULT_R6_RUN_ANIM_ID else DEFAULT_R15_RUN_ANIM_ID
	local fallbackIdleId = if isR6 then DEFAULT_R6_IDLE_ANIM_ID else DEFAULT_R15_IDLE_ANIM_ID

	local resolvedRunId: string? = visual.preferredRunAnimId
	local resolvedIdleId: string? = visual.preferredIdleAnimId

	-- Prioritas 1: animasi eksplisit dari BotRunnerService (RaceAnimations)
	if resolvedRunId == nil or resolvedIdleId == nil then
		local raceAnims = character:FindFirstChild("RaceAnimations")
		if raceAnims ~= nil then
			local runAnim = raceAnims:FindFirstChild("Run")
			if resolvedRunId == nil and runAnim ~= nil and runAnim:IsA("Animation") and runAnim.AnimationId ~= "" then
				resolvedRunId = runAnim.AnimationId
			end
			local idleAnim = raceAnims:FindFirstChild("Idle")
			if
				resolvedIdleId == nil
				and idleAnim ~= nil
				and idleAnim:IsA("Animation")
				and idleAnim.AnimationId ~= ""
			then
				resolvedIdleId = idleAnim.AnimationId
			end
		elseif not visual.isBot then
			-- Prioritas 2 (khusus pemain manusia, dijalankan sekali saat rig baru terdeteksi): hormati bundle Animate
			local animateScript = character:FindFirstChild("Animate")
			if animateScript ~= nil then
				local runContainer = animateScript:FindFirstChild("run") or animateScript:FindFirstChild("walk")
				if runContainer ~= nil then
					local animObj = runContainer:FindFirstChildOfClass("Animation")
					if resolvedRunId == nil and animObj ~= nil and animObj.AnimationId ~= "" then
						resolvedRunId = animObj.AnimationId
					end
				end
				local idleContainer = animateScript:FindFirstChild("idle")
				if idleContainer ~= nil then
					local animObj = idleContainer:FindFirstChildOfClass("Animation")
					if resolvedIdleId == nil and animObj ~= nil and animObj.AnimationId ~= "" then
						resolvedIdleId = animObj.AnimationId
					end
				end
			end
		end
	end

	-- Simpan ID animasi avatar agar konsisten bila pemain respawn di tengah lomba sebelum Animate selesai dimuat
	if resolvedRunId ~= nil then
		visual.preferredRunAnimId = resolvedRunId
	end
	if resolvedIdleId ~= nil then
		visual.preferredIdleAnimId = resolvedIdleId
	end

	return resolvedRunId or fallbackRunId, resolvedIdleId or fallbackIdleId
end

local function loadCachedTrack(
	animator: Animator,
	primaryId: string,
	fallbackId: string,
	priority: Enum.AnimationPriority
): AnimationTrack?
	local function tryLoad(animId: string): AnimationTrack?
		local animObj = Instance.new("Animation")
		animObj.AnimationId = animId
		local ok, trackOrErr = pcall(function()
			return animator:LoadAnimation(animObj)
		end)
		if ok and trackOrErr ~= nil then
			matchScope:AddInstance(animObj)
			trackOrErr.Priority = priority
			trackOrErr.Looped = true
			return trackOrErr
		end
		animObj:Destroy()
		return nil
	end

	local track = tryLoad(primaryId)
	if track == nil and fallbackId ~= primaryId then
		track = tryLoad(fallbackId)
	end
	return track
end

local function ensureRunnerAnimationTracks(
	visual: RunnerVisualState,
	character: Model
): (AnimationTrack?, AnimationTrack?)
	if visual.trackedCharacter == character then
		if visual.cachedAnimator ~= nil and visual.cachedAnimator.Parent == nil then
			clearVisualAnimationCache(visual)
			visual.trackedCharacter = character
		elseif visual.animLoadAttempted then
			if visual.animLoadFailed then
				return nil, nil
			end
			return visual.runTrack, visual.idleTrack
		elseif os.clock() < visual.animRetryAtClock then
			return nil, nil
		end
	else
		clearVisualAnimationCache(visual)
		visual.trackedCharacter = character
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil and humanoid.Health <= 0 then
		return nil, nil
	end
	local animator = if humanoid ~= nil then humanoid:FindFirstChildOfClass("Animator") else nil
	if humanoid == nil or animator == nil then
		visual.animRetryCount += 1
		if visual.animRetryCount >= ANIM_MAX_RETRIES then
			visual.animLoadAttempted = true
			visual.animLoadFailed = true
		else
			visual.animRetryAtClock = os.clock() + ANIM_RETRY_INTERVAL_SEC
		end
		return nil, nil
	end

	local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
	local fallbackRunId = if isR6 then DEFAULT_R6_RUN_ANIM_ID else DEFAULT_R15_RUN_ANIM_ID
	local fallbackIdleId = if isR6 then DEFAULT_R6_IDLE_ANIM_ID else DEFAULT_R15_IDLE_ANIM_ID
	local runAnimId, idleAnimId = resolveRunnerAnimationIds(visual, character, humanoid)

	-- Gunakan prioritas Action untuk runTrack agar tidak tertimpa skrip Animate bawaan saat karakter respawn di tengah lomba
	local runTrack = loadCachedTrack(animator, runAnimId, fallbackRunId, Enum.AnimationPriority.Action)
	local idleTrack = if visual.isBot
		then loadCachedTrack(animator, idleAnimId, fallbackIdleId, Enum.AnimationPriority.Idle)
		else nil

	if runTrack == nil and idleTrack == nil then
		visual.animRetryCount += 1
		if visual.animRetryCount >= ANIM_MAX_RETRIES then
			visual.animLoadAttempted = true
			visual.animLoadFailed = true
		else
			visual.animRetryAtClock = os.clock() + ANIM_RETRY_INTERVAL_SEC
		end
		return nil, nil
	end

	visual.cachedAnimator = animator
	visual.animLoadAttempted = true
	visual.runTrack = runTrack
	visual.idleTrack = idleTrack
	visual.animLoadFailed = false

	return runTrack, idleTrack
end

local function stopAllRunnerTracks()
	for _, visual in pairs(runnersByLane) do
		clearVisualAnimationCache(visual)
	end
end

local function formatOrdinal(place: number): string
	if place == 1 then
		return "1st"
	elseif place == 2 then
		return "2nd"
	elseif place == 3 then
		return "3rd"
	end
	return tostring(place) .. "th"
end

-- ---------------------------------------------------------------------------
-- Pembangunan UI (Registrasi, Lobby, Race HUD 3-Tombol, Ringkasan Finis)
-- ---------------------------------------------------------------------------

local function buildRegInfoRow(parent: Instance, name: string, posY: number, title: string): TextLabel
	local row = DrillUiUtil.newFrame(
		parent,
		name,
		UDim2.fromScale(0.90, 0.095),
		UDim2.fromScale(0.05, posY),
		Palette.BgTrack,
		0.25
	)
	DrillUiUtil.addCorner(row, 0.25, 0)
	DrillUiUtil.newLabel(
		row,
		"Key",
		title,
		UDim2.fromScale(0.38, 0.84),
		UDim2.fromScale(0.03, 0.08),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		10,
		15
	)
	return DrillUiUtil.newLabel(
		row,
		"Value",
		"-",
		UDim2.fromScale(0.56, 0.84),
		UDim2.fromScale(0.41, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right,
		10,
		15
	)
end

local function buildPhysiologyBar(
	parent: Instance,
	name: string,
	posY: number,
	title: string,
	fillColor: Color3
): (Frame, UIStroke, TextLabel, TextLabel)
	local row =
		DrillUiUtil.newFrame(parent, name, UDim2.fromScale(0.94, 0.27), UDim2.fromScale(0.03, posY), Palette.BgDark, 1)

	DrillUiUtil.newLabel(
		row,
		"Title",
		title,
		UDim2.fromScale(0.44, 0.44),
		UDim2.fromScale(0, 0),
		Palette.TextMuted,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		9,
		13
	)

	local tagLabel = DrillUiUtil.newLabel(
		row,
		"Tag",
		"",
		UDim2.fromScale(0.38, 0.44),
		UDim2.fromScale(0.44, 0),
		COLOR_GOLD,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		9,
		13
	)

	local valueLabel = DrillUiUtil.newLabel(
		row,
		"Value",
		"100%",
		UDim2.fromScale(0.18, 0.44),
		UDim2.fromScale(0.82, 0),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Right,
		10,
		14
	)

	local barBg =
		DrillUiUtil.newFrame(row, "BarBg", UDim2.fromScale(1, 0.42), UDim2.fromScale(0, 0.52), Palette.BgTrack, 0)
	DrillUiUtil.addCorner(barBg, 0.5, 0)
	local stroke = DrillUiUtil.addStroke(barBg, Palette.TextMuted, 1.2, 0.65)

	local fill = DrillUiUtil.newFrame(barBg, "Fill", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), fillColor, 0)
	DrillUiUtil.addCorner(fill, 0.5, 0)

	return fill, stroke, valueLabel, tagLabel
end

local function buildModeButton(
	parent: Instance,
	mode: ActiveRunMode,
	posX: number,
	keyHint: string,
	subtitle: string,
	baseColor: Color3,
	accentColor: Color3
): ModeButtonRefs
	local button = Instance.new("TextButton")
	button.Name = "Mode_" .. mode
	button.Size = UDim2.fromScale(0.315, 1)
	button.Position = UDim2.fromScale(posX, 0)
	button.BackgroundColor3 = baseColor
	button.BackgroundTransparency = 0.25
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Text = ""
	button.Parent = parent
	DrillUiUtil.addCorner(button, 0.16, 0)
	local stroke = DrillUiUtil.addStroke(button, accentColor, 2, 0.45)

	DrillUiUtil.newLabel(
		button,
		"KeyHint",
		keyHint,
		UDim2.fromScale(0.88, 0.24),
		UDim2.fromScale(0.06, 0.06),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		9,
		12
	)

	local titleLabel = DrillUiUtil.newLabel(
		button,
		"Title",
		string.upper(mode),
		UDim2.fromScale(0.92, 0.40),
		UDim2.fromScale(0.04, 0.29),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		13,
		22
	)

	local subLabel = DrillUiUtil.newLabel(
		button,
		"Sub",
		subtitle,
		UDim2.fromScale(0.92, 0.24),
		UDim2.fromScale(0.04, 0.70),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		8,
		12
	)

	return {
		button = button,
		stroke = stroke,
		titleLabel = titleLabel,
		subLabel = subLabel,
		baseColor = baseColor,
		accentColor = accentColor,
	}
end

local function buildGui(): GuiRefs
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("RunningMatchGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "RunningMatchGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 20

	local root =
		DrillUiUtil.newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 1)

	-- =========================================================================
	-- 1. Modal Registrasi Stadion (100m / 400m)
	-- =========================================================================
	local regBackdrop =
		DrillUiUtil.newFrame(root, "RegBackdrop", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 0.45)
	regBackdrop.Active = true
	regBackdrop.Visible = false
	regBackdrop.ZIndex = 10

	local regCard = DrillUiUtil.newFrame(
		regBackdrop,
		"RegCard",
		UDim2.fromScale(0.90, 0.92),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.03
	)
	regCard.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addSizeConstraint(regCard, Vector2.new(300, 270), Vector2.new(640, 480))
	DrillUiUtil.addCorner(regCard, 0.04, 0)
	local regCardStroke = DrillUiUtil.addStroke(regCard, Palette.Cyan, 2, 0.25)

	local regBadge = DrillUiUtil.newLabel(
		regCard,
		"Badge",
		"AMATEUR HEAT · GRATIS",
		UDim2.fromScale(0.90, 0.07),
		UDim2.fromScale(0.05, 0.04),
		Palette.Cyan,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		11,
		16
	)

	local regTitle = DrillUiUtil.newLabel(
		regCard,
		"Title",
		"100m SPRINT",
		UDim2.fromScale(0.90, 0.10),
		UDim2.fromScale(0.05, 0.11),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		16,
		28
	)

	local regSubtitle = DrillUiUtil.newLabel(
		regCard,
		"Subtitle",
		"Lintasan lurus 100m · Sistem 3-Tombol (Slow / Run / Sprint) + Start & Chest Lean",
		UDim2.fromScale(0.90, 0.06),
		UDim2.fromScale(0.05, 0.21),
		Palette.TextMuted,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		14
	)

	local guideBox = DrillUiUtil.newFrame(
		regCard,
		"GuideBox",
		UDim2.fromScale(0.90, 0.18),
		UDim2.fromScale(0.05, 0.28),
		Palette.BgCard,
		0.1
	)
	DrillUiUtil.addCorner(guideBox, 0.16, 0)
	DrillUiUtil.addStroke(guideBox, Palette.TextMuted, 1, 0.65)
	DrillUiUtil.newLabel(
		guideBox,
		"GuideText",
		"PC: [1/Q] Slow · [2/W] Run · [3/E] Sprint · [Space] Start / Chest Lean\nMobile: Tombol jempol besar di kanan bawah layar.\nBangun Momentum >= 85 di Run lalu masuk Sprint untuk SlingshotSurge! Flush Laktat di Slow bila Tie-Up.",
		UDim2.fromScale(0.94, 0.88),
		UDim2.fromScale(0.03, 0.06),
		Palette.TextPrimary,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		9,
		14
	)

	local regPrizeValue = buildRegInfoRow(regCard, "PrizeRow", 0.48, "Hadiah Cash")
	local regCondValue = buildRegInfoRow(regCard, "CondRow", 0.59, "Kondisi & Race Stamina")

	local regWarningLabel = DrillUiUtil.newLabel(
		regCard,
		"Warning",
		"",
		UDim2.fromScale(0.90, 0.06),
		UDim2.fromScale(0.05, 0.70),
		Palette.Amber,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		10,
		14
	)

	local regButtonsRow = DrillUiUtil.newFrame(
		regCard,
		"ButtonsRow",
		UDim2.fromScale(0.90, 0.15),
		UDim2.fromScale(0.05, 0.80),
		Palette.BgDark,
		1
	)
	local regButtonsLayout = Instance.new("UIListLayout")
	regButtonsLayout.FillDirection = Enum.FillDirection.Horizontal
	regButtonsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	regButtonsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	regButtonsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	regButtonsLayout.Padding = UDim.new(0.025, 0)
	regButtonsLayout.Parent = regButtonsRow

	local regCloseBtn = DrillUiUtil.newActionButton(
		regButtonsRow,
		"CloseBtn",
		"Tutup",
		UDim2.fromScale(0.25, 1),
		UDim2.fromScale(0, 0),
		Palette.BgTrack,
		Palette.TextMuted
	)
	regCloseBtn.LayoutOrder = 1
	DrillUiUtil.addSizeConstraint(regCloseBtn, Vector2.new(0, 38))

	local regQueueBtn = DrillUiUtil.newActionButton(
		regButtonsRow,
		"QueueBtn",
		"Antrean (10s)",
		UDim2.fromScale(0.36, 1),
		UDim2.fromScale(0, 0),
		Color3.fromRGB(2, 132, 199),
		Palette.Cyan
	)
	regQueueBtn.LayoutOrder = 2
	DrillUiUtil.addSizeConstraint(regQueueBtn, Vector2.new(0, 38))

	local regSoloBtn = DrillUiUtil.newActionButton(
		regButtonsRow,
		"SoloBtn",
		"Mulai Langsung",
		UDim2.fromScale(0.34, 1),
		UDim2.fromScale(0, 0),
		Color3.fromRGB(22, 163, 74),
		Palette.GreenBright
	)
	regSoloBtn.LayoutOrder = 3
	DrillUiUtil.addSizeConstraint(regSoloBtn, Vector2.new(0, 38))

	-- =========================================================================
	-- 2. Banner Waiting Lobby (saat InMatchLobby)
	-- =========================================================================
	local lobbyCard = DrillUiUtil.newFrame(
		root,
		"WaitingLobbyCard",
		UDim2.fromScale(0.58, 0.16),
		UDim2.new(0.5, 0, 0, 12),
		Palette.BgDark,
		0.06
	)
	lobbyCard.AnchorPoint = Vector2.new(0.5, 0)
	lobbyCard.Visible = false
	lobbyCard.ZIndex = 12
	DrillUiUtil.addSizeConstraint(lobbyCard, Vector2.new(300, 66), Vector2.new(540, 98))
	DrillUiUtil.addCorner(lobbyCard, 0.14, 0)
	DrillUiUtil.addStroke(lobbyCard, Palette.Cyan, 1.8, 0.25)

	local lobbyTitle = DrillUiUtil.newLabel(
		lobbyCard,
		"Title",
		"ANTREAN HEAT 100m",
		UDim2.fromScale(0.54, 0.36),
		UDim2.fromScale(0.03, 0.10),
		Palette.Cyan,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		11,
		18
	)

	local lobbyStatus = DrillUiUtil.newLabel(
		lobbyCard,
		"Status",
		"1 / 8 Pemain  ·  Mulai dalam 10s",
		UDim2.fromScale(0.54, 0.38),
		UDim2.fromScale(0.03, 0.50),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		10,
		15
	)

	local lobbyStartNowBtn = DrillUiUtil.newActionButton(
		lobbyCard,
		"StartNowBtn",
		"Mulai",
		UDim2.fromScale(0.185, 0.66),
		UDim2.fromScale(0.685, 0.50),
		Color3.fromRGB(22, 163, 74),
		Palette.GreenBright
	)
	DrillUiUtil.addSizeConstraint(lobbyStartNowBtn, Vector2.new(52, 36))

	local lobbyLeaveBtn = DrillUiUtil.newActionButton(
		lobbyCard,
		"LeaveBtn",
		"Batal",
		UDim2.fromScale(0.185, 0.66),
		UDim2.fromScale(0.885, 0.50),
		Color3.fromRGB(153, 27, 27),
		Palette.Red
	)
	DrillUiUtil.addSizeConstraint(lobbyLeaveBtn, Vector2.new(52, 36))

	-- =========================================================================
	-- 3. HUD Pertandingan Lari Aktif (3-Tombol Interdependen)
	-- =========================================================================
	local raceLayer =
		DrillUiUtil.newFrame(root, "RaceHudLayer", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 1)
	raceLayer.Visible = false
	raceLayer.ZIndex = 15

	-- Layer Vignette Tie-Up (denyut merah tipis di 4 tepi layar tanpa aset eksternal)
	local tieUpVignette =
		DrillUiUtil.newFrame(raceLayer, "TieUpVignette", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.Red, 1)
	tieUpVignette.ZIndex = 1
	tieUpVignette.Visible = false
	local tieUpEdges: { Frame } = {}
	local edgeSpecs: { { name: string, size: UDim2, pos: UDim2, rotation: number } } = {
		{ name = "TopEdge", size = UDim2.fromScale(1, 0.14), pos = UDim2.fromScale(0, 0), rotation = 90 },
		{ name = "BottomEdge", size = UDim2.fromScale(1, 0.14), pos = UDim2.fromScale(0, 0.86), rotation = -90 },
		{ name = "LeftEdge", size = UDim2.fromScale(0.11, 1), pos = UDim2.fromScale(0, 0), rotation = 0 },
		{ name = "RightEdge", size = UDim2.fromScale(0.11, 1), pos = UDim2.fromScale(0.89, 0), rotation = 180 },
	}
	for _, spec in ipairs(edgeSpecs) do
		local edge =
			DrillUiUtil.newFrame(tieUpVignette, spec.name, spec.size, spec.pos, Color3.fromRGB(220, 38, 38), 0.75)
		edge.ZIndex = 1
		local grad = Instance.new("UIGradient")
		grad.Rotation = spec.rotation
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.55, 0.65),
			NumberSequenceKeypoint.new(1, 1),
		})
		grad.Parent = edge
		table.insert(tieUpEdges, edge)
	end

	-- Layer Speed Lines SlingshotSurge (garis kecepatan tipis di tepi kiri/kanan layar)
	local speedLinesLayer = DrillUiUtil.newFrame(
		raceLayer,
		"SlingshotSpeedLines",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		COLOR_GOLD,
		1
	)
	speedLinesLayer.ZIndex = 2
	speedLinesLayer.Visible = false
	local speedLineBars: { Frame } = {}
	local streakYPositions = { 0.14, 0.28, 0.44, 0.60, 0.76 }
	for idx, posY in ipairs(streakYPositions) do
		local streakColor = if idx % 2 == 0 then Palette.Cyan else COLOR_GOLD
		local leftBar = DrillUiUtil.newFrame(
			speedLinesLayer,
			"LeftStreak_" .. idx,
			UDim2.fromScale(0.14, 0.008),
			UDim2.fromScale(0, posY),
			streakColor,
			0.68
		)
		leftBar.ZIndex = 2
		local leftGrad = Instance.new("UIGradient")
		leftGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		leftGrad.Parent = leftBar
		table.insert(speedLineBars, leftBar)

		local rightBar = DrillUiUtil.newFrame(
			speedLinesLayer,
			"RightStreak_" .. idx,
			UDim2.fromScale(0.14, 0.008),
			UDim2.fromScale(0.86, posY + 0.04),
			streakColor,
			0.68
		)
		rightBar.ZIndex = 2
		local rightGrad = Instance.new("UIGradient")
		rightGrad.Rotation = 180
		rightGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		rightGrad.Parent = rightBar
		table.insert(speedLineBars, rightBar)
	end

	-- Overlay Flash Halus Garis Finis
	local finishFlashOverlay = DrillUiUtil.newFrame(
		raceLayer,
		"FinishFlashOverlay",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		Color3.fromRGB(254, 249, 195),
		1
	)
	finishFlashOverlay.ZIndex = 20
	finishFlashOverlay.Visible = false

	-- Strip telemetri atas-tengah (GDD §11.2)
	local topTelemetry = DrillUiUtil.newFrame(
		raceLayer,
		"TopTelemetry",
		UDim2.fromScale(0.74, 0.14),
		UDim2.new(0.5, 0, 0, 6),
		Palette.BgDark,
		0.14
	)
	topTelemetry.AnchorPoint = Vector2.new(0.5, 0)
	local topTelemetryConstraint = DrillUiUtil.addSizeConstraint(topTelemetry, Vector2.new(280, 52), Vector2.new(680, 82))
	DrillUiUtil.addCorner(topTelemetry, 0.18, 0)
	DrillUiUtil.addStroke(topTelemetry, Palette.Cyan, 1.5, 0.35)

	local placementLabel = DrillUiUtil.newLabel(
		topTelemetry,
		"Placement",
		"1st / 1",
		UDim2.fromScale(0.24, 0.48),
		UDim2.fromScale(0.03, 0.08),
		COLOR_GOLD,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		13,
		24
	)

	local laneLabel = DrillUiUtil.newLabel(
		topTelemetry,
		"Lane",
		"Jalur 4 · 100m",
		UDim2.fromScale(0.24, 0.30),
		UDim2.fromScale(0.03, 0.56),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		9,
		13
	)

	local remainingLabel = DrillUiUtil.newLabel(
		topTelemetry,
		"Remaining",
		"100.0 m",
		UDim2.fromScale(0.24, 0.48),
		UDim2.fromScale(0.28, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		13,
		22
	)

	local timerLabel = DrillUiUtil.newLabel(
		topTelemetry,
		"Timer",
		"00.00s",
		UDim2.fromScale(0.22, 0.48),
		UDim2.fromScale(0.53, 0.08),
		Palette.Cyan,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		13,
		22
	)

	local speedLabel = DrillUiUtil.newLabel(
		topTelemetry,
		"Speed",
		"0.0 m/s",
		UDim2.fromScale(0.20, 0.36),
		UDim2.fromScale(0.77, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right,
		10,
		16
	)

	local sectorPill = DrillUiUtil.newFrame(
		topTelemetry,
		"SectorPill",
		UDim2.fromScale(0.19, 0.34),
		UDim2.fromScale(0.78, 0.46),
		Palette.BgTrack,
		0.1
	)
	DrillUiUtil.addCorner(sectorPill, 0.45, 0)
	local sectorLabel = DrillUiUtil.newLabel(
		sectorPill,
		"SectorLabel",
		"LURUS",
		UDim2.fromScale(0.92, 0.86),
		UDim2.fromScale(0.04, 0.07),
		Palette.TextMuted,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		8,
		12
	)

	local progressBg = DrillUiUtil.newFrame(
		topTelemetry,
		"ProgressBg",
		UDim2.fromScale(0.46, 0.14),
		UDim2.fromScale(0.29, 0.68),
		Palette.BgTrack,
		0
	)
	DrillUiUtil.addCorner(progressBg, 0.5, 0)
	local progressFill =
		DrillUiUtil.newFrame(progressBg, "Fill", UDim2.fromScale(0, 1), UDim2.fromScale(0, 0), Palette.Cyan, 0)
	DrillUiUtil.addCorner(progressFill, 0.5, 0)

	-- Callout tengah-atas (ON YOUR MARKS / SET / BANG!) — aman di bawah TopTelemetry pada 640x360
	local calloutLabel = DrillUiUtil.newLabel(
		raceLayer,
		"PhaseCallout",
		"",
		UDim2.fromScale(0.76, 0.10),
		UDim2.fromScale(0.12, 0.22),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		16,
		42
	)
	calloutLabel.TextStrokeTransparency = 0.35
	calloutLabel.TextStrokeColor3 = Palette.BgDark

	-- Banner peringatan permanen Tie-Up (aman di antara TopTelemetry dan FeedbackPill pada 640x360)
	local tieUpBanner = DrillUiUtil.newFrame(
		raceLayer,
		"TieUpBanner",
		UDim2.fromScale(0.54, 0.085),
		UDim2.fromScale(0.5, 0.26),
		Color3.fromRGB(127, 29, 29),
		0.1
	)
	tieUpBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	tieUpBanner.Visible = false
	tieUpBanner.ZIndex = 16
	local tieUpBannerConstraint = DrillUiUtil.addSizeConstraint(tieUpBanner, Vector2.new(220, 30), Vector2.new(460, 44))
	DrillUiUtil.addCorner(tieUpBanner, 0.35, 0)
	local tieUpBannerStroke = DrillUiUtil.addStroke(tieUpBanner, Palette.Red, 2.2, 0.05)
	DrillUiUtil.newLabel(
		tieUpBanner,
		"TieUpBannerLabel",
		AudioVisualConfig.Visuals.TieUp.BannerText,
		UDim2.fromScale(0.94, 0.84),
		UDim2.fromScale(0.03, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		11,
		20
	)

	-- Banner feedback mekanik (Perfect Start / SlingshotSurge / OverStride / Tie-Up / Chest Lean)
	local feedbackPill = DrillUiUtil.newFrame(
		raceLayer,
		"FeedbackPill",
		UDim2.fromScale(0.58, 0.075),
		UDim2.fromScale(0.5, 0.37),
		Palette.BgDark,
		0.12
	)
	feedbackPill.AnchorPoint = Vector2.new(0.5, 0.5)
	feedbackPill.Visible = false
	local feedbackPillConstraint = DrillUiUtil.addSizeConstraint(feedbackPill, Vector2.new(230, 30), Vector2.new(540, 48))
	DrillUiUtil.addCorner(feedbackPill, 0.4, 0)
	local feedbackStroke = DrillUiUtil.addStroke(feedbackPill, Palette.GreenBright, 1.8, 0.2)
	local feedbackLabel = DrillUiUtil.newLabel(
		feedbackPill,
		"FeedbackLabel",
		"",
		UDim2.fromScale(0.94, 0.84),
		UDim2.fromScale(0.03, 0.08),
		Palette.GreenBright,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		10,
		18
	)

	-- Panel 3 bar fisiologi di kiri-bawah (aman dari tombol kanan-bawah di layar Mobile sempit & notch)
	local physCard = DrillUiUtil.newFrame(
		raceLayer,
		"PhysiologyCard",
		UDim2.fromScale(0.44, 0.28),
		UDim2.new(0.02, 0, 1, -8),
		Palette.BgDark,
		0.14
	)
	physCard.AnchorPoint = Vector2.new(0, 1)
	local physCardConstraint = DrillUiUtil.addSizeConstraint(physCard, Vector2.new(175, 96), Vector2.new(400, 158))
	DrillUiUtil.addCorner(physCard, 0.10, 0)
	DrillUiUtil.addStroke(physCard, Palette.Cyan, 1.4, 0.45)

	local staminaFill, _staminaStroke, staminaValue =
		buildPhysiologyBar(physCard, "StaminaBar", 0.06, "RACE STAMINA", Palette.Cyan)
	local momentumFill, momentumStroke, momentumValue, momentumTag =
		buildPhysiologyBar(physCard, "MomentumBar", 0.365, "STRIDE MOMENTUM", COLOR_GOLD)
	local momentumShimmer = Instance.new("UIGradient")
	momentumShimmer.Name = "SlingshotShimmer"
	momentumShimmer.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, COLOR_GOLD),
		ColorSequenceKeypoint.new(0.42, COLOR_GOLD),
		ColorSequenceKeypoint.new(0.50, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.58, COLOR_GOLD),
		ColorSequenceKeypoint.new(1.0, COLOR_GOLD),
	})
	momentumShimmer.Offset = Vector2.new(-1, 0)
	momentumShimmer.Enabled = false
	momentumShimmer.Parent = momentumFill
	local lacticFill, lacticStroke, lacticValue, lacticTag =
		buildPhysiologyBar(physCard, "LacticBar", 0.67, "LACTIC STRAIN", Palette.Green)

	-- Panel kontrol kanan-bawah: Tombol kontekstual START!/LEAN! + 3 Tombol Slow / Run / Sprint
	local controlsPanel = DrillUiUtil.newFrame(
		raceLayer,
		"ControlsPanel",
		UDim2.fromScale(0.48, 0.35),
		UDim2.new(0.98, 0, 1, -8),
		Palette.BgDark,
		1
	)
	controlsPanel.AnchorPoint = Vector2.new(1, 1)
	local controlsPanelConstraint =
		DrillUiUtil.addSizeConstraint(controlsPanel, Vector2.new(215, 116), Vector2.new(470, 194))

	local actionButton = Instance.new("TextButton")
	actionButton.Name = "ContextActionButton"
	actionButton.Size = UDim2.fromScale(1, 0.38)
	actionButton.Position = UDim2.fromScale(0, 0)
	actionButton.BackgroundColor3 = Palette.Green
	actionButton.BackgroundTransparency = 0.08
	actionButton.BorderSizePixel = 0
	actionButton.AutoButtonColor = false
	actionButton.Text = "START!  [SPACE]"
	actionButton.TextColor3 = Palette.TextPrimary
	actionButton.Font = Enum.Font.GothamBlack
	actionButton.TextScaled = true
	actionButton.Visible = false
	actionButton.Parent = controlsPanel
	DrillUiUtil.addCorner(actionButton, 0.22, 0)
	local actionStroke = DrillUiUtil.addStroke(actionButton, Palette.GreenBright, 2.2, 0.15)
	DrillUiUtil.addTextSizeConstraint(actionButton, 14, 24)

	local modeRow = DrillUiUtil.newFrame(
		controlsPanel,
		"ModeRow",
		UDim2.fromScale(1, 0.56),
		UDim2.fromScale(0, 0.44),
		Palette.BgDark,
		1
	)

	local modeButtons: { [ActiveRunMode]: ModeButtonRefs } = {
		Slow = buildModeButton(modeRow, "Slow", 0, "1 / Q", "DRIVE · FLUSH", COLOR_SLOW_BG, Palette.Cyan),
		Run = buildModeButton(modeRow, "Run", 0.3425, "2 / W", "MOMENTUM", COLOR_RUN_BG, Palette.GreenBright),
		Sprint = buildModeButton(modeRow, "Sprint", 0.685, "3 / E", "MAX EFFORT", COLOR_SPRINT_BG, Palette.Orange),
	}

	-- =========================================================================
	-- 4. Ringkasan Finis Sementara M6 (di-override PostMatchSummaryController pada M7)
	-- =========================================================================
	local finishBackdrop =
		DrillUiUtil.newFrame(root, "FinishBackdrop", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Palette.BgDark, 0.45)
	finishBackdrop.Visible = false
	finishBackdrop.ZIndex = 22

	local finishCard = DrillUiUtil.newFrame(
		finishBackdrop,
		"FinishCard",
		UDim2.fromScale(0.84, 0.78),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.04
	)
	finishCard.AnchorPoint = Vector2.new(0.5, 0.5)
	DrillUiUtil.addSizeConstraint(finishCard, Vector2.new(300, 220), Vector2.new(560, 420))
	DrillUiUtil.addCorner(finishCard, 0.05, 0)
	DrillUiUtil.addStroke(finishCard, COLOR_GOLD, 2, 0.2)

	local finishTitle = DrillUiUtil.newLabel(
		finishCard,
		"Title",
		"HASIL LOMBA 100m",
		UDim2.fromScale(0.90, 0.14),
		UDim2.fromScale(0.05, 0.04),
		COLOR_GOLD,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		16,
		26
	)

	local finishList = Instance.new("ScrollingFrame")
	finishList.Name = "StandingsList"
	finishList.Size = UDim2.fromScale(0.90, 0.66)
	finishList.Position = UDim2.fromScale(0.05, 0.20)
	finishList.BackgroundTransparency = 1
	finishList.BorderSizePixel = 0
	finishList.CanvasSize = UDim2.fromOffset(0, 0)
	finishList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	finishList.ScrollBarThickness = 4
	finishList.ScrollingDirection = Enum.ScrollingDirection.Y
	finishList.ClipsDescendants = true
	finishList.Parent = finishCard
	local finishLayout = Instance.new("UIListLayout")
	finishLayout.SortOrder = Enum.SortOrder.LayoutOrder
	finishLayout.Padding = UDim.new(0, 6)
	finishLayout.Parent = finishList
	local finishPadding = Instance.new("UIPadding")
	finishPadding.PaddingRight = UDim.new(0, 8)
	finishPadding.Parent = finishList

	local finishFooter = DrillUiUtil.newLabel(
		finishCard,
		"Footer",
		"Kembali ke StadiumZone...",
		UDim2.fromScale(0.90, 0.10),
		UDim2.fromScale(0.05, 0.88),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		11,
		15
	)

	screenGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		regBackdrop = regBackdrop,
		regCard = regCard,
		regCardStroke = regCardStroke,
		regBadge = regBadge,
		regTitle = regTitle,
		regSubtitle = regSubtitle,
		regPrizeValue = regPrizeValue,
		regCondValue = regCondValue,
		regWarningLabel = regWarningLabel,
		regCloseBtn = regCloseBtn,
		regQueueBtn = regQueueBtn,
		regSoloBtn = regSoloBtn,
		lobbyCard = lobbyCard,
		lobbyTitle = lobbyTitle,
		lobbyStatus = lobbyStatus,
		lobbyStartNowBtn = lobbyStartNowBtn,
		lobbyLeaveBtn = lobbyLeaveBtn,
		raceLayer = raceLayer,
		topTelemetry = topTelemetry,
		topTelemetryConstraint = topTelemetryConstraint,
		placementLabel = placementLabel,
		laneLabel = laneLabel,
		remainingLabel = remainingLabel,
		timerLabel = timerLabel,
		progressFill = progressFill,
		speedLabel = speedLabel,
		sectorPill = sectorPill,
		sectorLabel = sectorLabel,
		calloutLabel = calloutLabel,
		feedbackPill = feedbackPill,
		feedbackPillConstraint = feedbackPillConstraint,
		feedbackStroke = feedbackStroke,
		feedbackLabel = feedbackLabel,
		physCard = physCard,
		physCardConstraint = physCardConstraint,
		staminaFill = staminaFill,
		staminaValue = staminaValue,
		momentumFill = momentumFill,
		momentumShimmer = momentumShimmer,
		momentumStroke = momentumStroke,
		momentumValue = momentumValue,
		momentumTag = momentumTag,
		lacticFill = lacticFill,
		lacticStroke = lacticStroke,
		lacticValue = lacticValue,
		lacticTag = lacticTag,
		speedLinesLayer = speedLinesLayer,
		speedLineBars = speedLineBars,
		tieUpVignette = tieUpVignette,
		tieUpEdges = tieUpEdges,
		tieUpBanner = tieUpBanner,
		tieUpBannerConstraint = tieUpBannerConstraint,
		tieUpBannerStroke = tieUpBannerStroke,
		finishFlashOverlay = finishFlashOverlay,
		controlsPanel = controlsPanel,
		controlsPanelConstraint = controlsPanelConstraint,
		actionButton = actionButton,
		actionStroke = actionStroke,
		modeButtons = modeButtons,
		finishBackdrop = finishBackdrop,
		finishTitle = finishTitle,
		finishList = finishList,
		finishFooter = finishFooter,
	}
end

-- ---------------------------------------------------------------------------
-- Helper Callout & Feedback Mekanik
-- ---------------------------------------------------------------------------

local function playMatchTween(instance: Instance, tweenInfo: TweenInfo, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, tweenInfo, goal)
	matchScope:AddCallback(function()
		pcall(function()
			tween:Cancel()
		end)
	end)
	tween:Play()
	return tween
end

local function showPhaseCallout(text: string, color: Color3, durationSec: number?)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	calloutToken += 1
	local token = calloutToken
	local label = guiRefs.calloutLabel
	label.Text = text
	label.TextColor3 = color
	label.TextTransparency = 0
	label.TextStrokeTransparency = 0.35
	label.Visible = true

	if durationSec ~= nil then
		task.delay(durationSec, function()
			if calloutToken ~= token then
				return
			end
			playMatchTween(label, TweenInfo.new(0.35), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			})
		end)
	end
end

local function setSlingshotFovTarget(targetBoost: number, durationSec: number)
	local fovVal = slingshotFovValue
	if fovVal == nil then
		return
	end
	if activeFovTween ~= nil then
		local prev = activeFovTween
		activeFovTween = nil
		pcall(function()
			prev:Cancel()
		end)
	end
	activeFovTween = playMatchTween(
		fovVal,
		TweenInfo.new(durationSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = targetBoost }
	)
end

local function ensureLocalSlingshotTrail(): Trail?
	local existing = localSlingshotTrail
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local character = localPlayer.Character
	if character == nil then
		return nil
	end
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end

	local halfWidth = AudioVisualConfig.Visuals.Slingshot.TrailWidthStuds * 0.5
	local att0 = Instance.new("Attachment")
	att0.Name = "SlingshotTrailAtt0"
	att0.Position = Vector3.new(0, halfWidth * 0.65, 0.35)
	att0.Parent = rootPart
	matchScope:AddInstance(att0)

	local att1 = Instance.new("Attachment")
	att1.Name = "SlingshotTrailAtt1"
	att1.Position = Vector3.new(0, -halfWidth * 0.65, 0.35)
	att1.Parent = rootPart
	matchScope:AddInstance(att1)

	local trail = Instance.new("Trail")
	trail.Name = "SlingshotSpeedTrail"
	trail.Attachment0 = att0
	trail.Attachment1 = att1
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR_GOLD),
		ColorSequenceKeypoint.new(0.55, Palette.Cyan),
		ColorSequenceKeypoint.new(1, Palette.TextPrimary),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.6, 0.65),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Lifetime = AudioVisualConfig.Visuals.Slingshot.TrailLifetimeSec
	trail.MinLength = 0.25
	trail.LightEmission = 0.5
	trail.FaceCamera = true
	trail.Enabled = false
	trail.Parent = rootPart
	matchScope:AddInstance(trail)

	localSlingshotTrail = trail
	return trail
end

local function spawnClientFinishTape(eventType: EventType)
	finishTapeLeft = nil
	finishTapeRight = nil
	finishTapeSnapped = false

	local laneCount = TrackSplineUtil.GetLaneCount()
	local cf1 = TrackSplineUtil.GetFinishLineCFrame(eventType, 1)
	local cfN = TrackSplineUtil.GetFinishLineCFrame(eventType, laneCount)
	local lateral = cfN.Position - cf1.Position
	if lateral.Magnitude < 1 then
		return
	end

	local lateralUnit = lateral.Unit
	local trackWidth = lateral.Magnitude + ATDCZoneConfig.StadiumTrack.LaneWidthStuds
	local halfSpan = trackWidth * 0.5
	local tapeCfg = AudioVisualConfig.Visuals.FinishLine
	local midPos = (cf1.Position + cfN.Position) * 0.5 + Vector3.new(0, tapeCfg.TapeHeightStuds, 0)

	local function createTapeHalf(name: string, centerPos: Vector3): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Color = Color3.fromRGB(254, 240, 138)
		part.Transparency = 0.12
		part.Size = Vector3.new(halfSpan, tapeCfg.TapeThicknessStuds, 0.12)
		part.CFrame = CFrame.fromMatrix(centerPos, lateralUnit, Vector3.yAxis)
		part.Parent = Workspace
		matchScope:AddInstance(part)
		return part
	end

	finishTapeLeft = createTapeHalf("ClientFinishTapeLeft", midPos - lateralUnit * (halfSpan * 0.5))
	finishTapeRight = createTapeHalf("ClientFinishTapeRight", midPos + lateralUnit * (halfSpan * 0.5))
end

local function snapClientFinishTape(eventType: EventType, winnerLane: number)
	if finishTapeSnapped then
		return
	end
	finishTapeSnapped = true

	local finishCfg = AudioVisualConfig.Visuals.FinishLine
	local finishCf = TrackSplineUtil.GetFinishLineCFrame(eventType, winnerLane)
	local forward = finishCf.LookVector
	local snapInfo = TweenInfo.new(finishCfg.TapeSnapDurationSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local leftPart = finishTapeLeft
	if leftPart ~= nil and leftPart.Parent ~= nil then
		local outLeft = -leftPart.CFrame.RightVector
		playMatchTween(leftPart, snapInfo, {
			CFrame = (leftPart.CFrame + forward * 7.5 + outLeft * 4.5) * CFrame.Angles(0, math.rad(28), 0),
			Transparency = 1,
		})
	end

	local rightPart = finishTapeRight
	if rightPart ~= nil and rightPart.Parent ~= nil then
		local outRight = rightPart.CFrame.RightVector
		playMatchTween(rightPart, snapInfo, {
			CFrame = (rightPart.CFrame + forward * 7.5 + outRight * 4.5) * CFrame.Angles(0, math.rad(-28), 0),
			Transparency = 1,
		})
	end
end

local function triggerLocalFinishVisualFx(eventType: EventType, lane: number)
	local guiRefs = refs
	local finishCfg = AudioVisualConfig.Visuals.FinishLine

	-- 1. Flash halus di layar
	if guiRefs ~= nil then
		guiRefs.finishFlashOverlay.BackgroundTransparency = finishCfg.FlashPeakTransparency
		guiRefs.finishFlashOverlay.Visible = true
		local flashTween = playMatchTween(
			guiRefs.finishFlashOverlay,
			TweenInfo.new(finishCfg.FlashDurationSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		matchScope:Connect(flashTween.Completed, function()
			guiRefs.finishFlashOverlay.Visible = false
		end)
	end

	-- Pastikan pita finis putus bila pelari lokal finis pertama sebelum render step mendeteksinya
	snapClientFinishTape(eventType, lane)

	local finishCf = TrackSplineUtil.GetFinishLineCFrame(eventType, lane)

	-- 2. Burst partikel personal singkat ringan (18 partikel sekali tembak, bebas asset ID eksternal)
	local burstAnchor = Instance.new("Part")
	burstAnchor.Name = "ClientFinishBurstAnchor"
	burstAnchor.Anchored = true
	burstAnchor.CanCollide = false
	burstAnchor.CanQuery = false
	burstAnchor.CanTouch = false
	burstAnchor.Transparency = 1
	burstAnchor.Size = Vector3.new(1, 1, 1)
	burstAnchor.CFrame = CFrame.new(finishCf.Position + Vector3.new(0, finishCfg.TapeHeightStuds, 0))
	burstAnchor.Parent = Workspace
	matchScope:AddInstance(burstAnchor)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "FinishBurst"
	emitter.Enabled = false
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR_GOLD),
		ColorSequenceKeypoint.new(0.5, Palette.Cyan),
		ColorSequenceKeypoint.new(1, Palette.TextPrimary),
	})
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.42, 0.72)
	emitter.Speed = NumberRange.new(10, 20)
	emitter.SpreadAngle = Vector2.new(65, 65)
	emitter.Acceleration = Vector3.new(0, -18, 0)
	emitter.Drag = 2.0
	emitter.LightEmission = 0.65
	emitter.Parent = burstAnchor
	emitter:Emit(finishCfg.ParticleBurstCount)

	task.delay(1.1, function()
		if burstAnchor.Parent ~= nil then
			burstAnchor:Destroy()
		end
	end)
end

local function showFeedbackBanner(text: string, color: Color3)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	feedbackToken += 1
	local token = feedbackToken

	guiRefs.feedbackLabel.Text = text
	guiRefs.feedbackLabel.TextColor3 = color
	guiRefs.feedbackStroke.Color = color
	guiRefs.feedbackPill.Visible = true

	task.delay(FEEDBACK_DURATION_SEC, function()
		if feedbackToken == token then
			guiRefs.feedbackPill.Visible = false
		end
	end)
end

local function handleRaceFeedbackAttribute()
	local raw = localPlayer:GetAttribute("RaceFeedbackEvent")
	if type(raw) ~= "string" or raw == "" or raw == lastProcessedFeedback then
		return
	end
	lastProcessedFeedback = raw

	local parts = string.split(raw, ":")
	local code = parts[1]
	local detail = parts[2] or ""

	if code == "PerfectStart" then
		FeedbackController:Play("RacePerfectStart")
		showFeedbackBanner(
			string.format("PERFECT START! (%ss · +2.2 m/s · +15 Momentum)", detail),
			Palette.GreenBright
		)
	elseif code == "FalseStart" then
		FeedbackController:Play("RaceFalseStart")
		showFeedbackBanner("FALSE START! Terkunci 0.35 detik di blok!", Palette.Red)
	elseif code == "NormalStart" then
		showFeedbackBanner(string.format("START (%ss) · Drive Phase 0–15m!", detail), Palette.Cyan)
	elseif code == "AutoStart" then
		showFeedbackBanner("AUTO START — Drive Phase aktif!", Palette.Amber)
	elseif code == "SlingshotSurge" then
		local coupling = RunningMatchConfig.ModeParams.Coupling
		localSlingshotVisualTimer = coupling.slingshotDurationSec
		FeedbackController:Play("RaceSlingshotSurge")
		setSlingshotFovTarget(
			AudioVisualConfig.Visuals.Slingshot.FovBoostDeg,
			AudioVisualConfig.Visuals.Slingshot.FovTweenInSec
		)
		local accelPct = math.floor((coupling.slingshotAccelMult - 1) * 100 + 0.5)
		local stamSavePct = math.floor((1 - coupling.slingshotStaminaDrainMult) * 100 + 0.5)
		showFeedbackBanner(
			string.format("SLINGSHOT SURGE! (+%d%% Accel · -%d%% Stamina)", accelPct, stamSavePct),
			COLOR_GOLD
		)
	elseif code == "OverStride" then
		FeedbackController:Play("RaceOverStride")
		showFeedbackBanner("OVER-STRIDE! (Momentum < 50 · Boros Stamina & Laktat)", Palette.Orange)
	elseif code == "HighSprintDrop" then
		showFeedbackBanner("REM MENDADAK! Momentum turun cepat di Slow (-25/dtk)", Palette.Amber)
	elseif code == "TiedUpRejected" then
		FeedbackController:Play("RaceTieUpPulse")
		showFeedbackBanner("SPRINT TERKUNCI (TIE-UP)! Tekan SLOW hingga Laktat < 65!", Palette.Red)
	elseif code == "TieUp" then
		FeedbackController:Play("RaceTieUpWarning")
		showFeedbackBanner("TIE-UP! OTOT MENGUNCI (-30% Run) — FLUSH DI SLOW!", Palette.Red)
	elseif code == "TieUpRecovered" then
		FeedbackController:StopPeriodicCue("RaceTieUpPulse")
		FeedbackController:Play("RaceTieUpRecovered")
		showFeedbackBanner("LACTIC FLUSHED! Sprint terbuka kembali!", Palette.GreenBright)
	elseif code == "IdealLean" then
		localLeanAnimTimer = 0.45
		FeedbackController:Play("RaceChestLean")
		showFeedbackBanner(string.format("CHEST LEAN SEMPURNA! (+%sm jangkauan dada)", detail), Palette.Cyan)
	elseif code == "LeanStumble" then
		localLeanAnimTimer = 0.35
		FeedbackController:Play("RaceChestLean", 0.8, 0.72)
		showFeedbackBanner("OLENG! Chest Lean terlalu jauh (> 3.5m · -15% Speed)", Palette.Orange)
	elseif code == "EarlyLean" then
		localLeanAnimTimer = 0.30
		FeedbackController:Play("RaceChestLean", 0.75, 0.9)
		showFeedbackBanner("Chest Lean sedikit terlalu awal!", Palette.Amber)
	end
end

-- ---------------------------------------------------------------------------
-- Modal Registrasi & Banner Waiting Lobby
-- ---------------------------------------------------------------------------

local function closeRegModal()
	regScope:Clean()
	pendingRegContext = nil
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.regBackdrop.Visible = false
	end
end

local function hideLobbyBanner()
	activeLobbyId = nil
	activeLobbyEvent = nil
	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.lobbyCard.Visible = false
	end
end

local function refreshRegModal()
	local guiRefs = refs
	local context = pendingRegContext
	if guiRefs == nil or context == nil or context.eventType == nil then
		return
	end

	local eventType = context.eventType
	local rewards = EconomyConfig.MatchRewards[eventType]
	local is400 = eventType == "400m"

	guiRefs.regCardStroke.Color = if is400 then Palette.Orange else Palette.Cyan
	guiRefs.regBadge.TextColor3 = if is400 then Palette.Orange else Palette.Cyan
	guiRefs.regBadge.Text = "AMATEUR HEAT · GRATIS ($0 CASH)"
	guiRefs.regTitle.Text = if is400 then "400m OVAL SATU PUTARAN" else "100m SPRINT"
	guiRefs.regSubtitle.Text = if is400
		then "Staggered start 8 jalur · 2 tikungan (Agility) · Uji taktik stamina & asam laktat"
		else "Lintasan lurus 100m (8 jalur) · Drag race presisi Start, Slingshot & Chest Lean"

	if rewards ~= nil then
		guiRefs.regPrizeValue.Text = string.format(
			"1st $%d · 2nd $%d · 3rd $%d · Finis $%d",
			rewards.placement[1] or 0,
			rewards.placement[2] or 0,
			rewards.placement[3] or 0,
			rewards.participation
		)
	end

	local profile = ProfileSyncController:GetProfile()
	if profile == nil then
		guiRefs.regCondValue.Text = "Memuat profil..."
		guiRefs.regWarningLabel.Text = "Menunggu sinkronisasi profil dari server..."
		guiRefs.regQueueBtn.BackgroundColor3 = COLOR_DISABLED
		guiRefs.regSoloBtn.BackgroundColor3 = COLOR_DISABLED
		return
	end

	local tier = FormulaPreviewUtil.evaluateConditionTier(profile.condition)
	local mods = FormulaPreviewUtil.getConditionModifiers(profile.condition)
	local startStamPct = math.floor(mods.startRaceStaminaRatio * 100 + 0.5)
	guiRefs.regCondValue.Text = string.format("%s  ·  Race Stamina Awal %d%%", tier, startStamPct)

	if profile.condition.activeInjury ~= nil then
		guiRefs.regCondValue.TextColor3 = Palette.Red
		guiRefs.regWarningLabel.Text =
			"TERKUNCI: Atlet sedang Cedera — pulihkan di Medical Zone (subsidi gratis tersedia)!"
		guiRefs.regWarningLabel.TextColor3 = Palette.Red
		guiRefs.regQueueBtn.BackgroundColor3 = COLOR_DISABLED
		guiRefs.regSoloBtn.BackgroundColor3 = COLOR_DISABLED
	elseif isQueueRequestInFlight then
		guiRefs.regCondValue.TextColor3 = Palette.Cyan
		guiRefs.regWarningLabel.Text = "Menghubungi server stadion..."
		guiRefs.regWarningLabel.TextColor3 = Palette.Cyan
		guiRefs.regQueueBtn.BackgroundColor3 = COLOR_DISABLED
		guiRefs.regSoloBtn.BackgroundColor3 = COLOR_DISABLED
	else
		guiRefs.regCondValue.TextColor3 = if startStamPct >= 100 then Palette.GreenBright else Palette.Amber
		if startStamPct < 100 then
			guiRefs.regWarningLabel.Text =
				string.format("Peringatan: Kondisi %s menurunkan stamina awal & mempercepat LacticStrain.", tier)
			guiRefs.regWarningLabel.TextColor3 = Palette.Amber
		else
			guiRefs.regWarningLabel.Text = "Siap bertanding! Pilih Antrean untuk PvP bersama atau Mulai Langsung Solo."
			guiRefs.regWarningLabel.TextColor3 = Palette.TextMuted
		end
		guiRefs.regQueueBtn.BackgroundColor3 = Color3.fromRGB(2, 132, 199)
		guiRefs.regSoloBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
	end
end

local function invokeRemoteSafe(remoteName: Remotes.RemoteFunctionName, payload: any): (boolean, any)
	return pcall(function()
		local remoteFn = Remotes.GetFunction(remoteName)
		return remoteFn:InvokeServer(payload)
	end)
end

local function sendJoinQueueRequest(eventType: EventType, instantSolo: boolean)
	if isQueueRequestInFlight then
		return
	end

	local profile = ProfileSyncController:GetProfile()
	if profile ~= nil and profile.condition.activeInjury ~= nil then
		HudController:ShowNotification("Atlet Sedang Cedera", JOIN_ERROR_MESSAGES.Injured, "Warning")
		return
	end

	isQueueRequestInFlight = true
	refreshRegModal()

	task.spawn(function()
		local payload: JoinRaceQueueRequest = {
			eventType = eventType,
			instantSolo = instantSolo,
		}
		local ok, rawResponse = invokeRemoteSafe("JoinRaceQueue", payload)

		isQueueRequestInFlight = false

		if not ok or type(rawResponse) ~= "table" then
			refreshRegModal()
			HudController:ShowNotification(
				"Gagal Mendaftar Lomba",
				"Terjadi kendala komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: JoinRaceQueueResponse
		if not response.ok then
			refreshRegModal()
			local reasonKey = response.reason or "Unknown"
			local friendly = JOIN_ERROR_MESSAGES[reasonKey] or "Pendaftaran lomba tidak dapat diproses saat ini."
			HudController:ShowNotification("Pendaftaran Ditolak", friendly, "Warning")
			return
		end

		PostMatchSummaryController:Close()
		closeRegModal()
	end)
end

local function sendLeaveQueueRequest()
	if isLeaveRequestInFlight then
		return
	end
	isLeaveRequestInFlight = true

	task.spawn(function()
		local ok, rawResponse = invokeRemoteSafe("LeaveRaceQueue", {})
		isLeaveRequestInFlight = false

		if not ok or type(rawResponse) ~= "table" then
			HudController:ShowNotification(
				"Gagal Keluar Antrean",
				"Terjadi kendala komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: LeaveRaceQueueResponse
		if response.ok then
			hideLobbyBanner()
			HudController:ShowNotification("Keluar Antrean", "Anda telah keluar dari antrean lomba.", "Info")
		end
	end)
end

local function openRegModal(context: InteractionContext)
	if activeMatchId ~= nil or activeLobbyId ~= nil or isQueueRequestInFlight then
		return
	end
	if context.eventType == nil then
		return
	end

	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	regScope:Clean()
	HudController:CloseProfileDrawer()
	FoodCourtGuiController:Close()
	InventoryGuiController:Close()
	TrainingMiniGameController:ClosePrePanel()
	PostMatchSummaryController:Close()

	pendingRegContext = context
	refreshRegModal()
	guiRefs.regBackdrop.Visible = true

	local unsubscribe = ProfileSyncController:Subscribe(function(_profile: PlayerProfile, _kind: any)
		refreshRegModal()
	end)
	regScope:AddCallback(unsubscribe)

	local maxRange = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds + REG_AUTO_CLOSE_EXTRA_STUDS
	regScope:Connect(RunService.Heartbeat, function()
		local currentCtx = pendingRegContext
		if currentCtx == nil then
			return
		end
		if not isEverydayState() and not isQueueRequestInFlight then
			closeRegModal()
			return
		end
		local pos = getLocalPlayerPosition()
		if pos == nil or currentCtx.anchorPart.Parent == nil then
			closeRegModal()
			return
		end
		if (currentCtx.anchorPart.Position - pos).Magnitude > maxRange then
			closeRegModal()
		end
	end)

	regScope:Connect(UserInputService.InputBegan, function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or not guiRefs.regBackdrop.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and not isQueueRequestInFlight then
			closeRegModal()
		end
	end)

	ContextActionService:BindActionAtPriority(
		INPUT_ACTION_REG_CLOSE,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not guiRefs.regBackdrop.Visible or isQueueRequestInFlight then
				return Enum.ContextActionResult.Pass
			end
			closeRegModal()
			return Enum.ContextActionResult.Sink
		end,
		false,
		REG_CLOSE_SHORTCUT_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	regScope:AddCallback(function()
		ContextActionService:UnbindAction(INPUT_ACTION_REG_CLOSE)
	end)
end

-- ---------------------------------------------------------------------------
-- Pengiriman Input Lomba (Coalesced SetRunMode, StartReaction, ChestLean)
-- ---------------------------------------------------------------------------

local function fireSetRunModeNow(mode: ActiveRunMode)
	lastSentMode = mode
	lastModeSendClock = os.clock()
	pendingModeToSend = nil
	local payload: SetRunModePayload = {
		mode = mode,
	}
	Remotes.GetEvent("SetRunMode"):FireServer(payload)
end

local function requestRunMode(mode: ActiveRunMode)
	if activeMatchId == nil or activeMatchPhase ~= "Running" then
		return
	end

	local localVisual = if localLane ~= nil then runnersByLane[localLane] else nil
	if localVisual ~= nil then
		if localVisual.finished then
			return
		end
		if mode == "Sprint" and localVisual.tiedUp then
			FeedbackController:Play("RaceTieUpPulse")
			showFeedbackBanner("SPRINT TERKUNCI (TIE-UP)! Tekan SLOW hingga Laktat < 65!", Palette.Red)
			return
		end
	end

	local changedMode = optimisticMode ~= mode
	optimisticMode = mode

	if lastSentMode == mode and pendingModeToSend == nil then
		return
	end

	if changedMode then
		local pitch = if mode == "Slow" then 0.85 elseif mode == "Run" then 1.05 else 1.25
		FeedbackController:Play("ModeSwitch", 0.85, pitch)
	end

	local now = os.clock()
	if (now - lastModeSendClock) >= MODE_SEND_MIN_INTERVAL_SEC then
		fireSetRunModeNow(mode)
	else
		pendingModeToSend = mode
	end
end

local function flushPendingModeIfReady()
	if pendingModeToSend == nil or activeMatchPhase ~= "Running" then
		return
	end
	local localVisual = if localLane ~= nil then runnersByLane[localLane] else nil
	if localVisual ~= nil and localVisual.tiedUp and pendingModeToSend == "Sprint" then
		pendingModeToSend = nil
		return
	end
	if (os.clock() - lastModeSendClock) >= MODE_SEND_MIN_INTERVAL_SEC then
		fireSetRunModeNow(pendingModeToSend)
	end
end

local function triggerContextualStartOrLean()
	local matchId = activeMatchId
	if matchId == nil then
		return
	end

	if activeMatchPhase == "Set" or (activeMatchPhase == "Running" and not hasSentStartReaction) then
		hasSentStartReaction = true
		local payload: RaceStartReactionPayload = {
			lobbyId = matchId,
		}
		Remotes.GetEvent("RaceStartReaction"):FireServer(payload)
		return
	end

	if activeMatchPhase == "Running" and not hasSentChestLean and localLane ~= nil and activeMatchEvent ~= nil then
		local localVisual = runnersByLane[localLane]
		if localVisual ~= nil and not localVisual.finished and localVisual.mode ~= "Idle" then
			local raceDistance = TrackSplineUtil.GetEventDistanceMeters(activeMatchEvent)
			local remaining = raceDistance - localVisual.displayDist
			if remaining > 0 and remaining <= RunningMatchConfig.ChestLean.UiPromptDistanceMeters then
				hasSentChestLean = true
				local payload: TriggerChestLeanPayload = {}
				Remotes.GetEvent("TriggerChestLean"):FireServer(payload)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Pembaruan Visual HUD, Interpolasi 60 FPS & Kamera Lintasan
-- ---------------------------------------------------------------------------

local function computeLivePlacement(): (number, number)
	local total = 0
	local myLane = localLane
	local myVisual = if myLane ~= nil then runnersByLane[myLane] else nil
	if myVisual == nil then
		return 1, 1
	end

	local aheadCount = 0
	for _, visual in pairs(runnersByLane) do
		total += 1
		if visual ~= myVisual then
			if visual.finished and myVisual.finished then
				local vTime = visual.finishTimeSec or math.huge
				local mTime = myVisual.finishTimeSec or math.huge
				if vTime < mTime or (vTime == mTime and visual.lane < myVisual.lane) then
					aheadCount += 1
				end
			elseif visual.finished and not myVisual.finished then
				aheadCount += 1
			elseif not visual.finished and not myVisual.finished then
				if visual.displayDist > myVisual.displayDist then
					aheadCount += 1
				end
			end
		end
	end

	return aheadCount + 1, math.max(1, total)
end

local function updateRaceHudFrame(dt: number)
	local guiRefs = refs
	local eventType = activeMatchEvent
	if guiRefs == nil or eventType == nil or localLane == nil then
		return
	end

	if localLeanAnimTimer > 0 then
		localLeanAnimTimer = math.max(0, localLeanAnimTimer - dt)
	end
	if localSlingshotVisualTimer > 0 then
		localSlingshotVisualTimer = math.max(0, localSlingshotVisualTimer - dt)
	end

	local localVisual = runnersByLane[localLane]
	if localVisual == nil then
		return
	end

	-- Deteksi momen tepat pelari lokal melintasi garis finis untuk SFX + efek pita/partikel/flash
	if localVisual.finished and not hasTriggeredLocalFinishFx then
		hasTriggeredLocalFinishFx = true
		FeedbackController:StopPeriodicCue("RaceTieUpPulse")
		FeedbackController:Play("RaceFinishLine")
		triggerLocalFinishVisualFx(eventType, localLane)
	end

	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)
	local remaining = math.max(0, raceDistance - localVisual.displayDist)
	local progressRatio = math.clamp(localVisual.displayDist / raceDistance, 0, 1)

	local placement, totalRunners = computeLivePlacement()
	guiRefs.placementLabel.Text = string.format("%s / %d", formatOrdinal(placement), totalRunners)
	guiRefs.laneLabel.Text = string.format("Jalur %d · %s", localLane, eventType)
	guiRefs.remainingLabel.Text = string.format("%.1f m", remaining)
	guiRefs.progressFill.Size = UDim2.fromScale(progressRatio, 1)
	guiRefs.speedLabel.Text = string.format("%.1f m/s", localVisual.speed)

	if localVisual.finished and localVisual.finishTimeSec ~= nil then
		guiRefs.timerLabel.Text = string.format("%.3fs", localVisual.finishTimeSec)
	elseif activeMatchPhase == "Running" and gunFiredLocalClock ~= nil then
		guiRefs.timerLabel.Text = string.format("%05.2fs", math.max(0, os.clock() - gunFiredLocalClock))
	else
		guiRefs.timerLabel.Text = "00.00s"
	end

	-- Indikator tikungan 400m (geometris sesuai lintasan oval jalur aktif)
	if eventType == "400m" then
		local onCurve = TrackSplineUtil.IsGeometricallyOnCurve("400m", localLane, localVisual.displayDist)
		if onCurve then
			guiRefs.sectorLabel.Text = "TIKUNGAN"
			guiRefs.sectorLabel.TextColor3 = Palette.BgDark
			guiRefs.sectorPill.BackgroundColor3 = Palette.Amber
		else
			guiRefs.sectorLabel.Text = "LURUS"
			guiRefs.sectorLabel.TextColor3 = Palette.TextPrimary
			guiRefs.sectorPill.BackgroundColor3 = Palette.BgTrack
		end
	else
		guiRefs.sectorLabel.Text = "100m LURUS"
		guiRefs.sectorLabel.TextColor3 = Palette.Cyan
		guiRefs.sectorPill.BackgroundColor3 = Palette.BgTrack
	end

	-- 3 Bar Fisiologi: RaceStamina, StrideMomentum, LacticStrain + Polish Visual (M8.3)
	local nowFxClock = os.clock()
	local pulse = 0.5 + 0.5 * math.sin(nowFxClock * 10)
	local slingshotCfg = AudioVisualConfig.Visuals.Slingshot
	local tieUpCfg = AudioVisualConfig.Visuals.TieUp

	local stamRatio = math.clamp(localVisual.stamina / 100, 0, 1)
	guiRefs.staminaFill.Size = UDim2.fromScale(stamRatio, 1)
	guiRefs.staminaFill.BackgroundColor3 = if localVisual.stamina < 25 then Palette.Orange else Palette.Cyan
	guiRefs.staminaValue.Text = string.format("%d%%", math.floor(localVisual.stamina + 0.5))

	local momRatio = math.clamp(localVisual.momentum / 100, 0, 1)
	local slingshotReady = localVisual.momentum >= RunningMatchConfig.ModeParams.Coupling.slingshotMomentumThreshold
		and not localVisual.tiedUp
	local isSlingshotActive = localSlingshotVisualTimer > 0 and not localVisual.tiedUp and not localVisual.finished

	if isSlingshotActive ~= wasSlingshotActive then
		wasSlingshotActive = isSlingshotActive
		if isSlingshotActive then
			setSlingshotFovTarget(slingshotCfg.FovBoostDeg, slingshotCfg.FovTweenInSec)
		else
			setSlingshotFovTarget(0, slingshotCfg.FovTweenOutSec)
		end
	end

	-- Speed lines overlay & jejak ringan di lintasan selama slingshotTimer > 0
	guiRefs.speedLinesLayer.Visible = isSlingshotActive
	if isSlingshotActive then
		for idx, bar in ipairs(guiRefs.speedLineBars) do
			local wave = 0.5 + 0.5 * math.sin(nowFxClock * 18 + idx * 1.35)
			bar.BackgroundTransparency = MathUtil.lerp(slingshotCfg.SpeedLinesMinTransparency, 0.90, wave)
			local isLeft = idx % 2 == 1
			local widthScale = 0.10 + 0.07 * (1 - wave)
			bar.Size = UDim2.fromScale(widthScale, 0.008)
			bar.Position = UDim2.fromScale(if isLeft then 0 else (1 - widthScale), bar.Position.Y.Scale)
		end
	end
	local trail = if isSlingshotActive then ensureLocalSlingshotTrail() else localSlingshotTrail
	if trail ~= nil and trail.Parent ~= nil then
		trail.Enabled = isSlingshotActive
	end

	guiRefs.momentumFill.Size = UDim2.fromScale(momRatio, 1)
	guiRefs.momentumValue.Text = string.format("%d", math.floor(localVisual.momentum + 0.5))
	if isSlingshotActive then
		guiRefs.momentumFill.BackgroundColor3 = Palette.TextPrimary
		guiRefs.momentumShimmer.Enabled = true
		local sweep = ((nowFxClock * slingshotCfg.ShimmerSpeed * 1.4) % 2.4) - 1.2
		guiRefs.momentumShimmer.Offset = Vector2.new(sweep, 0)
		guiRefs.momentumStroke.Color = COLOR_GOLD
		guiRefs.momentumStroke.Thickness = 2.2 + pulse * 1.2
		guiRefs.momentumStroke.Transparency = 0
		guiRefs.momentumTag.Text = "SLINGSHOT!"
		guiRefs.momentumTag.TextColor3 = COLOR_GOLD
	elseif slingshotReady then
		guiRefs.momentumFill.BackgroundColor3 = Palette.TextPrimary
		guiRefs.momentumShimmer.Enabled = true
		local sweep = ((nowFxClock * slingshotCfg.ShimmerSpeed) % 2.4) - 1.2
		guiRefs.momentumShimmer.Offset = Vector2.new(sweep, 0)
		guiRefs.momentumStroke.Color = COLOR_GOLD
		guiRefs.momentumStroke.Thickness = 1.6 + pulse * 1.1
		guiRefs.momentumStroke.Transparency = 0.05
		guiRefs.momentumTag.Text = "SIAP SLINGSHOT!"
		guiRefs.momentumTag.TextColor3 = COLOR_GOLD
	elseif
		localVisual.displayDist <= RunningMatchConfig.ModeParams.Slow.drivePhaseEndMeters
		and activeMatchPhase == "Running"
	then
		guiRefs.momentumShimmer.Enabled = false
		guiRefs.momentumFill.BackgroundColor3 = Palette.Cyan
		guiRefs.momentumStroke.Color = Palette.TextMuted
		guiRefs.momentumStroke.Thickness = 1.2
		guiRefs.momentumStroke.Transparency = 0.65
		guiRefs.momentumTag.Text = "DRIVE 0–15m"
		guiRefs.momentumTag.TextColor3 = Palette.Cyan
	elseif localVisual.momentum < RunningMatchConfig.ModeParams.Coupling.overStrideMomentumBelow then
		guiRefs.momentumShimmer.Enabled = false
		guiRefs.momentumFill.BackgroundColor3 = Palette.Amber
		guiRefs.momentumStroke.Color = Palette.TextMuted
		guiRefs.momentumStroke.Thickness = 1.2
		guiRefs.momentumStroke.Transparency = 0.65
		guiRefs.momentumTag.Text = "<50 OVER-STRIDE"
		guiRefs.momentumTag.TextColor3 = Palette.TextMuted
	else
		guiRefs.momentumShimmer.Enabled = false
		guiRefs.momentumFill.BackgroundColor3 = COLOR_GOLD
		guiRefs.momentumStroke.Color = Palette.TextMuted
		guiRefs.momentumStroke.Thickness = 1.2
		guiRefs.momentumStroke.Transparency = 0.65
		guiRefs.momentumTag.Text = ""
	end

	-- Peringatan Visual & Audio Periodik Tie-Up (vignette merah tepi + denyut bar + banner permanen)
	local isLocalTiedUp = localVisual.tiedUp and activeMatchPhase == "Running" and not localVisual.finished
	if isLocalTiedUp ~= wasLocalTiedUp then
		wasLocalTiedUp = isLocalTiedUp
		if isLocalTiedUp then
			FeedbackController:StartPeriodicCue("RaceTieUpPulse", "RaceTieUpPulse", tieUpCfg.AudioPulseIntervalSec)
		else
			FeedbackController:StopPeriodicCue("RaceTieUpPulse")
		end
	end

	guiRefs.tieUpVignette.Visible = isLocalTiedUp
	guiRefs.tieUpBanner.Visible = isLocalTiedUp
	if isLocalTiedUp then
		local tiePulse = 0.5 + 0.5 * math.sin(nowFxClock * tieUpCfg.PulseSpeedRad)
		local edgeTransparency =
			MathUtil.lerp(tieUpCfg.VignetteMinTransparency, tieUpCfg.VignetteMaxTransparency, tiePulse)
		for _, edge in ipairs(guiRefs.tieUpEdges) do
			edge.BackgroundTransparency = edgeTransparency
		end
		guiRefs.tieUpBanner.BackgroundTransparency = MathUtil.lerp(0.05, 0.24, tiePulse)
		guiRefs.tieUpBannerStroke.Thickness = 2.0 + (1 - tiePulse) * 1.4
	end

	local lacRatio = math.clamp(localVisual.lactic / 100, 0, 1)
	guiRefs.lacticFill.Size = UDim2.fromScale(lacRatio, 1)
	guiRefs.lacticValue.Text = string.format("%d%%", math.floor(localVisual.lactic + 0.5))
	if localVisual.tiedUp then
		guiRefs.lacticFill.BackgroundColor3 = Palette.Red:Lerp(Palette.TextPrimary, pulse * 0.42)
		guiRefs.lacticStroke.Color = Palette.Red
		guiRefs.lacticStroke.Thickness = 1.6 + pulse * 1.8
		guiRefs.lacticStroke.Transparency = 0
		guiRefs.lacticTag.Text = "TIED UP! FLUSH <65"
		guiRefs.lacticTag.TextColor3 = Palette.Red
	elseif localVisual.lactic >= 75 then
		guiRefs.lacticFill.BackgroundColor3 = Palette.Orange:Lerp(Palette.Red, pulse)
		guiRefs.lacticStroke.Color = Palette.Red
		guiRefs.lacticStroke.Thickness = 1.4 + pulse * 0.8
		guiRefs.lacticStroke.Transparency = 0.2
		guiRefs.lacticTag.Text = "AWAS TIE-UP!"
		guiRefs.lacticTag.TextColor3 = Palette.Orange
	elseif localVisual.lactic >= 50 then
		guiRefs.lacticFill.BackgroundColor3 = Palette.Amber
		guiRefs.lacticStroke.Color = Palette.TextMuted
		guiRefs.lacticStroke.Thickness = 1.2
		guiRefs.lacticStroke.Transparency = 0.65
		guiRefs.lacticTag.Text = ""
	else
		guiRefs.lacticFill.BackgroundColor3 = Palette.Green
		guiRefs.lacticStroke.Color = Palette.TextMuted
		guiRefs.lacticStroke.Thickness = 1.2
		guiRefs.lacticStroke.Transparency = 0.65
		guiRefs.lacticTag.Text = ""
	end

	-- Sorotan 3 tombol mode (Slow / Run / Sprint) dengan respons instan optimistik
	local nowClock = os.clock()
	local useOptimistic = optimisticMode ~= "Idle"
		and (nowClock - lastModeSendClock) < 0.22
		and not (optimisticMode == "Sprint" and localVisual.tiedUp)
	local displayMode: RunMode = if activeMatchPhase == "Running"
		then (if useOptimistic then optimisticMode else localVisual.mode)
		else "Idle"

	for modeName, btnRefs in pairs(guiRefs.modeButtons) do
		local isActive = displayMode == modeName
		local isSprintLocked = modeName == "Sprint" and localVisual.tiedUp

		if isSprintLocked then
			btnRefs.button.BackgroundColor3 = COLOR_DISABLED
			btnRefs.button.BackgroundTransparency = 0.25
			btnRefs.stroke.Color = Palette.Red
			btnRefs.stroke.Thickness = 2
			btnRefs.stroke.Transparency = 0.25
			btnRefs.subLabel.Text = "TERKUNCI!"
			btnRefs.subLabel.TextColor3 = Palette.Red
		elseif isActive then
			btnRefs.button.BackgroundColor3 = btnRefs.baseColor
			btnRefs.button.BackgroundTransparency = 0.0
			btnRefs.stroke.Color = if modeName == "Sprint" and localSlingshotVisualTimer > 0
				then COLOR_GOLD
				else Palette.TextPrimary
			btnRefs.stroke.Thickness = 3.2
			btnRefs.stroke.Transparency = 0
			btnRefs.subLabel.Text = if modeName == "Slow"
				then (if localVisual.tiedUp then "FLUSH LAKTAT!" else "AKTIF")
				elseif modeName == "Run" then "AKTIF"
				else (if localSlingshotVisualTimer > 0 then "SLINGSHOT!" else "MAX SPEED")
			btnRefs.subLabel.TextColor3 = Palette.TextPrimary
		else
			btnRefs.button.BackgroundColor3 = btnRefs.baseColor
			btnRefs.button.BackgroundTransparency = 0.45
			if modeName == "Sprint" and slingshotReady then
				btnRefs.stroke.Color = COLOR_GOLD
				btnRefs.stroke.Thickness = 2.6
				btnRefs.stroke.Transparency = 0.05
				btnRefs.subLabel.Text = "SLINGSHOT!"
				btnRefs.subLabel.TextColor3 = COLOR_GOLD
			elseif modeName == "Slow" and localVisual.tiedUp then
				btnRefs.stroke.Color = Palette.Cyan
				btnRefs.stroke.Thickness = 2.6
				btnRefs.stroke.Transparency = 0.05
				btnRefs.subLabel.Text = "TEKAN FLUSH!"
				btnRefs.subLabel.TextColor3 = Palette.Cyan
			else
				btnRefs.stroke.Color = btnRefs.accentColor
				btnRefs.stroke.Thickness = 1.6
				btnRefs.stroke.Transparency = 0.55
				btnRefs.subLabel.Text = if modeName == "Slow"
					then "DRIVE · FLUSH"
					elseif modeName == "Run" then "MOMENTUM"
					else "MAX EFFORT"
				btnRefs.subLabel.TextColor3 = Palette.TextMuted
			end
		end
	end

	-- Tombol kontekstual START! (Set / awal Running) dan LEAN! (8m terakhir)
	local showStartBtn = (activeMatchPhase == "Marks" or activeMatchPhase == "Set")
		or (
			activeMatchPhase == "Running"
			and not hasSentStartReaction
			and localVisual.mode == "Idle"
			and not localVisual.finished
		)
	local showLeanBtn = activeMatchPhase == "Running"
		and hasSentStartReaction
		and not hasSentChestLean
		and not localVisual.finished
		and remaining <= RunningMatchConfig.ChestLean.UiPromptDistanceMeters

	if showStartBtn then
		guiRefs.actionButton.Visible = true
		if activeMatchPhase == "Marks" then
			guiRefs.actionButton.Text = "BERSIAP..."
			guiRefs.actionButton.BackgroundColor3 = COLOR_DISABLED
			guiRefs.actionStroke.Color = Palette.TextMuted
		elseif activeMatchPhase == "Set" then
			guiRefs.actionButton.Text = "SIAP — TUNGGU PISTOL! [SPACE]"
			guiRefs.actionButton.BackgroundColor3 = Color3.fromRGB(161, 98, 7)
			guiRefs.actionStroke.Color = COLOR_GOLD
		else
			guiRefs.actionButton.Text = "START!  [SPACE]"
			guiRefs.actionButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
			guiRefs.actionStroke.Color = Palette.GreenBright
		end
	elseif showLeanBtn then
		guiRefs.actionButton.Visible = true
		local inIdeal = remaining <= (RunningMatchConfig.ChestLean.IdealMaxBaseMeters + 0.3)
		guiRefs.actionButton.Text = if inIdeal then "LEAN SEKARANG! [SPACE]" else "CHEST LEAN [SPACE]"
		guiRefs.actionButton.BackgroundColor3 = if inIdeal
			then Color3.fromRGB(22, 163, 74)
			else Color3.fromRGB(2, 132, 199)
		guiRefs.actionStroke.Color = if inIdeal then Palette.GreenBright else Palette.Cyan
	else
		guiRefs.actionButton.Visible = false
	end
end

local function stepRunnerInterpolation(dt: number)
	local eventType = activeMatchEvent
	if eventType == nil then
		return
	end

	flushPendingModeIfReady()

	local now = os.clock()
	local clampedDt = math.min(dt, 0.1)
	local smoothAlpha = 1 - math.exp(-18 * clampedDt)
	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)
	local maxVisualDist = raceDistance + 10.0
	local tapeBreakerLane: number? = nil
	local tapeBreakerDist = -1

	for lane, visual in pairs(runnersByLane) do
		if activeMatchPhase == "Prepared" or activeMatchPhase == "Marks" or activeMatchPhase == "Set" then
			visual.displayDist = 0
		else
			-- Dead-reckoning toleran hingga ~3 paket UnreliableRemoteEvent hilang (0.18s)
			local timeSinceSnap = math.min(math.max(0, now - visual.lastSnapshotClock), 0.18)
			local predicted = math.min(
				maxVisualDist,
				visual.targetDist + (if visual.finished then 0 else visual.speed * timeSinceSnap)
			)
			if math.abs(predicted - visual.displayDist) > 6.0 then
				visual.displayDist = predicted
			else
				local lerped = MathUtil.lerp(visual.displayDist, predicted, smoothAlpha)
				visual.displayDist = math.max(visual.displayDist, lerped)
			end
		end

		if
			not finishTapeSnapped
			and (activeMatchPhase == "Running" or activeMatchPhase == "Finished")
			and (visual.finished or visual.displayDist >= raceDistance)
		then
			if visual.displayDist > tapeBreakerDist then
				tapeBreakerDist = visual.displayDist
				tapeBreakerLane = lane
			end
		end

		local character = findRunnerCharacter(visual)
		if character ~= nil and character.Parent ~= nil then
			local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
			if rootPart ~= nil and rootPart:IsA("BasePart") and rootPart.Anchored then
				local hipOffset = computeCharacterHipOffset(character)
				local baseCFrame = TrackSplineUtil.GetRunnerCFrame(eventType, lane, visual.displayDist, hipOffset)

				local targetPitchDeg = 0
				if activeMatchPhase == "Set" then
					targetPitchDeg = -12
				elseif activeMatchPhase == "Running" and visual.speed > 0.35 then
					if lane == localLane and localLeanAnimTimer > 0 then
						targetPitchDeg = -22
					elseif visual.mode == "Sprint" then
						targetPitchDeg = if lane == localLane and localSlingshotVisualTimer > 0 then -11 else -8
					elseif
						visual.mode == "Slow"
						and visual.displayDist <= RunningMatchConfig.ModeParams.Slow.drivePhaseEndMeters
					then
						targetPitchDeg = -10
					else
						targetPitchDeg = -4
					end
				end

				visual.currentPitchDeg =
					MathUtil.lerp(visual.currentPitchDeg, targetPitchDeg, 1 - math.exp(-14 * clampedDt))
				character:PivotTo(baseCFrame * CFrame.Angles(math.rad(visual.currentPitchDeg), 0, 0))
			end

			local runTrack, idleTrack = ensureRunnerAnimationTracks(visual, character)
			if visual.speed > 0.35 then
				if idleTrack ~= nil and idleTrack.IsPlaying then
					idleTrack:Stop(0.12)
				end
				if runTrack ~= nil then
					if not runTrack.IsPlaying then
						runTrack:Play(0.1)
					end
					runTrack:AdjustSpeed(math.clamp(visual.speed / 5.2, 0.65, 2.35))
				end
			else
				if runTrack ~= nil and runTrack.IsPlaying then
					runTrack:Stop(0.15)
				end
				if idleTrack ~= nil and not idleTrack.IsPlaying then
					idleTrack:Play(0.15)
				end
			end
		end
	end

	if tapeBreakerLane ~= nil then
		snapClientFinishTape(eventType, tapeBreakerLane)
	end

	updateRaceHudFrame(dt)
end

local function stepRaceChaseCamera(dt: number)
	local camera = Workspace.CurrentCamera
	local eventType = activeMatchEvent
	if camera == nil or eventType == nil or localLane == nil then
		return
	end

	local localVisual = runnersByLane[localLane]
	if localVisual == nil then
		return
	end

	local surfaceCFrame = TrackSplineUtil.GetTrackSurfaceCFrame(eventType, localLane, localVisual.displayDist)
	local forward = surfaceCFrame.LookVector
	local pos = surfaceCFrame.Position

	local camBack = if activeMatchPhase == "Prepared"
			or activeMatchPhase == "Marks"
			or activeMatchPhase == "Set"
		then 11.5
		else 13.5
	local camUp = 6.2
	local lookAhead = 15.0

	local desiredPos = pos - forward * camBack + Vector3.new(0, camUp, 0)
	local desiredLook = pos + forward * lookAhead + Vector3.new(0, 2.4, 0)
	local desiredCFrame = CFrame.lookAt(desiredPos, desiredLook, Vector3.yAxis)

	if smoothedCameraCFrame == nil then
		smoothedCameraCFrame = desiredCFrame
	else
		local alpha = 1 - math.exp(-10 * math.min(dt, 0.1))
		smoothedCameraCFrame = smoothedCameraCFrame:Lerp(desiredCFrame, alpha)
	end

	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = smoothedCameraCFrame :: CFrame

	local baseTargetFov = 70
	if activeMatchPhase == "Running" then
		if localVisual.tiedUp then
			baseTargetFov = 66
		elseif localVisual.mode == "Sprint" then
			baseTargetFov = 75
		elseif localVisual.mode == "Run" then
			baseTargetFov = 72
		end
	end
	local slingshotBoost = if slingshotFovValue ~= nil then slingshotFovValue.Value else 0
	local targetFov = baseTargetFov + slingshotBoost
	camera.FieldOfView = MathUtil.lerp(camera.FieldOfView, targetFov, 1 - math.exp(-8 * math.min(dt, 0.1)))
end

-- ---------------------------------------------------------------------------
-- Siklus Hidup Lomba (Mount / Phase Transition / Teardown)
-- ---------------------------------------------------------------------------

local function renderInterimFinishStandings(eventType: EventType, standings: { RaceStandingEntry })
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	for _, child in guiRefs.finishList:GetChildren() do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end

	guiRefs.finishTitle.Text = string.format("HASIL LOMBA %s", eventType)
	guiRefs.finishFooter.Text = "Kembali ke StadiumZone dalam beberapa detik..."

	for index, entry in ipairs(standings) do
		local isMe = not entry.isBot and entry.userId == localPlayer.UserId
		local row = DrillUiUtil.newFrame(
			guiRefs.finishList,
			"Row_" .. index,
			UDim2.new(1, 0, 0, 34),
			UDim2.fromOffset(0, 0),
			if isMe then Color3.fromRGB(30, 58, 138) else Palette.BgCard,
			0.1
		)
		row.LayoutOrder = index
		matchScope:AddInstance(row)
		DrillUiUtil.addCorner(row, 0.25, 0)
		if isMe then
			DrillUiUtil.addStroke(row, Palette.Cyan, 1.5, 0.2)
		end

		DrillUiUtil.newLabel(
			row,
			"Place",
			"#" .. tostring(entry.placement),
			UDim2.fromScale(0.12, 0.84),
			UDim2.fromScale(0.02, 0.08),
			if entry.placement == 1 then COLOR_GOLD else Palette.TextPrimary,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Left,
			12,
			17
		)

		local nameText = if isMe then (entry.displayName .. " (Anda)") else entry.displayName
		DrillUiUtil.newLabel(
			row,
			"Name",
			string.format("%s  [Jalur %d]", nameText, entry.lane),
			UDim2.fromScale(0.56, 0.84),
			UDim2.fromScale(0.15, 0.08),
			Palette.TextPrimary,
			if isMe then Enum.Font.GothamBlack else Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			11,
			16
		)

		DrillUiUtil.newLabel(
			row,
			"Time",
			string.format("%.3fs", entry.finishTimeSec),
			UDim2.fromScale(0.24, 0.84),
			UDim2.fromScale(0.74, 0.08),
			if entry.placement == 1 then COLOR_GOLD else Palette.Cyan,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Right,
			12,
			17
		)
	end

	guiRefs.finishBackdrop.Visible = true
end

local function teardownActiveMatchUi()
	FeedbackController:StopPeriodicCue("RaceTieUpPulse")
	stopAllRunnerTracks()
	matchScope:Clean()

	activeMatchId = nil
	activeMatchEvent = nil
	activeMatchPhase = "Waiting"
	localLane = nil
	gunFiredLocalClock = nil
	lastSnapshotSeq = -1
	lastSnapshotElapsedSec = -1
	table.clear(runnersByLane)

	hasSentStartReaction = false
	hasSentChestLean = false
	localLeanAnimTimer = 0
	localSlingshotVisualTimer = 0
	wasSlingshotActive = false
	wasLocalTiedUp = false
	hasTriggeredLocalFinishFx = false
	slingshotFovValue = nil
	activeFovTween = nil
	localSlingshotTrail = nil
	finishTapeLeft = nil
	finishTapeRight = nil
	finishTapeSnapped = false
	lastSentMode = nil
	pendingModeToSend = nil
	optimisticMode = "Idle"
	smoothedCameraCFrame = nil
	calloutToken += 1
	feedbackToken += 1

	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.raceLayer.Visible = false
		guiRefs.feedbackPill.Visible = false
		guiRefs.calloutLabel.Visible = false
		guiRefs.finishBackdrop.Visible = false
		guiRefs.speedLinesLayer.Visible = false
		guiRefs.tieUpVignette.Visible = false
		guiRefs.tieUpBanner.Visible = false
		guiRefs.finishFlashOverlay.Visible = false
		guiRefs.momentumShimmer.Enabled = false
	end
end

local function mountActiveMatchUi(payload: MatchStateChangedPayload)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	closeRegModal()
	hideLobbyBanner()
	teardownActiveMatchUi()

	activeMatchId = payload.lobbyId
	activeMatchEvent = payload.eventType
	activeMatchPhase = payload.phase

	local now = os.clock()
	if payload.lanes ~= nil then
		for _, assignment in ipairs(payload.lanes) do
			runnersByLane[assignment.lane] = {
				lane = assignment.lane,
				isBot = assignment.isBot,
				userId = assignment.userId,
				displayName = assignment.displayName,
				targetDist = 0,
				displayDist = 0,
				speed = 0,
				mode = "Idle",
				stamina = 100,
				momentum = 0,
				lactic = 0,
				tiedUp = false,
				finished = false,
				finishTimeSec = nil,
				lastSnapshotClock = now,
				cachedAnimator = nil,
				runTrack = nil,
				idleTrack = nil,
				preferredRunAnimId = nil,
				preferredIdleAnimId = nil,
				animLoadAttempted = false,
				animLoadFailed = false,
				animRetryCount = 0,
				animRetryAtClock = 0,
				trackedCharacter = nil,
				currentPitchDeg = 0,
			}
			if not assignment.isBot and assignment.userId == localPlayer.UserId then
				localLane = assignment.lane
			end
		end
	end

	-- Sembunyikan HUD ATDC & panel modal lain secara aman
	HudController:CloseProfileDrawer()
	FoodCourtGuiController:Close()
	InventoryGuiController:Close()
	TrainingMiniGameController:ClosePrePanel()
	PostMatchSummaryController:Close()
	HudController:SetVisible(false)
	matchScope:AddCallback(stopAllRunnerTracks)
	matchScope:AddCallback(function()
		HudController:SetVisible(true)
	end)

	-- Sembunyikan thumbstick & tombol lompat Mobile agar kontrol 3-tombol leluasa
	pcall(function()
		UserInputService.ModalEnabled = true
	end)
	matchScope:AddCallback(function()
		pcall(function()
			UserInputService.ModalEnabled = false
		end)
	end)

	-- Simpan & pulihkan kamera ke Enum.CameraType.Custom (mengikuti karakter lokal) saat lomba selesai/batal
	local camera = Workspace.CurrentCamera
	local savedFov = if camera ~= nil then camera.FieldOfView else 70
	matchScope:AddCallback(function()
		local currentCam = Workspace.CurrentCamera
		if currentCam ~= nil then
			currentCam.CameraType = Enum.CameraType.Custom
			currentCam.FieldOfView = savedFov
			local character = localPlayer.Character
			if character ~= nil then
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid ~= nil then
					currentCam.CameraSubject = humanoid
				end
			end
		end
	end)

	-- Ikat input PC (1/2/3 atau Q/W/E + Space) lewat ContextActionService
	local priority = Enum.ContextActionPriority.High.Value + 100

	local function bindModeAction(actionName: string, mode: ActiveRunMode, keyA: Enum.KeyCode, keyB: Enum.KeyCode)
		ContextActionService:BindActionAtPriority(actionName, function(_name, inputState)
			if UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if inputState == Enum.UserInputState.Begin then
				requestRunMode(mode)
			end
			return Enum.ContextActionResult.Sink
		end, false, priority, keyA, keyB)
		matchScope:AddCallback(function()
			ContextActionService:UnbindAction(actionName)
		end)
	end

	bindModeAction(INPUT_ACTION_MODE_SLOW, "Slow", Enum.KeyCode.One, Enum.KeyCode.Q)
	bindModeAction(INPUT_ACTION_MODE_RUN, "Run", Enum.KeyCode.Two, Enum.KeyCode.W)
	bindModeAction(INPUT_ACTION_MODE_SPRINT, "Sprint", Enum.KeyCode.Three, Enum.KeyCode.E)

	ContextActionService:BindActionAtPriority(INPUT_ACTION_CONTEXT, function(_name, inputState)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return Enum.ContextActionResult.Pass
		end
		if inputState == Enum.UserInputState.Begin then
			triggerContextualStartOrLean()
		end
		return Enum.ContextActionResult.Sink
	end, false, priority, Enum.KeyCode.Space)
	matchScope:AddCallback(function()
		ContextActionService:UnbindAction(INPUT_ACTION_CONTEXT)
	end)

	ContextActionService:BindActionAtPriority(
		INPUT_ACTION_SINK,
		function()
			if UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			return Enum.ContextActionResult.Sink
		end,
		false,
		priority,
		Enum.KeyCode.A,
		Enum.KeyCode.S,
		Enum.KeyCode.D,
		Enum.KeyCode.Up,
		Enum.KeyCode.Down,
		Enum.KeyCode.Left,
		Enum.KeyCode.Right
	)
	matchScope:AddCallback(function()
		ContextActionService:UnbindAction(INPUT_ACTION_SINK)
	end)

	-- Ikat tombol sentuh / klik instan untuk Mobile & Mouse
	for modeName, btnRefs in pairs(guiRefs.modeButtons) do
		local capturedMode = modeName
		DrillUiUtil.bindInstantPress(matchScope, btnRefs.button, function()
			requestRunMode(capturedMode)
		end)
	end

	DrillUiUtil.bindInstantPress(matchScope, guiRefs.actionButton, function()
		triggerContextualStartOrLean()
	end)

	-- Ikat interpolasi pelari 60 FPS & kamera lintasan
	RunService:BindToRenderStep(RENDER_INTERP_NAME, Enum.RenderPriority.Character.Value + 1, stepRunnerInterpolation)
	matchScope:AddCallback(function()
		RunService:UnbindFromRenderStep(RENDER_INTERP_NAME)
	end)

	RunService:BindToRenderStep(RENDER_CAMERA_NAME, Enum.RenderPriority.Camera.Value + 1, stepRaceChaseCamera)
	matchScope:AddCallback(function()
		RunService:UnbindFromRenderStep(RENDER_CAMERA_NAME)
	end)

	-- Siapkan NumberValue FOV boost Slingshot & pita finis lintasan lokal (dibersihkan via matchScope)
	local fovNumber = Instance.new("NumberValue")
	fovNumber.Name = "SlingshotFovBoost"
	fovNumber.Value = 0
	slingshotFovValue = fovNumber
	matchScope:AddInstance(fovNumber)
	matchScope:AddCallback(function()
		FeedbackController:StopPeriodicCue("RaceTieUpPulse")
	end)
	spawnClientFinishTape(payload.eventType)

	guiRefs.raceLayer.Visible = true
	guiRefs.finishBackdrop.Visible = false
	showPhaseCallout("BERSIAP DI BLOK START", Palette.Cyan, nil)
end

local function handleRaceLobbyUpdated(payload: any)
	if type(payload) ~= "table" or type(payload.lobbyId) ~= "string" then
		return
	end
	local typed = payload :: RaceLobbyUpdatedPayload
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	-- Jangan tampilkan banner lobby jika lomba sudah berjalan
	if activeMatchId ~= nil then
		return
	end

	PostMatchSummaryController:Close()
	closeRegModal()
	activeLobbyId = typed.lobbyId
	activeLobbyEvent = typed.eventType

	guiRefs.lobbyTitle.Text = string.format("ANTREAN HEAT %s", typed.eventType)
	if typed.countdownSec > 0 then
		guiRefs.lobbyStatus.Text =
			string.format("%d / %d Pemain  ·  Mulai dalam %ds", typed.humanCount, typed.maxLanes, typed.countdownSec)
	else
		guiRefs.lobbyStatus.Text =
			string.format("%d / %d Pemain  ·  Menyiapkan lintasan...", typed.humanCount, typed.maxLanes)
	end

	guiRefs.lobbyStartNowBtn.Visible = typed.humanCount == 1 and typed.countdownSec > 0
	guiRefs.lobbyCard.Visible = true
end

local function handleMatchStateChanged(payload: any)
	if type(payload) ~= "table" or type(payload.phase) ~= "string" or type(payload.lobbyId) ~= "string" then
		return
	end
	local typed = payload :: MatchStateChangedPayload

	if typed.phase == "Prepared" then
		mountActiveMatchUi(typed)
		return
	end

	if activeMatchId == nil or activeMatchId ~= typed.lobbyId then
		if typed.lanes ~= nil then
			mountActiveMatchUi(typed)
		else
			return
		end
	end

	activeMatchPhase = typed.phase

	if typed.phase == "Marks" then
		FeedbackController:Play("RaceOnYourMarks")
		showPhaseCallout("ON YOUR MARKS", Palette.TextPrimary, nil)
	elseif typed.phase == "Set" then
		FeedbackController:Play("RaceSet")
		showPhaseCallout("SET...", COLOR_GOLD, nil)
	elseif typed.phase == "Running" then
		lastSentMode = nil
		pendingModeToSend = nil
		optimisticMode = "Idle"
		gunFiredLocalClock = os.clock()
		FeedbackController:Play("RaceStartGun")
		showPhaseCallout("BANG!  GO!", Palette.GreenBright, 1.1)
	elseif typed.phase == "Finished" then
		lastSentMode = nil
		pendingModeToSend = nil
		optimisticMode = "Idle"
		FeedbackController:StopPeriodicCue("RaceTieUpPulse")
		showPhaseCallout("FINISH!", COLOR_GOLD, 1.2)
		if customFinishHandler ~= nil then
			customFinishHandler(typed)
		elseif typed.standings ~= nil then
			renderInterimFinishStandings(typed.eventType, typed.standings)
		end
	end
end

local function handleRaceSnapshot(payload: any)
	if type(payload) ~= "table" or payload.lobbyId ~= activeMatchId or typeof(payload.data) ~= "buffer" then
		return
	end

	local typed = payload :: RaceSnapshotPayload
	-- Abaikan paket UnreliableRemoteEvent yang terlambat / datang tidak berurutan
	if type(typed.seq) == "number" then
		if typed.seq <= lastSnapshotSeq then
			return
		end
		lastSnapshotSeq = typed.seq
	elseif type(typed.elapsedSec) == "number" then
		if typed.elapsedSec < lastSnapshotElapsedSec then
			return
		end
	end
	if type(typed.elapsedSec) == "number" then
		lastSnapshotElapsedSec = math.max(lastSnapshotElapsedSec, typed.elapsedSec)
	end

	local decodeOk, runnersOrErr = pcall(RaceSnapshotCodec.Decode, typed.data)
	if not decodeOk or type(runnersOrErr) ~= "table" then
		return
	end
	local runners = runnersOrErr :: { RunnerSnapshot }

	local now = os.clock()

	for _, snap in ipairs(runners) do
		local visual = runnersByLane[snap.lane]
		if visual ~= nil then
			visual.targetDist = math.max(visual.targetDist, snap.dist)
			visual.speed = snap.speed
			visual.mode = snap.mode
			visual.stamina = snap.stamina
			visual.momentum = snap.momentum
			visual.lactic = snap.lactic
			visual.tiedUp = snap.tiedUp
			if snap.finished then
				visual.finished = true
				visual.finishTimeSec = snap.finishTimeSec
			end
			visual.lastSnapshotClock = now

			-- Sinkronkan status lokal bila server menolak Sprint karena Tie-Up atau menjalankan AutoStart
			if snap.lane == localLane then
				if snap.mode ~= "Idle" then
					hasSentStartReaction = true
				end
				if snap.tiedUp then
					if pendingModeToSend == "Sprint" then
						pendingModeToSend = nil
					end
					if lastSentMode == "Sprint" or optimisticMode == "Sprint" then
						local forcedMode: ActiveRunMode = if snap.mode == "Slow" then "Slow" else "Run"
						lastSentMode = forcedMode
						optimisticMode = forcedMode
					end
				elseif snap.mode == optimisticMode then
					optimisticMode = snap.mode
				end
			end
		end
	end
end

local function updateResponsiveLobbyLayout()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	local camera = Workspace.CurrentCamera
	local viewport = if camera ~= nil then camera.ViewportSize else Vector2.new(1280, 720)
	-- Di layar < 1160px (640x360, 844x390, 1024x768), geser banner antrean ke bawah InfoCard HUD ATDC agar bebas tumpang tindih.
	if viewport.X < 1160 then
		local hudScale = math.clamp(math.min(viewport.X / 960, viewport.Y / 620), 0.62, 1)
		local yOffset = math.ceil(106 * hudScale) + 8
		guiRefs.lobbyCard.Position = UDim2.new(0.5, 0, 0, yOffset)
	else
		guiRefs.lobbyCard.Position = UDim2.new(0.5, 0, 0, 12)
	end
end

local function updateResponsiveRaceHudLayout()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local camera = Workspace.CurrentCamera
	local layerSize = guiRefs.raceLayer.AbsoluteSize
	local viewport = if layerSize.X > 0 and layerSize.Y > 0
		then layerSize
		elseif camera ~= nil then camera.ViewportSize
		else Vector2.new(1280, 720)

	if viewport.X < PORTRAIT_WIDTH_THRESHOLD_PX then
		-- Mode Portrait (< 410px, terverifikasi 360x640 & 375x667): susun vertikal bebas tumpang tindih
		guiRefs.topTelemetry.AnchorPoint = Vector2.new(0.5, 0)
		guiRefs.topTelemetry.Position = UDim2.new(0.5, 0, 0, 8)
		guiRefs.topTelemetry.Size = UDim2.new(0.94, 0, 0, 68)
		guiRefs.topTelemetryConstraint.MinSize = Vector2.new(280, 64)
		guiRefs.topTelemetryConstraint.MaxSize = Vector2.new(390, 74)

		guiRefs.calloutLabel.Position = UDim2.new(0.05, 0, 0, 82)
		guiRefs.calloutLabel.Size = UDim2.new(0.90, 0, 0, 36)

		guiRefs.tieUpBanner.AnchorPoint = Vector2.new(0.5, 0)
		guiRefs.tieUpBanner.Position = UDim2.new(0.5, 0, 0, 122)
		guiRefs.tieUpBanner.Size = UDim2.new(0.90, 0, 0, 32)
		guiRefs.tieUpBannerConstraint.MinSize = Vector2.new(240, 30)
		guiRefs.tieUpBannerConstraint.MaxSize = Vector2.new(380, 36)

		guiRefs.feedbackPill.AnchorPoint = Vector2.new(0.5, 0)
		guiRefs.feedbackPill.Position = UDim2.new(0.5, 0, 0, 160)
		guiRefs.feedbackPill.Size = UDim2.new(0.90, 0, 0, 32)
		guiRefs.feedbackPillConstraint.MinSize = Vector2.new(240, 30)
		guiRefs.feedbackPillConstraint.MaxSize = Vector2.new(380, 36)

		guiRefs.controlsPanel.AnchorPoint = Vector2.new(0.5, 1)
		guiRefs.controlsPanel.Position = UDim2.new(0.5, 0, 1, -10)
		guiRefs.controlsPanel.Size = UDim2.new(0.94, 0, 0, 132)
		guiRefs.controlsPanelConstraint.MinSize = Vector2.new(280, 124)
		guiRefs.controlsPanelConstraint.MaxSize = Vector2.new(390, 144)

		guiRefs.physCard.AnchorPoint = Vector2.new(0.5, 1)
		guiRefs.physCard.Position = UDim2.new(0.5, 0, 1, -150)
		guiRefs.physCard.Size = UDim2.new(0.94, 0, 0, 96)
		guiRefs.physCardConstraint.MinSize = Vector2.new(280, 92)
		guiRefs.physCardConstraint.MaxSize = Vector2.new(390, 108)
	else
		-- Mode Landscape / Layar Lebar (>= 410px)
		guiRefs.topTelemetry.AnchorPoint = Vector2.new(0.5, 0)
		guiRefs.topTelemetry.Position = UDim2.new(0.5, 0, 0, 6)
		guiRefs.topTelemetry.Size = UDim2.fromScale(0.74, 0.14)
		guiRefs.topTelemetryConstraint.MinSize = Vector2.new(280, 52)
		guiRefs.topTelemetryConstraint.MaxSize = Vector2.new(680, 82)

		guiRefs.calloutLabel.Position = UDim2.fromScale(0.12, 0.22)
		guiRefs.calloutLabel.Size = UDim2.fromScale(0.76, 0.10)

		guiRefs.tieUpBanner.AnchorPoint = Vector2.new(0.5, 0.5)
		guiRefs.tieUpBanner.Position = UDim2.fromScale(0.5, 0.26)
		guiRefs.tieUpBanner.Size = UDim2.fromScale(0.54, 0.085)
		guiRefs.tieUpBannerConstraint.MinSize = Vector2.new(220, 30)
		guiRefs.tieUpBannerConstraint.MaxSize = Vector2.new(460, 44)

		guiRefs.feedbackPill.AnchorPoint = Vector2.new(0.5, 0.5)
		guiRefs.feedbackPill.Position = UDim2.fromScale(0.5, 0.37)
		guiRefs.feedbackPill.Size = UDim2.fromScale(0.58, 0.075)
		guiRefs.feedbackPillConstraint.MinSize = Vector2.new(230, 30)
		guiRefs.feedbackPillConstraint.MaxSize = Vector2.new(540, 48)

		guiRefs.physCard.AnchorPoint = Vector2.new(0, 1)
		guiRefs.physCard.Position = UDim2.new(0.02, 0, 1, -8)
		guiRefs.physCard.Size = UDim2.fromScale(0.44, 0.28)
		guiRefs.physCardConstraint.MinSize = Vector2.new(175, 96)
		guiRefs.physCardConstraint.MaxSize = Vector2.new(400, 158)

		guiRefs.controlsPanel.AnchorPoint = Vector2.new(1, 1)
		guiRefs.controlsPanel.Position = UDim2.new(0.98, 0, 1, -8)
		guiRefs.controlsPanel.Size = UDim2.fromScale(0.48, 0.35)
		guiRefs.controlsPanelConstraint.MinSize = Vector2.new(215, 116)
		guiRefs.controlsPanelConstraint.MaxSize = Vector2.new(470, 194)
	end
end

local function updateResponsiveLayouts()
	updateResponsiveLobbyLayout()
	updateResponsiveRaceHudLayout()
end

local function bindViewportLayout()
	cameraViewportScope:Clean()
	updateResponsiveLayouts()
	local camera = Workspace.CurrentCamera
	if camera ~= nil then
		cameraViewportScope:Connect(camera:GetPropertyChangedSignal("ViewportSize"), updateResponsiveLayouts)
	end
	local guiRefs = refs
	if guiRefs ~= nil then
		cameraViewportScope:Connect(
			guiRefs.raceLayer:GetPropertyChangedSignal("AbsoluteSize"),
			updateResponsiveRaceHudLayout
		)
	end
end

local RunningMatchController = {
	Name = "RunningMatchController",
}

function RunningMatchController:IsInMatch(): boolean
	return activeMatchId ~= nil
end

function RunningMatchController:SetCustomFinishHandler(handler: CustomFinishHandler?)
	customFinishHandler = handler
end

function RunningMatchController:CloseRegistrationModal()
	closeRegModal()
end

function RunningMatchController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local guiRefs = buildGui()
	refs = guiRefs
	if customFinishHandler == nil then
		customFinishHandler = function(payload: MatchStateChangedPayload)
			PostMatchSummaryController:Show(payload)
		end
	end
	bindViewportLayout()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportLayout)

	guiRefs.regCloseBtn.Activated:Connect(function()
		if not isQueueRequestInFlight then
			closeRegModal()
		end
	end)

	guiRefs.regQueueBtn.Activated:Connect(function()
		local ctx = pendingRegContext
		if ctx ~= nil and ctx.eventType ~= nil then
			sendJoinQueueRequest(ctx.eventType, false)
		end
	end)

	guiRefs.regSoloBtn.Activated:Connect(function()
		local ctx = pendingRegContext
		if ctx ~= nil and ctx.eventType ~= nil then
			sendJoinQueueRequest(ctx.eventType, true)
		end
	end)

	guiRefs.lobbyStartNowBtn.Activated:Connect(function()
		if activeLobbyEvent ~= nil then
			sendJoinQueueRequest(activeLobbyEvent, true)
		end
	end)

	guiRefs.lobbyLeaveBtn.Activated:Connect(function()
		sendLeaveQueueRequest()
	end)

	Remotes.GetEvent("RaceLobbyUpdated").OnClientEvent:Connect(handleRaceLobbyUpdated)
	Remotes.GetEvent("MatchStateChanged").OnClientEvent:Connect(handleMatchStateChanged)
	Remotes.GetUnreliableEvent("RaceSnapshot").OnClientEvent:Connect(handleRaceSnapshot)

	localPlayer:GetAttributeChangedSignal("RaceFeedbackEvent"):Connect(handleRaceFeedbackAttribute)

	-- Pengaman sinkronisasi: saat server mengembalikan state ke EverydayATDC, bersihkan seluruh UI lomba/lobby
	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		local state = localPlayer:GetAttribute("ActivityState")
		if state ~= "InMatchLobby" and activeLobbyId ~= nil then
			hideLobbyBanner()
		end
		if state ~= "InRunningMatch" and activeMatchId ~= nil then
			teardownActiveMatchUi()
		end
	end)
end

function RunningMatchController:Start()
	if isStarted then
		return
	end
	isStarted = true

	InteractionController:RegisterHandler("RaceRegistration", openRegModal)
end

return RunningMatchController
