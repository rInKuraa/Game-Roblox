--!strict

-- Umpan balik progress bar pemulihan aktif di klien (SRS FR-COND-05 & Backlog M4.3):
-- menghubungkan interaksi kasur DormZone (DormRest), area stretching (GymRecovery),
-- klinik berbayar (MedicalPaid), dan ranjang subsidi gratis (MedicalFree) ke server ConditionService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local ConditionConfig = require(Shared.Config.ConditionConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)

local FeedbackController = require(script.Parent.FeedbackController)
local FoodCourtGuiController = require(script.Parent.FoodCourtGuiController)
local HudController = require(script.Parent.HudController)
local InteractionController = require(script.Parent.InteractionController)
local InventoryGuiController = require(script.Parent.InventoryGuiController)
local PostMatchSummaryController = require(script.Parent.PostMatchSummaryController)
local ProfileSyncController = require(script.Parent.ProfileSyncController)

type InteractionContext = InteractionController.InteractionContext
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type RecoveryActionType = PlayerProfileTypes.RecoveryActionType
type RequestRecoveryActionRequest = NetworkTypes.RequestRecoveryActionRequest
type RequestRecoveryActionResponse = NetworkTypes.RequestRecoveryActionResponse

type RecoveryVisualSpec = {
	title: string,
	completedTitle: string,
	badgeText: string,
	accent: Color3,
}

type RecoveryGuiRefs = {
	screenGui: ScreenGui,
	root: Frame,
	uiScale: UIScale,
	card: Frame,
	cardStroke: UIStroke,
	badge: Frame,
	badgeStroke: UIStroke,
	badgeLabel: TextLabel,
	titleLabel: TextLabel,
	timerLabel: TextLabel,
	effectsLabel: TextLabel,
	barFill: Frame,
	percentLabel: TextLabel,
	hintLabel: TextLabel,
}

local COLOR_PANEL = Color3.fromRGB(15, 23, 42)
local COLOR_PANEL_SOFT = Color3.fromRGB(30, 41, 59)
local COLOR_TEXT = Color3.fromRGB(241, 245, 249)
local COLOR_MUTED = Color3.fromRGB(148, 163, 184)
local COLOR_INDIGO = Color3.fromRGB(129, 140, 248)
local COLOR_TEAL = Color3.fromRGB(45, 212, 191)
local COLOR_CYAN = Color3.fromRGB(56, 189, 248)
local COLOR_GREEN = Color3.fromRGB(34, 197, 94)

local ACTION_VISUALS: { [string]: RecoveryVisualSpec } = table.freeze({
	DormRest = table.freeze({
		title = "Istirahat di Asrama ATDC",
		completedTitle = "Dorm Rest Selesai",
		badgeText = "DORM REST",
		accent = COLOR_INDIGO,
	}),
	GymRecovery = table.freeze({
		title = "Peregangan Gym Recovery",
		completedTitle = "Gym Recovery Selesai",
		badgeText = "STRETCHING",
		accent = COLOR_TEAL,
	}),
	MedicalPaid = table.freeze({
		title = "Perawatan Cepat Klinik Medis",
		completedTitle = "Perawatan Cepat Selesai",
		badgeText = "KLINIK · $60",
		accent = COLOR_CYAN,
	}),
	MedicalFree = table.freeze({
		title = "Perawatan Subsidi ATDC",
		completedTitle = "Perawatan Subsidi Selesai",
		badgeText = "SUBSIDI GRATIS",
		accent = COLOR_GREEN,
	}),
})

local ERROR_MESSAGES: { [string]: string } = table.freeze({
	InvalidAction = "Aksi pemulihan tidak dikenali.",
	AlreadyInRecovery = "Sesi pemulihan sedang berlangsung.",
	InvalidState = "Pemulihan hanya bisa dimulai saat eksplorasi ATDC.",
	TooFar = "Anda terlalu jauh dari fasilitas pemulihan. Mendekatlah kembali.",
	NoCharacter = "Karakter belum siap untuk melakukan pemulihan.",
	UnknownAnchor = "Fasilitas pemulihan tidak ditemukan.",
	ProfileNotReady = "Profil atlet belum selesai dimuat.",
	AlreadyRested = "Energy Anda masih penuh dan kelelahan sangat rendah. Belum perlu tidur di asrama.",
	NoRecoveryNeeded = "Kelelahan dan risiko cedera Anda sudah sangat rendah. Belum perlu stretching Gym Recovery.",
	RecoveryOnCooldown = "Fasilitas pemulihan ini sedang dalam jeda cooldown. Tunggu sebentar sebelum menggunakannya lagi.",
	NoInjuryToTreat = "Tidak ada cedera atau risiko cedera aktif untuk dirawat.",
	NoTreatmentNeeded = "Kondisi Anda sudah bebas cedera, risiko cedera, dan kelelahan.",
	InsufficientCash = "Saldo Cash tidak cukup ($60 Cash). Gunakan Ranjang Subsidi Gratis (0 Cash) di sebelah!",
	RateLimited = "Terlalu cepat. Tunggu sebentar sebelum mencoba lagi.",
	InvalidPayload = "Permintaan pemulihan tidak valid.",
})

