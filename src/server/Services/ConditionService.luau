--!strict

-- Otoritas Kondisi Fisik Universal & Pemulihan Aktif di server (SRS FR-COND-01..05):
--  * Decay pasif Energy (-1.5/menit) & Hunger (-2.0/menit) tiap 5 detik saat status EverydayATDC.
--  * Evaluasi 5 ConditionTier (SangatBaik, CukupBaik, Lelah, SangatLelah, Cedera) & gerbang latihan/lomba.
--  * Dampak kondisi latihan/lomba & uji peluang cedera pasca-lomba.
--  * 4 aksi pemulihan aktif: DormRest, GymRecovery, MedicalPaid (60 Cash), & MedicalFree (0 Cash anti-softlock).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local ConditionConfig = require(Shared.Config.ConditionConfig)
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)

local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)
local CharacterClockService = require(script.Parent.CharacterClockService)
local EconomyService = require(script.Parent.EconomyService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type ActiveInjuryData = PlayerProfileTypes.ActiveInjuryData
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type ConditionTier = PlayerProfileTypes.ConditionTier
type ConditionTierConfig = ConditionConfig.ConditionTierConfig
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type RecoveryActionType = PlayerProfileTypes.RecoveryActionType
type EventType = RunningMatchTypes.EventType
type RequestRecoveryActionResponse = NetworkTypes.RequestRecoveryActionResponse

export type ConditionDelta = {
	energy: number?,
	fatigue: number?,
	fitness: number?,
	hunger: number?,
	injuryRisk: number?,
}

export type PostMatchConditionResult = {
	conditionBefore: ConditionSnapshot,
	condition: ConditionSnapshot,
	tierBefore: ConditionTier,
	tierAfter: ConditionTier,
	didInjure: boolean,
	newInjuryId: string?,
	injuryProbability: number,
}

type DecayRuntime = {
	player: Player,
	elapsedSec: number,
	pendingEnergyDecay: number,
	pendingHungerDecay: number,
}

type ActiveRecoverySession = {
	sessionId: number,
	userId: number,
	player: Player,
	actionType: RecoveryActionType,
	durationSec: number,
	costPaid: number,
	startClock: number,
	startServerTime: number,
	cancelDistanceStuds: number,
}

local MAX_HEARTBEAT_DT_SEC = 0.5
local RECOVERY_POLL_INTERVAL_SEC = 0.15
local CANCEL_DISTANCE_GRACE_STUDS = 4

local VALID_RECOVERY_ACTIONS: { [string]: boolean } = table.freeze({
	DormRest = true,
	GymRecovery = true,
	MedicalPaid = true,
	MedicalFree = true,
})

local decayRuntimes: { [number]: DecayRuntime } = {}
local activeRecoveries: { [number]: ActiveRecoverySession } = {}
local recoveryCooldownUntilByUser: { [number]: { [string]: number } } = {}
local nextRecoverySessionId = 0

local isInitialized = false
local isStarted = false

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function cloneCondition(condition: ConditionSnapshot): ConditionSnapshot
	local injuryCopy: ActiveInjuryData? = nil
	if condition.activeInjury ~= nil then
		injuryCopy = {
			injuryId = condition.activeInjury.injuryId,
			severity = condition.activeInjury.severity,
			remainingSec = condition.activeInjury.remainingSec,
		}
	end

	return {
		energy = condition.energy,
		fatigue = condition.fatigue,
		fitness = condition.fitness,
		hunger = condition.hunger,
		injuryRisk = condition.injuryRisk,
		activeInjury = injuryCopy,
	}
end

local function syncConditionAttribute(player: Player, condition: ConditionSnapshot)
	if player.Parent ~= Players then
		return
	end
	local tier = FormulaPreviewUtil.evaluateConditionTier(condition)
	player:SetAttribute("ConditionTier", tier)
	player:SetAttribute("ConditionEnergy", condition.energy)
	player:SetAttribute("ConditionHunger", condition.hunger)
end

local function clearRecoveryAttributes(player: Player)
	player:SetAttribute("RecoveryActionType", nil)
	player:SetAttribute("RecoveryDurationSec", nil)
	player:SetAttribute("RecoveryStartServerTime", nil)
end

local function clearRecoveryCooldownAttributes(player: Player)
	player:SetAttribute("RecoveryCooldownUntil_DormRest", nil)
	player:SetAttribute("RecoveryCooldownUntil_GymRecovery", nil)
end

local function getRecoveryCooldownRemainingSec(userId: number, actionType: RecoveryActionType): number
	local userCooldowns = recoveryCooldownUntilByUser[userId]
	if userCooldowns == nil then
		return 0
	end
	local untilClock = userCooldowns[actionType]
	if untilClock == nil then
		return 0
	end
	local remaining = untilClock - os.clock()
	if remaining <= 0 then
		userCooldowns[actionType] = nil
		return 0
	end
	return remaining
end

local function recordRecoveryCooldown(player: Player, actionType: RecoveryActionType, cooldownSec: number)
	if cooldownSec <= 0 then
		return
	end
	local userId = player.UserId
	local userCooldowns = recoveryCooldownUntilByUser[userId]
	if userCooldowns == nil then
		userCooldowns = {}
		recoveryCooldownUntilByUser[userId] = userCooldowns
	end
	userCooldowns[actionType] = os.clock() + cooldownSec
	if player.Parent == Players then
		player:SetAttribute("RecoveryCooldownUntil_" .. actionType, Workspace:GetServerTimeNow() + cooldownSec)
	end
end

local function cancelRecoverySession(session: ActiveRecoverySession, reason: string, isReleasing: boolean)
	local userId = session.userId
	if activeRecoveries[userId] ~= session then
		return
	end
	activeRecoveries[userId] = nil

	local player = session.player
	if session.costPaid > 0 then
		EconomyService:AddCash(player, session.costPaid, "Refund_Recovery_" .. session.actionType)
	end

	if not isReleasing and player.Parent == Players then
		clearRecoveryAttributes(player)
		player:SetAttribute(
			"RecoveryResult",
			string.format("Cancelled:%s:%s:%d", session.actionType, reason, session.sessionId)
		)
		if PlayerStateService:GetState(player) == "InRecovery" then
			PlayerStateService:ResetToATDC(player, "RecoveryCancelled_" .. reason)
		end
	end
end

local function completeRecoverySession(session: ActiveRecoverySession)
	local userId = session.userId
	if activeRecoveries[userId] ~= session then
		return
	end
	activeRecoveries[userId] = nil

	local player = session.player
	local actionType = session.actionType
	local actionConfig = ConditionConfig.RecoveryActions[actionType]
	if actionConfig == nil or player.Parent ~= Players then
		return
	end

	local updatedCondition: ConditionSnapshot? = nil
	local ok = false
	PlayerDataService:RunBatch(player, function()
		ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
			local cond = profile.condition
			if actionConfig.energyDelta ~= 0 then
				cond.energy = MathUtil.clampCondition(cond.energy + actionConfig.energyDelta)
			end
			if actionConfig.fatigueDelta ~= 0 then
				cond.fatigue = MathUtil.clampCondition(cond.fatigue + actionConfig.fatigueDelta)
			end
			if actionConfig.injuryRiskDelta ~= 0 then
				cond.injuryRisk = MathUtil.clampCondition(cond.injuryRisk + actionConfig.injuryRiskDelta)
			end
			if actionConfig.fitnessDelta ~= 0 then
				cond.fitness = MathUtil.clampCondition(cond.fitness + actionConfig.fitnessDelta)
			end
			if actionConfig.clearInjury then
				cond.activeInjury = nil
			end
			if actionConfig.resetInjuryRisk then
				cond.injuryRisk = 0
			end

			if actionType == "DormRest" then
				profile.phase2Hooks.disciplineMetrics.sleepSessionsCount += 1
			else
				profile.phase2Hooks.disciplineMetrics.recoverySessionsCount += 1
			end

			updatedCondition = cloneCondition(cond)
		end)

		if ok and actionConfig.clockAdvanceSec > 0 then
			CharacterClockService:AdvanceClock(player, actionConfig.clockAdvanceSec, "Recovery_" .. actionType)
		end
	end)

	if ok and actionConfig.cooldownSec > 0 then
		recordRecoveryCooldown(player, actionType, actionConfig.cooldownSec)
	end

	if updatedCondition ~= nil then
		syncConditionAttribute(player, updatedCondition)
	end

	clearRecoveryAttributes(player)
	player:SetAttribute("RecoveryResult", string.format("Completed:%s:%d", actionType, session.sessionId))
	if PlayerStateService:GetState(player) == "InRecovery" then
		PlayerStateService:ResetToATDC(player, "RecoveryCompleted_" .. actionType)
	end
