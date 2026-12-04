--!strict

-- Penangan ProximityPrompt zona ATDC (Dorm/Training/FoodCourt/Medical/Stadium).
-- Milestone 2: menampilkan info interaksi lewat toast HUD. Controller milestone berikutnya (M3 FoodCourt,
-- M4 Recovery, M5 Training, M6 Race) mendaftarkan handler lewat RegisterHandler() untuk menggantikan perilaku default.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local AttributeConfig = require(Shared.Config.AttributeConfig)
local ConditionConfig = require(Shared.Config.ConditionConfig)
local EconomyConfig = require(Shared.Config.EconomyConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)

local HudController = require(script.Parent.HudController)

type ZoneId = ATDCZoneConfig.ZoneId
type InteractionType = ATDCZoneConfig.InteractionType
type MainAttributeId = PlayerProfileTypes.MainAttributeId
type RecoveryActionType = PlayerProfileTypes.RecoveryActionType
type EventType = RunningMatchTypes.EventType

export type InteractionContext = {
	prompt: ProximityPrompt,
	anchorPart: BasePart,
	zoneId: ZoneId,
	anchorId: string,
	interactionType: InteractionType,
	recoveryActionType: RecoveryActionType?,
	attributeId: MainAttributeId?,
	drillId: string?,
	eventType: EventType?,
}

export type InteractionHandler = (context: InteractionContext) -> ()

local TRIGGER_DEBOUNCE_SEC = 0.4

local VALID_INTERACTION_TYPES: { [string]: boolean } = table.freeze({
	Recovery = true,
	Training = true,
	FoodCourt = true,
	RaceRegistration = true,
	PortalPlaceholder = true,
})

local VALID_RECOVERY_ACTIONS: { [string]: boolean } = table.freeze({
	DormRest = true,
	GymRecovery = true,
	MedicalPaid = true,
	MedicalFree = true,
})

local RECOVERY_TITLES: { [string]: string } = table.freeze({
	DormRest = "Dorm Rest / Sleep",
	GymRecovery = "Gym Recovery",
	MedicalPaid = "Perawatan Cepat",
	MedicalFree = "Perawatan Subsidi",
})

local localPlayer = Players.LocalPlayer

local handlersByType: { [string]: InteractionHandler } = {}
local lastTriggerClock = 0
local isInitialized = false
local isStarted = false

local function isEverydayState(): boolean
	local state = localPlayer:GetAttribute("ActivityState")
	return state == nil or state == "EverydayATDC"
end

local function syncPromptAvailability()
	ProximityPromptService.Enabled = isEverydayState()
end

local function buildContext(prompt: ProximityPrompt): InteractionContext?
	local anchor = prompt.Parent
	if anchor == nil or not anchor:IsA("BasePart") then
		return nil
	end

	local zoneRaw = anchor:GetAttribute("ZoneId")
	local anchorIdRaw = anchor:GetAttribute("AnchorId")
	local typeRaw = anchor:GetAttribute("InteractionType")
	if type(zoneRaw) ~= "string" or type(anchorIdRaw) ~= "string" or type(typeRaw) ~= "string" then
		return nil
	end
	if ATDCZoneConfig.Zones[zoneRaw] == nil or VALID_INTERACTION_TYPES[typeRaw] ~= true then
		return nil
	end

	local recoveryRaw = anchor:GetAttribute("RecoveryActionType")
	local recoveryActionType: RecoveryActionType? = nil
	if type(recoveryRaw) == "string" and VALID_RECOVERY_ACTIONS[recoveryRaw] == true then
		recoveryActionType = recoveryRaw :: RecoveryActionType
	end

	local attributeRaw = anchor:GetAttribute("AttributeId")
	local attributeId: MainAttributeId? = nil
	if type(attributeRaw) == "string" then
		for _, candidate in AttributeConfig.MainAttributesOrder do
			if candidate == attributeRaw then
				attributeId = candidate
			end
		end
	end

	local drillRaw = anchor:GetAttribute("DrillId")
	local drillId: string? = if type(drillRaw) == "string" then drillRaw else nil

	local eventRaw = anchor:GetAttribute("EventType")
	local eventType: EventType? = nil
	if eventRaw == "100m" then
		eventType = "100m"
	elseif eventRaw == "400m" then
		eventType = "400m"
	end

	return {
		prompt = prompt,
		anchorPart = anchor,
		zoneId = zoneRaw :: ZoneId,
		anchorId = anchorIdRaw,
		interactionType = typeRaw :: InteractionType,
		recoveryActionType = recoveryActionType,
		attributeId = attributeId,
		drillId = drillId,
		eventType = eventType,
	}
end

