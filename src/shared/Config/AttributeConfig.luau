--!strict

local PlayerProfileTypes = require(script.Parent.Parent.Types.PlayerProfileTypes)

type MainAttributeId = PlayerProfileTypes.MainAttributeId
type RunningAttributeId = PlayerProfileTypes.RunningAttributeId
type CareerStage = PlayerProfileTypes.CareerStage

export type AlignmentWeightSet = {
	Strength: number,
	Speed: number,
	Stamina: number,
	Agility: number,
	Coordination: number,
}

export type CareerStageThreshold = {
	stage: CareerStage,
	minRating: number,
}

local MainAttributesOrder: { MainAttributeId } = table.freeze({
	"Strength",
	"Speed",
	"Stamina",
	"Agility",
	"Coordination",
})

local RunningAttributesOrder: { RunningAttributeId } = table.freeze({
	"SprintTechnique",
	"EnduranceRunning",
	"RunningEfficiency",
})

local AlignmentWeights: {
	SprintTechnique: AlignmentWeightSet,
	EnduranceRunning: AlignmentWeightSet,
	RunningEfficiency: AlignmentWeightSet,
} =
	table.freeze({
		SprintTechnique = table.freeze({
			Strength = 0.30,
			Speed = 0.50,
			Stamina = 0.00,
			Agility = 0.00,
			Coordination = 0.20,
		}),
		EnduranceRunning = table.freeze({
			Strength = 0.20,
			Speed = 0.00,
			Stamina = 0.60,
			Agility = 0.00,
			Coordination = 0.20,
		}),
		RunningEfficiency = table.freeze({
			Strength = 0.00,
			Speed = 0.00,
			Stamina = 0.20,
			Agility = 0.35,
			Coordination = 0.45,
		}),
	})

local CareerStageThresholds: { CareerStageThreshold } = table.freeze({
	table.freeze({ stage = "Legend" :: CareerStage, minRating = 95 }),
	table.freeze({ stage = "Superstar" :: CareerStage, minRating = 80 }),
	table.freeze({ stage = "Pro" :: CareerStage, minRating = 60 }),
	table.freeze({ stage = "SemiPro" :: CareerStage, minRating = 40 }),
	table.freeze({ stage = "Academy" :: CareerStage, minRating = 20 }),
	table.freeze({ stage = "Amateur" :: CareerStage, minRating = 1 }),
})

local CareerStageMinRatings = table.freeze({
	Amateur = 1,
	Academy = 20,
	SemiPro = 40,
	Pro = 60,
	Superstar = 80,
	Legend = 95,
})

local AttributeConfig = table.freeze({
	MinValue = 1.00,
	MaxValue = 100.00,
	DefaultMainValue = 10.00,
	DefaultSportValue = 5.00,
	MainAttributesOrder = MainAttributesOrder,
	RunningAttributesOrder = RunningAttributesOrder,
	PotentialBase = 0.85,
	PotentialScale = 0.45, -- 0.85x s.d. 1.30x
	OverallMainWeight = 0.65,
	OverallSportWeight = 0.35,
	AlignmentWeights = AlignmentWeights,
	CareerStageThresholds = CareerStageThresholds,
	CareerStageMinRatings = CareerStageMinRatings,
})

return AttributeConfig
