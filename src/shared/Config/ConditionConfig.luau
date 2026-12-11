--!strict

local ATDCZoneConfig = require(script.Parent.ATDCZoneConfig)
local EconomyConfig = require(script.Parent.EconomyConfig)
local TimeConfig = require(script.Parent.TimeConfig)

export type ConditionTierConfig = {
	conditionMod: number,
	startRaceStaminaRatio: number,
	lacticRateMult: number,
	baseInjuryProb: number,
	locksTrainingAndMatch: boolean,
}

export type RecoveryActionConfig = {
	durationSec: number,
	costCash: number,
	energyDelta: number,
	fatigueDelta: number,
	injuryRiskDelta: number,
	fitnessDelta: number,
	clockAdvanceSec: number,
	clearInjury: boolean,
	resetInjuryRisk: boolean,
	maxInteractionDistanceStuds: number,
	cooldownSec: number,
	energyBelowThreshold: number?,
	fatigueAboveThreshold: number?,
	requiresInjuryRiskAboveZero: boolean?,
}

local Thresholds = table.freeze({
	SangatLelahEnergyBelow = 25,
	SangatLelahFatigueAbove = 75,
	LelahEnergyBelow = 50,
	LelahFatigueAbove = 50,
	SangatBaikEnergyMin = 75,
	SangatBaikFatigueMax = 25,
})

local Tiers: {
	Cedera: ConditionTierConfig,
	SangatLelah: ConditionTierConfig,
	Lelah: ConditionTierConfig,
	CukupBaik: ConditionTierConfig,
	SangatBaik: ConditionTierConfig,
} =
	table.freeze({
		Cedera = table.freeze({
			conditionMod = 0.00,
			startRaceStaminaRatio = 0.00,
			lacticRateMult = 1.00,
			baseInjuryProb = 0.00,
			locksTrainingAndMatch = true,
		}),
		SangatLelah = table.freeze({
			conditionMod = 0.78,
			startRaceStaminaRatio = 0.70,
			lacticRateMult = 1.50,
			baseInjuryProb = 0.18,
			locksTrainingAndMatch = false,
		}),
		Lelah = table.freeze({
			conditionMod = 0.90,
			startRaceStaminaRatio = 0.85,
			lacticRateMult = 1.20,
			baseInjuryProb = 0.06,
			locksTrainingAndMatch = false,
		}),
		CukupBaik = table.freeze({
			conditionMod = 1.00,
			startRaceStaminaRatio = 1.00,
			lacticRateMult = 1.00,
			baseInjuryProb = 0.015,
			locksTrainingAndMatch = false,
		}),
		SangatBaik = table.freeze({
			conditionMod = 1.05,
			startRaceStaminaRatio = 1.00,
			lacticRateMult = 0.95,
			baseInjuryProb = 0.005,
			locksTrainingAndMatch = false,
		}),
	})

local PostMatchInjury = table.freeze({
	InjuryRiskWeight = 0.25,
	TieUpPenaltyProb = 0.12,
	FitnessMitigationWeight = 0.08,
	MaxInjuryProb = 0.75,
	DefaultInjury = table.freeze({
		injuryId = "HamstringStrain",
		severity = 1,
		remainingSec = 30,
	}),
})

local RecoveryActions: {
	DormRest: RecoveryActionConfig,
	GymRecovery: RecoveryActionConfig,
	MedicalPaid: RecoveryActionConfig,
	MedicalFree: RecoveryActionConfig,
} =
	table.freeze({
		DormRest = table.freeze({
			durationSec = 12,
			costCash = 0,
			energyDelta = 35,
			fatigueDelta = -30,
			injuryRiskDelta = 0,
			fitnessDelta = 0,
			clockAdvanceSec = TimeConfig.DormRestAdvanceSec,
			clearInjury = false,
			resetInjuryRisk = false,
			maxInteractionDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
			cooldownSec = 60,
			energyBelowThreshold = 95,
			fatigueAboveThreshold = 5,
			requiresInjuryRiskAboveZero = nil,
		}),
		GymRecovery = table.freeze({
			durationSec = 15,
			costCash = 0,
			energyDelta = 0,
			fatigueDelta = -20,
			injuryRiskDelta = -15,
			fitnessDelta = 0.5,
			clockAdvanceSec = 0,
			clearInjury = false,
			resetInjuryRisk = false,
			maxInteractionDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
			cooldownSec = 45,
			energyBelowThreshold = nil,
			fatigueAboveThreshold = 5,
			requiresInjuryRiskAboveZero = true,
		}),
		MedicalPaid = table.freeze({
			durationSec = 2,
			costCash = EconomyConfig.MedicalPaidTreatmentFee,
			energyDelta = 0,
			fatigueDelta = -15,
			injuryRiskDelta = 0,
			fitnessDelta = 0,
			clockAdvanceSec = 0,
			clearInjury = true,
			resetInjuryRisk = true,
			maxInteractionDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
			cooldownSec = 0,
			energyBelowThreshold = nil,
			fatigueAboveThreshold = nil,
			requiresInjuryRiskAboveZero = nil,
		}),
		MedicalFree = table.freeze({
			durationSec = 30,
			costCash = 0,
			energyDelta = 0,
			fatigueDelta = 0,
			injuryRiskDelta = 0,
			fitnessDelta = 0,
			clockAdvanceSec = 0,
			clearInjury = true,
			resetInjuryRisk = true,
			maxInteractionDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
			cooldownSec = 0,
			energyBelowThreshold = nil,
			fatigueAboveThreshold = nil,
			requiresInjuryRiskAboveZero = nil,
		}),
	})

local ConditionConfig = table.freeze({
	MinStat = 0,
	MaxStat = 100,
	DefaultEnergy = 100,
	DefaultFatigue = 0,
	DefaultFitness = 50,
	DefaultHunger = 100,
	DefaultInjuryRisk = 0,
	DecayTickIntervalSec = 5,
	EnergyDecayPerRealMin = 1.5,
	HungerDecayPerRealMin = 2.0,
	LowHungerThreshold = 25,
	LowHungerTrainingMod = 0.92,
	Thresholds = Thresholds,
	Tiers = Tiers,
	PostMatchInjury = PostMatchInjury,
	RecoveryActions = RecoveryActions,
})

return ConditionConfig
