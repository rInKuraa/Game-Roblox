--!strict

local PlayerProfileTypes = require(script.Parent.Parent.Types.PlayerProfileTypes)

type MainAttributeId = PlayerProfileTypes.MainAttributeId

export type DrillCategory = "Core" | "Alternative" | "Special"

export type PerformanceTierConfig = {
	name: string,
	minScore: number,
	maxScore: number,
	multiplier: number,
}

export type DrillDefinition = {
	id: string,
	attributeId: MainAttributeId,
	category: DrillCategory,
	displayName: string,
	mechanicType: string,
	minDurationSec: number,
	targetDurationSec: number,
	maxDurationSec: number,
	enabledInMvp: boolean,
}

local DiminishingMultipliers: { [number]: number } = table.freeze({
	[0] = 1.00,
	[1] = 0.80,
	[2] = 0.60,
	[3] = 0.40,
})

local PerformanceTiers: { PerformanceTierConfig } = table.freeze({
	table.freeze({ name = "Poor", minScore = 0, maxScore = 299, multiplier = 0.50 }),
	table.freeze({ name = "Average", minScore = 300, maxScore = 549, multiplier = 0.85 }),
	table.freeze({ name = "Good", minScore = 550, maxScore = 749, multiplier = 1.00 }),
	table.freeze({ name = "Excellent", minScore = 750, maxScore = 899, multiplier = 1.20 }),
	table.freeze({ name = "Perfect", minScore = 900, maxScore = 1000, multiplier = 1.40 }),
})

local Drills: { [string]: DrillDefinition } = table.freeze({
	PowerSledDrive = table.freeze({
		id = "PowerSledDrive",
		attributeId = "Strength" :: MainAttributeId,
		category = "Core" :: DrillCategory,
		displayName = "Power Sled Drive",
		mechanicType = "Timing + Control",
		minDurationSec = 15,
		targetDurationSec = 22,
		maxDurationSec = 45,
		enabledInMvp = true,
	}),
	Flying30mGates = table.freeze({
		id = "Flying30mGates",
		attributeId = "Speed" :: MainAttributeId,
		category = "Core" :: DrillCategory,
		displayName = "Flying 30m Optical Gates",
		mechanicType = "Reflex + Timing",
		minDurationSec = 15,
		targetDurationSec = 20,
		maxDurationSec = 45,
		enabledInMvp = true,
	}),
	PacedTempoShuttle = table.freeze({
		id = "PacedTempoShuttle",
		attributeId = "Stamina" :: MainAttributeId,
		category = "Core" :: DrillCategory,
		displayName = "Paced Tempo Shuttle",
		mechanicType = "Control + Pacing",
		minDurationSec = 15,
		targetDurationSec = 30,
		maxDurationSec = 45,
		enabledInMvp = true,
	}),
	LateralConeWeave = table.freeze({
		id = "LateralConeWeave",
		attributeId = "Agility" :: MainAttributeId,
		category = "Core" :: DrillCategory,
		displayName = "Lateral Cone Weave",
		mechanicType = "Movement + Reflex",
		minDurationSec = 15,
		targetDurationSec = 24,
		maxDurationSec = 45,
		enabledInMvp = true,
	}),
	DualSyncRings = table.freeze({
		id = "DualSyncRings",
		attributeId = "Coordination" :: MainAttributeId,
		category = "Core" :: DrillCategory,
		displayName = "Dual-Sync Rhythm Rings",
		mechanicType = "Dual Timing",
		minDurationSec = 15,
		targetDurationSec = 25,
		maxDurationSec = 45,
		enabledInMvp = true,
	}),
})

local CoreDrillByAttribute: { [string]: string } = table.freeze({
	Strength = "PowerSledDrive",
	Speed = "Flying30mGates",
	Stamina = "PacedTempoShuttle",
	Agility = "LateralConeWeave",
	Coordination = "DualSyncRings",
})

local TrainingConfig = table.freeze({
	SessionFeeCash = 25,
	EnergyCost = 12,
	FatigueCost = 10,
	FitnessGain = 0.5,
	BaseGain = 0.35,
	DefaultFacilityMod = 1.0,
	MaxStationDistanceStuds = 14,
	MinRawScore = 0,
	MaxRawScore = 1000,
	ScoreNormBase = 0.50,
	ScoreNormScale = 0.50,
	DiminishingMultipliers = DiminishingMultipliers,
	MaxDiminishingStreakIndex = 3,
	PerformanceTiers = PerformanceTiers,
	Drills = Drills,
	CoreDrillByAttribute = CoreDrillByAttribute,
})

return TrainingConfig
