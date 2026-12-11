--!strict

-- Otoritas pembelian makanan/minuman di FoodCourtZone (SRS FR-INV-01):
-- validasi status EverydayATDC, jarak <= 14 studs dari FoodCourtCounter, katalog, kuantitas 1..20, dan transaksi atomik Cash -> Inventory.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local EconomyConfig = require(Shared.Config.EconomyConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)

local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type PurchaseFoodItemResponse = NetworkTypes.PurchaseFoodItemResponse

local FOOD_COURT_ANCHOR_ID = "FoodCourtCounter"

local isInitialized = false
local isStarted = false

local function isValidPurchaseQuantity(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and math.floor(value) == value
		and value >= 1
		and value <= EconomyConfig.MaxFoodPurchaseQuantity
end

local function buildPurchaseReason(itemId: string, quantity: number): string
	if quantity == 1 then
		return "Food_" .. itemId
	end
	return string.format("Food_%s_x%d", itemId, quantity)
end

local FoodCourtService = {
	Name = "FoodCourtService",
}

function FoodCourtService:PurchaseItem(player: Player, itemId: string, quantity: number): PurchaseFoodItemResponse
	if not PlayerStateService:IsInEverydayATDC(player) then
		return {
			ok = false,
			reason = "InvalidState",
			newCash = nil,
			newQty = nil,
		}
	end

	local inRange, distanceReason = ZoneValidationSystem.ValidateAnchorDistance(
		player,
		FOOD_COURT_ANCHOR_ID,
		EconomyConfig.MaxZoneInteractionDistanceStuds
	)
	if not inRange then
		return {
			ok = false,
			reason = distanceReason or "TooFar",
			newCash = nil,
			newQty = nil,
		}
	end

	local itemDef = FoodCatalog.GetItem(itemId)
	if itemDef == nil then
		return {
			ok = false,
			reason = "InvalidItem",
			newCash = nil,
			newQty = nil,
		}
	end

	if not isValidPurchaseQuantity(quantity) then
		return {
			ok = false,
			reason = "InvalidQuantity",
			newCash = nil,
			newQty = nil,
		}
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {
			ok = false,
			reason = "ProfileNotReady",
			newCash = nil,
			newQty = nil,
		}
	end

	local totalCost = itemDef.price * quantity
	if not EconomyService:CanAfford(player, totalCost) then
		return {
			ok = false,
			reason = "InsufficientCash",
			newCash = EconomyService:GetCash(player),
			newQty = InventoryService:GetItemQuantity(player, itemDef.id),
		}
	end

	local spendOk = false
	local newCash: number? = nil
	local spendReason: string? = nil
	local addOk = false
	local newQty: number? = nil
	local addReason: string? = nil

	PlayerDataService:RunBatch(player, function()
		spendOk, newCash, spendReason =
			EconomyService:SpendCash(player, totalCost, buildPurchaseReason(itemDef.id, quantity))
		if not spendOk then
			return
		end

		addOk, newQty, addReason = InventoryService:AddItem(player, itemDef.id, quantity)
		if not addOk then
			-- Kompensasi refund agar saldo tidak terpotong jika penambahan stok gagal
			EconomyService:AddCash(player, totalCost, "Refund_Food_" .. itemDef.id)
		end
	end)

	if not spendOk then
		return {
			ok = false,
			reason = spendReason or "InsufficientCash",
			newCash = newCash,
			newQty = InventoryService:GetItemQuantity(player, itemDef.id),
		}
	end

	if not addOk then
		return {
			ok = false,
			reason = addReason or "InventoryError",
			newCash = EconomyService:GetCash(player),
			newQty = InventoryService:GetItemQuantity(player, itemDef.id),
		}
	end

	return {
		ok = true,
		reason = nil,
		newCash = newCash,
		newQty = newQty,
	}
end

function FoodCourtService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local purchaseRemote = Remotes.GetFunction("PurchaseFoodItem")
	purchaseRemote.OnServerInvoke = function(player: Player, payload: any): PurchaseFoodItemResponse
		if not Remotes.CheckRateLimit(player, "PurchaseFoodItem") then
			return {
				ok = false,
				reason = "RateLimited",
				newCash = nil,
				newQty = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.itemId) ~= "string" or type(payload.quantity) ~= "number" then
			return {
				ok = false,
				reason = "InvalidPayload",
				newCash = nil,
				newQty = nil,
			}
		end

		return self:PurchaseItem(player, payload.itemId, payload.quantity)
	end
end

function FoodCourtService:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return FoodCourtService
