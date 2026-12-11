--!strict

local ATDCZoneConfig = require(script.Parent.ATDCZoneConfig)

export type EventRewardTable = {
	placement: { [number]: number },
	participation: number,
}

local MatchRewards: { [string]: EventRewardTable } = table.freeze({
	["100m"] = table.freeze({
		placement = table.freeze({
			[1] = 160,
			[2] = 120,
			[3] = 90,
		}),
		participation = 60,
	}),
	["400m"] = table.freeze({
		placement = table.freeze({
			[1] = 225,
			[2] = 170,
			[3] = 130,
		}),
		participation = 85,
	}),
})

local EconomyConfig = table.freeze({
	StartingCash = 500,
	AmateurHeatEntryFee = 0,
	MaxTransactionLogEntries = 50,
	TrainingSessionFee = 25,
	MedicalPaidTreatmentFee = 60,
	MaxFoodPurchaseQuantity = 20,
	MaxZoneInteractionDistanceStuds = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds,
	MatchRewards = MatchRewards,
})

return EconomyConfig