end

local function monitorRecoverySession(session: ActiveRecoverySession)
	local player = session.player
	local userId = session.userId

	while activeRecoveries[userId] == session do
		local elapsed = os.clock() - session.startClock
		if elapsed >= session.durationSec then
			break
		end

		if player.Parent ~= Players then
			cancelRecoverySession(session, "PlayerLeft", true)
			return
		end

		if PlayerStateService:GetState(player) ~= "InRecovery" then
			cancelRecoverySession(session, "StateChanged", false)
			return
		end

		local inRange, distanceReason =
			ZoneValidationSystem.ValidateAnchorDistance(player, session.actionType, session.cancelDistanceStuds)
		if not inRange then
			cancelRecoverySession(session, distanceReason or "TooFar", false)
			return
		end

		local remaining = session.durationSec - elapsed
		task.wait(math.min(RECOVERY_POLL_INTERVAL_SEC, math.max(0.05, remaining)))
	end

	if activeRecoveries[userId] ~= session then
		return
	end

	if player.Parent ~= Players then
		cancelRecoverySession(session, "PlayerLeft", true)
		return
	end

	if PlayerStateService:GetState(player) ~= "InRecovery" then
		cancelRecoverySession(session, "StateChanged", false)
		return
	end

	local inRange, distanceReason =
		ZoneValidationSystem.ValidateAnchorDistance(player, session.actionType, session.cancelDistanceStuds)
	if not inRange then
		cancelRecoverySession(session, distanceReason or "TooFar", false)
		return
	end

	completeRecoverySession(session)
