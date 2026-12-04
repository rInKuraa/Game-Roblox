--!strict

-- Otoritas mutasi Atribut 2 Lapis (5 Atribut Utama + 3 Atribut Lari), AthleticPotential,
-- OverallRating, dan CareerStage di server (SRS FR-ATTR-01..04).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)

local PlayerDataService = require(script.Parent.PlayerDataService)

type CareerStage = PlayerProfileTypes.CareerStage
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type MainAttributeId = PlayerProfileTypes.MainAttributeId
type MainAttributes = PlayerProfileTypes.MainAttributes
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type RunningAttributeId = PlayerProfileTypes.RunningAttributeId
type RunningSportAttributes = PlayerProfileTypes.RunningSportAttributes
type EventType = RunningMatchTypes.EventType
type SportGainMap = NetworkTypes.SportGainMap

export type TrainingGainResult = {
	attributeId: MainAttributeId,
	tier: string,
	statGain: number,
	newValue: number,
	streakUsed: number,
	overallRating: number,
	careerStage: CareerStage,
}

local VALID_MAIN_ATTRIBUTES: { [string]: boolean } = table.freeze({
	Strength = true,
	Speed = true,
	Stamina = true,
	Agility = true,
	Coordination = true,
})

local VALID_RUNNING_ATTRIBUTES: { [string]: boolean } = table.freeze({
	SprintTechnique = true,
	EnduranceRunning = true,
	RunningEfficiency = true,
})

local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function cloneMainAttributes(attrs: MainAttributes): MainAttributes
	return {
		Strength = attrs.Strength,
		Speed = attrs.Speed,
		Stamina = attrs.Stamina,
		Agility = attrs.Agility,
		Coordination = attrs.Coordination,
	}
end

local function cloneRunningAttributes(attrs: RunningSportAttributes): RunningSportAttributes
	return {
		SprintTechnique = attrs.SprintTechnique,
		EnduranceRunning = attrs.EnduranceRunning,
		RunningEfficiency = attrs.RunningEfficiency,
	}
end

local function syncCareerAttributes(player: Player, profile: PlayerProfile)
	player:SetAttribute("OverallRating", profile.career.overallRating)
	player:SetAttribute("CareerStage", profile.career.stage)
end

local AttributeService = {
	Name = "AttributeService",
}

function AttributeService:IsValidMainAttribute(attributeId: any): boolean
	return type(attributeId) == "string" and VALID_MAIN_ATTRIBUTES[attributeId] == true
end

function AttributeService:IsValidRunningAttribute(attributeId: any): boolean
	return type(attributeId) == "string" and VALID_RUNNING_ATTRIBUTES[attributeId] == true
end

function AttributeService:GetMainAttributes(player: Player): MainAttributes?
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return cloneMainAttributes(profile.attributes)
end

function AttributeService:GetRunningAttributes(player: Player): RunningSportAttributes?
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return cloneRunningAttributes(profile.sportAttributes.Athletics_Running)
end

function AttributeService:GetMainAttribute(player: Player, attributeId: MainAttributeId): number?
	if not self:IsValidMainAttribute(attributeId) then
		return nil
	end
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return profile.attributes[attributeId]
end

function AttributeService:GetRunningAttribute(player: Player, attributeId: RunningAttributeId): number?
	if not self:IsValidRunningAttribute(attributeId) then
		return nil
	end
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return profile.sportAttributes.Athletics_Running[attributeId]
end

function AttributeService:ComputeAlignmentScore(attributes: MainAttributes, runningAttrId: RunningAttributeId): number
	return FormulaPreviewUtil.computeAlignmentScore(attributes, runningAttrId)
end

function AttributeService:ComputePotentialMultiplier(
	attributes: MainAttributes,
	runningAttrId: RunningAttributeId
): number
	return FormulaPreviewUtil.computePotentialMultiplier(attributes, runningAttrId)
end

function AttributeService:GetPlayerPotentialMultiplier(player: Player, runningAttrId: RunningAttributeId): number?
	if not self:IsValidRunningAttribute(runningAttrId) then
		return nil
	end
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, runningAttrId)
end

