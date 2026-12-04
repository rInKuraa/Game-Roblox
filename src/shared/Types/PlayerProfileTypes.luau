--!strict

export type MainAttributeId = "Strength" | "Speed" | "Stamina" | "Agility" | "Coordination"
export type RunningAttributeId = "SprintTechnique" | "EnduranceRunning" | "RunningEfficiency"
export type SportId = "Athletics_Running"
export type CareerStage = "Amateur" | "Academy" | "SemiPro" | "Pro" | "Superstar" | "Legend"
export type ConditionTier = "SangatBaik" | "CukupBaik" | "Lelah" | "SangatLelah" | "Cedera"
export type RecoveryActionType = "DormRest" | "GymRecovery" | "MedicalPaid" | "MedicalFree"
export type PlayerActivityState =
	"EverydayATDC"
	| "InTrainingMiniGame"
	| "InMatchLobby"
	| "InRunningMatch"
	| "InRecovery"
export type TransactionKind = "Income" | "Expense"

export type ActiveInjuryData = {
	injuryId: string,
	severity: number,
	remainingSec: number,
}

export type TransactionEntry = {
	timestamp: number,
	kind: TransactionKind,
	amount: number,
	balanceAfter: number,
	reason: string,
}

export type MainAttributes = {
	Strength: number,
	Speed: number,
	Stamina: number,
	Agility: number,
	Coordination: number,
}

export type RunningSportAttributes = {
	SprintTechnique: number,
	EnduranceRunning: number,
	RunningEfficiency: number,
}

export type ConditionSnapshot = {
	energy: number,
	fatigue: number,
	fitness: number,
	hunger: number,
	injuryRisk: number,
	activeInjury: ActiveInjuryData?,
}

export type DisciplineMetrics = {
	trainingConsistencyDays: number,
	sleepSessionsCount: number,
	recoverySessionsCount: number,
}

export type PlayerMeta = {
	createdAt: number,
	lastLoginAt: number,
	totalPlayTimeSec: number,
	sessionLockId: string?,
	sessionLockTime: number?,
}

export type CharacterClockData = {
	clockSecondsInDay: number,
	careerDaysElapsed: number,
}

export type CareerData = {
	stage: CareerStage,
	overallRating: number,
	characterAgeYears: number,
	activeSports: { string },
}

export type SportAttributesMap = {
	Athletics_Running: RunningSportAttributes,
}

export type TrainingTrackerData = {
	lastResetDay: number,
	dailyStreakByAttr: { [string]: number }, -- key: MainAttributeId
}

export type WalletData = {
	cash: number,
}

export type InventoryData = {
	consumables: { [string]: number },
}

export type StatsSummaryData = {
	racesCompleted100m: number,
	racesCompleted400m: number,
	wins100m: number,
	wins400m: number,
	personalBest100mSec: number?,
	personalBest400mSec: number?,
	totalTrainingSessions: number,
}

export type Phase2HooksData = {
	disciplineMetrics: DisciplineMetrics,
	isRetired: boolean,
}

export type PlayerProfile = {
	schemaVersion: number,
	meta: PlayerMeta,
	clock: CharacterClockData,
	career: CareerData,
	attributes: MainAttributes,
	sportAttributes: SportAttributesMap,
	condition: ConditionSnapshot,
	trainingTracker: TrainingTrackerData,
	wallet: WalletData,
	inventory: InventoryData,
	statsSummary: StatsSummaryData,
	transactionLog: { TransactionEntry },
	phase2Hooks: Phase2HooksData,
}

return table.freeze({})