end

local function handleProfileLoaded(player: Player, profile: PlayerProfile)
	decayRuntimes[player.UserId] = {
		player = player,
		elapsedSec = 0,
		pendingEnergyDecay = 0,
		pendingHungerDecay = 0,
	}
	recoveryCooldownUntilByUser[player.UserId] = nil
	clearRecoveryAttributes(player)
	clearRecoveryCooldownAttributes(player)
	player:SetAttribute("RecoveryResult", nil)
	syncConditionAttribute(player, profile.condition)
end

local function handleProfileReleasing(player: Player, _profile: PlayerProfile)
	local userId = player.UserId
	decayRuntimes[userId] = nil
	recoveryCooldownUntilByUser[userId] = nil

	local session = activeRecoveries[userId]
	if session ~= nil then
		cancelRecoverySession(session, "PlayerLeft", true)
	end
end

local function stepPassiveDecay(dt: number)
	local clampedDt = math.min(dt, MAX_HEARTBEAT_DT_SEC)
	local tickInterval = ConditionConfig.DecayTickIntervalSec
	local energyRatePerSec = ConditionConfig.EnergyDecayPerRealMin / 60
	local hungerRatePerSec = ConditionConfig.HungerDecayPerRealMin / 60

	for _, runtime in decayRuntimes do
		local player = runtime.player
		if player.Parent == Players and PlayerStateService:IsInEverydayATDC(player) then
			runtime.elapsedSec += clampedDt
			runtime.pendingEnergyDecay += energyRatePerSec * clampedDt
			runtime.pendingHungerDecay += hungerRatePerSec * clampedDt

			if runtime.elapsedSec >= tickInterval then
				runtime.elapsedSec -= tickInterval

				local energyStep = math.floor(runtime.pendingEnergyDecay * 100) / 100
				local hungerStep = math.floor(runtime.pendingHungerDecay * 100) / 100
				runtime.pendingEnergyDecay -= energyStep
				runtime.pendingHungerDecay -= hungerStep

				local profile = PlayerDataService:GetProfile(player)
				if profile ~= nil then
					local oldEnergy = profile.condition.energy
					local oldHunger = profile.condition.hunger
					local nextEnergy = MathUtil.clampCondition(oldEnergy - energyStep)
					local nextHunger = MathUtil.clampCondition(oldHunger - hungerStep)

					if nextEnergy <= ConditionConfig.MinStat then
						runtime.pendingEnergyDecay = 0
					end
					if nextHunger <= ConditionConfig.MinStat then
						runtime.pendingHungerDecay = 0
					end

					if nextEnergy ~= oldEnergy or nextHunger ~= oldHunger then
						local tierBefore: ConditionTier = "CukupBaik"
						local tierAfter: ConditionTier = "CukupBaik"
						local mutatedCondition: ConditionSnapshot? = nil
						local ok = PlayerDataService:ModifyProfileSilent(player, function(targetProfile: PlayerProfile)
							local cond = targetProfile.condition
							tierBefore = FormulaPreviewUtil.evaluateConditionTier(cond)
							cond.energy = MathUtil.clampCondition(cond.energy - energyStep)
							cond.hunger = MathUtil.clampCondition(cond.hunger - hungerStep)
							tierAfter = FormulaPreviewUtil.evaluateConditionTier(cond)
							mutatedCondition = cond
						end)
						if ok and mutatedCondition ~= nil then
							syncConditionAttribute(player, mutatedCondition)
							if tierAfter ~= tierBefore then
								PlayerDataService:PushProfileUpdate(player, "Updated")
							end
						end
					end
				end
			end
		end
	end
