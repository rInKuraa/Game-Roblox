--!strict

-- Otoritas Inventory unlimited stackable tanpa kedaluwarsa & aksi konsumsi kapan saja saat EverydayATDC (SRS FR-INV-02).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local FoodCatalog = require(Shared.Config.FoodCatalog)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local MathUtil = require(Shared.Util.MathUtil)

local ConditionService = require(script.Parent.ConditionService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type ActiveInjuryData = PlayerProfileTypes.ActiveInjuryData
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ConsumeFoodItemResponse = NetworkTypes.ConsumeFoodItemResponse

local isInitialized = false
local isStarted = false

local function isValidPositiveInteger(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value >= 1
		and math.floor(value) == value
end

local function cloneCondition(condition: ConditionSnapshot): ConditionSnapshot
	local injuryCopy: ActiveInjuryData? = nil
	if condition.activeInjury ~= nil then
		injuryCopy = {
			injuryId = condition.activeInjury.injuryId,
			severity = condition.activeInjury.severity,
			remainingSec = condition.activeInjury.remainingSec,
		}
	end

	return {
		energy = condition.energy,
		fatigue = condition.fatigue,
		fitness = condition.fitness,
		hunger = condition.hunger,
		injuryRisk = condition.injuryRisk,
		activeInjury = injuryCopy,
	}
end

local InventoryService = {
	Name = "InventoryService",
}

function InventoryService:GetItemQuantity(player: Player, itemId: string): number
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return 0
	end
	local qty = profile.inventory.consumables[itemId]
	if type(qty) ~= "number" or qty <= 0 then
		return 0
	end
	return math.floor(qty)
end

function InventoryService:GetAllConsumables(player: Player): { [string]: number }
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {}
	end

	local copy: { [string]: number } = {}
	for itemId, qty in pairs(profile.inventory.consumables) do
		if type(qty) == "number" and qty > 0 then
			copy[itemId] = math.floor(qty)
		end
	end
	return copy
end

function InventoryService:AddItem(player: Player, itemId: string, quantity: number): (boolean, number?, string?)
	if FoodCatalog.GetItem(itemId) == nil then
		return false, nil, "InvalidItem"
	end
	if not isValidPositiveInteger(quantity) then
		return false, nil, "InvalidQuantity"
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false, nil, "ProfileNotReady"
	end

	local newQty = 0
	local ok = PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		local current = targetProfile.inventory.consumables[itemId] or 0
		newQty = math.floor(current) + quantity
		targetProfile.inventory.consumables[itemId] = newQty
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	return true, newQty, nil
end

function InventoryService:RemoveItem(player: Player, itemId: string, quantity: number): (boolean, number?, string?)
	if FoodCatalog.GetItem(itemId) == nil then
		return false, nil, "InvalidItem"
	end
	if not isValidPositiveInteger(quantity) then
		return false, nil, "InvalidQuantity"
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false, nil, "ProfileNotReady"
	end

	local currentQty = profile.inventory.consumables[itemId] or 0
	if currentQty < quantity then
		return false, currentQty, "OutOfStock"
	end

	local newQty = currentQty
	local removed = false
	local ok = PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		local stock = targetProfile.inventory.consumables[itemId] or 0
		if stock < quantity then
			newQty = stock
			return
		end
		newQty = math.floor(stock) - quantity
		if newQty <= 0 then
			newQty = 0
			targetProfile.inventory.consumables[itemId] = nil
		else
			targetProfile.inventory.consumables[itemId] = newQty
		end
		removed = true
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	if not removed then
		return false, newQty, "OutOfStock"
	end

	return true, newQty, nil
end

function InventoryService:ConsumeItem(player: Player, itemId: string): ConsumeFoodItemResponse
	if not PlayerStateService:IsInEverydayATDC(player) then
		return {
			ok = false,
			reason = "InvalidState",
			condition = nil,
		}
	end

	local itemDef = FoodCatalog.GetItem(itemId)
	if itemDef == nil then
		return {
			ok = false,
			reason = "InvalidItem",
			condition = nil,
		}
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {
			ok = false,
			reason = "ProfileNotReady",
			condition = nil,
		}
	end

	local currentStock = profile.inventory.consumables[itemId] or 0
	if currentStock < 1 then
		return {
			ok = false,
			reason = "OutOfStock",
			condition = nil,
		}
	end

	local consumed = false
	local updatedCondition: ConditionSnapshot? = nil

	local ok = PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		local stock = targetProfile.inventory.consumables[itemId] or 0
		if stock < 1 then
			return
		end

		local nextStock = math.floor(stock) - 1
		if nextStock <= 0 then
			targetProfile.inventory.consumables[itemId] = nil
		else
			targetProfile.inventory.consumables[itemId] = nextStock
		end

		local cond = targetProfile.condition
		cond.energy = MathUtil.clampCondition(cond.energy + itemDef.energy)
		cond.hunger = MathUtil.clampCondition(cond.hunger + itemDef.hunger)
		cond.fatigue = MathUtil.clampCondition(cond.fatigue + itemDef.fatigue)

		updatedCondition = cloneCondition(cond)
		consumed = true
	end)

	if not ok then
		return {
			ok = false,
			reason = "ProfileNotReady",
			condition = nil,
		}
	end

	if not consumed then
		return {
			ok = false,
			reason = "OutOfStock",
			condition = nil,
		}
	end

	ConditionService:SyncConditionAttribute(player)

	return {
		ok = true,
		reason = nil,
		condition = updatedCondition,
	}
end

function InventoryService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local consumeRemote = Remotes.GetFunction("ConsumeFoodItem")
	consumeRemote.OnServerInvoke = function(player: Player, payload: any): ConsumeFoodItemResponse
		if not Remotes.CheckRateLimit(player, "ConsumeFoodItem") then
			return {
				ok = false,
				reason = "RateLimited",
				condition = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.itemId) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
				condition = nil,
			}
		end

		return self:ConsumeItem(player, payload.itemId)
	end
end

function InventoryService:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return InventoryService
