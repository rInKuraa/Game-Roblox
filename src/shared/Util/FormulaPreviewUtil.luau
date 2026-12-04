--!strict

local AttributeConfig = require(script.Parent.Parent.Config.AttributeConfig)
local ConditionConfig = require(script.Parent.Parent.Config.ConditionConfig)
local EconomyConfig = require(script.Parent.Parent.Config.EconomyConfig)
local TrainingConfig = require(script.Parent.Parent.Config.TrainingConfig)
local PlayerProfileTypes = require(script.Parent.Parent.Types.PlayerProfileTypes)
local RunningMatchTypes = require(script.Parent.Parent.Types.RunningMatchTypes)
local MathUtil = require(script.Parent.MathUtil)

type MainAttributes = PlayerProfileTypes.MainAttributes
type RunningSportAttributes = PlayerProfileTypes.RunningSportAttributes
type RunningAttributeId = PlayerProfileTypes.RunningAttributeId
type CareerStage = PlayerProfileTypes.CareerStage
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type ConditionTier = PlayerProfileTypes.ConditionTier
type ConditionTierConfig = ConditionConfig.ConditionTierConfig
type EventType = RunningMatchTypes.EventType

export type PerformanceTierResult = {
	name: string,
	multiplier: number,
}

local function computeAlignmentScore(attributes: MainAttributes, runningAttrId: RunningAttributeId): number
	local weights = AttributeConfig.AlignmentWeights[runningAttrId]
	local raw = weights.Strength * attributes.Strength
		+ weights.Speed * attributes.Speed
		+ weights.Stamina * attributes.Stamina
		+ weights.Agility * attributes.Agility
		+ weights.Coordination * attributes.Coordination
	return MathUtil.clampAttribute(raw)
end

local function computePotentialMultiplier(attributes: MainAttributes, runningAttrId: RunningAttributeId): number
	local alignment = computeAlignmentScore(attributes, runningAttrId)
	return AttributeConfig.PotentialBase + AttributeConfig.PotentialScale * (alignment / 100)
end

local function computeOverallRating(attributes: MainAttributes, runningAttrs: RunningSportAttributes): number
	local mainAvg = (
		attributes.Strength
		+ attributes.Speed
		+ attributes.Stamina
		+ attributes.Agility
		+ attributes.Coordination
	) / 5
	local sportAvg = (runningAttrs.SprintTechnique + runningAttrs.EnduranceRunning + runningAttrs.RunningEfficiency) / 3
	local weighted = AttributeConfig.OverallMainWeight * mainAvg + AttributeConfig.OverallSportWeight * sportAvg
	return math.clamp(math.floor(weighted + 0.5), 1, 100)
end

local function resolveCareerStage(overallRating: number): CareerStage
	for _, entry in AttributeConfig.CareerStageThresholds do
		if overallRating >= entry.minRating then
			return entry.stage
		end
	end
	return "Amateur"
end

local function evaluateConditionTier(condition: ConditionSnapshot): ConditionTier
	if condition.activeInjury ~= nil then
		return "Cedera"
	end
	local thresholds = ConditionConfig.Thresholds
	if
		condition.energy < thresholds.SangatLelahEnergyBelow
		or condition.fatigue > thresholds.SangatLelahFatigueAbove
	then
		return "SangatLelah"
	end
	if condition.energy < thresholds.LelahEnergyBelow or condition.fatigue > thresholds.LelahFatigueAbove then
		return "Lelah"
	end
	if condition.energy >= thresholds.SangatBaikEnergyMin and condition.fatigue <= thresholds.SangatBaikFatigueMax then
		return "SangatBaik"
	end
	return "CukupBaik"
end

local function getConditionModifiers(condition: ConditionSnapshot): ConditionTierConfig
	local tier = evaluateConditionTier(condition)
	return ConditionConfig.Tiers[tier]
end

local function resolveTrainingPerformanceTier(rawScore: number): PerformanceTierResult
	local clampedScore = math.clamp(rawScore, TrainingConfig.MinRawScore, TrainingConfig.MaxRawScore)
	local roundedScore =
		math.clamp(math.floor(clampedScore + 0.5), TrainingConfig.MinRawScore, TrainingConfig.MaxRawScore)
	for _, tier in TrainingConfig.PerformanceTiers do
		if roundedScore >= tier.minScore and roundedScore <= tier.maxScore then
			return {
				name = tier.name,
				multiplier = tier.multiplier,
			}
		end
	end
	local fallback = TrainingConfig.PerformanceTiers[1]
	return {
		name = fallback.name,
		multiplier = fallback.multiplier,
	}
end

local function getDiminishingMultiplier(streakCount: number): number
	local idx = math.clamp(math.floor(streakCount), 0, TrainingConfig.MaxDiminishingStreakIndex)
	return TrainingConfig.DiminishingMultipliers[idx] or 0.40
end

local function previewTrainingStatGain(
	rawScore: number,
	condition: ConditionSnapshot,
	streakCount: number,
	facilityMod: number?
): number
	local clampedScore = math.clamp(rawScore, TrainingConfig.MinRawScore, TrainingConfig.MaxRawScore)
	local scoreNorm = TrainingConfig.ScoreNormBase
		+ TrainingConfig.ScoreNormScale * (clampedScore / TrainingConfig.MaxRawScore)
	local tier = resolveTrainingPerformanceTier(clampedScore)
	local conditionMod = getConditionModifiers(condition).conditionMod
	local diminishing = getDiminishingMultiplier(streakCount)
	local hungerMod = if condition.hunger < ConditionConfig.LowHungerThreshold
		then ConditionConfig.LowHungerTrainingMod
		else 1.00
	local effectiveFacilityMod = facilityMod or TrainingConfig.DefaultFacilityMod
	local gain = TrainingConfig.BaseGain
		* scoreNorm
		* tier.multiplier
		* conditionMod
		* diminishing
		* hungerMod
		* effectiveFacilityMod
	return MathUtil.round2(math.max(0, gain))
end

local function getMatchCashReward(eventType: EventType, placement: number): number
	local rewardTable = EconomyConfig.MatchRewards[eventType]
	if rewardTable == nil then
		return 0
	end
	return rewardTable.placement[placement] or rewardTable.participation
end

local FormulaPreviewUtil = table.freeze({
	computeAlignmentScore = computeAlignmentScore,
	computePotentialMultiplier = computePotentialMultiplier,
	computeOverallRating = computeOverallRating,
	resolveCareerStage = resolveCareerStage,
	evaluateConditionTier = evaluateConditionTier,
	getConditionModifiers = getConditionModifiers,
	resolveTrainingPerformanceTier = resolveTrainingPerformanceTier,
	getDiminishingMultiplier = getDiminishingMultiplier,
	previewTrainingStatGain = previewTrainingStatGain,
	getMatchCashReward = getMatchCashReward,
})

return FormulaPreviewUtil