end

local ConditionService = {
	Name = "ConditionService",
}

function ConditionService:EvaluateConditionTier(condition: ConditionSnapshot): ConditionTier
	return FormulaPreviewUtil.evaluateConditionTier(condition)
end

function ConditionService:EvaluateTier(player: Player): ConditionTier?
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return FormulaPreviewUtil.evaluateConditionTier(profile.condition)
end

function ConditionService:GetConditionModifiers(player: Player): ConditionTierConfig?
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return FormulaPreviewUtil.getConditionModifiers(profile.condition)
end

function ConditionService:GetConditionSnapshot(player: Player): ConditionSnapshot?
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return nil
	end
	return cloneCondition(profile.condition)
end

function ConditionService:GetHungerTrainingModifier(player: Player): number
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return 1.00
	end
	if profile.condition.hunger < ConditionConfig.LowHungerThreshold then
		return ConditionConfig.LowHungerTrainingMod
	end
	return 1.00
end

function ConditionService:SyncConditionAttribute(player: Player)
	local profile = PlayerDataService:GetProfile(player)
	if profile ~= nil then
		syncConditionAttribute(player, profile.condition)
	end
end

function ConditionService:IsInjured(player: Player): boolean
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false
	end
	return profile.condition.activeInjury ~= nil
end

function ConditionService:CanJoinRace(player: Player): (boolean, string?)
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return false, "ProfileNotReady"
	end
	if profile.condition.activeInjury ~= nil then
		return false, "Injured"
	end
	return true, nil
end

