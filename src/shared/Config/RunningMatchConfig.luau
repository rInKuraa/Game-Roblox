--!strict

export type CurveRangeMeters = {
	startM: number,
	endM: number,
}

export type SportXpWeights = {
	SprintTechnique: number,
	EnduranceRunning: number,
	RunningEfficiency: number,
}

export type RaceEventConfig = {
	distanceMeters: number,
	timeoutSec: number,
	hasCurves: boolean,
	curveRangesMeters: { CurveRangeMeters },
	energyCost: number,
	fatigueCost: number,
	fitnessGain: number,
	baseInjuryRisk: number,
	tieUpInjuryRisk: number,
	baseSportGain: number,
	placementSportBonus: { [number]: number },
	xpWeights: SportXpWeights,
}

export type BotArchetypeConfig = {
	mainWeights: {
		Strength: number,
		Speed: number,
		Stamina: number,
		Agility: number,
		Coordination: number,
	},
	sportWeights: {
		SprintTechnique: number,
		EnduranceRunning: number,
		RunningEfficiency: number,
	},
	momentumSprintThreshold: number,
	sprintsOnCurveEarly: boolean,
}

local Events: { [string]: RaceEventConfig } = table.freeze({
	["100m"] = table.freeze({
		distanceMeters = 100,
		timeoutSec = 30,
		hasCurves = false,
		curveRangesMeters = table.freeze({}),
		energyCost = 14,
		fatigueCost = 12,
		fitnessGain = 0.6,
		baseInjuryRisk = 4,
		tieUpInjuryRisk = 12,
		baseSportGain = 0.30,
		placementSportBonus = table.freeze({
			[1] = 0.20,
			[2] = 0.14,
			[3] = 0.09,
		}),
		xpWeights = table.freeze({
			SprintTechnique = 0.60,
			RunningEfficiency = 0.25,
			EnduranceRunning = 0.15,
		}),
	}),
	["400m"] = table.freeze({
		distanceMeters = 400,
		timeoutSec = 95,
		hasCurves = true,
		curveRangesMeters = table.freeze({
			table.freeze({ startM = 0, endM = 100 }),
			table.freeze({ startM = 200, endM = 300 }),
		}),
		energyCost = 24,
		fatigueCost = 22,
		fitnessGain = 1.2,
		baseInjuryRisk = 8,
		tieUpInjuryRisk = 18,
		baseSportGain = 0.42,
		placementSportBonus = table.freeze({
			[1] = 0.28,
			[2] = 0.20,
			[3] = 0.12,
		}),
		xpWeights = table.freeze({
			EnduranceRunning = 0.50,
			RunningEfficiency = 0.30,
			SprintTechnique = 0.20,
		}),
	}),
})

local StarterSequence = table.freeze({
	marksDurationSec = 2.0,
	setMinDurationSec = 1.2,
	setMaxDurationSec = 2.4,
})

local RunnerStatScaling = table.freeze({
	BaseTopSpeedMin = 8.30,
	SpeedTopSpeedScale = 1.80,
	SprintTechTopSpeedScale = 0.60,
	BaseAccelMin = 2.80,
	StrengthAccelScale = 2.40,
	SprintTechAccelScale = 0.80,
	NaturalDecelPerSec = 4.5,
	TransitionRespBase = 0.70,
	AgilityTransitionScale = 0.60,
	MomentumChargeBase = 0.80,
	CoordinationMomentumScale = 0.50,
	LacticResistanceBase = 1.00,
	StaminaLacticMitigation = 0.30,
	EnduranceLacticMitigation = 0.20,
})

local StartReaction = table.freeze({
	MaxPingCompensationSec = 0.12,
	FalseStartThresholdSec = 0.08,
	FalseStartLockSec = 0.35,
	PerfectStartMinSec = 0.10,
	PerfectStartMaxSec = 0.16,
	AgilityWindowBonusMaxSec = 0.02,
	PerfectStartSpeedImpulse = 2.2,
	PerfectStartMomentumBonus = 15,
	AutoStartFallbackSec = 0.60,
})

