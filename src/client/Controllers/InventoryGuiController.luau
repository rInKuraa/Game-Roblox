--!strict

-- UI Inventory unlimited stackable (makanan & minuman) untuk konsumsi kapan saja saat EverydayATDC (SRS FR-INV-02).
-- Responsif PC & Mobile dengan target sentuh besar dan tombol pintas keyboard (B / Escape).

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local ConditionConfig = require(Shared.Config.ConditionConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local HudController = require(script.Parent.HudController)
local PostMatchSummaryController = require(script.Parent.PostMatchSummaryController)
local ProfileSyncController = require(script.Parent.ProfileSyncController)

type CleanupScope = CleanupUtil.CleanupScope
type FoodItemDefinition = FoodCatalog.FoodItemDefinition
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ConsumeFoodItemRequest = NetworkTypes.ConsumeFoodItemRequest
type ConsumeFoodItemResponse = NetworkTypes.ConsumeFoodItemResponse

type ItemRowRefs = {
	itemId: string,
	card: Frame,
	qtyBadge: TextLabel,
	consumeButton: TextButton,
}

type InventoryGuiRefs = {
	screenGui: ScreenGui,
	root: Frame,
	modal: Frame,
	totalBadgeLabel: TextLabel,
	energyValue: TextLabel,
	hungerValue: TextLabel,
	fatigueValue: TextLabel,
	emptyState: Frame,
	rowsById: { [string]: ItemRowRefs },
}

local COLOR_PANEL = Color3.fromRGB(15, 23, 42)
local COLOR_PANEL_SOFT = Color3.fromRGB(30, 41, 59)
local COLOR_CARD = Color3.fromRGB(23, 33, 52)
local COLOR_TEXT = Color3.fromRGB(241, 245, 249)
local COLOR_MUTED = Color3.fromRGB(148, 163, 184)
local COLOR_ACCENT = Color3.fromRGB(56, 189, 248)
local COLOR_GREEN = Color3.fromRGB(34, 197, 94)
local COLOR_GREEN_DARK = Color3.fromRGB(21, 128, 61)
local COLOR_ORANGE = Color3.fromRGB(251, 146, 60)
local COLOR_RED = Color3.fromRGB(239, 68, 68)
local COLOR_CYAN = Color3.fromRGB(34, 211, 238)
local COLOR_DISABLED = Color3.fromRGB(51, 65, 85)

local ERROR_MESSAGES: { [string]: string } = table.freeze({
	InvalidState = "Konsumsi hanya bisa dilakukan saat eksplorasi ATDC.",
	InvalidItem = "Item tidak dikenali.",
	OutOfStock = "Stok item sudah habis.",
	RateLimited = "Terlalu cepat. Coba lagi sebentar.",
	ProfileNotReady = "Profil atlet belum selesai dimuat.",
	InvalidPayload = "Permintaan tidak valid.",
})

local CLOSE_ACTION_NAME = "ProAthlete_InventoryClose"
local CLOSE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value + 120

local localPlayer = Players.LocalPlayer

local refs: InventoryGuiRefs? = nil
local modalOpenScope: CleanupScope = CleanupUtil.New()
local lastProfile: PlayerProfile? = nil
local openedListeners: { () -> () } = {}
local activeItemInFlight: string? = nil
local isOpen = false
local isInitialized = false
local isStarted = false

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
	color: Color3,
	strokeColor: Color3
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Size = size
	button.Position = position
	button.BackgroundColor3 = color
	button.BackgroundTransparency = 0.05
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Text = text
	button.TextColor3 = COLOR_TEXT
	button.TextSize = 14
	button.TextScaled = true
	button.Font = Enum.Font.GothamBold
	button.Parent = parent
	addCorner(button, 8)
	addStroke(button, strokeColor, 1, 0.35)
	addTextSizeConstraint(button, 11, 16)
	return button
end

local function formatItemEffects(itemDef: FoodItemDefinition): string
	local parts: { string } = {}
	if itemDef.energy ~= 0 then
		table.insert(parts, string.format("%+d Energy", itemDef.energy))
	end
	if itemDef.hunger ~= 0 then
		table.insert(parts, string.format("%+d Hunger", itemDef.hunger))
	end
	if itemDef.fatigue ~= 0 then
		table.insert(parts, string.format("%+d Fatigue", itemDef.fatigue))
	end
	return table.concat(parts, "  ·  ")
end

local function isEverydayState(): boolean
	local state = localPlayer:GetAttribute("ActivityState")
	return state == nil or state == "EverydayATDC"
end

local function createStatPill(parent: Instance, name: string, title: string, xScale: number, accent: Color3): TextLabel
	local pill = newFrame(parent, name, UDim2.fromScale(0.32, 1), UDim2.fromScale(xScale, 0), COLOR_PANEL_SOFT, 0.15)
	addCorner(pill, 8)
	addStroke(pill, accent, 1, 0.5)

	newLabel(
		pill,
		"Title",
		title,
		UDim2.new(1, -12, 0, 16),
		UDim2.fromOffset(6, 3),
		10,
		COLOR_MUTED,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center
	)

	return newLabel(
		pill,
		"Value",
		"100",
		UDim2.new(1, -12, 0, 20),
		UDim2.fromOffset(6, 17),
		15,
		accent,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)
end

local function refreshView()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local profile = lastProfile
	local canConsumeNow = isEverydayState()

	if profile == nil then
		guiRefs.totalBadgeLabel.Text = "Memuat..."
		guiRefs.emptyState.Visible = true
		for _, row in pairs(guiRefs.rowsById) do
			row.card.Visible = false
		end
		return
	end

	local condition = profile.condition
	guiRefs.energyValue.Text = string.format("%d", math.floor(condition.energy + 0.5))
	guiRefs.energyValue.TextColor3 = if condition.energy < ConditionConfig.Thresholds.SangatLelahEnergyBelow
		then COLOR_ORANGE
		else COLOR_CYAN

	guiRefs.hungerValue.Text = string.format("%d", math.floor(condition.hunger + 0.5))
	guiRefs.hungerValue.TextColor3 = if condition.hunger < ConditionConfig.LowHungerThreshold
		then COLOR_RED
		else COLOR_ORANGE

	guiRefs.fatigueValue.Text = string.format("%d", math.floor(condition.fatigue + 0.5))
	guiRefs.fatigueValue.TextColor3 = COLOR_GREEN:Lerp(COLOR_RED, math.clamp(condition.fatigue / 100, 0, 1))

	local totalCount = 0
	local visibleRows = 0
	for _, itemId in FoodCatalog.OrderedIds do
		local row = guiRefs.rowsById[itemId]
		if row ~= nil then
			local qty = profile.inventory.consumables[itemId] or 0
			if qty > 0 then
				totalCount += qty
				visibleRows += 1
				row.card.Visible = true
				row.qtyBadge.Text = string.format("x%d", qty)

				local isBusy = activeItemInFlight ~= nil
				if isBusy and activeItemInFlight == itemId then
					row.consumeButton.Text = "Memproses..."
					row.consumeButton.BackgroundColor3 = COLOR_DISABLED
					row.consumeButton.Active = false
				elseif not canConsumeNow then
					row.consumeButton.Text = "Terkunci"
					row.consumeButton.BackgroundColor3 = COLOR_DISABLED
					row.consumeButton.Active = false
				elseif isBusy then
					row.consumeButton.Text = "Konsumsi"
					row.consumeButton.BackgroundColor3 = COLOR_DISABLED
					row.consumeButton.Active = false
				else
					row.consumeButton.Text = "Konsumsi"
					row.consumeButton.BackgroundColor3 = COLOR_GREEN_DARK
					row.consumeButton.Active = true
				end
			else
				row.card.Visible = false
			end
		end
	end

	guiRefs.totalBadgeLabel.Text = string.format("%d Item · Unlimited", totalCount)
	guiRefs.emptyState.Visible = visibleRows == 0
end

local function invokeRemoteSafe(remoteName: Remotes.RemoteFunctionName, payload: any): (boolean, any)
	return pcall(function()
		local remoteFn = Remotes.GetFunction(remoteName)
		return remoteFn:InvokeServer(payload)
	end)
end

local function handleConsumeRequest(itemId: string)
	if activeItemInFlight ~= nil then
		return
	end
	if not isEverydayState() then
		HudController:ShowNotification("Tidak Tersedia", ERROR_MESSAGES.InvalidState, "Warning")
		return
	end

	local itemDef = FoodCatalog.GetItem(itemId)
	if itemDef == nil then
		return
	end

	activeItemInFlight = itemId
	refreshView()

	task.spawn(function()
		local requestPayload: ConsumeFoodItemRequest = {
			itemId = itemId,
		}
		local ok, rawResponse = invokeRemoteSafe("ConsumeFoodItem", requestPayload)

		activeItemInFlight = nil
		refreshView()

		if not ok or type(rawResponse) ~= "table" then
			HudController:ShowNotification(
				"Gagal Mengonsumsi",
				"Terjadi gangguan komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: ConsumeFoodItemResponse
		if not response.ok then
			local reasonKey = response.reason or "Unknown"
			local friendly = ERROR_MESSAGES[reasonKey] or "Tidak dapat mengonsumsi item saat ini."
			HudController:ShowNotification("Gagal Mengonsumsi", friendly, "Warning")
			return
		end

		local cond = response.condition
		local summary = if cond ~= nil
			then string.format(
				"Energy %d · Hunger %d · Fatigue %d",
				math.floor(cond.energy + 0.5),
				math.floor(cond.hunger + 0.5),
				math.floor(cond.fatigue + 0.5)
			)
			else formatItemEffects(itemDef)

		FeedbackController:Play("FoodConsume")
		HudController:ShowNotification("Dikonsumsi · " .. itemDef.displayName, summary, "Success")
	end)
end

local function buildGui(onClose: () -> ()): InventoryGuiRefs
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("InventoryGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "InventoryGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 16

	local root = newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)

	local modal =
		newFrame(root, "InventoryModal", UDim2.fromScale(0.90, 0.92), UDim2.fromScale(0.5, 0.5), COLOR_PANEL, 0.04)
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Visible = false
	local modalSizeConstraint = Instance.new("UISizeConstraint")
	modalSizeConstraint.MinSize = Vector2.new(300, 240)
	modalSizeConstraint.MaxSize = Vector2.new(500, 460)
	modalSizeConstraint.Parent = modal
	addCorner(modal, 14)
	addStroke(modal, COLOR_ACCENT, 1.5, 0.3)

	-- Header
	newLabel(
		modal,
		"Title",
		"INVENTORY ATLET",
		UDim2.new(1, -220, 0, 32),
		UDim2.fromOffset(16, 12),
		20,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)

	local totalBadge =
		newFrame(modal, "TotalBadge", UDim2.fromOffset(142, 30), UDim2.new(1, -206, 0, 13), COLOR_ACCENT, 0.82)
	addCorner(totalBadge, 14)
	addStroke(totalBadge, COLOR_ACCENT, 1, 0.3)
	local totalBadgeLabel = newLabel(
		totalBadge,
		"Label",
		"0 Item · Unlimited",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		12,
		COLOR_ACCENT,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center
	)

	local closeButton = newButton(
		modal,
		"CloseButton",
		"X",
		UDim2.fromOffset(48, 44),
		UDim2.new(1, -56, 0, 6),
		Color3.fromRGB(127, 29, 29),
		COLOR_RED
	)
	closeButton.Activated:Connect(onClose)

	-- Subjudul & status kondisi live
	newLabel(
		modal,
		"Subtitle",
		"Konsumsi kapan saja saat eksplorasi ATDC (tanpa kedaluwarsa & tanpa batas slot).",
		UDim2.new(1, -32, 0, 18),
		UDim2.fromOffset(16, 50),
		12,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)

	local conditionStrip =
		newFrame(modal, "ConditionStrip", UDim2.new(1, -32, 0, 40), UDim2.fromOffset(16, 72), COLOR_PANEL, 1)
	local energyValue = createStatPill(conditionStrip, "EnergyPill", "ENERGY", 0, COLOR_CYAN)
	local hungerValue = createStatPill(conditionStrip, "HungerPill", "HUNGER", 0.34, COLOR_ORANGE)
	local fatigueValue = createStatPill(conditionStrip, "FatiguePill", "FATIGUE", 0.68, COLOR_GREEN)

	-- Area konten scrollable
	local contentContainer =
		newFrame(modal, "ContentContainer", UDim2.new(1, -32, 1, -128), UDim2.fromOffset(16, 118), COLOR_PANEL, 1)

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "ItemList"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Size = UDim2.fromScale(1, 1)
	scroller.CanvasSize = UDim2.fromOffset(0, 0)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ScrollBarThickness = 5
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.Parent = contentContainer

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 10)
	listLayout.Parent = scroller

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingRight = UDim.new(0, 8)
	listPadding.PaddingBottom = UDim.new(0, 6)
	listPadding.Parent = scroller

	local emptyState = newFrame(
		contentContainer,
		"EmptyState",
		UDim2.new(1, 0, 0, 130),
		UDim2.fromOffset(0, 40),
		COLOR_PANEL_SOFT,
		0.35
	)
	addCorner(emptyState, 12)
	addStroke(emptyState, COLOR_MUTED, 1, 0.65)
	newLabel(
		emptyState,
		"EmptyTitle",
		"Inventory Masih Kosong",
		UDim2.new(1, -24, 0, 28),
		UDim2.fromOffset(12, 26),
		16,
		COLOR_TEXT,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)
	local emptyDesc = newLabel(
		emptyState,
		"EmptyDesc",
		"Kunjungi Food Court Zone di pusat kampus ATDC untuk membeli makanan & minuman nutrisi.",
		UDim2.new(1, -36, 0, 48),
		UDim2.fromOffset(18, 58),
		13,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Center
	)
	emptyDesc.TextWrapped = true

	local rowsById: { [string]: ItemRowRefs } = {}
	for index, itemId in ipairs(FoodCatalog.OrderedIds) do
		local itemDef = FoodCatalog.Items[itemId]
		local card =
			newFrame(scroller, "Item_" .. itemId, UDim2.new(1, 0, 0, 84), UDim2.fromOffset(0, 0), COLOR_CARD, 0)
		card.LayoutOrder = index
		card.Visible = false
		addCorner(card, 10)
		addStroke(card, COLOR_ACCENT, 1, 0.6)

		newLabel(
			card,
			"Name",
			itemDef.displayName,
			UDim2.new(1, -210, 0, 24),
			UDim2.fromOffset(14, 10),
			16,
			COLOR_TEXT,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Left
		)

		local qtyPill =
			newFrame(card, "QtyPill", UDim2.fromOffset(58, 24), UDim2.new(1, -184, 0, 10), COLOR_ACCENT, 0.8)
		addCorner(qtyPill, 12)
		addStroke(qtyPill, COLOR_ACCENT, 1, 0.3)
		local qtyBadge = newLabel(
			qtyPill,
			"QtyText",
			"x0",
			UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, 0),
			13,
			COLOR_ACCENT,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center
		)

		local effectsLabel = newLabel(
			card,
			"Effects",
			formatItemEffects(itemDef),
			UDim2.new(1, -142, 0, 20),
			UDim2.fromOffset(14, 38),
			12,
			COLOR_GREEN,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left
		)
		effectsLabel.TextTruncate = Enum.TextTruncate.AtEnd

		local descLabel = newLabel(
			card,
			"Description",
			itemDef.description,
			UDim2.new(1, -142, 0, 18),
			UDim2.fromOffset(14, 58),
			11,
			COLOR_MUTED,
			Enum.Font.GothamMedium,
			Enum.TextXAlignment.Left
		)
		descLabel.TextTruncate = Enum.TextTruncate.AtEnd

		local consumeButton = newButton(
			card,
			"ConsumeButton",
			"Konsumsi",
			UDim2.fromOffset(116, 48),
			UDim2.new(1, -126, 0.5, -24),
			COLOR_GREEN_DARK,
			COLOR_GREEN
		)
		consumeButton.Activated:Connect(function()
			handleConsumeRequest(itemId)
		end)

		rowsById[itemId] = {
			itemId = itemId,
			card = card,
			qtyBadge = qtyBadge,
			consumeButton = consumeButton,
		}
	end

	screenGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		modal = modal,
		totalBadgeLabel = totalBadgeLabel,
		energyValue = energyValue,
		hungerValue = hungerValue,
		fatigueValue = fatigueValue,
		emptyState = emptyState,
		rowsById = rowsById,
	}