function AttributeService:ComputeOverallRating(attributes: MainAttributes, runningAttrs: RunningSportAttributes): number
	return FormulaPreviewUtil.computeOverallRating(attributes, runningAttrs)
end

function AttributeService:ResolveCareerStage(overallRating: number): CareerStage
	return FormulaPreviewUtil.resolveCareerStage(overallRating)
end

function AttributeService:GetOverallAndStage(player: Player): (number?, CareerStage?)
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil, nil
	end
	return profile.career.overallRating, profile.career.stage
end

function AttributeService:AddMainAttribute(
	player: Player,
	attributeId: MainAttributeId,
	delta: number
): (boolean, number?, number?, string?)
	if not self:IsValidMainAttribute(attributeId) then
		return false, nil, nil, "InvalidAttribute"
	end
	if not isFiniteNumber(delta) then
		return false, nil, nil, "InvalidDelta"
	end

	local appliedGain = 0
	local newValue = AttributeConfig.DefaultMainValue

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local oldValue = profile.attributes[attributeId]
		newValue = MathUtil.clampAttribute(oldValue + delta)
		appliedGain = MathUtil.round2(newValue - oldValue)
		profile.attributes[attributeId] = newValue
	end)

	if not ok then
		return false, nil, nil, "ProfileNotReady"
	end

	local updatedProfile = PlayerDataService:GetProfile(player)
	if updatedProfile ~= nil then
		syncCareerAttributes(player, updatedProfile)
	end

	return true, appliedGain, newValue, nil
end

function AttributeService:SetMainAttribute(
	player: Player,
	attributeId: MainAttributeId,
	value: number
): (boolean, number?, string?)
	if not self:IsValidMainAttribute(attributeId) then
		return false, nil, "InvalidAttribute"
	end
	if not isFiniteNumber(value) then
		return false, nil, "InvalidValue"
	end

	local clamped = MathUtil.clampAttribute(value)
	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		profile.attributes[attributeId] = clamped
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	local updatedProfile = PlayerDataService:GetProfile(player)
	if updatedProfile ~= nil then
		syncCareerAttributes(player, updatedProfile)
	end

	return true, clamped, nil
end

function AttributeService:AddRunningAttribute(
	player: Player,
	attributeId: RunningAttributeId,
	delta: number,
	applyPotentialMultiplier: boolean?
): (boolean, number?, number?, string?)
	if not self:IsValidRunningAttribute(attributeId) then
		return false, nil, nil, "InvalidAttribute"
	end
	if not isFiniteNumber(delta) then
		return false, nil, nil, "InvalidDelta"
	end

	local appliedGain = 0
	local newValue = AttributeConfig.DefaultSportValue

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local effectiveDelta = delta
		if applyPotentialMultiplier == true and delta > 0 then
			local mult = FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, attributeId)
			effectiveDelta = delta * mult
		end

		local runningAttrs = profile.sportAttributes.Athletics_Running
		local oldValue = runningAttrs[attributeId]
		newValue = MathUtil.clampAttribute(oldValue + effectiveDelta)
		appliedGain = MathUtil.round2(newValue - oldValue)
		runningAttrs[attributeId] = newValue
	end)

	if not ok then
		return false, nil, nil, "ProfileNotReady"
	end

	local updatedProfile = PlayerDataService:GetProfile(player)
	if updatedProfile ~= nil then
		syncCareerAttributes(player, updatedProfile)
	end

	return true, appliedGain, newValue, nil
end