local ModeParams = table.freeze({
	Slow = table.freeze({
		drivePhaseEndMeters = 15,
		driveTargetSpeedRatio = 0.82,
		driveAccelMult = 1.25,
		driveMomentumCap = 50,
		driveMomentumGainPerSec = 32.0,
		cruiseTargetSpeedRatio = 0.72,
		cruiseAccelMult = 0.90,
		momentumDecayNormalPerSec = 10.0,
		momentumDecayFromHighSprintPerSec = 25.0,
		highSprintDropThresholdRatio = 0.95,
		staminaDrainPerSec = 0.8,
		lacticFlushPerSec = 18.0,
		curvePenalty = 1.00,
	}),
	Run = table.freeze({
		targetSpeedRatio = 0.85,
		tiedUpSpeedMult = 0.70,
		accelMult = 1.00,
		momentumGainPerSec = 26.0,
		staminaDrainPerSec = 1.25,
		lacticFlushThreshold = 60,
		lacticDecayBelowThresholdPerSec = -3.0,
		lacticCreepAboveThresholdPerSec = 0.5,
		curvePenaltyBase = 0.985,
		curveAgilityBonusScale = 0.015,
		curveEfficiencyBonusScale = 0.010,
	}),
	Sprint = table.freeze({
		baseTargetSpeedRatio = 1.00,
		sprintTechBonusScale = 0.05,
		zeroStaminaSpeedMult = 0.82,
		zeroStaminaEfficiencyBonusScale = 0.08,
		accelMult = 1.15,
		staminaDrainPerSec = 6.8,
		baseLacticMinPerSec = 11.5,
		baseLacticStaminaSpanPerSec = 5.5,
		momentumDecayPerSec = 6.0,
		curvePenaltyBase = 0.94,
		curveAgilityBonusScale = 0.05,
		curveEfficiencyBonusScale = 0.03,
	}),
	Coupling = table.freeze({
		slingshotMomentumThreshold = 85,
		slingshotDurationSec = 2.0,
		slingshotAccelMult = 1.25,
		slingshotStaminaDrainMult = 0.65,
		slingshotCooldownSec = 4.0,
		slingshotMomentumCost = 15,
		overStrideMomentumBelow = 50,
		overStrideDurationSec = 2.4,
		overStrideAccelMult = 0.45,
		overStrideStaminaDrainMult = 1.75,
		overStrideLacticGainMult = 2.20,
		tieUpLacticThreshold = 100,
		tieUpReleaseLacticBelow = 65,
	}),
})

local ChestLean = table.freeze({
	UiPromptDistanceMeters = 8.0,
	IdealMaxBaseMeters = 2.5,
	CoordinationIdealBonusMeters = 0.5,
	ReachBonusMinMeters = 0.35,
	ReachBonusMaxMeters = 0.60,
	StumbleDistanceAboveMeters = 3.5,
	StumbleDurationSec = 0.60,
	StumbleSpeedMult = 0.85,
})

local BotArchetypes: {
	ExplosiveStarter: BotArchetypeConfig,
	RhythmCruiser: BotArchetypeConfig,
	KickFinisher: BotArchetypeConfig,
} =
	table.freeze({
		ExplosiveStarter = table.freeze({
			mainWeights = table.freeze({
				Strength = 0.24,
				Agility = 0.23,
				Speed = 0.21,
				Coordination = 0.17,
				Stamina = 0.15,
			}),
			sportWeights = table.freeze({
				SprintTechnique = 0.42,
				RunningEfficiency = 0.32,
				EnduranceRunning = 0.26,
			}),
			momentumSprintThreshold = 78,
			sprintsOnCurveEarly = true,
		}),
		RhythmCruiser = table.freeze({
			mainWeights = table.freeze({
				Coordination = 0.23,
				Speed = 0.20,
				Stamina = 0.20,
				Agility = 0.19,
				Strength = 0.18,
			}),
			sportWeights = table.freeze({
				RunningEfficiency = 0.40,
				SprintTechnique = 0.30,
				EnduranceRunning = 0.30,
			}),
			momentumSprintThreshold = 88,
			sprintsOnCurveEarly = false,
		}),
		KickFinisher = table.freeze({
			mainWeights = table.freeze({
				Speed = 0.24,
				Stamina = 0.24,
				Coordination = 0.19,
				Agility = 0.17,
				Strength = 0.16,
			}),
			sportWeights = table.freeze({
				EnduranceRunning = 0.42,
				SprintTechnique = 0.32,
				RunningEfficiency = 0.26,
			}),
			momentumSprintThreshold = 85,
			sprintsOnCurveEarly = false,
		}),
	})

local BotConfig = table.freeze({
	DecisionRateHz = 4,
	DecisionIntervalSec = 0.25,
	StatJitterMin = -0.06,
	StatJitterMax = 0.06,
	ReactionMinSec = 0.13,
	ReactionMaxSec = 0.28,
	LacticBackoffThreshold = 86,
	LacticBackoffMinRemainingMeters = 35,
	CurveFinalKickRemainingMeters = 85,
	LeanTriggerRemainingMeters = 2.4,
	Archetypes = BotArchetypes,
})

local RunningMatchConfig = table.freeze({
	TickRateHz = 20,
	TickDt = 0.05,
	StudsPerMeter = 3.5,
	LaneWidthMeters = 1.22,
	MaxLanes = 8,
	LobbyWaitSec = 10,
	RaceTimeoutSec = 95,
	StarterSequence = StarterSequence,
	Events = Events,
	RunnerStatScaling = RunnerStatScaling,
	StartReaction = StartReaction,
	ModeParams = ModeParams,
	ChestLean = ChestLean,
	BotConfig = BotConfig,
})

return RunningMatchConfig
