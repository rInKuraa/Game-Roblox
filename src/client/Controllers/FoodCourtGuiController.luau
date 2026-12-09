--!strict

-- UI katalog pembelian FoodCourtZone (SRS FR-INV-01):
-- menampilkan 4 menu FoodCatalog, pemilih kuantitas 1..20, saldo Cash real-time, serta tombol cepat ke Inventory.
-- Responsif PC & Mobile; otomatis tertutup jika pemain menjauh dari konter atau meninggalkan status EverydayATDC.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local EconomyConfig = require(Shared.Config.EconomyConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local HudController = require(script.Parent.HudController)
local InteractionController = require(script.Parent.InteractionController)
local InventoryGuiController = require(script.Parent.InventoryGuiController)
local PostMatchSummaryController = require(script.Parent.PostMatchSummaryController)
local ProfileSyncController = require(script.Parent.ProfileSyncController)

type CleanupScope = CleanupUtil.CleanupScope
type FoodItemDefinition = FoodCatalog.FoodItemDefinition
type InteractionContext = InteractionController.InteractionContext
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type PurchaseFoodItemRequest = NetworkTypes.PurchaseFoodItemRequest
type PurchaseFoodItemResponse = NetworkTypes.PurchaseFoodItemResponse

type CatalogRowRefs = {
	itemId: string,
	card: Frame,
	nameLabel: TextLabel,
	unitPriceLabel: TextLabel,
	ownedPill: Frame,
	ownedLabel: TextLabel,
	descLabel: TextLabel,
	effectsLabel: TextLabel,
	qtyBox: Frame,
	qtyLabel: TextLabel,
	minusButton: TextButton,
	plusButton: TextButton,
	plusFiveButton: TextButton,
	buyButton: TextButton,
}

type FoodCourtGuiRefs = {
	screenGui: ScreenGui,
	root: Frame,
	modal: Frame,
	modalSizeConstraint: UISizeConstraint,
	titleLabel: TextLabel,
	cashPill: Frame,
	cashLabel: TextLabel,
	closeButton: TextButton,
	subtitleLabel: TextLabel,
	scroller: ScrollingFrame,
	footer: Frame,
	footerHint: TextLabel,
	openInventoryButton: TextButton,
	rowsById: { [string]: CatalogRowRefs },
}

local COLOR_PANEL = Color3.fromRGB(15, 23, 42)
local COLOR_PANEL_SOFT = Color3.fromRGB(30, 41, 59)
local COLOR_CARD = Color3.fromRGB(23, 33, 52)
local COLOR_TEXT = Color3.fromRGB(241, 245, 249)
local COLOR_MUTED = Color3.fromRGB(148, 163, 184)
local COLOR_ACCENT = Color3.fromRGB(56, 189, 248)
local COLOR_ORANGE = Color3.fromRGB(251, 146, 60)
local COLOR_ORANGE_DARK = Color3.fromRGB(194, 65, 12)
local COLOR_AMBER = Color3.fromRGB(251, 191, 36)
local COLOR_GREEN = Color3.fromRGB(34, 197, 94)
local COLOR_RED = Color3.fromRGB(239, 68, 68)
local COLOR_DISABLED = Color3.fromRGB(51, 65, 85)

local AUTO_CLOSE_EXTRA_STUDS = 4
local RANGE_POLL_INTERVAL_SEC = 0.35
local PORTRAIT_WIDTH_THRESHOLD_PX = 410
local CLOSE_ACTION_NAME = "ProAthlete_FoodCourtClose"
local CLOSE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value + 120

local ERROR_MESSAGES: { [string]: string } = table.freeze({
	InvalidState = "Pembelian hanya tersedia saat eksplorasi ATDC.",
	TooFar = "Anda terlalu jauh dari konter Food Court. Mendekatlah kembali.",
	NoCharacter = "Karakter belum siap untuk bertransaksi.",
	UnknownAnchor = "Konter Food Court tidak ditemukan.",
	InvalidItem = "Menu tidak ditemukan di katalog.",
	InvalidQuantity = "Jumlah pembelian harus antara 1 hingga 20.",
	ProfileNotReady = "Profil atlet belum selesai dimuat.",
	InsufficientCash = "Saldo Cash tidak cukup untuk pembelian ini.",
	RateLimited = "Terlalu cepat. Tunggu sebentar sebelum membeli lagi.",
	InvalidPayload = "Permintaan pembelian tidak valid.",
})

local localPlayer = Players.LocalPlayer

local refs: FoodCourtGuiRefs? = nil
local modalOpenScope: CleanupScope = CleanupUtil.New()
local viewportScope: CleanupScope = CleanupUtil.New()
local lastProfile: PlayerProfile? = nil
local selectedQuantities: { [string]: number } = {}
local activeAnchorPart: BasePart? = nil
local activePurchaseItemId: string? = nil
local isOpen = false
local isInitialized = false
local isStarted = false

for _, itemId in FoodCatalog.OrderedIds do
	selectedQuantities[itemId] = 1
end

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

local function refreshView()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local profile = lastProfile
	local cash = if profile ~= nil then profile.wallet.cash else 0
	guiRefs.cashLabel.Text = string.format("$%d Cash", cash)

	local isBusy = activePurchaseItemId ~= nil
	for _, itemId in FoodCatalog.OrderedIds do
		local itemDef = FoodCatalog.Items[itemId]
		local row = guiRefs.rowsById[itemId]
		if row ~= nil then
			local qty = math.clamp(selectedQuantities[itemId] or 1, 1, EconomyConfig.MaxFoodPurchaseQuantity)
			selectedQuantities[itemId] = qty
			local owned = if profile ~= nil then (profile.inventory.consumables[itemId] or 0) else 0
			local totalCost = itemDef.price * qty
			local affordable = profile ~= nil and cash >= totalCost

			row.ownedLabel.Text = string.format("Stok: %d", owned)
			row.qtyLabel.Text = tostring(qty)

			if isBusy and activePurchaseItemId == itemId then
				row.buyButton.Text = "Memproses..."
				row.buyButton.BackgroundColor3 = COLOR_DISABLED
				row.buyButton.Active = false
			elseif isBusy then
				row.buyButton.Text = string.format("Beli · $%d", totalCost)
				row.buyButton.BackgroundColor3 = COLOR_DISABLED
				row.buyButton.Active = false
			elseif not affordable then
				row.buyButton.Text = string.format("Kurang ($%d)", totalCost)
				row.buyButton.BackgroundColor3 = COLOR_DISABLED
				row.buyButton.Active = true
			else
				row.buyButton.Text = string.format("Beli · $%d", totalCost)
				row.buyButton.BackgroundColor3 = COLOR_ORANGE_DARK
				row.buyButton.Active = true
			end
		end
	end
end

local function adjustQuantity(itemId: string, delta: number)
	if activePurchaseItemId ~= nil then
		return
	end
	local current = selectedQuantities[itemId] or 1
	selectedQuantities[itemId] = math.clamp(current + delta, 1, EconomyConfig.MaxFoodPurchaseQuantity)
	refreshView()
end

local function invokeRemoteSafe(remoteName: Remotes.RemoteFunctionName, payload: any): (boolean, any)
	return pcall(function()
		local remoteFn = Remotes.GetFunction(remoteName)
		return remoteFn:InvokeServer(payload)
	end)
end

local function handlePurchaseRequest(itemId: string)
	if activePurchaseItemId ~= nil then
		return
	end

	local itemDef = FoodCatalog.GetItem(itemId)
	if itemDef == nil then
		return
	end

	local quantity = math.clamp(selectedQuantities[itemId] or 1, 1, EconomyConfig.MaxFoodPurchaseQuantity)
	local totalCost = itemDef.price * quantity
	local profile = lastProfile
	if profile ~= nil and profile.wallet.cash < totalCost then
		HudController:ShowNotification(
			"Saldo Tidak Cukup",
			string.format("Butuh $%d Cash untuk %dx %s.", totalCost, quantity, itemDef.displayName),
			"Warning"
		)
		return
	end

	activePurchaseItemId = itemId
	refreshView()

	task.spawn(function()
		local requestPayload: PurchaseFoodItemRequest = {
			itemId = itemId,
			quantity = quantity,
		}
		local ok, rawResponse = invokeRemoteSafe("PurchaseFoodItem", requestPayload)

		activePurchaseItemId = nil

		if not ok or type(rawResponse) ~= "table" then
			refreshView()
			HudController:ShowNotification(
				"Pembelian Gagal",
				"Terjadi gangguan komunikasi dengan server. Coba lagi.",
				"Error"
			)
			return
		end

		local response = rawResponse :: PurchaseFoodItemResponse
		if not response.ok then
			refreshView()
			local reasonKey = response.reason or "Unknown"
			local friendly = ERROR_MESSAGES[reasonKey] or "Pembelian tidak dapat diproses saat ini."
			HudController:ShowNotification("Pembelian Gagal", friendly, "Warning")
			return
		end

		selectedQuantities[itemId] = 1
		refreshView()
		FeedbackController:Play("CashTransaction")

		local totalOwnedText = if response.newQty ~= nil then string.format(" Total stok: %d.", response.newQty) else ""
		HudController:ShowNotification(
			"Pembelian Berhasil",
			string.format("Membeli %dx %s (-$%d Cash).%s", quantity, itemDef.displayName, totalCost, totalOwnedText),
			"Success"
		)
	end)
end

local function buildGui(onClose: () -> (), onOpenInventory: () -> ()): FoodCourtGuiRefs
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("FoodCourtGui")
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "FoodCourtGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 15

	local root = newFrame(screenGui, "Root", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), COLOR_PANEL, 1)

	local modal =
		newFrame(root, "FoodCourtModal", UDim2.fromScale(0.92, 0.92), UDim2.fromScale(0.5, 0.5), COLOR_PANEL, 0.04)
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Visible = false
	local modalSizeConstraint = Instance.new("UISizeConstraint")
	modalSizeConstraint.MinSize = Vector2.new(300, 240)
	modalSizeConstraint.MaxSize = Vector2.new(540, 480)
	modalSizeConstraint.Parent = modal
	addCorner(modal, 14)
	addStroke(modal, COLOR_ORANGE, 1.5, 0.25)

	-- Header
	local titleLabel = newLabel(
		modal,
		"Title",
		"KANTIN NUTRISI ATDC",
		UDim2.new(1, -206, 0, 32),
		UDim2.fromOffset(16, 12),
		20,
		COLOR_ORANGE,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left
	)

	local cashPill = newFrame(modal, "CashPill", UDim2.fromOffset(120, 32), UDim2.new(1, -184, 0, 12), COLOR_AMBER, 0.8)
	addCorner(cashPill, 15)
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

	local subtitleLabel = newLabel(
		modal,
		"Subtitle",
		"Pilih jumlah (1–20) lalu beli. Stok tersimpan di Inventory tanpa batas & tanpa kedaluwarsa.",
		UDim2.new(1, -32, 0, 18),
		UDim2.fromOffset(16, 52),
		12,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)
	subtitleLabel.TextWrapped = true

	-- Katalog scrollable
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "CatalogList"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Position = UDim2.fromOffset(16, 76)
	scroller.Size = UDim2.new(1, -32, 1, -138)
	scroller.CanvasSize = UDim2.fromOffset(0, 0)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ScrollBarThickness = 5
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.Parent = modal

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 10)
	listLayout.Parent = scroller

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingRight = UDim.new(0, 8)
	listPadding.PaddingBottom = UDim.new(0, 6)
	listPadding.Parent = scroller

	local rowsById: { [string]: CatalogRowRefs } = {}
	for index, itemId in ipairs(FoodCatalog.OrderedIds) do
		local itemDef = FoodCatalog.Items[itemId]
		local card =
			newFrame(scroller, "Menu_" .. itemId, UDim2.new(1, 0, 0, 128), UDim2.fromOffset(0, 0), COLOR_CARD, 0)
		card.LayoutOrder = index
		addCorner(card, 10)
		addStroke(card, COLOR_ORANGE, 1, 0.65)

		local nameLabel = newLabel(
			card,
			"Name",
			itemDef.displayName,
			UDim2.new(1, -196, 0, 22),
			UDim2.fromOffset(14, 8),
			16,
			COLOR_TEXT,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Left
		)

		local unitPriceLabel = newLabel(
			card,
			"UnitPrice",
			string.format("$%d / item", itemDef.price),
			UDim2.fromOffset(88, 22),
			UDim2.new(1, -182, 0, 8),
			12,
			COLOR_AMBER,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Right
		)

		local ownedPill =
			newFrame(card, "OwnedPill", UDim2.fromOffset(78, 22), UDim2.new(1, -88, 0, 8), COLOR_PANEL_SOFT, 0)
		addCorner(ownedPill, 11)
		addStroke(ownedPill, COLOR_ACCENT, 1, 0.5)
		local ownedLabel = newLabel(
			ownedPill,
			"OwnedText",
			"Stok: 0",
			UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, 0),
			11,
			COLOR_ACCENT,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center
		)

		local descLabel = newLabel(
			card,
			"Description",
			itemDef.description,
			UDim2.new(1, -28, 0, 18),
			UDim2.fromOffset(14, 32),
			11,
			COLOR_MUTED,
			Enum.Font.GothamMedium,
			Enum.TextXAlignment.Left
		)
		descLabel.TextTruncate = Enum.TextTruncate.AtEnd

		local effectsLabel = newLabel(
			card,
			"Effects",
			formatItemEffects(itemDef),
			UDim2.new(1, -28, 0, 18),
			UDim2.fromOffset(14, 50),
			12,
			COLOR_GREEN,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left
		)
		effectsLabel.TextTruncate = Enum.TextTruncate.AtEnd

		-- Baris kontrol jumlah + tombol beli (target sentuh >= 48px ramah jempol Mobile)
		local minusButton = newButton(
			card,
			"MinusButton",
			"-",
			UDim2.fromOffset(46, 48),
			UDim2.fromOffset(12, 72),
			COLOR_PANEL_SOFT,
			COLOR_MUTED
		)
		minusButton.TextSize = 18

		local qtyBox = newFrame(card, "QtyBox", UDim2.fromOffset(42, 48), UDim2.fromOffset(64, 72), COLOR_PANEL, 0.1)
		addCorner(qtyBox, 8)
		addStroke(qtyBox, COLOR_MUTED, 1, 0.55)
		local qtyLabel = newLabel(
			qtyBox,
			"QtyLabel",
			"1",
			UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, 0),
			15,
			COLOR_TEXT,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center
		)

		local plusButton = newButton(
			card,
			"PlusButton",
			"+",
			UDim2.fromOffset(46, 48),
			UDim2.fromOffset(112, 72),
			COLOR_PANEL_SOFT,
			COLOR_MUTED
		)
		plusButton.TextSize = 18

		local plusFiveButton = newButton(
			card,
			"PlusFiveButton",
			"+5",
			UDim2.fromOffset(48, 48),
			UDim2.fromOffset(164, 72),
			COLOR_PANEL_SOFT,
			COLOR_ORANGE
		)
		plusFiveButton.TextSize = 14

		local buyButton = newButton(
			card,
			"BuyButton",
			string.format("Beli · $%d", itemDef.price),
			UDim2.fromOffset(146, 48),
			UDim2.new(1, -158, 0, 72),
			COLOR_ORANGE_DARK,
			COLOR_ORANGE
		)

		minusButton.Activated:Connect(function()
			adjustQuantity(itemId, -1)
		end)
		plusButton.Activated:Connect(function()
			adjustQuantity(itemId, 1)
		end)
		plusFiveButton.Activated:Connect(function()
			adjustQuantity(itemId, 5)
		end)
		buyButton.Activated:Connect(function()
			handlePurchaseRequest(itemId)
		end)

		rowsById[itemId] = {
			itemId = itemId,
			card = card,
			nameLabel = nameLabel,
			unitPriceLabel = unitPriceLabel,
			ownedPill = ownedPill,
			ownedLabel = ownedLabel,
			descLabel = descLabel,
			effectsLabel = effectsLabel,
			qtyBox = qtyBox,
			qtyLabel = qtyLabel,
			minusButton = minusButton,
			plusButton = plusButton,
			plusFiveButton = plusFiveButton,
			buyButton = buyButton,
		}
	end

	-- Footer
	local footer = newFrame(modal, "Footer", UDim2.new(1, -32, 0, 50), UDim2.new(0, 16, 1, -56), COLOR_PANEL, 1)
	local footerHint = newLabel(
		footer,
		"FooterHint",
		"Transaksi divalidasi server secara atomik.",
		UDim2.new(1, -162, 1, 0),
		UDim2.fromOffset(0, 0),
		12,
		COLOR_MUTED,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left
	)

	local openInventoryButton = newButton(
		footer,
		"OpenInventoryButton",
		"Buka Inventory",
		UDim2.fromOffset(152, 48),
		UDim2.new(1, -152, 0.5, -24),
		COLOR_PANEL_SOFT,
		COLOR_ACCENT
	)
	openInventoryButton.Activated:Connect(onOpenInventory)

	screenGui.Parent = playerGui

	return {
		screenGui = screenGui,
		root = root,
		modal = modal,
		modalSizeConstraint = modalSizeConstraint,
		titleLabel = titleLabel,
		cashPill = cashPill,
		cashLabel = cashLabel,
		closeButton = closeButton,
		subtitleLabel = subtitleLabel,
		scroller = scroller,
		footer = footer,
		footerHint = footerHint,
		openInventoryButton = openInventoryButton,
		rowsById = rowsById,
	}
