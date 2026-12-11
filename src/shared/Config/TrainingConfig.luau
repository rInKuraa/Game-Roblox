--!strict

local ATDCZoneConfig = require(script.Parent.ATDCZoneConfig)
local EconomyConfig = require(script.Parent.EconomyConfig)
local PlayerProfileTypes = require(script.Parent.Parent.Types.PlayerProfileTypes)

type MainAttributeId = PlayerProfileTypes.MainAttributeId

export type DrillCategory = "Core" | "Alternative" | "Special"

export type PerformanceTierConfig = {
	name: string,
	minScore: number,
	maxScore: number,
	multiplier: number,
}

export type DrillTelemetryBounds = {
	minInputsForAnyScore: number,
	maxInputsPerSec: number,
	maxScorePerHitCap: number,
	minActiveDurationSec: number,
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
	telemetryBounds: DrillTelemetryBounds,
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
		telemetryBounds = table.freeze({
			minInputsForAnyScore = 1,
			maxInputsPerSec = 5,
			maxScorePerHitCap = 300,
			minActiveDurationSec = 15,
		}),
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
		telemetryBounds = table.freeze({
			minInputsForAnyScore = 1,
			maxInputsPerSec = 4,
			maxScorePerHitCap = 290,
			minActiveDurationSec = 15,
		}),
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
		telemetryBounds = table.freeze({
			minInputsForAnyScore = 1,
			maxInputsPerSec = 16,
			maxScorePerHitCap = 250,
			minActiveDurationSec = 15,
		}),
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
		telemetryBounds = table.freeze({
			minInputsForAnyScore = 1,
			maxInputsPerSec = 8,
			maxScorePerHitCap = 65,
			minActiveDurationSec = 15,
		}),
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
		telemetryBounds = table.freeze({
			minInputsForAnyScore = 1,
			maxInputsPerSec = 10,
			maxScorePerHitCap = 50,
			minActiveDurationSec = 15,
		}),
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
	SessionFeeCash = EconomyConfig.TrainingSessionFee,
	EnergyCost = 12,
	FatigueCost = 10,
	FitnessGain = 0.5,
	BaseGain = 0.35,
	DefaultFacilityMod = 1.0,
	MaxStationDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
	MinRawScore = 0,
	MaxRawScore = 1000,
	ScoreNormBase = 0.50,
	ScoreNormScale = 0.50,
	TelemetryInputMargin = 6,
	TelemetryHitMissMargin = 2,
	TelemetryDurationGraceSec = 2.0,
	DiminishingMultipliers = DiminishingMultipliers,
	MaxDiminishingStreakIndex = 3,
	PerformanceTiers = PerformanceTiers,
	Drills = Drills,
	CoreDrillByAttribute = CoreDrillByAttribute,
})

return TrainingConfig