-- Menerapkan hasil sesi latihan (SRS FR-TRN-03): StatGain + DiminishingFactor harian + counter sesi.
function AttributeService:ApplyTrainingGain(
	player: Player,
	attributeId: MainAttributeId,
	rawScore: number,
	conditionOverride: ConditionSnapshot?,
	facilityMod: number?
): (boolean, TrainingGainResult?, string?)
	if not self:IsValidMainAttribute(attributeId) then
		return false, nil, "InvalidAttribute"
	end
	if not isFiniteNumber(rawScore) then
		return false, nil, "InvalidScore"
	end

	local result: TrainingGainResult? = nil

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local streakUsed = profile.trainingTracker.dailyStreakByAttr[attributeId] or 0
		local condition = conditionOverride or profile.condition
		local tier = FormulaPreviewUtil.resolveTrainingPerformanceTier(rawScore)
		local gain = FormulaPreviewUtil.previewTrainingStatGain(rawScore, condition, streakUsed, facilityMod)

		local oldValue = profile.attributes[attributeId]
		local newValue = MathUtil.clampAttribute(oldValue + gain)
		local appliedGain = MathUtil.round2(newValue - oldValue)

		profile.attributes[attributeId] = newValue
		profile.trainingTracker.dailyStreakByAttr[attributeId] = streakUsed + 1
		profile.statsSummary.totalTrainingSessions += 1

		local nextRating =
			FormulaPreviewUtil.computeOverallRating(profile.attributes, profile.sportAttributes.Athletics_Running)
		local nextStage = FormulaPreviewUtil.resolveCareerStage(nextRating)

		result = {
			attributeId = attributeId,
			tier = tier.name,
			statGain = appliedGain,
			newValue = newValue,
			streakUsed = streakUsed,
			overallRating = nextRating,
			careerStage = nextStage,
		}
	end)

	if not ok or result == nil then
		return false, nil, "ProfileNotReady"
	end

	local updatedProfile = PlayerDataService:GetProfile(player)
	if updatedProfile ~= nil then
		syncCareerAttributes(player, updatedProfile)
	end

	return true, result, nil
end

-- Distribusi XP 3 Atribut Khusus Lari pasca-lomba dikalikan AthleticPotential (SRS FR-ATTR-03).
function AttributeService:ApplyPostMatchRunningXp(
	player: Player,
	eventType: EventType,
	placement: number
): (boolean, SportGainMap?, string?)
	local eventCfg = RunningMatchConfig.Events[eventType]
	if eventCfg == nil then
		return false, nil, "InvalidEventType"
	end
	if not isFiniteNumber(placement) or placement < 1 then
		return false, nil, "InvalidPlacement"
	end

	local roundedPlacement = math.floor(placement)
	local placementBonus = eventCfg.placementSportBonus[roundedPlacement] or 0
	local baseSportGain = eventCfg.baseSportGain + placementBonus

	local gains: SportGainMap = {
		SprintTechnique = 0,
		EnduranceRunning = 0,
		RunningEfficiency = 0,
	}

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local runningAttrs = profile.sportAttributes.Athletics_Running

		local sprintMult = FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, "SprintTechnique")
		local sprintOld = runningAttrs.SprintTechnique
		local sprintNew =
			MathUtil.clampAttribute(sprintOld + baseSportGain * eventCfg.xpWeights.SprintTechnique * sprintMult)
		runningAttrs.SprintTechnique = sprintNew
		gains.SprintTechnique = MathUtil.round2(sprintNew - sprintOld)

		local enduranceMult = FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, "EnduranceRunning")
		local enduranceOld = runningAttrs.EnduranceRunning
		local enduranceNew =
			MathUtil.clampAttribute(enduranceOld + baseSportGain * eventCfg.xpWeights.EnduranceRunning * enduranceMult)
		runningAttrs.EnduranceRunning = enduranceNew
		gains.EnduranceRunning = MathUtil.round2(enduranceNew - enduranceOld)

		local efficiencyMult = FormulaPreviewUtil.computePotentialMultiplier(profile.attributes, "RunningEfficiency")
		local efficiencyOld = runningAttrs.RunningEfficiency
		local efficiencyNew = MathUtil.clampAttribute(
			efficiencyOld + baseSportGain * eventCfg.xpWeights.RunningEfficiency * efficiencyMult
		)
		runningAttrs.RunningEfficiency = efficiencyNew
		gains.RunningEfficiency = MathUtil.round2(efficiencyNew - efficiencyOld)
	end)

	if not ok then
		return false, nil, "ProfileNotReady"
	end

	local updatedProfile = PlayerDataService:GetProfile(player)
	if updatedProfile ~= nil then
		syncCareerAttributes(player, updatedProfile)
	end

	return true, gains, nil
end

function AttributeService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	PlayerDataService:OnProfileLoaded(function(player: Player, profile: PlayerProfile)
		syncCareerAttributes(player, profile)
	end)
end

function AttributeService:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return AttributeService