end

local InventoryGuiController = {
	Name = "InventoryGuiController",
}

function InventoryGuiController:IsOpen(): boolean
	return isOpen
end

function InventoryGuiController:Open()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	if not isEverydayState() then
		return
	end
	HudController:CloseProfileDrawer()
	PostMatchSummaryController:Close()
	modalOpenScope:Clean()
	isOpen = true
	guiRefs.modal.Visible = true
	refreshView()

	ContextActionService:BindActionAtPriority(
		CLOSE_ACTION_NAME,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not isOpen then
				return Enum.ContextActionResult.Pass
			end
			self:Close()
			return Enum.ContextActionResult.Sink
		end,
		false,
		CLOSE_ACTION_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	modalOpenScope:AddCallback(function()
		ContextActionService:UnbindAction(CLOSE_ACTION_NAME)
	end)

	for _, listener in openedListeners do
		task.spawn(listener)
	end
end

function InventoryGuiController:Close()
	modalOpenScope:Clean()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	isOpen = false
	guiRefs.modal.Visible = false
end

function InventoryGuiController:Toggle()
	if isOpen then
		self:Close()
	else
		self:Open()
	end
end

function InventoryGuiController:OnOpened(callback: () -> ()): () -> ()
	table.insert(openedListeners, callback)
	return function()
		local idx = table.find(openedListeners, callback)
		if idx ~= nil then
			table.remove(openedListeners, idx)
		end
	end
end

function InventoryGuiController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local guiRefs = buildGui(function()
		self:Close()
	end)
	refs = guiRefs

	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		if not isEverydayState() and isOpen then
			self:Close()
		end
		refreshView()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and isOpen then
			self:Close()
			return
		end
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			if isOpen then
				self:Close()
			elseif isEverydayState() then
				self:Open()
			end
		end
	end)
end

function InventoryGuiController:Start()
	if isStarted then
		return
	end
	isStarted = true

	HudController:SetInventoryButtonHandler(function()
		self:Toggle()
	end)

	ProfileSyncController:Subscribe(function(profile: PlayerProfile, _kind: any)
		lastProfile = profile
		refreshView()
	end)
end

return InventoryGuiController
