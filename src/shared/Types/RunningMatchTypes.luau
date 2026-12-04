--!strict

export type RunMode = "Idle" | "Slow" | "Run" | "Sprint"
export type ActiveRunMode = "Slow" | "Run" | "Sprint"
export type BotArchetype = "ExplosiveStarter" | "RhythmCruiser" | "KickFinisher"
export type EventType = "100m" | "400m"
export type MatchPhase = "Waiting" | "Prepared" | "Marks" | "Set" | "Running" | "Finished"

export type RunnerRuntimeState = {
	lane: number,
	isBot: boolean,
	userId: number?,
	displayName: string,
	archetype: BotArchetype?,
	distanceMeters: number,
	currentSpeed: number,
	currentMode: RunMode,
	raceStamina: number,
	strideMomentum: number,
	lacticStrain: number,
	isTiedUp: boolean,
	didTieUp: boolean,
	wasFromHighSprint: boolean?,
	slingshotTimer: number,
	overStrideTimer: number,
	leanStumbleTimer: number,
	falseStartLockTimer: number,
	hasReactedStart: boolean,
	hasLeaned: boolean,
	finishTimeSec: number?,
}

export type MatchLobbyState = {
	lobbyId: string,
	eventType: EventType,
	phase: MatchPhase,
	humanUserIds: { number },
	runners: { [number]: RunnerRuntimeState },
	gunFiredTimestamp: number?,
	elapsedRaceSec: number,
}

export type TrainingSessionToken = {
	sessionId: string,
	userId: number,
	attributeId: string,
	drillId: string,
	startedAt: number,
	minDurationSec: number,
	maxDurationSec: number,
}

export type LaneAssignment = {
	lane: number,
	isBot: boolean,
	userId: number?,
	displayName: string,
	archetype: BotArchetype?,
}

export type RunnerSnapshot = {
	lane: number,
	dist: number,
	speed: number,
	mode: RunMode,
	stamina: number,
	momentum: number,
	lactic: number,
	tiedUp: boolean,
	finished: boolean,
	finishTimeSec: number?,
}

export type RaceStandingEntry = {
	placement: number,
	rank: number,
	lane: number,
	isBot: boolean,
	userId: number?,
	displayName: string,
	archetype: BotArchetype?,
	finishTimeSec: number,
	didFinish: boolean,
	didTieUp: boolean,
	isPersonalBest: boolean,
}

return table.freeze({})
