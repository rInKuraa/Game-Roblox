--!strict

-- Otoritas ekonomi Cash di server (SRS FR-ECON-01 & FR-ECON-02):
-- validasi saldo sebelum pengurangan, mutasi atomik, dan pencatatan ring buffer transactionLog (maks 50 entri).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local EconomyConfig = require(Shared.Config.EconomyConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)

local PlayerDataService = require(script.Parent.PlayerDataService)

type PlayerProfile = PlayerProfileTypes.PlayerProfile
type TransactionEntry = PlayerProfileTypes.TransactionEntry
type TransactionKind = PlayerProfileTypes.TransactionKind

local MAX_REASON_LENGTH = 64

local isInitialized = false
local isStarted = false

local function isValidNonNegativeInteger(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value >= 0
		and math.floor(value) == value
end

local function isValidPositiveInteger(value: any): boolean
	return isValidNonNegativeInteger(value) and (value :: number) > 0
end

local function sanitizeReason(reason: any): string
	if type(reason) ~= "string" then
		return "Unknown"
	end
	local trimmed = string.gsub(reason, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return "Unknown"
	end
	if #trimmed > MAX_REASON_LENGTH then
		return string.sub(trimmed, 1, MAX_REASON_LENGTH)
	end
	return trimmed
end

local function appendTransaction(
	profile: PlayerProfile,
	kind: TransactionKind,
	amount: number,
	balanceAfter: number,
	reason: string
)
	local entry: TransactionEntry = {
		timestamp = os.time(),
		kind = kind,
		amount = amount,
		balanceAfter = balanceAfter,
		reason = reason,
	}

	local logList = profile.transactionLog
	table.insert(logList, entry)

	local maxEntries = EconomyConfig.MaxTransactionLogEntries
	while #logList > maxEntries do
		table.remove(logList, 1)
	end
end

local EconomyService = {
	Name = "EconomyService",
}

function EconomyService:GetCash(player: Player): number
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return 0
	end
	return profile.wallet.cash
end

function EconomyService:CanAfford(player: Player, amount: number): boolean
	if not isValidNonNegativeInteger(amount) then
		return false
	end
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false
	end
	return profile.wallet.cash >= amount
end

function EconomyService:AddCash(player: Player, amount: number, reason: string): (boolean, number?, string?)
	if not isValidPositiveInteger(amount) then
		return false, nil, "InvalidAmount"
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false, nil, "ProfileNotReady"
	end

	local cleanReason = sanitizeReason(reason)
	local newCash = 0

	local ok = PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		targetProfile.wallet.cash = math.max(0, targetProfile.wallet.cash + amount)
		newCash = targetProfile.wallet.cash
		appendTransaction(targetProfile, "Income", amount, newCash, cleanReason)
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	return true, newCash, nil
end

function EconomyService:SpendCash(player: Player, amount: number, reason: string): (boolean, number?, string?)
	if not isValidPositiveInteger(amount) then
		return false, nil, "InvalidAmount"
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false, nil, "ProfileNotReady"
	end

	if profile.wallet.cash < amount then
		return false, profile.wallet.cash, "InsufficientCash"
	end

	local cleanReason = sanitizeReason(reason)
	local newCash = profile.wallet.cash
	local deducted = false

	local ok = PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		if targetProfile.wallet.cash < amount then
			newCash = targetProfile.wallet.cash
			return
		end
		targetProfile.wallet.cash -= amount
		newCash = targetProfile.wallet.cash
		deducted = true
		appendTransaction(targetProfile, "Expense", amount, newCash, cleanReason)
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	if not deducted then
		return false, newCash, "InsufficientCash"
	end

	return true, newCash, nil
end

function EconomyService:GetTransactionLog(player: Player): { TransactionEntry }
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {}
	end

	local copy: { TransactionEntry } = table.create(#profile.transactionLog)
	for index, entry in ipairs(profile.transactionLog) do
		copy[index] = {
			timestamp = entry.timestamp,
			kind = entry.kind,
			amount = entry.amount,
			balanceAfter = entry.balanceAfter,
			reason = entry.reason,
		}
	end
	return copy
end

function EconomyService:Init()
	if isInitialized then
		return
	end
	isInitialized = true
end

function EconomyService:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return EconomyService