local CANCEL_REASON_MESSAGES: { [string]: string } = table.freeze({
	TooFar = "Anda menjauh dari area pemulihan.",
	NoCharacter = "Karakter tidak aktif saat pemulihan berlangsung.",
	StateChanged = "Status aktivitas berubah sebelum pemulihan selesai.",
	Interrupted = "Sesi pemulihan terhenti sebelum selesai.",
	Cancelled = "Sesi pemulihan dibatalkan.",
})

local localPlayer = Players.LocalPlayer

local refs: RecoveryGuiRefs? = nil
local cameraViewportConn: RBXScriptConnection? = nil
local isRequestInFlight = false
local isChannelVisible = false
local activeActionType: RecoveryActionType? = nil
local activeDurationSec = 0
local activeStartServerTime = 0
local lastProcessedResult = ""
local isInitialized = false
local isStarted = false

local function addCorner(instance: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = instance
end

local function addStroke(instance: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = instance
	return stroke
end

local function newFrame(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	color: Color3,
	transparency: number
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function addTextSizeConstraint(instance: GuiObject, minSize: number, maxSize: number)
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = instance
end

local function newLabel(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	textSize: number,
	color: Color3,
	font: Enum.Font,
	alignment: Enum.TextXAlignment
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Text = text
	label.TextSize = textSize
	label.TextScaled = true
	label.TextColor3 = color
	label.Font = font
	label.TextXAlignment = alignment
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = parent
	addTextSizeConstraint(label, math.max(9, textSize - 4), textSize)
	return label
end

local function computeScale(viewport: Vector2): number
	return math.clamp(math.min(viewport.X / 960, viewport.Y / 620), 0.62, 1)
end

local function applyViewportScale(guiRefs: RecoveryGuiRefs)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local scale = computeScale(camera.ViewportSize)
	guiRefs.uiScale.Scale = scale
	guiRefs.root.Size = UDim2.fromScale(1 / scale, 1 / scale)
end

local function formatEffectsSummary(actionType: RecoveryActionType): string
	local config = ConditionConfig.RecoveryActions[actionType]
	if config == nil then
		return ""
	end

	local parts: { string } = {}
	if config.energyDelta ~= 0 then
		table.insert(parts, string.format("%+d Energy", config.energyDelta))
	end
	if config.fatigueDelta ~= 0 then
		table.insert(parts, string.format("%+d Fatigue", config.fatigueDelta))
	end
	if config.injuryRiskDelta ~= 0 then
		table.insert(parts, string.format("%+d InjuryRisk", config.injuryRiskDelta))
	end
	if config.fitnessDelta ~= 0 then
		table.insert(parts, string.format("%+.1f Fitness", config.fitnessDelta))
	end
	if config.clearInjury then
		table.insert(parts, "Sembuhkan Cedera")
	end
	if config.resetInjuryRisk then
		table.insert(parts, "InjuryRisk = 0")
	end
	if config.clockAdvanceSec > 0 then
		local hours = math.floor(config.clockAdvanceSec / 3600 + 0.5)
		table.insert(parts, string.format("+%d Jam Karakter", hours))
	end

	return table.concat(parts, "  ·  ")
end

local function buildGui(): RecoveryGuiRefs
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("RecoveryProgressGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "RecoveryProgressGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 12

	local root = newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = root

	-- Posisi tepat di atas ConditionCluster & AlertStrip agar tidak bertumpuk di PC maupun Mobile
	local card =
		newFrame(root, "RecoveryCard", UDim2.fromOffset(396, 114), UDim2.new(0.5, 0, 1, -162), COLOR_PANEL, 0.06)
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Visible = false
	addCorner(card, 12)
	local cardStroke = addStroke(card, COLOR_CYAN, 1.5, 0.25)

	local badge = newFrame(card, "ActionBadge", UDim2.fromOffset(118, 22), UDim2.fromOffset(14, 10), COLOR_CYAN, 0.8)
	addCorner(badge, 11)
	local badgeStroke = addStroke(badge, COLOR_CYAN, 1, 0.25)
	local badgeLabel = newLabel(
		badge,
		"BadgeLabel",
		"PEMULIHAN",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		COLOR_CYAN,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)

	local timerLabel = newLabel(
		card,
		"TimerLabel",
		"0.0s",
		UDim2.fromOffset(80, 22),
		UDim2.new(1, -94, 0, 10),
		14,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Right
	)

	local titleLabel = newLabel(
		card,
		"TitleLabel",
		"Memulihkan Kondisi...",
		UDim2.new(1, -28, 0, 22),
		UDim2.fromOffset(14, 34),
		15,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)

	local effectsLabel = newLabel(
		card,
		"EffectsLabel",
		"",
		UDim2.new(1, -28, 0, 16),
		UDim2.fromOffset(14, 55),
		11,
		COLOR_MUTED,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left
	)
	effectsLabel.TextTruncate = Enum.TextTruncate.AtEnd

	local barBackground =
		newFrame(card, "BarBackground", UDim2.new(1, -76, 0, 12), UDim2.fromOffset(14, 77), COLOR_PANEL_SOFT, 0)
	addCorner(barBackground, 6)
	local barFill = newFrame(barBackground, "BarFill", UDim2.fromScale(0, 1), UDim2.fromOffset(0, 0), COLOR_CYAN, 0)
	addCorner(barFill, 6)

	local percentLabel = newLabel(
		card,
		"PercentLabel",
		"0%",
		UDim2.fromOffset(48, 16),
		UDim2.new(1, -60, 0, 75),
		12,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right
	)

	local hintLabel = newLabel(
		card,
		"HintLabel",
		"Tetap di dekat fasilitas ini — menjauh untuk membatalkan.",
		UDim2.new(1, -28, 0, 14),
		UDim2.fromOffset(14, 94),
		10,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)

	screenGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		uiScale = uiScale,
		card = card,
		cardStroke = cardStroke,
		badge = badge,
		badgeStroke = badgeStroke,
		badgeLabel = badgeLabel,
		titleLabel = titleLabel,
		timerLabel = timerLabel,
		effectsLabel = effectsLabel,
		barFill = barFill,
		percentLabel = percentLabel,
		hintLabel = hintLabel,
	}
end

local function hideOverlay()
	isChannelVisible = false
	activeActionType = nil
	activeDurationSec = 0
	activeStartServerTime = 0

	local guiRefs = refs
	if guiRefs ~= nil then
		guiRefs.card.Visible = false
	end
end

local function showOverlay(actionType: RecoveryActionType, durationSec: number, startServerTime: number)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	HudController:CloseProfileDrawer()
	FoodCourtGuiController:Close()
	InventoryGuiController:Close()
	PostMatchSummaryController:Close()

	local visual = ACTION_VISUALS[actionType]
	local accent = if visual ~= nil then visual.accent else COLOR_CYAN

	activeActionType = actionType
	activeDurationSec = math.max(0.1, durationSec)
	activeStartServerTime = startServerTime
	isChannelVisible = true

	guiRefs.cardStroke.Color = accent
	guiRefs.badge.BackgroundColor3 = accent
	guiRefs.badgeStroke.Color = accent
	guiRefs.badgeLabel.TextColor3 = accent
	guiRefs.badgeLabel.Text = if visual ~= nil then visual.badgeText else string.upper(actionType)
	guiRefs.titleLabel.Text = if visual ~= nil then visual.title else actionType
	guiRefs.effectsLabel.Text = formatEffectsSummary(actionType)
	guiRefs.barFill.BackgroundColor3 = accent
	guiRefs.barFill.Size = UDim2.fromScale(0, 1)
	guiRefs.percentLabel.Text = "0%"
	guiRefs.timerLabel.Text = string.format("%.1fs", activeDurationSec)
	guiRefs.card.Visible = true
end

local function syncOverlayFromAttributes()
	local rawAction = localPlayer:GetAttribute("RecoveryActionType")
	local rawDuration = localPlayer:GetAttribute("RecoveryDurationSec")
	local rawStart = localPlayer:GetAttribute("RecoveryStartServerTime")

	if
		type(rawAction) == "string"
		and ACTION_VISUALS[rawAction] ~= nil
		and type(rawDuration) == "number"
		and type(rawStart) == "number"
	then
		HudController:CloseProfileDrawer()
		FoodCourtGuiController:Close()
		InventoryGuiController:Close()
		PostMatchSummaryController:Close()
		showOverlay(rawAction :: RecoveryActionType, rawDuration, rawStart)
	elseif isChannelVisible then
		hideOverlay()
	end
end

local function handleRecoveryResultAttribute()
	local rawResult = localPlayer:GetAttribute("RecoveryResult")
	if type(rawResult) ~= "string" or rawResult == "" or rawResult == lastProcessedResult then
		return
	end
	lastProcessedResult = rawResult

	local segments = string.split(rawResult, ":")
	local status = segments[1]
	local actionName = segments[2]

	if status == "Completed" and actionName ~= nil and ACTION_VISUALS[actionName] ~= nil then
		local actionType = actionName :: RecoveryActionType
		local visual = ACTION_VISUALS[actionType]
		hideOverlay()
		FeedbackController:Play("RecoveryComplete")
		HudController:ShowNotification(visual.completedTitle, formatEffectsSummary(actionType), "Success")
	elseif status == "Cancelled" then
		local reasonKey = segments[3] or "Cancelled"
		hideOverlay()
		local baseMessage = CANCEL_REASON_MESSAGES[reasonKey] or "Sesi pemulihan dibatalkan."
		if actionName == "MedicalPaid" then
			local cost = ConditionConfig.RecoveryActions.MedicalPaid.costCash
			baseMessage = string.format("%s Biaya $%d Cash dikembalikan.", baseMessage, cost)
		end
		HudController:ShowNotification("Pemulihan Dibatalkan", baseMessage, "Warning")
	end
end

local function updateProgressFrame()
	if not isChannelVisible then
		return
	end

	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local elapsed = math.max(0, Workspace:GetServerTimeNow() - activeStartServerTime)
	local ratio = math.clamp(elapsed / activeDurationSec, 0, 1)
	local remaining = math.max(0, activeDurationSec - elapsed)

	guiRefs.barFill.Size = UDim2.fromScale(ratio, 1)
	guiRefs.percentLabel.Text = string.format("%d%%", math.floor(ratio * 100 + 0.5))
	guiRefs.timerLabel.Text = string.format("%.1fs", remaining)
end

local function invokeRemoteSafe(remoteName: Remotes.RemoteFunctionName, payload: any): (boolean, any)
	return pcall(function()
		local remoteFn = Remotes.GetFunction(remoteName)
		return remoteFn:InvokeServer(payload)
	end)
end

local function handleRecoveryInteraction(context: InteractionContext)
	local actionType = context.recoveryActionType
	if actionType == nil then
		return
	end
	if isRequestInFlight or isChannelVisible then
		HudController:ShowNotification("Pemulihan Aktif", ERROR_MESSAGES.AlreadyInRecovery, "Info")
		return
	end

	local actionConfig = ConditionConfig.RecoveryActions[actionType]
	if actionConfig == nil then
		return
	end

	-- Pratinjau cepat klien untuk UX lebih ramah (validasi penuh tetap dilakukan di server)
	local profile: PlayerProfile? = ProfileSyncController:GetProfile()
	if profile ~= nil then
		local cond = profile.condition
		if actionType == "DormRest" then
			local energyLimit = actionConfig.energyBelowThreshold or 95
			local fatigueMin = actionConfig.fatigueAboveThreshold or 5
			if cond.energy >= energyLimit and cond.fatigue <= fatigueMin then
				HudController:ShowNotification("Sudah Cukup Istirahat", ERROR_MESSAGES.AlreadyRested, "Info")
				return
			end
		elseif actionType == "GymRecovery" then
			local fatigueMin = actionConfig.fatigueAboveThreshold or 5
			local needsRiskRecovery = actionConfig.requiresInjuryRiskAboveZero == true and cond.injuryRisk > 0
			if cond.fatigue <= fatigueMin and not needsRiskRecovery then
				HudController:ShowNotification("Pemulihan Belum Diperlukan", ERROR_MESSAGES.NoRecoveryNeeded, "Info")
				return
			end
		elseif actionType == "MedicalFree" and cond.activeInjury == nil and cond.injuryRisk <= 0 then
			HudController:ShowNotification("Tidak Perlu Perawatan", ERROR_MESSAGES.NoInjuryToTreat, "Info")
			return
		elseif actionType == "MedicalPaid" then
			if cond.activeInjury == nil and cond.injuryRisk <= 0 and cond.fatigue <= 0 then
				HudController:ShowNotification("Kondisi Prima", ERROR_MESSAGES.NoTreatmentNeeded, "Info")
				return
			end
			if profile.wallet.cash < actionConfig.costCash then
				HudController:ShowNotification("Saldo Tidak Cukup", ERROR_MESSAGES.InsufficientCash, "Warning")
				return
			end
		end
	end

	if actionConfig.cooldownSec > 0 then
		local rawCooldownUntil = localPlayer:GetAttribute("RecoveryCooldownUntil_" .. actionType)
		if type(rawCooldownUntil) == "number" then
			local remainingSec = math.ceil(rawCooldownUntil - Workspace:GetServerTimeNow())
			if remainingSec > 0 then
				local visual = ACTION_VISUALS[actionType]
				local facilityLabel = if visual ~= nil then visual.title else actionType
				HudController:ShowNotification(
					"Pemulihan Cooldown",
					string.format("%s sedang cooldown. Coba lagi dalam %d detik.", facilityLabel, remainingSec),
					"Info"
				)
				return
			end
		end
	end

	PostMatchSummaryController:Close()
	isRequestInFlight = true

	task.spawn(function()
		local payload: RequestRecoveryActionRequest = {
			actionType = actionType,
		}
		local ok, rawResponse = invokeRemoteSafe("RequestRecoveryAction", payload)

		isRequestInFlight = false

		if not ok or type(rawResponse) ~= "table" then
			HudController:ShowNotification(
				"Gagal Memulai Pemulihan",
				"Terjadi gangguan komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: RequestRecoveryActionResponse
		if not response.ok then
			local reasonKey = response.reason or "Unknown"
			local friendly = ERROR_MESSAGES[reasonKey] or "Pemulihan tidak dapat dimulai saat ini."
			if reasonKey == "RecoveryOnCooldown" then
				local rawCooldownUntil = localPlayer:GetAttribute("RecoveryCooldownUntil_" .. actionType)
				if type(rawCooldownUntil) == "number" then
					local remainingSec = math.ceil(rawCooldownUntil - Workspace:GetServerTimeNow())
					if remainingSec > 0 then
						friendly = string.format(
							"Fasilitas pemulihan ini sedang cooldown. Coba lagi dalam %d detik.",
							remainingSec
						)
					end
				end
			end
			local tone: HudController.NotificationTone = if reasonKey == "NoInjuryToTreat"
					or reasonKey == "NoTreatmentNeeded"
					or reasonKey == "AlreadyRested"
					or reasonKey == "NoRecoveryNeeded"
					or reasonKey == "RecoveryOnCooldown"
				then "Info"
				else "Warning"
			HudController:ShowNotification("Pemulihan Tidak Tersedia", friendly, tone)
			return
		end

		HudController:CloseProfileDrawer()
		FoodCourtGuiController:Close()
		InventoryGuiController:Close()
		PostMatchSummaryController:Close()

		if actionConfig.costCash > 0 then
			FeedbackController:Play("CashTransaction")
		end

		-- Tampilkan progress bar segera dengan timestamp server (atau sinkron ulang begitu attribute tiba)
		if not isChannelVisible then
			local rawStart = localPlayer:GetAttribute("RecoveryStartServerTime")
			local startServerTime = if type(rawStart) == "number" then rawStart else Workspace:GetServerTimeNow()
			local durationSec = response.durationSec or actionConfig.durationSec
			showOverlay(actionType, durationSec, startServerTime)
		end
	end)
end

local RecoveryGuiController = {
	Name = "RecoveryGuiController",
}

function RecoveryGuiController:IsRecovering(): boolean
	return isChannelVisible
end

function RecoveryGuiController:GetActiveActionType(): RecoveryActionType?
	return activeActionType
end

function RecoveryGuiController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local guiRefs = buildGui()
	refs = guiRefs

	local function bindCameraScale()
		if cameraViewportConn ~= nil then
			cameraViewportConn:Disconnect()
			cameraViewportConn = nil
		end
		applyViewportScale(guiRefs)
		local camera = Workspace.CurrentCamera
		if camera ~= nil then
			cameraViewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				applyViewportScale(guiRefs)
			end)
		end
	end
	bindCameraScale()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCameraScale)

	for _, attrName in { "RecoveryActionType", "RecoveryDurationSec", "RecoveryStartServerTime" } do
		localPlayer:GetAttributeChangedSignal(attrName):Connect(syncOverlayFromAttributes)
	end

	localPlayer:GetAttributeChangedSignal("RecoveryResult"):Connect(handleRecoveryResultAttribute)

	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		local state = localPlayer:GetAttribute("ActivityState")
		if state ~= "InRecovery" and isChannelVisible then
			hideOverlay()
		end
	end)
end

function RecoveryGuiController:Start()
	if isStarted then
		return
	end
	isStarted = true

	InteractionController:RegisterHandler("Recovery", handleRecoveryInteraction)
	syncOverlayFromAttributes()

	RunService.RenderStepped:Connect(updateProgressFrame)
end

return RecoveryGuiController
