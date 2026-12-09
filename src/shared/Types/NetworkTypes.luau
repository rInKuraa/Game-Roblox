--!strict

local PlayerProfileTypes = require(script.Parent.PlayerProfileTypes)
local RunningMatchTypes = require(script.Parent.RunningMatchTypes)

export type CareerStage = PlayerProfileTypes.CareerStage
export type ConditionTier = PlayerProfileTypes.ConditionTier
export type MainAttributeId = PlayerProfileTypes.MainAttributeId
export type RecoveryActionType = PlayerProfileTypes.RecoveryActionType
export type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
export type PlayerProfile = PlayerProfileTypes.PlayerProfile
export type EventType = RunningMatchTypes.EventType
export type MatchPhase = RunningMatchTypes.MatchPhase
export type ActiveRunMode = RunningMatchTypes.ActiveRunMode
export type LaneAssignment = RunningMatchTypes.LaneAssignment
export type RunnerSnapshot = RunningMatchTypes.RunnerSnapshot
export type RaceStandingEntry = RunningMatchTypes.RaceStandingEntry

-- RemoteFunction Request & Response Contracts

export type RequestProfileSnapshotRequest = {}

export type RequestProfileSnapshotResponse = {
	ok: boolean,
	reason: string?,
	profile: PlayerProfile?,
}

export type RequestStartTrainingRequest = {
	attributeId: MainAttributeId,
	drillId: string?,
}

export type RequestStartTrainingResponse = {
	ok: boolean,
	reason: string?,
	sessionId: string?,
	drillId: string?,
}

export type TrainingTelemetrySummary = {
	inputCount: number,
	hitCount: number,
	missCount: number,
	activeDurationSec: number,
	maxCombo: number,
}

export type SubmitTrainingResultRequest = {
	sessionId: string,
	rawScore: number,
	telemetry: TrainingTelemetrySummary,
}

export type SubmitTrainingResultResponse = {
	ok: boolean,
	reason: string?,
	tier: string?,
	statGain: number?,
	newValue: number?,
}

export type CancelTrainingRequest = {
	sessionId: string,
}

export type CancelTrainingResponse = {
	ok: boolean,
	reason: string?,
}

export type PurchaseFoodItemRequest = {
	itemId: string,
	quantity: number,
}

export type PurchaseFoodItemResponse = {
	ok: boolean,
	reason: string?,
	newCash: number?,
	newQty: number?,
}

export type ConsumeFoodItemRequest = {
	itemId: string,
}

export type ConsumeFoodItemResponse = {
	ok: boolean,
	reason: string?,
	condition: ConditionSnapshot?,
}

export type RequestRecoveryActionRequest = {
	actionType: RecoveryActionType,
}

export type RequestRecoveryActionResponse = {
	ok: boolean,
	reason: string?,
	durationSec: number?,
}

export type JoinRaceQueueRequest = {
	eventType: EventType,
	instantSolo: boolean?,
}

export type JoinRaceQueueResponse = {
	ok: boolean,
	reason: string?,
	lobbyId: string?,
}

export type LeaveRaceQueueRequest = {}

export type LeaveRaceQueueResponse = {
	ok: boolean,
	reason: string?,
}

-- RemoteEvent Payloads

export type ProfileUpdateKind = "Hydrated" | "Updated"

export type ProfileUpdatedPayload = {
	kind: ProfileUpdateKind,
	profile: PlayerProfile,
}

export type RaceLobbyUpdatedPayload = {
	lobbyId: string,
	eventType: EventType,
	countdownSec: number,
	humanCount: number,
	maxLanes: number,
}

export type SportGainMap = {
	SprintTechnique: number,
	EnduranceRunning: number,
	RunningEfficiency: number,
}

export type MatchRewardSummary = {
	cashEarned: number,
	sportGains: SportGainMap,
	didInjure: boolean,
	newInjuryId: string?,
}

export type MatchConditionDelta = {
	energy: number,
	fatigue: number,
	fitness: number,
	injuryRisk: number,
}

export type MatchPersonalResult = {
	rank: number,
	lane: number,
	didFinish: boolean,
	finishTimeSec: number?,
	didTieUp: boolean,
	cashEarned: number,
	sportGains: SportGainMap,
	newOverallRating: number,
	careerStage: CareerStage,
	conditionDelta: MatchConditionDelta,
	newConditionTier: ConditionTier,
	didSustainInjury: boolean,
	injuryId: string?,
	isNewPersonalBest: boolean,
	personalBestSec: number?,
}

export type MatchStateChangedPayload = {
	lobbyId: string,
	eventType: EventType,
	phase: MatchPhase,
	gunFiredTimestamp: number?,
	lanes: { LaneAssignment }?,
	standings: { RaceStandingEntry }?,
	reward: MatchRewardSummary?,
	condition: ConditionSnapshot?,
	personal: MatchPersonalResult?,
	returnAfterSec: number?,
}

export type RaceStartReactionPayload = {
	lobbyId: string,
}

export type SetRunModePayload = {
	mode: ActiveRunMode,
}

export type TriggerChestLeanPayload = {}

export type RaceSnapshotPayload = {
	lobbyId: string,
	seq: number?,
	elapsedSec: number,
	data: buffer,
}

return table.freeze({})