function ConditionService:ApplyConditionDelta(
	player: Player,
	delta: ConditionDelta
): (boolean, ConditionSnapshot?, string?)
	local updatedCondition: ConditionSnapshot? = nil

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local cond = profile.condition
		if delta.energy ~= nil and isFiniteNumber(delta.energy) then
			cond.energy = MathUtil.clampCondition(cond.energy + delta.energy)
		end
		if delta.fatigue ~= nil and isFiniteNumber(delta.fatigue) then
			cond.fatigue = MathUtil.clampCondition(cond.fatigue + delta.fatigue)
		end
		if delta.fitness ~= nil and isFiniteNumber(delta.fitness) then
			cond.fitness = MathUtil.clampCondition(cond.fitness + delta.fitness)
		end
		if delta.hunger ~= nil and isFiniteNumber(delta.hunger) then
			cond.hunger = MathUtil.clampCondition(cond.hunger + delta.hunger)
		end
		if delta.injuryRisk ~= nil and isFiniteNumber(delta.injuryRisk) then
			cond.injuryRisk = MathUtil.clampCondition(cond.injuryRisk + delta.injuryRisk)
		end
		updatedCondition = cloneCondition(cond)
	end)

	if not ok or updatedCondition == nil then
		return false, nil, "ProfileNotReady"
	end

	syncConditionAttribute(player, updatedCondition)
	return true, updatedCondition, nil
end

function ConditionService:ApplyTrainingCost(player: Player): (boolean, ConditionSnapshot?, string?)
	return self:ApplyConditionDelta(player, {
		energy = -TrainingConfig.EnergyCost,
		fatigue = TrainingConfig.FatigueCost,
		fitness = TrainingConfig.FitnessGain,
	})
end

function ConditionService:InflictInjury(player: Player, injuryData: ActiveInjuryData?): (boolean, string?)
	local defaultInjury = ConditionConfig.PostMatchInjury.DefaultInjury
	local targetInjury: ActiveInjuryData = if injuryData ~= nil
		then {
			injuryId = injuryData.injuryId,
			severity = math.clamp(math.floor(injuryData.severity), 1, 3),
			remainingSec = math.max(0, MathUtil.round2(injuryData.remainingSec)),
		}
		else {
			injuryId = defaultInjury.injuryId,
			severity = defaultInjury.severity,
			remainingSec = defaultInjury.remainingSec,
		}

	local updatedCondition: ConditionSnapshot? = nil
	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		profile.condition.activeInjury = targetInjury
		updatedCondition = cloneCondition(profile.condition)
	end)

	if not ok or updatedCondition == nil then
		return false, "ProfileNotReady"
	end

	syncConditionAttribute(player, updatedCondition)
	return true, nil
end

function ConditionService:ClearInjury(player: Player, resetRisk: boolean?): (boolean, string?)
	local updatedCondition: ConditionSnapshot? = nil
	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		profile.condition.activeInjury = nil
		if resetRisk ~= false then
			profile.condition.injuryRisk = 0
		end
		updatedCondition = cloneCondition(profile.condition)
	end)

	if not ok or updatedCondition == nil then
		return false, "ProfileNotReady"
	end

	syncConditionAttribute(player, updatedCondition)
	return true, nil
end