end

local function updateResponsiveLayout()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end

	local camera = Workspace.CurrentCamera
	local rootSize = guiRefs.root.AbsoluteSize
	local viewport = if rootSize.X > 0 and rootSize.Y > 0
		then rootSize
		elseif camera ~= nil then camera.ViewportSize
		else Vector2.new(1280, 720)

	local isPortrait = viewport.X < PORTRAIT_WIDTH_THRESHOLD_PX
	if isPortrait then
		-- Mode Portrait (< 410px, terverifikasi 360x640 & 375x667): 2 baris kontrol kartu & footer bertumpuk
		guiRefs.modal.Size = UDim2.fromScale(0.94, 0.90)
		guiRefs.modalSizeConstraint.MinSize = Vector2.new(300, 320)
		guiRefs.modalSizeConstraint.MaxSize = Vector2.new(400, 620)

		guiRefs.titleLabel.Position = UDim2.fromOffset(14, 10)
		guiRefs.titleLabel.Size = UDim2.new(1, -74, 0, 26)
		guiRefs.closeButton.Position = UDim2.new(1, -56, 0, 8)
		guiRefs.closeButton.Size = UDim2.fromOffset(46, 44)
		guiRefs.cashPill.Position = UDim2.fromOffset(14, 40)
		guiRefs.cashPill.Size = UDim2.fromOffset(132, 26)
		guiRefs.subtitleLabel.Position = UDim2.fromOffset(14, 70)
		guiRefs.subtitleLabel.Size = UDim2.new(1, -28, 0, 26)

		guiRefs.scroller.Position = UDim2.fromOffset(14, 100)
		guiRefs.scroller.Size = UDim2.new(1, -28, 1, -192)

		guiRefs.footer.Position = UDim2.new(0, 14, 1, -86)
		guiRefs.footer.Size = UDim2.new(1, -28, 0, 76)
		guiRefs.footerHint.Position = UDim2.fromOffset(0, 0)
		guiRefs.footerHint.Size = UDim2.new(1, 0, 0, 22)
		guiRefs.footerHint.TextXAlignment = Enum.TextXAlignment.Center
		guiRefs.openInventoryButton.Position = UDim2.fromOffset(0, 28)
		guiRefs.openInventoryButton.Size = UDim2.new(1, 0, 0, 46)

		for _, row in pairs(guiRefs.rowsById) do
			row.card.Size = UDim2.new(1, 0, 0, 190)
			row.nameLabel.Position = UDim2.fromOffset(12, 8)
			row.nameLabel.Size = UDim2.new(1, -104, 0, 22)
			row.ownedPill.Position = UDim2.new(1, -86, 0, 8)
			row.ownedPill.Size = UDim2.fromOffset(74, 22)
			row.unitPriceLabel.Position = UDim2.fromOffset(12, 32)
			row.unitPriceLabel.Size = UDim2.fromOffset(88, 18)
			row.unitPriceLabel.TextXAlignment = Enum.TextXAlignment.Left
			row.effectsLabel.Position = UDim2.fromOffset(104, 32)
			row.effectsLabel.Size = UDim2.new(1, -116, 0, 18)
			row.effectsLabel.TextXAlignment = Enum.TextXAlignment.Right
			row.descLabel.Position = UDim2.fromOffset(12, 52)
			row.descLabel.Size = UDim2.new(1, -24, 0, 16)

			row.minusButton.Position = UDim2.new(0.04, 0, 0, 76)
			row.minusButton.Size = UDim2.new(0.21, 0, 0, 46)
			row.qtyBox.Position = UDim2.new(0.275, 0, 0, 76)
			row.qtyBox.Size = UDim2.new(0.20, 0, 0, 46)
			row.plusButton.Position = UDim2.new(0.50, 0, 0, 76)
			row.plusButton.Size = UDim2.new(0.21, 0, 0, 46)
			row.plusFiveButton.Position = UDim2.new(0.735, 0, 0, 76)
			row.plusFiveButton.Size = UDim2.new(0.225, 0, 0, 46)

			row.buyButton.Position = UDim2.new(0.04, 0, 0, 130)
			row.buyButton.Size = UDim2.new(0.92, 0, 0, 48)
		end
	else
		-- Mode Landscape / Layar Lebar (>= 410px)
		guiRefs.modal.Size = UDim2.fromScale(0.92, 0.92)
		guiRefs.modalSizeConstraint.MinSize = Vector2.new(300, 240)
		guiRefs.modalSizeConstraint.MaxSize = Vector2.new(540, 480)

		guiRefs.titleLabel.Position = UDim2.fromOffset(16, 12)
		guiRefs.titleLabel.Size = UDim2.new(1, -206, 0, 32)
		guiRefs.closeButton.Position = UDim2.new(1, -56, 0, 6)
		guiRefs.closeButton.Size = UDim2.fromOffset(48, 44)
		guiRefs.cashPill.Position = UDim2.new(1, -184, 0, 12)
		guiRefs.cashPill.Size = UDim2.fromOffset(120, 32)
		guiRefs.subtitleLabel.Position = UDim2.fromOffset(16, 52)
		guiRefs.subtitleLabel.Size = UDim2.new(1, -32, 0, 18)

		guiRefs.scroller.Position = UDim2.fromOffset(16, 76)
		guiRefs.scroller.Size = UDim2.new(1, -32, 1, -138)

		guiRefs.footer.Position = UDim2.new(0, 16, 1, -56)
		guiRefs.footer.Size = UDim2.new(1, -32, 0, 50)
		guiRefs.footerHint.Position = UDim2.fromOffset(0, 0)
		guiRefs.footerHint.Size = UDim2.new(1, -162, 1, 0)
		guiRefs.footerHint.TextXAlignment = Enum.TextXAlignment.Left
		guiRefs.openInventoryButton.Position = UDim2.new(1, -152, 0.5, -24)
		guiRefs.openInventoryButton.Size = UDim2.fromOffset(152, 48)

		for _, row in pairs(guiRefs.rowsById) do
			row.card.Size = UDim2.new(1, 0, 0, 128)
			row.nameLabel.Position = UDim2.fromOffset(14, 8)
			row.nameLabel.Size = UDim2.new(1, -196, 0, 22)
			row.ownedPill.Position = UDim2.new(1, -88, 0, 8)
			row.ownedPill.Size = UDim2.fromOffset(78, 22)
			row.unitPriceLabel.Position = UDim2.new(1, -182, 0, 8)
			row.unitPriceLabel.Size = UDim2.fromOffset(88, 22)
			row.unitPriceLabel.TextXAlignment = Enum.TextXAlignment.Right
			row.descLabel.Position = UDim2.fromOffset(14, 32)
			row.descLabel.Size = UDim2.new(1, -28, 0, 18)
			row.effectsLabel.Position = UDim2.fromOffset(14, 50)
			row.effectsLabel.Size = UDim2.new(1, -28, 0, 18)
			row.effectsLabel.TextXAlignment = Enum.TextXAlignment.Left

			row.minusButton.Position = UDim2.fromOffset(12, 72)
			row.minusButton.Size = UDim2.fromOffset(46, 48)
			row.qtyBox.Position = UDim2.fromOffset(64, 72)
			row.qtyBox.Size = UDim2.fromOffset(42, 48)
			row.plusButton.Position = UDim2.fromOffset(112, 72)
			row.plusButton.Size = UDim2.fromOffset(46, 48)
			row.plusFiveButton.Position = UDim2.fromOffset(164, 72)
			row.plusFiveButton.Size = UDim2.fromOffset(48, 48)

			row.buyButton.Position = UDim2.new(1, -158, 0, 72)
			row.buyButton.Size = UDim2.fromOffset(146, 48)
		end
	end
