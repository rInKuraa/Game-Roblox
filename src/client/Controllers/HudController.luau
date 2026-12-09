--!strict

-- HUD eksplorasi ATDC: CharacterClock, Cash, OverallRating/CareerStage, bar Energy/Fatigue/Hunger,
-- badge ConditionTier, panel Profil & Atribut, serta toast notifikasi. Responsif PC & Mobile.
-- Tata letak sengaja menghindari pojok kiri-bawah & kanan-bawah (area thumbstick & tombol lompat Mobile).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local ConditionConfig = require(Shared.Config.ConditionConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local TimeConfig = require(Shared.Config.TimeConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)

local ProfileSyncController = require(script.Parent.ProfileSyncController)

type CleanupScope = CleanupUtil.CleanupScope
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ConditionTier = PlayerProfileTypes.ConditionTier

export type NotificationTone = "Info" | "Success" | "Warning" | "Error"

type AttributeRow = {
	value: TextLabel,
	fill: Frame,
}

type HudRefs = {
	screenGui: ScreenGui,
	root: Frame,
	uiScale: UIScale,
	dayLabel: TextLabel,
	clockLabel: TextLabel,
	statusChip: Frame,
	statusLabel: TextLabel,
	ovrLabel: TextLabel,
	cashLabel: TextLabel,
	tierBadge: Frame,
	tierLabel: TextLabel,
	tierModLabel: TextLabel,
	energyFill: Frame,
	energyValue: TextLabel,
	fatigueFill: Frame,
	fatigueValue: TextLabel,
	hungerFill: Frame,
	hungerValue: TextLabel,
	alertStrip: Frame,
	alertLabel: TextLabel,
	toastGui: ScreenGui,
	toastRoot: Frame,
	toastUiScale: UIScale,
	toastFrame: Frame,
	toastAccent: Frame,
	toastTitle: TextLabel,
	toastMessage: TextLabel,
	drawer: Frame,
	generalValues: { [string]: TextLabel },
	mainRows: { [string]: AttributeRow },
	runningRows: { [string]: AttributeRow },
}

type TierStyle = {
	label: string,
	color: Color3,
}

local COLOR_PANEL = Color3.fromRGB(15, 23, 42)
local COLOR_PANEL_SOFT = Color3.fromRGB(30, 41, 59)
local COLOR_TEXT = Color3.fromRGB(241, 245, 249)
local COLOR_MUTED = Color3.fromRGB(148, 163, 184)
local COLOR_ACCENT = Color3.fromRGB(56, 189, 248)
local COLOR_GREEN = Color3.fromRGB(34, 197, 94)
local COLOR_AMBER = Color3.fromRGB(251, 191, 36)
local COLOR_ORANGE = Color3.fromRGB(251, 146, 60)
local COLOR_RED = Color3.fromRGB(239, 68, 68)
local COLOR_CYAN = Color3.fromRGB(34, 211, 238)

local TIER_STYLES: { [string]: TierStyle } = table.freeze({
	SangatBaik = table.freeze({ label = "SANGAT BAIK", color = Color3.fromRGB(34, 197, 94) }),
	CukupBaik = table.freeze({ label = "CUKUP BAIK", color = Color3.fromRGB(56, 189, 248) }),
	Lelah = table.freeze({ label = "LELAH", color = Color3.fromRGB(250, 204, 21) }),
	SangatLelah = table.freeze({ label = "SANGAT LELAH", color = Color3.fromRGB(249, 115, 22) }),
	Cedera = table.freeze({ label = "CEDERA", color = Color3.fromRGB(239, 68, 68) }),
})

local TONE_COLORS: { [string]: Color3 } = table.freeze({
	Info = COLOR_ACCENT,
	Success = COLOR_GREEN,
	Warning = COLOR_AMBER,
	Error = COLOR_RED,
})

local PAUSE_LABELS: { [string]: string } = table.freeze({
	InTrainingMiniGame = "JEDA · LATIHAN",
	InMatchLobby = "JEDA · LOMBA",
	InRunningMatch = "JEDA · LOMBA",
	InRecovery = "JEDA · PEMULIHAN",
})

local TOAST_DISPLAY_ORDER = 40
local TOAST_DURATION_SEC = 4.5
local TOAST_SHOWN_Y_WIDE = 10
local TOAST_SHOWN_Y_COMPACT = 112
local TOAST_HIDDEN_POSITION = UDim2.new(0.5, 0, 0, -90)
local CLOCK_RENDER_INTERVAL_SEC = 0.2
local BAR_WIDTH_PIXELS = 224

local localPlayer = Players.LocalPlayer

local hudScope: CleanupScope = CleanupUtil.New()
local cameraViewportScope: CleanupScope = CleanupUtil.New()
local refs: HudRefs? = nil
local inventoryHandler: (() -> ())? = nil
local lastProfile: PlayerProfile? = nil
local currentToastShownY = TOAST_SHOWN_Y_WIDE
local hasClockBase = false
local clockBaseSec = 0
local clockBaseDays = 0
local clockBaseTime = 0
local toastToken = 0
local isInitialized = false
local isStarted = false

-- ---------------------------------------------------------------------------
-- Helper pembuat UI
-- ---------------------------------------------------------------------------

local function addCorner(instance: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = instance
end

local function addStroke(instance: Instance, color: Color3, thickness: number, transparency: number)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = instance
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

local function newButton(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	color: Color3
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Size = size
	button.Position = position
	button.BackgroundColor3 = color
	button.BackgroundTransparency = 0.1
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Text = text
	button.TextColor3 = COLOR_TEXT
	button.TextSize = 15
	button.TextScaled = true
	button.Font = Enum.Font.GothamBold
	button.Parent = parent
	addCorner(button, 8)
	addStroke(button, COLOR_ACCENT, 1, 0.55)
	addTextSizeConstraint(button, 11, 16)
	return button
end

local function newBar(parent: Instance, name: string, y: number, title: string): (Frame, TextLabel)
	newLabel(
		parent,
		name .. "Title",
		title,
		UDim2.fromOffset(70, 18),
		UDim2.fromOffset(0, y),
		12,
		COLOR_MUTED,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left
	)
	local background = newFrame(
		parent,
		name .. "Background",
		UDim2.fromOffset(BAR_WIDTH_PIXELS, 10),
		UDim2.fromOffset(76, y + 4),
		COLOR_PANEL_SOFT,
		0
	)
	addCorner(background, 5)
	local fill = newFrame(background, name .. "Fill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_GREEN, 0)
	addCorner(fill, 5)
	local valueLabel = newLabel(
		parent,
		name .. "Value",
		"100",
		UDim2.fromOffset(50, 18),
		UDim2.fromOffset(304, y),
		13,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right
	)
	return fill, valueLabel
end

local function createSectionHeader(parent: Instance, order: number, text: string)
	local label = newLabel(
		parent,
		"Section_" .. order,
		text,
		UDim2.new(1, 0, 0, 24),
		UDim2.fromOffset(0, 0),
		13,
		COLOR_ACCENT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)
	label.LayoutOrder = order
end

local function createInfoRow(parent: Instance, order: number, title: string): TextLabel
	local row = newFrame(parent, "Info_" .. title, UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)
	row.LayoutOrder = order
	newLabel(
		row,
		"Title",
		title,
		UDim2.fromScale(0.5, 1),
		UDim2.fromOffset(0, 0),
		14,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)
	return newLabel(
		row,
		"Value",
		"-",
		UDim2.fromScale(0.5, 1),
		UDim2.fromScale(0.5, 0),
		14,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right
	)
end

local function createAttributeRow(parent: Instance, order: number, title: string, accent: Color3): AttributeRow
	local row = newFrame(parent, "Attr_" .. title, UDim2.new(1, 0, 0, 38), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)
	row.LayoutOrder = order
	newLabel(
		row,
		"Title",
		title,
		UDim2.new(0.45, 0, 0, 20),
		UDim2.fromOffset(0, 0),
		14,
		COLOR_TEXT,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)
	local value = newLabel(
		row,
		"Value",
		"0.00",
		UDim2.new(0.55, 0, 0, 20),
		UDim2.fromScale(0.45, 0),
		14,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right
	)
	local background =
		newFrame(row, "BarBackground", UDim2.new(1, 0, 0, 8), UDim2.fromOffset(0, 24), COLOR_PANEL_SOFT, 0)
	addCorner(background, 4)
	local fill = newFrame(background, "BarFill", UDim2.fromScale(0, 1), UDim2.fromOffset(0, 0), accent, 0)
	addCorner(fill, 4)
	return { value = value, fill = fill }
end

-- ---------------------------------------------------------------------------
-- Pembangunan HUD
-- ---------------------------------------------------------------------------

local function computeHudScale(viewport: Vector2): number
	return math.clamp(math.min(viewport.X / 960, viewport.Y / 620), 0.62, 1)
end

local function applyViewportScale(hud: HudRefs)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local viewport = camera.ViewportSize
	local scale = computeHudScale(viewport)
	hud.uiScale.Scale = scale
	hud.root.Size = UDim2.fromScale(1 / scale, 1 / scale)
	hud.toastUiScale.Scale = scale
	hud.toastRoot.Size = UDim2.fromScale(1 / scale, 1 / scale)
	local effectiveWidth = viewport.X / scale
	currentToastShownY = if effectiveWidth < 940 then TOAST_SHOWN_Y_COMPACT else TOAST_SHOWN_Y_WIDE
	if hud.toastFrame.Visible then
		hud.toastFrame.Position = UDim2.new(0.5, 0, 0, currentToastShownY)
	end
end

local function buildDrawer(
	screenGui: ScreenGui,
	onClose: () -> ()
): (Frame, { [string]: TextLabel }, { [string]: AttributeRow }, { [string]: AttributeRow })
	local drawer =
		newFrame(screenGui, "ProfileDrawer", UDim2.fromScale(0.88, 0.90), UDim2.fromScale(0.5, 0.5), COLOR_PANEL, 0.04)
	drawer.AnchorPoint = Vector2.new(0.5, 0.5)
	drawer.Visible = false
	drawer.ZIndex = 20
	local drawerSizeConstraint = Instance.new("UISizeConstraint")
	drawerSizeConstraint.MinSize = Vector2.new(280, 220)
	drawerSizeConstraint.MaxSize = Vector2.new(460, 420)
	drawerSizeConstraint.Parent = drawer
	addCorner(drawer, 14)
	addStroke(drawer, COLOR_ACCENT, 1.5, 0.35)

	newLabel(
		drawer,
		"Title",
		"PROFIL ATLET",
		UDim2.new(1, -84, 0, 44),
		UDim2.fromOffset(16, 6),
		20,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)

	local closeButton = newButton(
		drawer,
		"CloseButton",
		"X",
		UDim2.fromOffset(48, 44),
		UDim2.new(1, -56, 0, 6),
		Color3.fromRGB(127, 29, 29)
	)
	closeButton.Activated:Connect(onClose)

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Content"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Position = UDim2.fromOffset(16, 56)
	scroller.Size = UDim2.new(1, -32, 1, -68)
	scroller.CanvasSize = UDim2.fromOffset(0, 0)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ScrollBarThickness = 4
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.Parent = drawer

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = scroller

	local scrollerPadding = Instance.new("UIPadding")
	scrollerPadding.PaddingRight = UDim.new(0, 14)
	scrollerPadding.Parent = scroller

	local generalValues: { [string]: TextLabel } = {}
	local mainRows: { [string]: AttributeRow } = {}
	local runningRows: { [string]: AttributeRow } = {}

	local order = 1
	createSectionHeader(scroller, order, "RINGKASAN KARIER")
	for _, key in { "Tahap", "OverallRating", "Usia", "Hari Karier", "Fitness", "Injury Risk", "PB 100m", "PB 400m" } do
		order += 1
		generalValues[key] = createInfoRow(scroller, order, key)
	end

	order += 1
	createSectionHeader(scroller, order, "ATRIBUT UTAMA")
	for _, attributeId in AttributeConfig.MainAttributesOrder do
		order += 1
		mainRows[attributeId] = createAttributeRow(scroller, order, attributeId, COLOR_ACCENT)
	end

	order += 1
	createSectionHeader(scroller, order, "ATRIBUT LARI · AthleticPotential")
	for _, attributeId in AttributeConfig.RunningAttributesOrder do
		order += 1
		runningRows[attributeId] = createAttributeRow(scroller, order, attributeId, COLOR_ORANGE)
	end

	return drawer, generalValues, mainRows, runningRows
end

local function buildHud(onToggleProfile: () -> (), onInventory: () -> ()): HudRefs
	hudScope:Clean()
	cameraViewportScope:Clean()

	local playerGui = localPlayer:WaitForChild("PlayerGui")

	local existing = playerGui:FindFirstChild("ATDCExplorationHud")
	if existing ~= nil then
		existing:Destroy()
	end
	local existingToastGui = playerGui:FindFirstChild("ToastGui")
	if existingToastGui ~= nil then
		existingToastGui:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ATDCExplorationHud"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 5
	hudScope:AddInstance(screenGui)

	local root = newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = root

	-- Kartu info kiri-atas
	local infoCard = newFrame(root, "InfoCard", UDim2.fromOffset(280, 96), UDim2.fromOffset(12, 10), COLOR_PANEL, 0.12)
	addCorner(infoCard, 12)
	addStroke(infoCard, COLOR_ACCENT, 1.2, 0.5)

	local dayLabel = newLabel(
		infoCard,
		"DayLabel",
		"HARI 1",
		UDim2.fromOffset(130, 16),
		UDim2.fromOffset(14, 8),
		12,
		COLOR_MUTED,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left
	)
	local clockLabel = newLabel(
		infoCard,
		"ClockLabel",
		"07:00",
		UDim2.fromOffset(130, 36),
		UDim2.fromOffset(14, 22),
		32,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)
	local statusChip =
		newFrame(infoCard, "StatusChip", UDim2.fromOffset(122, 24), UDim2.fromOffset(146, 14), COLOR_GREEN, 0.78)
	addCorner(statusChip, 12)
	addStroke(statusChip, COLOR_GREEN, 1, 0.3)
	local statusLabel = newLabel(
		statusChip,
		"StatusLabel",
		"AKTIF · 48x",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		12,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center
	)
	local ovrLabel = newLabel(
		infoCard,
		"OvrLabel",
		"OVR 1 · Amateur",
		UDim2.fromOffset(136, 22),
		UDim2.fromOffset(14, 64),
		14,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left
	)
	local cashPill =
		newFrame(infoCard, "CashPill", UDim2.fromOffset(122, 26), UDim2.fromOffset(146, 62), COLOR_AMBER, 0.8)
	addCorner(cashPill, 13)
	addStroke(cashPill, COLOR_AMBER, 1, 0.3)
	local cashLabel = newLabel(
		cashPill,
		"CashLabel",
		"$0 Cash",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		14,
		COLOR_AMBER,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)

	-- Aksi cepat kanan-atas (tinggi nyaman untuk jempol Mobile meski diskalakan)
	local actions = newFrame(root, "QuickActions", UDim2.fromOffset(252, 56), UDim2.new(1, -12, 0, 10), COLOR_PANEL, 1)
	actions.AnchorPoint = Vector2.new(1, 0)
	local profileButton =
		newButton(actions, "ProfileButton", "Profil", UDim2.fromOffset(120, 56), UDim2.fromOffset(0, 0), COLOR_PANEL)
	profileButton.Activated:Connect(onToggleProfile)
	local inventoryButton = newButton(
		actions,
		"InventoryButton",
		"Inventory",
		UDim2.fromOffset(120, 56),
		UDim2.fromOffset(132, 0),
		COLOR_PANEL
	)
	inventoryButton.Activated:Connect(onInventory)

	-- Klaster kondisi bawah-tengah
	local cluster =
		newFrame(root, "ConditionCluster", UDim2.fromOffset(380, 108), UDim2.new(0.5, 0, 1, -12), COLOR_PANEL, 0.12)
	cluster.AnchorPoint = Vector2.new(0.5, 1)
	addCorner(cluster, 12)
	addStroke(cluster, COLOR_ACCENT, 1.2, 0.5)

	local inner = newFrame(cluster, "Inner", UDim2.new(1, -24, 1, -16), UDim2.fromOffset(12, 8), COLOR_PANEL, 1)
	local tierBadge = newFrame(inner, "TierBadge", UDim2.fromOffset(150, 26), UDim2.fromOffset(0, 0), COLOR_ACCENT, 0.7)
	addCorner(tierBadge, 13)
	addStroke(tierBadge, COLOR_ACCENT, 1, 0.2)
	local tierLabel = newLabel(
		tierBadge,
		"TierLabel",
		"CUKUP BAIK",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		13,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)
	local tierModLabel = newLabel(
		inner,
		"TierModLabel",
		"Performa NORMAL",
		UDim2.fromOffset(190, 26),
		UDim2.fromOffset(160, 0),
		13,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)
	local energyFill, energyValue = newBar(inner, "Energy", 32, "ENERGY")
	local fatigueFill, fatigueValue = newBar(inner, "Fatigue", 53, "FATIGUE")
	local hungerFill, hungerValue = newBar(inner, "Hunger", 74, "HUNGER")

	-- Strip peringatan di atas klaster kondisi
	local alertStrip =
		newFrame(root, "AlertStrip", UDim2.fromOffset(380, 28), UDim2.new(0.5, 0, 1, -128), COLOR_RED, 0.75)
	alertStrip.AnchorPoint = Vector2.new(0.5, 1)
	alertStrip.Visible = false
	addCorner(alertStrip, 8)
	addStroke(alertStrip, COLOR_RED, 1, 0.3)
	local alertLabel = newLabel(
		alertStrip,
		"AlertLabel",
		"",
		UDim2.new(1, -16, 1, 0),
		UDim2.fromOffset(8, 0),
		12,
		COLOR_TEXT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center
	)
	alertLabel.TextWrapped = true

	-- ScreenGui terpisah untuk toast agar selalu tampil di atas ProfileDrawer dan seluruh modal UI
	local toastGui = Instance.new("ScreenGui")
	toastGui.Name = "ToastGui"
	toastGui.ResetOnSpawn = false
	toastGui.IgnoreGuiInset = false
	toastGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	toastGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	toastGui.DisplayOrder = TOAST_DISPLAY_ORDER
	hudScope:AddInstance(toastGui)

	local toastRoot = newFrame(toastGui, "ToastRoot", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)
	local toastUiScale = Instance.new("UIScale")
	toastUiScale.Parent = toastRoot

	-- Toast tengah-atas
	local toastFrame = newFrame(toastRoot, "Toast", UDim2.fromOffset(360, 74), TOAST_HIDDEN_POSITION, COLOR_PANEL, 0.05)
	toastFrame.AnchorPoint = Vector2.new(0.5, 0)
	toastFrame.Visible = false
	toastFrame.ZIndex = 30
	addCorner(toastFrame, 10)
	addStroke(toastFrame, COLOR_ACCENT, 1, 0.5)
	local toastAccent = newFrame(toastFrame, "Accent", UDim2.new(0, 6, 1, 0), UDim2.fromOffset(0, 0), COLOR_ACCENT, 0)
	toastAccent.ZIndex = 31
	addCorner(toastAccent, 3)
	local toastTitle = newLabel(
		toastFrame,
		"Title",
		"",
		UDim2.new(1, -24, 0, 20),
		UDim2.fromOffset(16, 8),
		15,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)
	toastTitle.ZIndex = 31
	local toastMessage = newLabel(
		toastFrame,
		"Message",
		"",
		UDim2.new(1, -24, 0, 40),
		UDim2.fromOffset(16, 28),
		12,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)
	toastMessage.TextWrapped = true
	toastMessage.TextYAlignment = Enum.TextYAlignment.Top
	toastMessage.ZIndex = 31

	local drawer, generalValues, mainRows, runningRows = buildDrawer(screenGui, onToggleProfile)

	screenGui.Parent = playerGui
	toastGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		uiScale = uiScale,
		dayLabel = dayLabel,
		clockLabel = clockLabel,
		statusChip = statusChip,
		statusLabel = statusLabel,
		ovrLabel = ovrLabel,
		cashLabel = cashLabel,
		tierBadge = tierBadge,
		tierLabel = tierLabel,
		tierModLabel = tierModLabel,
		energyFill = energyFill,
		energyValue = energyValue,
		fatigueFill = fatigueFill,
		fatigueValue = fatigueValue,
		hungerFill = hungerFill,
		hungerValue = hungerValue,
		alertStrip = alertStrip,
		alertLabel = alertLabel,
		toastGui = toastGui,
		toastRoot = toastRoot,
		toastUiScale = toastUiScale,
		toastFrame = toastFrame,
		toastAccent = toastAccent,
		toastTitle = toastTitle,
		toastMessage = toastMessage,
		drawer = drawer,
		generalValues = generalValues,
		mainRows = mainRows,
		runningRows = runningRows,
	}
end

-- ---------------------------------------------------------------------------
-- Pembaruan tampilan
-- ---------------------------------------------------------------------------

local function setBar(fill: Frame, valueLabel: TextLabel, value: number, color: Color3)
	local clamped = math.clamp(value, 0, 100)
	valueLabel.Text = string.format("%d", math.floor(clamped + 0.5))
	fill.BackgroundColor3 = color
	TweenService:Create(fill, TweenInfo.new(0.2), { Size = UDim2.fromScale(clamped / 100, 1) }):Play()
end

local function formatTierModifier(tier: ConditionTier): string
	if tier == "Cedera" then
		return "Performa TERKUNCI"
	end
	local modifier = ConditionConfig.Tiers[tier].conditionMod
	local percent = math.floor((modifier - 1) * 100 + 0.5)
	if percent > 0 then
		return string.format("Performa +%d%%", percent)
	elseif percent < 0 then
		return string.format("Performa %d%%", percent)
	end
	return "Performa NORMAL"
end

local function formatPersonalBest(seconds: number?): string
	if seconds == nil then
		return "--.---"
	end
	return string.format("%.3f s", seconds)
end

local function updateDrawer(hud: HudRefs, profile: PlayerProfile)
	local general = hud.generalValues
	general["Tahap"].Text = profile.career.stage
	general["OverallRating"].Text = tostring(profile.career.overallRating)
	general["Usia"].Text = string.format("%.1f thn", profile.career.characterAgeYears)
	general["Hari Karier"].Text = tostring(profile.clock.careerDaysElapsed + 1)
	general["Fitness"].Text = string.format("%.1f", profile.condition.fitness)
	general["Injury Risk"].Text = string.format("%.1f", profile.condition.injuryRisk)
	general["PB 100m"].Text = formatPersonalBest(profile.statsSummary.personalBest100mSec)
	general["PB 400m"].Text = formatPersonalBest(profile.statsSummary.personalBest400mSec)

	for _, attributeId in AttributeConfig.MainAttributesOrder do
		local row = hud.mainRows[attributeId]
		local value = profile.attributes[attributeId]
		row.value.Text = string.format("%.2f", value)
		row.fill.Size = UDim2.fromScale(math.clamp(value / AttributeConfig.MaxValue, 0, 1), 1)
	end

	local runningAttributes = profile.sportAttributes.Athletics_Running
	for _, attributeId in AttributeConfig.RunningAttributesOrder do
		local row = hud.runningRows[attributeId]
		local value = runningAttributes[attributeId]
		local multiplier = FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, attributeId)
		row.value.Text = string.format("%.2f   x%.2f", value, multiplier)
		row.fill.Size = UDim2.fromScale(math.clamp(value / AttributeConfig.MaxValue, 0, 1), 1)
	end
end

local function isClockPaused(): boolean
	local pausedAttribute = localPlayer:GetAttribute("ClockPaused")
	if type(pausedAttribute) == "boolean" and pausedAttribute then
		return true
	end
	local state = localPlayer:GetAttribute("ActivityState")
	if type(state) == "string" and state ~= "EverydayATDC" then
		return true
	end
	return false
end

local function renderStatusChip(hud: HudRefs)
	if isClockPaused() then
		local state = localPlayer:GetAttribute("ActivityState")
		hud.statusLabel.Text = if type(state) == "string" then (PAUSE_LABELS[state] or "JEDA") else "JEDA"
		hud.statusChip.BackgroundColor3 = COLOR_AMBER
	else
		hud.statusLabel.Text = string.format("AKTIF · %dx", TimeConfig.CharacterSecondsPerRealSecond)
		hud.statusChip.BackgroundColor3 = COLOR_GREEN
	end
end

local function rebaseClock()
	local rawSec = localPlayer:GetAttribute("ClockSecondsInDay")
	local rawDays = localPlayer:GetAttribute("CareerDaysElapsed")
	if type(rawSec) == "number" and type(rawDays) == "number" then
		clockBaseSec = rawSec
		clockBaseDays = rawDays
	elseif lastProfile ~= nil then
		clockBaseSec = lastProfile.clock.clockSecondsInDay
		clockBaseDays = lastProfile.clock.careerDaysElapsed
	else
		return
	end
	clockBaseTime = os.clock()
	hasClockBase = true
end

local function renderClock()
	local hud = refs
	if hud == nil or not hasClockBase then
		return
	end

	local elapsedChar = 0
	if not isClockPaused() then
		elapsedChar = (os.clock() - clockBaseTime) * TimeConfig.CharacterSecondsPerRealSecond
	end
	local total = clockBaseSec + elapsedChar
	local extraDays = math.floor(total / TimeConfig.SecondsPerDay)
	local secondsInDay = total - extraDays * TimeConfig.SecondsPerDay

	hud.dayLabel.Text = string.format("HARI %d", clockBaseDays + extraDays + 1)
	hud.clockLabel.Text = MathUtil.formatClock24h(secondsInDay)
	renderStatusChip(hud)
end

local function updateFromProfile(profile: PlayerProfile)
	local hud = refs
	if hud == nil then
		return
	end
	lastProfile = profile

	hud.ovrLabel.Text = string.format("OVR %d · %s", profile.career.overallRating, profile.career.stage)
	hud.cashLabel.Text = string.format("$%d Cash", profile.wallet.cash)

	local condition = profile.condition
	local tier = FormulaPreviewUtil.evaluateConditionTier(condition)
	local style = TIER_STYLES[tier]
	hud.tierLabel.Text = style.label
	hud.tierBadge.BackgroundColor3 = style.color
	hud.tierModLabel.Text = formatTierModifier(tier)

	local energyColor = if condition.energy < ConditionConfig.Thresholds.SangatLelahEnergyBelow
		then COLOR_ORANGE
		else COLOR_CYAN
	setBar(hud.energyFill, hud.energyValue, condition.energy, energyColor)
	setBar(
		hud.fatigueFill,
		hud.fatigueValue,
		condition.fatigue,
		COLOR_GREEN:Lerp(COLOR_RED, math.clamp(condition.fatigue / 100, 0, 1))
	)
	local hungerColor = if condition.hunger < ConditionConfig.LowHungerThreshold then COLOR_RED else COLOR_ORANGE
	setBar(hud.hungerFill, hud.hungerValue, condition.hunger, hungerColor)

	if condition.activeInjury ~= nil then
		hud.alertLabel.Text = "Cedera aktif — kunjungi MedicalZone (subsidi gratis tersedia)"
		hud.alertStrip.Visible = true
	elseif condition.hunger < ConditionConfig.LowHungerThreshold then
		hud.alertLabel.Text = "Lapar (<25) — efisiensi latihan -8%"
		hud.alertStrip.Visible = true
	else
		hud.alertStrip.Visible = false
	end

	updateDrawer(hud, profile)

	if localPlayer:GetAttribute("ClockSecondsInDay") == nil then
		rebaseClock()
	end
	renderClock()
end

-- ---------------------------------------------------------------------------
-- Interaksi
-- ---------------------------------------------------------------------------

local function toggleProfileDrawer()
	local hud = refs
	if hud == nil or not hud.screenGui.Enabled then
		return
	end
	hud.drawer.Visible = not hud.drawer.Visible
end

local function summarizeInventory(): string
	local profile = lastProfile
	if profile == nil then
		return "Profil belum termuat."
	end
	local parts: { string } = {}
	for _, itemId in FoodCatalog.OrderedIds do
		local quantity = profile.inventory.consumables[itemId]
		if quantity ~= nil and quantity > 0 then
			table.insert(parts, string.format("%s x%d", FoodCatalog.Items[itemId].displayName, quantity))
		end
	end
	if #parts == 0 then
		return "Inventory kosong. Beli makanan di Food Court."
	end
	return table.concat(parts, ", ")
end

local HudController = {
	Name = "HudController",
}

function HudController:ShowNotification(title: string, message: string, tone: NotificationTone?)
	local hud = refs
	if hud == nil then
		return
	end

	local color = TONE_COLORS[tone or "Info"] or COLOR_ACCENT
	hud.toastTitle.Text = title
	hud.toastMessage.Text = message
	hud.toastAccent.BackgroundColor3 = color

	toastToken += 1
	local token = toastToken

	hud.toastFrame.Position = TOAST_HIDDEN_POSITION
	hud.toastFrame.Visible = true
	TweenService:Create(
		hud.toastFrame,
		TweenInfo.new(0.25, Enum.EasingStyle.Quad),
		{ Position = UDim2.new(0.5, 0, 0, currentToastShownY) }
	):Play()

	task.delay(TOAST_DURATION_SEC, function()
		if toastToken ~= token then
			return
		end
		TweenService
			:Create(hud.toastFrame, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Position = TOAST_HIDDEN_POSITION })
			:Play()
		task.delay(0.3, function()
			if toastToken == token then
				hud.toastFrame.Visible = false
			end
		end)
	end)
end

function HudController:SetVisible(visible: boolean)
	local hud = refs
	if hud == nil then
		return
	end
	hud.screenGui.Enabled = visible
end

function HudController:SetInventoryButtonHandler(handler: (() -> ())?)
	inventoryHandler = handler
end

function HudController:CloseProfileDrawer()
	local hud = refs
	if hud == nil then
		return
	end
	hud.drawer.Visible = false
end

function HudController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local hud = buildHud(toggleProfileDrawer, function()
		local handler = inventoryHandler
		if handler ~= nil then
			handler()
			return
		end
		HudController:ShowNotification("Inventory", summarizeInventory(), "Info")
	end)
	refs = hud

	local function bindCameraScale()
		cameraViewportScope:Clean()
		applyViewportScale(hud)
		local camera = Workspace.CurrentCamera
		if camera ~= nil then
			cameraViewportScope:Connect(camera:GetPropertyChangedSignal("ViewportSize"), function()
				applyViewportScale(hud)
			end)
		end
	end
	hudScope:AddCallback(function()
		cameraViewportScope:Clean()
	end)
	bindCameraScale()
	hudScope:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), bindCameraScale)

	for _, attributeName in { "ClockSecondsInDay", "CareerDaysElapsed", "ClockPaused", "ActivityState" } do
		hudScope:Connect(localPlayer:GetAttributeChangedSignal(attributeName), function()
			rebaseClock()
			renderClock()
		end)
	end

	hudScope:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.C then
			toggleProfileDrawer()
		end
	end)
end

function HudController:Start()
	if isStarted then
		return
	end
	isStarted = true

	ProfileSyncController:Subscribe(function(profile: PlayerProfile, _kind: any)
		updateFromProfile(profile)
	end)

	rebaseClock()
	renderClock()

	task.spawn(function()
		while true do
			task.wait(CLOCK_RENDER_INTERVAL_SEC)
			renderClock()
		end
	end)
end

return HudController