-- Dampak kondisi pasca-lomba 100m/400m & uji peluang cedera (SRS FR-COND-03);
-- BaseInjuryProb dievaluasi dari ConditionTier pemain sebelum pengurangan kondisi pasca-lomba.
function ConditionService:ApplyPostMatchEffects(
	player: Player,
	eventType: EventType,
	didTieUp: boolean
): (boolean, PostMatchConditionResult?, string?)
	local eventCfg = RunningMatchConfig.Events[eventType]
	if eventCfg == nil then
		return false, nil, "InvalidEventType"
	end

	local postInjuryCfg = ConditionConfig.PostMatchInjury
	local result: PostMatchConditionResult? = nil

	local ok = PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
		local cond = profile.condition
		local conditionBefore = cloneCondition(cond)
		local tierBefore = FormulaPreviewUtil.evaluateConditionTier(cond)
		local baseInjuryProb = ConditionConfig.Tiers[tierBefore].baseInjuryProb

		cond.energy = MathUtil.clampCondition(cond.energy - eventCfg.energyCost)
		cond.fatigue = MathUtil.clampCondition(cond.fatigue + eventCfg.fatigueCost)
		cond.fitness = MathUtil.clampCondition(cond.fitness + eventCfg.fitnessGain)

		local riskGain = eventCfg.baseInjuryRisk + (if didTieUp then eventCfg.tieUpInjuryRisk else 0)
		cond.injuryRisk = MathUtil.clampCondition(cond.injuryRisk + riskGain)

		local finalInjuryProb = math.clamp(
			baseInjuryProb
				+ (cond.injuryRisk / 100) * postInjuryCfg.InjuryRiskWeight
				+ (if didTieUp then postInjuryCfg.TieUpPenaltyProb else 0)
				- (cond.fitness / 100) * postInjuryCfg.FitnessMitigationWeight,
			0,
			postInjuryCfg.MaxInjuryProb
		)

		local didInjure = false
		local newInjuryId: string? = nil
		if cond.activeInjury == nil and math.random() < finalInjuryProb then
			local defaultInjury = postInjuryCfg.DefaultInjury
			cond.activeInjury = {
				injuryId = defaultInjury.injuryId,
				severity = defaultInjury.severity,
				remainingSec = defaultInjury.remainingSec,
			}
			didInjure = true
			newInjuryId = defaultInjury.injuryId
		end

		local tierAfter = FormulaPreviewUtil.evaluateConditionTier(cond)

		result = {
			conditionBefore = conditionBefore,
			condition = cloneCondition(cond),
			tierBefore = tierBefore,
			tierAfter = tierAfter,
			didInjure = didInjure,
			newInjuryId = newInjuryId,
			injuryProbability = MathUtil.round3(finalInjuryProb),
		}
	end)

	if not ok or result == nil then
		return false, nil, "ProfileNotReady"
	end

	syncConditionAttribute(player, result.condition)
	return true, result, nil
end

function ConditionService:CancelActiveRecovery(player: Player, reason: string?): boolean
	local session = activeRecoveries[player.UserId]
	if session == nil then
		return false
	end
	cancelRecoverySession(session, reason or "Cancelled", false)
	return true
end