end

local function bindViewportLayout()
	viewportScope:Clean()
	updateResponsiveLayout()
	local camera = Workspace.CurrentCamera
	if camera ~= nil then
		viewportScope:Connect(camera:GetPropertyChangedSignal("ViewportSize"), updateResponsiveLayout)
	end
	local guiRefs = refs
	if guiRefs ~= nil then
		viewportScope:Connect(guiRefs.root:GetPropertyChangedSignal("AbsoluteSize"), updateResponsiveLayout)
	end
end

local FoodCourtGuiController = {
	Name = "FoodCourtGuiController",
}

function FoodCourtGuiController:IsOpen(): boolean
	return isOpen
end

function FoodCourtGuiController:Open(anchorPart: BasePart?)
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	if not isEverydayState() then
		HudController:ShowNotification("Tidak Tersedia", ERROR_MESSAGES.InvalidState, "Warning")
		return
	end

	HudController:CloseProfileDrawer()
	InventoryGuiController:Close()
	PostMatchSummaryController:Close()

	modalOpenScope:Clean()
	activeAnchorPart = anchorPart
	isOpen = true
	updateResponsiveLayout()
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
end

function FoodCourtGuiController:Close()
	modalOpenScope:Clean()
	local guiRefs = refs
	if guiRefs == nil then
		return
	end
	isOpen = false
	activeAnchorPart = nil
	guiRefs.modal.Visible = false