-- ---------------------------------------------------------------------------
-- Perilaku default Milestone 2 (informasi saja)
-- ---------------------------------------------------------------------------

local function describeRecovery(actionType: RecoveryActionType): (string, string)
	local config = ConditionConfig.RecoveryActions[actionType]
	local effects: { string } = {}
	if config.energyDelta ~= 0 then
		table.insert(effects, string.format("%+d Energy", config.energyDelta))
	end
	if config.fatigueDelta ~= 0 then
		table.insert(effects, string.format("%+d Fatigue", config.fatigueDelta))
	end
	if config.injuryRiskDelta ~= 0 then
		table.insert(effects, string.format("%+d InjuryRisk", config.injuryRiskDelta))
	end
	if config.fitnessDelta ~= 0 then
		table.insert(effects, string.format("%+.1f Fitness", config.fitnessDelta))
	end
	if config.clearInjury then
		table.insert(effects, "sembuhkan cedera")
	end
	if config.clockAdvanceSec > 0 then
		table.insert(effects, string.format("jam karakter +%d jam", config.clockAdvanceSec / 3600))
	end

	local cost = if config.costCash == 0 then "Gratis" else string.format("%d Cash", config.costCash)
	local message = string.format("%s · %ds · %s.", cost, config.durationSec, table.concat(effects, ", "))
	return RECOVERY_TITLES[actionType] or actionType, message
end

local function showDefaultFeedback(context: InteractionContext)
	local interactionType = context.interactionType

	if interactionType == "PortalPlaceholder" then
		HudController:ShowNotification(
			"PortalHub — Segera Hadir",
			"Portal multi-sport & multi-place dibuka pada Fase 2.",
			"Info"
		)
	elseif interactionType == "FoodCourt" then
		local names: { string } = {}
		for _, itemId in FoodCatalog.OrderedIds do
			table.insert(names, FoodCatalog.Items[itemId].displayName)
		end
		HudController:ShowNotification(
			"Kantin Nutrisi ATDC",
			table.concat(names, ", ") .. ". Mendekatlah untuk membuka katalog makanan.",
			"Info"
		)
	elseif interactionType == "Recovery" then
		local actionType = context.recoveryActionType
		if actionType == nil then
			return
		end
		local title, message = describeRecovery(actionType)
		HudController:ShowNotification(title, message, "Info")
	elseif interactionType == "Training" then
		local drillId = context.drillId
		local drill = if drillId ~= nil then TrainingConfig.Drills[drillId] else nil
		if drill == nil or context.attributeId == nil then
			return
		end
		HudController:ShowNotification(
			drill.displayName,
			string.format(
				"Melatih %s · $%d Cash, -%d Energy. Mendekatlah untuk membuka panel latihan.",
				context.attributeId,
				TrainingConfig.SessionFeeCash,
				TrainingConfig.EnergyCost
			),
			"Info"
		)
	elseif interactionType == "RaceRegistration" then
		local eventType = context.eventType
		local rewards = if eventType ~= nil then EconomyConfig.MatchRewards[eventType] else nil
		if eventType == nil or rewards == nil then
			return
		end
		HudController:ShowNotification(
			string.format("Heat %s", eventType),
			string.format(
				"Gratis · hadiah %d–%d Cash. Mendekatlah untuk membuka papan pendaftaran.",
				rewards.participation,
				rewards.placement[1] or rewards.participation
			),
			"Info"
		)
	end
end

local function handlePromptTriggered(prompt: ProximityPrompt, playerWhoTriggered: Player)
	if playerWhoTriggered ~= localPlayer then
		return
	end

	local now = os.clock()
	if (now - lastTriggerClock) < TRIGGER_DEBOUNCE_SEC then
		return
	end
	lastTriggerClock = now

	if not isEverydayState() then
		HudController:ShowNotification(
			"Tidak Tersedia",
			"Selesaikan aktivitas yang sedang berjalan terlebih dahulu.",
			"Warning"
		)
		return
	end

	local context = buildContext(prompt)
	if context == nil then
		return
	end

	local handler = handlersByType[context.interactionType]
	if handler ~= nil then
		handler(context)
		return
	end
	showDefaultFeedback(context)
end

local InteractionController = {
	Name = "InteractionController",
}

function InteractionController:RegisterHandler(interactionType: InteractionType, handler: InteractionHandler): () -> ()
	handlersByType[interactionType] = handler
	return function()
		if handlersByType[interactionType] == handler then
			handlersByType[interactionType] = nil
		end
	end
end

function InteractionController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	ProximityPromptService.PromptTriggered:Connect(handlePromptTriggered)
	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(syncPromptAvailability)
end

function InteractionController:Start()
	if isStarted then
		return
	end
	isStarted = true

	syncPromptAvailability()
end

return InteractionController