function ConditionService:StartRecoveryAction(
	player: Player,
	actionType: RecoveryActionType
): RequestRecoveryActionResponse
	if VALID_RECOVERY_ACTIONS[actionType] ~= true then
		return {
			ok = false,
			reason = "InvalidAction",
			durationSec = nil,
		}
	end

	local actionConfig = ConditionConfig.RecoveryActions[actionType]
	if actionConfig == nil then
		return {
			ok = false,
			reason = "InvalidAction",
			durationSec = nil,
		}
	end

	local userId = player.UserId
	if activeRecoveries[userId] ~= nil then
		return {
			ok = false,
			reason = "AlreadyInRecovery",
			durationSec = nil,
		}
	end

	if not PlayerStateService:IsInEverydayATDC(player) then
		return {
			ok = false,
			reason = "InvalidState",
			durationSec = nil,
		}
	end

	local inRange, distanceReason = ZoneValidationSystem.ValidateRecoveryAnchor(player, actionType)
	if not inRange then
		return {
			ok = false,
			reason = distanceReason or "TooFar",
			durationSec = nil,
		}
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {
			ok = false,
			reason = "ProfileNotReady",
			durationSec = nil,
		}
	end

	-- Cek relevansi & anti-spam cooldown aksi pemulihan agar pemain tidak menyalahgunakan pemulihan/waktu
	local cond = profile.condition
	if actionType == "DormRest" then
		local energyLimit = actionConfig.energyBelowThreshold or 95
		local fatigueMin = actionConfig.fatigueAboveThreshold or 5
		if cond.energy >= energyLimit and cond.fatigue <= fatigueMin then
			return {
				ok = false,
				reason = "AlreadyRested",
				durationSec = nil,
			}
		end
	elseif actionType == "GymRecovery" then
		local fatigueMin = actionConfig.fatigueAboveThreshold or 5
		local needsRiskRecovery = actionConfig.requiresInjuryRiskAboveZero == true and cond.injuryRisk > 0
		if cond.fatigue <= fatigueMin and not needsRiskRecovery then
			return {
				ok = false,
				reason = "NoRecoveryNeeded",
				durationSec = nil,
			}
		end
	elseif actionType == "MedicalFree" then
		if cond.activeInjury == nil and cond.injuryRisk <= 0 then
			return {
				ok = false,
				reason = "NoInjuryToTreat",
				durationSec = nil,
			}
		end
	elseif actionType == "MedicalPaid" then
		if cond.activeInjury == nil and cond.injuryRisk <= 0 and cond.fatigue <= 0 then
			return {
				ok = false,
				reason = "NoTreatmentNeeded",
				durationSec = nil,
			}
		end
		if not EconomyService:CanAfford(player, actionConfig.costCash) then
			return {
				ok = false,
				reason = "InsufficientCash",
				durationSec = nil,
			}
		end
	end

	if actionConfig.cooldownSec > 0 and getRecoveryCooldownRemainingSec(userId, actionType) > 0 then
		return {
			ok = false,
			reason = "RecoveryOnCooldown",
			durationSec = nil,
		}
	end

	local transitioned =
		PlayerStateService:TryTransition(player, "EverydayATDC", "InRecovery", "Recovery_" .. actionType)
	if not transitioned then
		return {
			ok = false,
			reason = "InvalidState",
			durationSec = nil,
		}
	end

	local costPaid = 0
	if actionConfig.costCash > 0 then
		local spendOk, _newCash, spendReason =
			EconomyService:SpendCash(player, actionConfig.costCash, "Recovery_" .. actionType)
		if not spendOk then
			PlayerStateService:ResetToATDC(player, "RecoverySpendFailed")
			return {
				ok = false,
				reason = spendReason or "InsufficientCash",
				durationSec = nil,
			}
		end
		costPaid = actionConfig.costCash
	end

	nextRecoverySessionId += 1
	local session: ActiveRecoverySession = {
		sessionId = nextRecoverySessionId,
		userId = userId,
		player = player,
		actionType = actionType,
		durationSec = actionConfig.durationSec,
		costPaid = costPaid,
		startClock = os.clock(),
		startServerTime = Workspace:GetServerTimeNow(),
		cancelDistanceStuds = actionConfig.maxInteractionDistanceStuds + CANCEL_DISTANCE_GRACE_STUDS,
	}
	activeRecoveries[userId] = session

	player:SetAttribute("RecoveryActionType", actionType)
	player:SetAttribute("RecoveryDurationSec", actionConfig.durationSec)
	player:SetAttribute("RecoveryStartServerTime", session.startServerTime)

	task.spawn(monitorRecoverySession, session)

	return {
		ok = true,
		reason = nil,
		durationSec = actionConfig.durationSec,
	}
end

function ConditionService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	PlayerDataService:OnProfileLoaded(handleProfileLoaded)
	PlayerDataService:OnProfileReleasing(handleProfileReleasing)

	local recoveryRemote = Remotes.GetFunction("RequestRecoveryAction")
	recoveryRemote.OnServerInvoke = function(player: Player, payload: any): RequestRecoveryActionResponse
		if not Remotes.CheckRateLimit(player, "RequestRecoveryAction") then
			return {
				ok = false,
				reason = "RateLimited",
				durationSec = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.actionType) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
				durationSec = nil,
			}
		end

		if VALID_RECOVERY_ACTIONS[payload.actionType] ~= true then
			return {
				ok = false,
				reason = "InvalidAction",
				durationSec = nil,
			}
		end

		return self:StartRecoveryAction(player, payload.actionType :: RecoveryActionType)
	end
end

function ConditionService:Start()
	if isStarted then
		return
	end
	isStarted = true

	RunService.Heartbeat:Connect(stepPassiveDecay)
end

return ConditionService