end

function FoodCourtGuiController:Toggle(anchorPart: BasePart?)
	if isOpen then
		self:Close()
	else
		self:Open(anchorPart)
	end
end

function FoodCourtGuiController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local guiRefs = buildGui(function()
		self:Close()
	end, function()
		self:Close()
		InventoryGuiController:Open()
	end)
	refs = guiRefs
	bindViewportLayout()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportLayout)

	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		if not isEverydayState() and isOpen then
			self:Close()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and isOpen then
			self:Close()
		end
	end)
end

function FoodCourtGuiController:Start()
	if isStarted then
		return
	end
	isStarted = true

	InteractionController:RegisterHandler("FoodCourt", function(context: InteractionContext)
		self:Open(context.anchorPart)
	end)

	InventoryGuiController:OnOpened(function()
		if isOpen then
			self:Close()
		end
	end)

	ProfileSyncController:Subscribe(function(profile: PlayerProfile, _kind: any)
		lastProfile = profile
		refreshView()
	end)

	-- Tutup otomatis bila pemain berjalan menjauh dari konter Food Court
	task.spawn(function()
		local autoCloseDistance = EconomyConfig.MaxZoneInteractionDistanceStuds + AUTO_CLOSE_EXTRA_STUDS
		while true do
			task.wait(RANGE_POLL_INTERVAL_SEC)
			if isOpen and activeAnchorPart ~= nil then
				if activeAnchorPart.Parent == nil then
					self:Close()
				else
					local playerPos = getPlayerPosition()
					if playerPos ~= nil and (playerPos - activeAnchorPart.Position).Magnitude > autoCloseDistance then
						self:Close()
					end
				end
			end
		end
	end)
end

return FoodCourtGuiController
