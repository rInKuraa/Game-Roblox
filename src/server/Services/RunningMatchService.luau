--!strict

-- Otoritas pertandingan lari 100m & 400m di server (SRS FR-RACE-01..07, FR-BOT-01..02, FR-ATTR-03, FR-COND-03, Backlog M6.3 & M7.2):
--  * Antrean lobby 1–8 pemain (10 detik hitung mundur atau instantSolo) dengan proteksi 1 lintasan fisik aktif.
--  * Fase lomba deterministik: Prepared -> On Your Marks (2s) -> Set (1.2-2.4s acak) -> Running (20 Hz) -> Finished.
--  * Integrasi BotRunnerService (Stat-Mirrored 8 jalur penuh, refleks 20 Hz, AI 4 Hz, sinkronisasi rig & cleanup tuntas).
--  * Loop pasca-lomba: hadiah Cash, XP 3 atribut lari x PotentialMultiplier, kondisi & uji cedera, statistik karier & Personal Best.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local EconomyConfig = require(Shared.Config.EconomyConfig)
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local MathUtil = require(Shared.Util.MathUtil)
local RaceSnapshotCodec = require(Shared.Util.RaceSnapshotCodec)

local RunnerPhysicsSimulator = require(script.Parent.Parent.Systems.RunnerPhysicsSimulator)
local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)
local AttributeService = require(script.Parent.AttributeService)
local ConditionService = require(script.Parent.ConditionService)
local EconomyService = require(script.Parent.EconomyService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local WorldTeleportAdapter = require(script.Parent.WorldTeleportAdapter)

type ActiveRunMode = RunningMatchTypes.ActiveRunMode
type EventType = RunningMatchTypes.EventType
type LaneAssignment = RunningMatchTypes.LaneAssignment
type MatchPhase = RunningMatchTypes.MatchPhase
type RaceStandingEntry = RunningMatchTypes.RaceStandingEntry
type RunnerRuntimeState = RunningMatchTypes.RunnerRuntimeState
type RunnerSnapshot = RunningMatchTypes.RunnerSnapshot
type CareerStage = PlayerProfileTypes.CareerStage
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type ConditionTier = PlayerProfileTypes.ConditionTier
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type JoinRaceQueueResponse = NetworkTypes.JoinRaceQueueResponse
type LeaveRaceQueueResponse = NetworkTypes.LeaveRaceQueueResponse
type MatchConditionDelta = NetworkTypes.MatchConditionDelta
type MatchPersonalResult = NetworkTypes.MatchPersonalResult
type MatchRewardSummary = NetworkTypes.MatchRewardSummary
type MatchStateChangedPayload = NetworkTypes.MatchStateChangedPayload
type RaceLobbyUpdatedPayload = NetworkTypes.RaceLobbyUpdatedPayload
type RaceSnapshotPayload = NetworkTypes.RaceSnapshotPayload
type SportGainMap = NetworkTypes.SportGainMap
type RunnerPhysicsProfile = RunnerPhysicsSimulator.RunnerPhysicsProfile

-- Hook ekstensi BotRunnerService (Milestone 7)
export type BotSpawnEntry = {
	lane: number,
	runner: RunnerRuntimeState,
	profile: RunnerPhysicsProfile,
}

export type BotProviderHooks = {
	PopulateBots: (
		matchId: string,
		eventType: EventType,
		humanProfiles: { PlayerProfile },
		emptyLanes: { number }
	) -> { BotSpawnEntry },
	StepBotReflexes: (
		matchId: string,
		eventType: EventType,
		runnersByLane: { [number]: RunnerRuntimeState },
		profilesByLane: { [number]: RunnerPhysicsProfile },
		tickStartSec: number
	) -> (),
	StepBots: (
		matchId: string,
		eventType: EventType,
		runnersByLane: { [number]: RunnerRuntimeState },
		profilesByLane: { [number]: RunnerPhysicsProfile },
		elapsedRaceSec: number,
		dt: number
	) -> (),
	SyncBotRigs: (matchId: string, eventType: EventType, runnersByLane: { [number]: RunnerRuntimeState }) -> (),
	CleanupBots: (matchId: string) -> (),
}

type WaitingLobby = {
	lobbyId: string,
	eventType: EventType,
	humanUserIds: { number },
	countdownSec: number,
	instantRequested: boolean,
	createdAt: number,
}

type ActiveMatch = {
	lobbyId: string,
	eventType: EventType,
	phase: MatchPhase,
	humanUserIds: { number },
	connectedHumanSet: { [number]: boolean },
	laneByUserId: { [number]: number },
	runnersByLane: { [number]: RunnerRuntimeState },
	profilesByLane: { [number]: RunnerPhysicsProfile },
	laneAssignments: { LaneAssignment },
	gunFiredClock: number?,
	gunFiredServerTime: number?,
	elapsedRaceSec: number,
	snapshotSeq: number,
	accumulatorSec: number,
	botAccumulatorSec: number,
	allFinishedElapsedSec: number?,
	hasBots: boolean,
	aborted: boolean,
	cleanedUp: boolean,
	returnedUserSet: { [number]: boolean },
	conditionAppliedUserSet: { [number]: boolean },
	manualInputCountByUserId: { [number]: number },
	personalByUserId: { [number]: MatchPersonalResult },
}

type SessionBestRecord = {
	timeSec: number,
	displayName: string,
}

local laneRng = Random.new()
local VALID_EVENT_TYPES: { [string]: boolean } = table.freeze({
	["100m"] = true,
	["400m"] = true,
})
local VALID_ACTIVE_MODES: { [string]: boolean } = table.freeze({
	Slow = true,
	Run = true,
	Sprint = true,
})

local PREPARED_DURATION_SEC = 1.5
local POST_FINISH_RUNOUT_SEC = 0.85
local POST_MATCH_RETURN_DELAY_SEC = 3.0
local MAX_HEARTBEAT_DT_SEC = 0.25
local LOBBY_TICK_INTERVAL_SEC = 1.0

local waitingLobbiesByEvent: { [string]: WaitingLobby } = {}
local waitingLobbyByUserId: { [number]: WaitingLobby } = {}
local activeMatch: ActiveMatch? = nil

local botProvider: BotProviderHooks? = nil

local sessionBestByEvent: { [string]: SessionBestRecord } = {}
local feedbackSeqByUser: { [number]: number } = {}
local lastLaneByUserId: { [number]: number } = {}
local lobbyTickAccumulator = 0

local isInitialized = false
local isStarted = false
local tryLaunchReadyLobby: () -> ()

local function buildShuffledLanes(avoidFirstLane: number?): { number }
	local maxLanes = RunningMatchConfig.MaxLanes
	local lanes: { number } = table.create(maxLanes)
	for lane = 1, maxLanes do
		lanes[lane] = lane
	end
	for i = maxLanes, 2, -1 do
		local j = laneRng:NextInteger(1, i)
		lanes[i], lanes[j] = lanes[j], lanes[i]
	end
	if avoidFirstLane ~= nil and maxLanes > 1 and lanes[1] == avoidFirstLane then
		local swapIdx = laneRng:NextInteger(2, maxLanes)
		lanes[1], lanes[swapIdx] = lanes[swapIdx], lanes[1]
	end
	return lanes
end

local function getEventTimeoutSec(eventType: EventType): number
	local cfg = RunningMatchConfig.Events[eventType]
	if cfg ~= nil then
		return cfg.timeoutSec
	end
	return RunningMatchConfig.RaceTimeoutSec
end

local function emitFeedback(player: Player, code: string, detail: string?)
	if player.Parent ~= Players then
		return
	end
	local userId = player.UserId
	local nextSeq = (feedbackSeqByUser[userId] or 0) + 1
	feedbackSeqByUser[userId] = nextSeq
	player:SetAttribute("RaceFeedbackEvent", string.format("%s:%s:%d", code, detail or "", nextSeq))
end

local function clearFeedbackAttribute(player: Player)
	if player.Parent == Players then
		player:SetAttribute("RaceFeedbackEvent", nil)
	end
end

local function getRegistrationAnchorId(eventType: EventType): string
	if eventType == "400m" then
		return "StadiumRegister400m"
	end
	return "StadiumRegister100m"
end

local function broadcastLobbyUpdated(lobby: WaitingLobby)
	local payload: RaceLobbyUpdatedPayload = {
		lobbyId = lobby.lobbyId,
		eventType = lobby.eventType,
		countdownSec = math.max(0, math.ceil(lobby.countdownSec)),
		humanCount = #lobby.humanUserIds,
		maxLanes = RunningMatchConfig.MaxLanes,
	}
	local event = Remotes.GetEvent("RaceLobbyUpdated")
	for _, userId in lobby.humanUserIds do
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player.Parent == Players then
			event:FireClient(player, payload)
		end
	end
end

local function broadcastMatchStateToAll(match: ActiveMatch, payload: MatchStateChangedPayload)
	local event = Remotes.GetEvent("MatchStateChanged")
	for _, userId in match.humanUserIds do
		if match.connectedHumanSet[userId] then
			local player = Players:GetPlayerByUserId(userId)
			if player ~= nil and player.Parent == Players then
				event:FireClient(player, payload)
			end
		end
	end
end

local function broadcastRaceSnapshot(match: ActiveMatch)
	local snapshots: { RunnerSnapshot } = {}
	for lane = 1, RunningMatchConfig.MaxLanes do
		local runner = match.runnersByLane[lane]
		if runner ~= nil then
			table.insert(snapshots, RunnerPhysicsSimulator.BuildRunnerSnapshot(runner))
		end
	end

	match.snapshotSeq += 1
	local payload: RaceSnapshotPayload = {
		lobbyId = match.lobbyId,
		seq = match.snapshotSeq,
		elapsedSec = MathUtil.round3(match.elapsedRaceSec),
		data = RaceSnapshotCodec.Encode(snapshots),
	}

	local unreliable = Remotes.GetUnreliableEvent("RaceSnapshot")
	for _, userId in match.humanUserIds do
		if match.connectedHumanSet[userId] then
			local player = Players:GetPlayerByUserId(userId)
			if player ~= nil and player.Parent == Players then
				unreliable:FireClient(player, payload)
			end
		end
	end
end

local function updateStadiumLeaderboardUi()
	local world = Workspace:FindFirstChild(ATDCZoneConfig.WorldFolderName)
	if world == nil then
		return
	end
	local stadium = world:FindFirstChild("StadiumZone")
	if stadium == nil then
		return
	end
	local board = stadium:FindFirstChild("StadiumLeaderboard")
	if board == nil then
		return
	end
	local surfaceGui = board:FindFirstChildOfClass("SurfaceGui")
	if surfaceGui == nil then
		return
	end
	local label = surfaceGui:FindFirstChildOfClass("TextLabel")
	if label == nil then
		return
	end

	local best100 = sessionBestByEvent["100m"]
	local best400 = sessionBestByEvent["400m"]
	local text100 = if best100 ~= nil then string.format("%.3fs", best100.timeSec) else "--.---"
	local text400 = if best400 ~= nil then string.format("%.3fs", best400.timeSec) else "--.---"
	label.Text = string.format("CATATAN WAKTU SESI\n100m  %s    400m  %s", text100, text400)
end

local function recordSessionBest(eventType: EventType, standings: { RaceStandingEntry })
	local timeoutSec = getEventTimeoutSec(eventType)
	local bestHuman: RaceStandingEntry? = nil
	for _, entry in ipairs(standings) do
		if not entry.isBot and entry.didFinish and entry.finishTimeSec < timeoutSec then
			if bestHuman == nil or entry.finishTimeSec < bestHuman.finishTimeSec then
				bestHuman = entry
			end
		end
	end
	if bestHuman == nil then
		return
	end
	local current = sessionBestByEvent[eventType]
	if current == nil or bestHuman.finishTimeSec < current.timeSec then
		sessionBestByEvent[eventType] = {
			timeSec = bestHuman.finishTimeSec,
			displayName = bestHuman.displayName,
		}
		updateStadiumLeaderboardUi()
	end
end

local function recordManualInput(match: ActiveMatch, userId: number)
	match.manualInputCountByUserId[userId] = (match.manualInputCountByUserId[userId] or 0) + 1
end

local function applyDisconnectConditionPenalty(match: ActiveMatch, player: Player)
	if match.phase ~= "Running" then
		return
	end
	local userId = player.UserId
	if match.conditionAppliedUserSet[userId] then
		return
	end
	local lane = match.laneByUserId[userId]
	if lane == nil then
		return
	end
	local runner = match.runnersByLane[lane]
	if runner == nil or runner.isBot then
		return
	end
	if PlayerDataService:GetProfile(player) == nil then
		return
	end

	match.conditionAppliedUserSet[userId] = true
	local ok, err = pcall(function()
		local condOk, _condResult, condErr =
			ConditionService:ApplyPostMatchEffects(player, match.eventType, runner.didTieUp)
		if not condOk and condErr ~= nil then
			warn(
				string.format(
					"[RunningMatchService] Gagal applyDisconnectConditionPenalty userId=%d: %s",
					userId,
					tostring(condErr)
				)
			)
		end
	end)
	if not ok then
		warn(
			string.format(
				"[RunningMatchService] Error applyDisconnectConditionPenalty userId=%d: %s",
				userId,
				tostring(err)
			)
		)
	end
end

local function removeUserFromWaitingLobby(userId: number, resetPlayerState: boolean, reason: string?): boolean
	local lobby = waitingLobbyByUserId[userId]
	if lobby == nil then
		return false
	end

	waitingLobbyByUserId[userId] = nil
	local idx = table.find(lobby.humanUserIds, userId)
	if idx ~= nil then
		table.remove(lobby.humanUserIds, idx)
	end

	if resetPlayerState then
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player.Parent == Players and PlayerStateService:GetState(player) == "InMatchLobby" then
			PlayerStateService:ResetToATDC(player, reason or "LeftRaceQueue")
		end
	end

	if #lobby.humanUserIds == 0 then
		if waitingLobbiesByEvent[lobby.eventType] == lobby then
			waitingLobbiesByEvent[lobby.eventType] = nil
		end
	else
		broadcastLobbyUpdated(lobby)
	end

	return true
end

local function hasAnyConnectedHuman(match: ActiveMatch): boolean
	for _, userId in match.humanUserIds do
		if match.connectedHumanSet[userId] then
			local player = Players:GetPlayerByUserId(userId)
			if player ~= nil and player.Parent == Players then
				return true
			end
		end
	end
	return false
end

local function areAllActiveRunnersFinished(match: ActiveMatch): boolean
	local activeCount = 0
	for lane = 1, RunningMatchConfig.MaxLanes do
		local runner = match.runnersByLane[lane]
		if runner ~= nil then
			local isStillActive = runner.isBot
				or (runner.userId ~= nil and match.connectedHumanSet[runner.userId] == true)
			if isStillActive then
				activeCount += 1
				if runner.finishTimeSec == nil then
					return false
				end
			end
		end
	end
	return activeCount > 0
end

local function formatRankOrdinal(rank: number): string
	if rank == 1 then
		return "1st"
	elseif rank == 2 then
		return "2nd"
	elseif rank == 3 then
		return "3rd"
	end
	return tostring(rank) .. "th"
end

local function buildSortedStandings(
	match: ActiveMatch,
	personalByUserId: { [number]: MatchPersonalResult }?
): { RaceStandingEntry }
	local list: { RunnerRuntimeState } = {}
	for lane = 1, RunningMatchConfig.MaxLanes do
		local runner = match.runnersByLane[lane]
		if runner ~= nil then
			table.insert(list, runner)
		end
	end

	table.sort(list, function(a: RunnerRuntimeState, b: RunnerRuntimeState): boolean
		local aFin = a.finishTimeSec
		local bFin = b.finishTimeSec
		if aFin ~= nil and bFin ~= nil then
			if aFin ~= bFin then
				return aFin < bFin
			end
			return a.lane < b.lane
		elseif aFin ~= nil then
			return true
		elseif bFin ~= nil then
			return false
		else
			if a.distanceMeters ~= b.distanceMeters then
				return a.distanceMeters > b.distanceMeters
			end
			return a.lane < b.lane
		end
	end)

	local timeoutSec = getEventTimeoutSec(match.eventType)
	local standings: { RaceStandingEntry } = table.create(#list)
	for placement, runner in ipairs(list) do
		local userId = runner.userId
		local personal = if personalByUserId ~= nil and userId ~= nil then personalByUserId[userId] else nil
		standings[placement] = {
			placement = placement,
			rank = placement,
			lane = runner.lane,
			isBot = runner.isBot,
			userId = userId,
			displayName = runner.displayName,
			archetype = runner.archetype,
			finishTimeSec = runner.finishTimeSec or timeoutSec,
			didFinish = runner.finishTimeSec ~= nil,
			didTieUp = runner.didTieUp,
			isPersonalBest = if personal ~= nil and personal.isNewPersonalBest then true else false,
		}
	end
	return standings
end

local function finalizeMatchResults(
	match: ActiveMatch,
	preliminaryStandings: { RaceStandingEntry }
): { [number]: MatchPersonalResult }
	local resultsByUserId: { [number]: MatchPersonalResult } = {}
	local eventType = match.eventType
	local rewardTable = EconomyConfig.MatchRewards[eventType]

	for _, entry in ipairs(preliminaryStandings) do
		local userId = entry.userId
		if entry.isBot or userId == nil or not match.connectedHumanSet[userId] then
			continue
		end

		local player = Players:GetPlayerByUserId(userId)
		if player == nil or player.Parent ~= Players then
			continue
		end

		local runner = match.runnersByLane[entry.lane]
		if runner == nil then
			continue
		end

		local ok, err = pcall(function()
			local rank = entry.placement
			local didFinish = runner.finishTimeSec ~= nil
			local didTieUp = runner.didTieUp
			local manualInputCount = match.manualInputCountByUserId[userId] or 0
			local qualifiesForFullRewards = didFinish and manualInputCount >= 1

			local cashEarned = 0
			local sportGains: SportGainMap = {
				SprintTechnique = 0,
				EnduranceRunning = 0,
				RunningEfficiency = 0,
			}
			local conditionDelta: MatchConditionDelta = {
				energy = 0,
				fatigue = 0,
				fitness = 0,
				injuryRisk = 0,
			}
			local newConditionTier: ConditionTier = ConditionService:EvaluateTier(player) or "CukupBaik"
			local didSustainInjury = false
			local injuryId: string? = nil
			local isNewPersonalBest = false
			local personalBestSec: number? = nil

			PlayerDataService:RunBatch(player, function()
				-- 1. Hadiah Cash (Participation + Winner Bonus) — hanya bila finis & partisipasi aktif (>= 1 input manual)
				if qualifiesForFullRewards and rewardTable ~= nil then
					local targetCash = rewardTable.placement[rank] or rewardTable.participation
					if targetCash > 0 then
						local reason = string.format("Match_%s_%s", eventType, formatRankOrdinal(rank))
						local cashOk = EconomyService:AddCash(player, targetCash, reason)
						if cashOk then
							cashEarned = targetCash
						end
					end
				end

				-- 2. Progres 3 Atribut Khusus Lari x PotentialMultiplier (SRS FR-ATTR-03)
				if qualifiesForFullRewards then
					local xpOk, appliedGains = AttributeService:ApplyPostMatchRunningXp(player, eventType, rank)
					if xpOk and appliedGains ~= nil then
						sportGains = appliedGains
					end
				end

				-- 3. Dampak Kondisi Fisik & Uji Peluang Cedera (SRS FR-COND-03) — tetap berlaku meski DNF / AFK
				if not match.conditionAppliedUserSet[userId] then
					match.conditionAppliedUserSet[userId] = true
					local condOk, condResult = ConditionService:ApplyPostMatchEffects(player, eventType, didTieUp)
					if condOk and condResult ~= nil then
						conditionDelta = {
							energy = MathUtil.round2(condResult.condition.energy - condResult.conditionBefore.energy),
							fatigue = MathUtil.round2(condResult.condition.fatigue - condResult.conditionBefore.fatigue),
							fitness = MathUtil.round2(condResult.condition.fitness - condResult.conditionBefore.fitness),
							injuryRisk = MathUtil.round2(
								condResult.condition.injuryRisk - condResult.conditionBefore.injuryRisk
							),
						}
						newConditionTier = condResult.tierAfter
						didSustainInjury = condResult.didInjure
						injuryId = condResult.newInjuryId
					end
				end

				-- 4. Statistik Karier & Personal Best
				if qualifiesForFullRewards then
					PlayerDataService:ModifyProfile(player, function(profile: PlayerProfile)
						local stats = profile.statsSummary
						if eventType == "100m" then
							stats.racesCompleted100m += 1
							if rank == 1 then
								stats.wins100m += 1
							end
							if runner.finishTimeSec ~= nil then
								if
									stats.personalBest100mSec == nil
									or runner.finishTimeSec < stats.personalBest100mSec
								then
									stats.personalBest100mSec = runner.finishTimeSec
									isNewPersonalBest = true
								end
							end
							personalBestSec = stats.personalBest100mSec
						else
							stats.racesCompleted400m += 1
							if rank == 1 then
								stats.wins400m += 1
							end
							if runner.finishTimeSec ~= nil then
								if
									stats.personalBest400mSec == nil
									or runner.finishTimeSec < stats.personalBest400mSec
								then
									stats.personalBest400mSec = runner.finishTimeSec
									isNewPersonalBest = true
								end
							end
							personalBestSec = stats.personalBest400mSec
						end
					end)
				else
					local existingProfile = PlayerDataService:GetProfile(player)
					if existingProfile ~= nil then
						personalBestSec = if eventType == "100m"
							then existingProfile.statsSummary.personalBest100mSec
							else existingProfile.statsSummary.personalBest400mSec
					end
				end

				-- Pastikan snapshot profil terbaru tersinkron ke klien setelah seluruh mutasi pasca-lomba selesai
				PlayerDataService:PushProfileUpdate(player, "Updated")
			end)

			local updatedProfile = PlayerDataService:GetProfile(player)
			local newOverallRating = if updatedProfile ~= nil then updatedProfile.career.overallRating else 10
			local careerStage: CareerStage = if updatedProfile ~= nil then updatedProfile.career.stage else "Amateur"

			resultsByUserId[userId] = {
				rank = rank,
				lane = entry.lane,
				didFinish = didFinish,
				finishTimeSec = runner.finishTimeSec,
				didTieUp = didTieUp,
				cashEarned = cashEarned,
				sportGains = sportGains,
				newOverallRating = newOverallRating,
				careerStage = careerStage,
				conditionDelta = conditionDelta,
				newConditionTier = newConditionTier,
				didSustainInjury = didSustainInjury,
				injuryId = injuryId,
				isNewPersonalBest = isNewPersonalBest,
				personalBestSec = personalBestSec,
			}
		end)

		if not ok then
			warn(string.format("[RunningMatchService] Error finalizeMatchResults userId=%d: %s", userId, tostring(err)))
		end
	end

	return resultsByUserId
end

local function cleanupAndReturnPlayers(match: ActiveMatch)
	if match.cleanedUp then
		return
	end
	match.cleanedUp = true

	if botProvider ~= nil then
		local ok, err = pcall(botProvider.CleanupBots, match.lobbyId)
		if not ok then
			warn(string.format("[RunningMatchService] Error CleanupBots: %s", tostring(err)))
		end
	end

	for _, userId in match.humanUserIds do
		if match.returnedUserSet[userId] then
			continue
		end
		match.returnedUserSet[userId] = true
		match.connectedHumanSet[userId] = false

		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player.Parent == Players then
			clearFeedbackAttribute(player)
			-- Reset ActivityState lebih dulu agar interpolasi klien berhenti sebelum karakter di-unanchor & dipindahkan.
			if PlayerStateService:GetState(player) == "InRunningMatch" then
				PlayerStateService:ResetToATDC(player, "MatchFinished")
			end
			WorldTeleportAdapter:ReturnPlayerToATDC(player, "Stadium")
		end
	end

	if activeMatch == match then
		activeMatch = nil
		task.defer(tryLaunchReadyLobby)
	end
end

local function finishActiveMatch(match: ActiveMatch)
	if match.phase == "Finished" or match.aborted then
		return
	end
	match.phase = "Finished"

	-- Kirim snapshot final & sinkronisasi akhir rig Bot agar posisi finis pelari presisi di klien
	broadcastRaceSnapshot(match)
	if match.hasBots and botProvider ~= nil then
		local ok, err = pcall(botProvider.SyncBotRigs, match.lobbyId, match.eventType, match.runnersByLane)
		if not ok then
			warn(string.format("[RunningMatchService] Error SyncBotRigs final: %s", tostring(err)))
		end
	end

	local preliminaryStandings = buildSortedStandings(match, nil)
	match.personalByUserId = finalizeMatchResults(match, preliminaryStandings)

	local finalStandings = buildSortedStandings(match, match.personalByUserId)
	recordSessionBest(match.eventType, finalStandings)

	local stateEvent = Remotes.GetEvent("MatchStateChanged")
	for _, userId in match.humanUserIds do
		if match.connectedHumanSet[userId] then
			local player = Players:GetPlayerByUserId(userId)
			if player ~= nil and player.Parent == Players then
				local personal = match.personalByUserId[userId]
				local rewardSummary: MatchRewardSummary? = nil
				if personal ~= nil then
					rewardSummary = {
						cashEarned = personal.cashEarned,
						sportGains = personal.sportGains,
						didInjure = personal.didSustainInjury,
						newInjuryId = personal.injuryId,
					}
				end
				local payload: MatchStateChangedPayload = {
					lobbyId = match.lobbyId,
					eventType = match.eventType,
					phase = "Finished",
					gunFiredTimestamp = match.gunFiredServerTime,
					lanes = match.laneAssignments,
					standings = finalStandings,
					reward = rewardSummary,
					condition = ConditionService:GetConditionSnapshot(player),
					personal = personal,
					returnAfterSec = POST_MATCH_RETURN_DELAY_SEC,
				}
				stateEvent:FireClient(player, payload)
			end
		end
	end

	task.delay(POST_MATCH_RETURN_DELAY_SEC, function()
		cleanupAndReturnPlayers(match)
	end)
end

local function stepActiveMatch(match: ActiveMatch, dt: number)
	if match.phase ~= "Running" or match.aborted then
		return
	end

	if not hasAnyConnectedHuman(match) then
		match.aborted = true
		cleanupAndReturnPlayers(match)
		return
	end

	local clampedDt = math.min(dt, MAX_HEARTBEAT_DT_SEC)
	match.accumulatorSec += clampedDt

	local tickDt = RunningMatchConfig.TickDt
	local botInterval = RunningMatchConfig.BotConfig.DecisionIntervalSec
	local steppedAny = false

	while match.accumulatorSec >= tickDt do
		match.accumulatorSec -= tickDt
		steppedAny = true

		local tickStartSec = match.elapsedRaceSec

		-- Refleks Bot presisi 20 Hz (start reaction & Chest Lean) + AI Taktis BotBrain 4 Hz
		if match.hasBots and botProvider ~= nil then
			local reflexOk, reflexErr = pcall(
				botProvider.StepBotReflexes,
				match.lobbyId,
				match.eventType,
				match.runnersByLane,
				match.profilesByLane,
				tickStartSec
			)
			if not reflexOk then
				warn(string.format("[RunningMatchService] Error StepBotReflexes: %s", tostring(reflexErr)))
			end

			match.botAccumulatorSec += tickDt
			if match.botAccumulatorSec >= botInterval - 1e-6 then
				match.botAccumulatorSec -= botInterval
				local ok, err = pcall(
					botProvider.StepBots,
					match.lobbyId,
					match.eventType,
					match.runnersByLane,
					match.profilesByLane,
					tickStartSec,
					botInterval
				)
				if not ok then
					warn(string.format("[RunningMatchService] Error StepBots: %s", tostring(err)))
				end
			end
		end

		for lane = 1, RunningMatchConfig.MaxLanes do
			local runner = match.runnersByLane[lane]
			local profile = match.profilesByLane[lane]
			if runner ~= nil and profile ~= nil then
				if not runner.isBot and (runner.userId == nil or not match.connectedHumanSet[runner.userId]) then
					runner.currentSpeed = 0
					continue
				end

				local stepResult =
					RunnerPhysicsSimulator.StepRunner(runner, profile, match.eventType, tickStartSec, tickDt)

				if not runner.isBot and runner.userId ~= nil and match.connectedHumanSet[runner.userId] then
					local player = Players:GetPlayerByUserId(runner.userId)
					if player ~= nil and player.Parent == Players then
						WorldTeleportAdapter:SetRaceCharacterCFrame(
							player,
							match.eventType,
							lane,
							runner.distanceMeters
						)

						if stepResult.enteredTieUp then
							emitFeedback(player, "TieUp", "")
						elseif stepResult.exitedTieUp then
							emitFeedback(player, "TieUpRecovered", "")
						end
						if stepResult.autoStarted then
							emitFeedback(player, "AutoStart", "")
						end
					end
				end
			end
		end

		match.elapsedRaceSec = MathUtil.round3(match.elapsedRaceSec + tickDt)

		if match.elapsedRaceSec >= getEventTimeoutSec(match.eventType) then
			finishActiveMatch(match)
			return
		end

		if areAllActiveRunnersFinished(match) then
			if match.allFinishedElapsedSec == nil then
				match.allFinishedElapsedSec = 0
			else
				match.allFinishedElapsedSec += tickDt
			end

			if (match.allFinishedElapsedSec :: number) >= POST_FINISH_RUNOUT_SEC then
				finishActiveMatch(match)
				return
			end
		end
	end

	if steppedAny and match.phase == "Running" then
		if match.hasBots and botProvider ~= nil then
			local ok, err = pcall(botProvider.SyncBotRigs, match.lobbyId, match.eventType, match.runnersByLane)
			if not ok then
				warn(string.format("[RunningMatchService] Error SyncBotRigs: %s", tostring(err)))
			end
		end
		broadcastRaceSnapshot(match)
	end
end

local function startMatchFromLobby(lobby: WaitingLobby)
	if activeMatch ~= nil then
		return
	end

	-- Cabut lobby dari antrean menunggu sebelum memulai fase lomba
	if waitingLobbiesByEvent[lobby.eventType] == lobby then
		waitingLobbiesByEvent[lobby.eventType] = nil
	end
	for _, userId in lobby.humanUserIds do
		if waitingLobbyByUserId[userId] == lobby then
			waitingLobbyByUserId[userId] = nil
		end
	end

	local validHumans: { Player } = {}
	local validHumanProfiles: { PlayerProfile } = {}
	for _, userId in lobby.humanUserIds do
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player.Parent == Players then
			local profile = PlayerDataService:GetProfile(player)
			local canJoin = ConditionService:CanJoinRace(player)
			local hasAliveChar = ZoneValidationSystem.GetCharacterPosition(player) ~= nil
			if profile ~= nil and canJoin and hasAliveChar then
				table.insert(validHumans, player)
				table.insert(validHumanProfiles, profile)
			else
				if PlayerStateService:GetState(player) == "InMatchLobby" then
					PlayerStateService:ResetToATDC(player, "RaceLaunchInvalid")
				end
			end
		end
	end

	if #validHumans == 0 then
		return
	end

	local match: ActiveMatch = {
		lobbyId = lobby.lobbyId,
		eventType = lobby.eventType,
		phase = "Prepared",
		humanUserIds = {},
		connectedHumanSet = {},
		laneByUserId = {},
		runnersByLane = {},
		profilesByLane = {},
		laneAssignments = {},
		gunFiredClock = nil,
		gunFiredServerTime = nil,
		elapsedRaceSec = 0,
		snapshotSeq = 0,
		accumulatorSec = 0,
		botAccumulatorSec = 0,
		allFinishedElapsedSec = nil,
		hasBots = false,
		aborted = false,
		cleanedUp = false,
		returnedUserSet = {},
		conditionAppliedUserSet = {},
		manualInputCountByUserId = {},
		personalByUserId = {},
	}

	local avoidSoloRepeatLane: number? = if #validHumans == 1 then lastLaneByUserId[validHumans[1].UserId] else nil
	local shuffledLanes = buildShuffledLanes(avoidSoloRepeatLane)

	local usedLanes: { [number]: boolean } = {}
	for index, player in ipairs(validHumans) do
		local lane = shuffledLanes[index] or index
		usedLanes[lane] = true

		local profile = validHumanProfiles[index]
		local userId = player.UserId
		lastLaneByUserId[userId] = lane

		PlayerStateService:SetState(player, "InRunningMatch", "Match_" .. lobby.eventType)
		clearFeedbackAttribute(player)

		local movedOk, startCFrame = WorldTeleportAdapter:MovePlayerToEvent(player, lobby.eventType, lane)
		if movedOk and startCFrame ~= nil then
			WorldTeleportAdapter:LockCharacterForRace(player, startCFrame)
		else
			WorldTeleportAdapter:LockCharacterForRace(player, nil)
		end

		local physicsProfile = RunnerPhysicsSimulator.BuildPhysicsProfile(
			profile.attributes,
			profile.sportAttributes.Athletics_Running,
			profile.condition
		)
		local runnerState =
			RunnerPhysicsSimulator.CreateRunnerState(lane, player.DisplayName, false, userId, nil, physicsProfile)

		table.insert(match.humanUserIds, userId)
		match.connectedHumanSet[userId] = true
		match.manualInputCountByUserId[userId] = 0
		match.laneByUserId[userId] = lane
		match.runnersByLane[lane] = runnerState
		match.profilesByLane[lane] = physicsProfile
		table.insert(match.laneAssignments, {
			lane = lane,
			isBot = false,
			userId = userId,
			displayName = player.DisplayName,
			archetype = nil,
		})
	end

	-- Hook M7: isi jalur kosong dengan Stat-Mirrored Bots bila BotRunnerService terdaftar
	if botProvider ~= nil then
		local emptyLanes: { number } = {}
		for lane = 1, RunningMatchConfig.MaxLanes do
			if not usedLanes[lane] then
				table.insert(emptyLanes, lane)
			end
		end

		if #emptyLanes > 0 then
			local ok, spawnedOrErr =
				pcall(botProvider.PopulateBots, match.lobbyId, match.eventType, validHumanProfiles, emptyLanes)
			if ok and type(spawnedOrErr) == "table" then
				for _, entry in ipairs(spawnedOrErr :: { BotSpawnEntry }) do
					local botLane = entry.lane
					if match.runnersByLane[botLane] == nil then
						match.runnersByLane[botLane] = entry.runner
						match.profilesByLane[botLane] = entry.profile
						match.hasBots = true
						table.insert(match.laneAssignments, {
							lane = botLane,
							isBot = true,
							userId = nil,
							displayName = entry.runner.displayName,
							archetype = entry.runner.archetype,
						})
					end
				end
			elseif not ok then
				warn(string.format("[RunningMatchService] Error PopulateBots: %s", tostring(spawnedOrErr)))
			end
		end
	end

	table.sort(match.laneAssignments, function(a: LaneAssignment, b: LaneAssignment): boolean
		return a.lane < b.lane
	end)

	activeMatch = match

	-- Fase 1: Prepared
	broadcastMatchStateToAll(match, {
		lobbyId = match.lobbyId,
		eventType = match.eventType,
		phase = "Prepared",
		gunFiredTimestamp = nil,
		lanes = match.laneAssignments,
		standings = nil,
		reward = nil,
		condition = nil,
	})
	broadcastRaceSnapshot(match)

	-- Jalankan rangkaian aba-aba pistol di thread terpisah (non-blocking)
	task.spawn(function()
		task.wait(PREPARED_DURATION_SEC)
		if activeMatch ~= match or match.aborted or not hasAnyConnectedHuman(match) then
			if activeMatch == match and not match.aborted then
				match.aborted = true
				cleanupAndReturnPlayers(match)
			end
			return
		end

		-- Fase 2: On Your Marks (2.0s)
		match.phase = "Marks"
		broadcastMatchStateToAll(match, {
			lobbyId = match.lobbyId,
			eventType = match.eventType,
			phase = "Marks",
			gunFiredTimestamp = nil,
			lanes = match.laneAssignments,
			standings = nil,
			reward = nil,
			condition = nil,
		})

		task.wait(RunningMatchConfig.StarterSequence.marksDurationSec)
		if activeMatch ~= match or match.aborted or not hasAnyConnectedHuman(match) then
			if activeMatch == match and not match.aborted then
				match.aborted = true
				cleanupAndReturnPlayers(match)
			end
			return
		end

		-- Fase 3: Set (1.2s .. 2.4s acak di server)
		match.phase = "Set"
		broadcastMatchStateToAll(match, {
			lobbyId = match.lobbyId,
			eventType = match.eventType,
			phase = "Set",
			gunFiredTimestamp = nil,
			lanes = match.laneAssignments,
			standings = nil,
			reward = nil,
			condition = nil,
		})

		local setMin = RunningMatchConfig.StarterSequence.setMinDurationSec
		local setMax = RunningMatchConfig.StarterSequence.setMaxDurationSec
		local setDuration = setMin + math.random() * (setMax - setMin)
		task.wait(setDuration)

		if activeMatch ~= match or match.aborted or not hasAnyConnectedHuman(match) then
			if activeMatch == match and not match.aborted then
				match.aborted = true
				cleanupAndReturnPlayers(match)
			end
			return
		end

		-- Fase 4: Bang! -> Running (20 Hz)
		match.phase = "Running"
		match.gunFiredClock = os.clock()
		match.gunFiredServerTime = Workspace:GetServerTimeNow()
		match.elapsedRaceSec = 0
		match.accumulatorSec = 0
		match.botAccumulatorSec = 0

		broadcastMatchStateToAll(match, {
			lobbyId = match.lobbyId,
			eventType = match.eventType,
			phase = "Running",
			gunFiredTimestamp = match.gunFiredServerTime,
			lanes = match.laneAssignments,
			standings = nil,
			reward = nil,
			condition = nil,
		})
		broadcastRaceSnapshot(match)
	end)
end

tryLaunchReadyLobby = function()
	if activeMatch ~= nil then
		return
	end

	local bestLobby: WaitingLobby? = nil
	for _, lobby in pairs(waitingLobbiesByEvent) do
		local isReady = #lobby.humanUserIds >= RunningMatchConfig.MaxLanes
			or lobby.instantRequested
			or lobby.countdownSec <= 0
		if isReady and #lobby.humanUserIds > 0 then
			if bestLobby == nil or lobby.createdAt < bestLobby.createdAt then
				bestLobby = lobby
			end
		end
	end

	if bestLobby ~= nil then
		startMatchFromLobby(bestLobby)
	end
end

local function stepWaitingLobbies(dt: number)
	lobbyTickAccumulator += math.min(dt, MAX_HEARTBEAT_DT_SEC)
	if lobbyTickAccumulator < LOBBY_TICK_INTERVAL_SEC then
		return
	end

	local wholeSeconds = math.floor(lobbyTickAccumulator)
	lobbyTickAccumulator -= wholeSeconds

	for _, lobby in pairs(waitingLobbiesByEvent) do
		if lobby.countdownSec > 0 then
			lobby.countdownSec = math.max(0, lobby.countdownSec - wholeSeconds)
		end
		broadcastLobbyUpdated(lobby)
	end

	tryLaunchReadyLobby()
end

local function handleRaceStartReaction(player: Player, payload: any)
	if not Remotes.CheckRateLimit(player, "RaceStartReaction") then
		return
	end
	local match = activeMatch
	if match == nil or match.aborted then
		return
	end
	if type(payload) ~= "table" or payload.lobbyId ~= match.lobbyId then
		return
	end

	if not match.connectedHumanSet[player.UserId] then
		return
	end
	local lane = match.laneByUserId[player.UserId]
	if lane == nil then
		return
	end
	local runner = match.runnersByLane[lane]
	local profile = match.profilesByLane[lane]
	if runner == nil or profile == nil then
		return
	end

	if match.phase == "Set" then
		local outcome = RunnerPhysicsSimulator.ApplyStartReaction(runner, profile, -1, true)
		if outcome == "FalseStart" then
			recordManualInput(match, player.UserId)
			emitFeedback(player, "FalseStart", "EARLY")
		end
	elseif match.phase == "Running" and match.gunFiredClock ~= nil then
		local rawDelta = os.clock() - match.gunFiredClock
		local rawPing = player:GetNetworkPing()
		local safePing = if rawPing == rawPing and rawPing > 0 then rawPing else 0
		local pingComp = math.clamp(safePing * 2, 0, RunningMatchConfig.StartReaction.MaxPingCompensationSec)
		local reactionTime = rawDelta - pingComp
		local outcome = RunnerPhysicsSimulator.ApplyStartReaction(runner, profile, reactionTime, false)
		if outcome ~= "Ignored" then
			recordManualInput(match, player.UserId)
			local displayMs = string.format("%.3f", math.max(0, reactionTime))
			emitFeedback(player, outcome, displayMs)
		end
	end
end

local function handleSetRunMode(player: Player, payload: any)
	if not Remotes.CheckRateLimit(player, "SetRunMode") then
		return
	end
	local match = activeMatch
	if match == nil or match.aborted or match.phase ~= "Running" then
		return
	end
	if type(payload) ~= "table" or type(payload.mode) ~= "string" or VALID_ACTIVE_MODES[payload.mode] ~= true then
		return
	end
	if not match.connectedHumanSet[player.UserId] then
		return
	end

	local lane = match.laneByUserId[player.UserId]
	if lane == nil then
		return
	end
	local runner = match.runnersByLane[lane]
	local profile = match.profilesByLane[lane]
	if runner == nil or profile == nil then
		return
	end

	local exactElapsed = if match.gunFiredClock ~= nil
		then math.max(match.elapsedRaceSec, os.clock() - match.gunFiredClock)
		else match.elapsedRaceSec

	local setOk, tag = RunnerPhysicsSimulator.SetRunMode(runner, profile, payload.mode :: ActiveRunMode, exactElapsed)
	if setOk or tag == "TiedUpRejected" then
		recordManualInput(match, player.UserId)
	end
	if tag == "SlingshotSurge" or tag == "OverStride" or tag == "HighSprintDrop" or tag == "TiedUpRejected" then
		emitFeedback(player, tag, "")
	end
end

local function handleTriggerChestLean(player: Player, _payload: any)
	if not Remotes.CheckRateLimit(player, "TriggerChestLean") then
		return
	end
	local match = activeMatch
	if match == nil or match.aborted or match.phase ~= "Running" then
		return
	end
	if not match.connectedHumanSet[player.UserId] then
		return
	end

	local lane = match.laneByUserId[player.UserId]
	if lane == nil then
		return
	end
	local runner = match.runnersByLane[lane]
	local profile = match.profilesByLane[lane]
	if runner == nil or profile == nil then
		return
	end

	local simElapsed = match.elapsedRaceSec + math.clamp(match.accumulatorSec, 0, RunningMatchConfig.TickDt)

	local outcome, reachBonus = RunnerPhysicsSimulator.ApplyChestLean(runner, profile, match.eventType, simElapsed)
	if outcome ~= "Ignored" then
		recordManualInput(match, player.UserId)
	end
	if outcome == "IdealLean" then
		emitFeedback(player, "IdealLean", string.format("%.2f", reachBonus))
	elseif outcome == "Stumble" then
		emitFeedback(player, "LeanStumble", "")
	elseif outcome == "EarlyNeutral" then
		emitFeedback(player, "EarlyLean", "")
	end
end

local function handleRequestReturnFromMatch(player: Player)
	if not Remotes.CheckRateLimit(player, "RequestReturnFromMatch") then
		return
	end
	local match = activeMatch
	if match == nil or match.phase ~= "Finished" or match.cleanedUp then
		return
	end

	local userId = player.UserId
	if not match.connectedHumanSet[userId] or match.returnedUserSet[userId] then
		return
	end

	match.returnedUserSet[userId] = true
	match.connectedHumanSet[userId] = false

	clearFeedbackAttribute(player)
	if PlayerStateService:GetState(player) == "InRunningMatch" then
		PlayerStateService:ResetToATDC(player, "MatchFinished")
	end
	WorldTeleportAdapter:ReturnPlayerToATDC(player, "Stadium")

	if not hasAnyConnectedHuman(match) then
		cleanupAndReturnPlayers(match)
	end
end

local function handleProfileReleasing(player: Player, _profile: PlayerProfile)
	local match = activeMatch
	if match == nil then
		return
	end
	applyDisconnectConditionPenalty(match, player)
end

local function handlePlayerRemoving(player: Player)
	local userId = player.UserId
	feedbackSeqByUser[userId] = nil
	lastLaneByUserId[userId] = nil

	removeUserFromWaitingLobby(userId, false, "PlayerLeft")

	local match = activeMatch
	if match ~= nil and match.connectedHumanSet[userId] then
		applyDisconnectConditionPenalty(match, player)
		match.connectedHumanSet[userId] = false
		if not hasAnyConnectedHuman(match) then
			if match.phase ~= "Finished" then
				match.aborted = true
			end
			cleanupAndReturnPlayers(match)
		end
	end
end

local RunningMatchService = {
	Name = "RunningMatchService",
}

function RunningMatchService:SetBotProvider(provider: BotProviderHooks?)
	botProvider = provider
end

function RunningMatchService:HasActiveMatch(): boolean
	return activeMatch ~= nil
end

function RunningMatchService:IsPlayerInRaceOrLobby(player: Player): boolean
	local userId = player.UserId
	if waitingLobbyByUserId[userId] ~= nil then
		return true
	end
	local match = activeMatch
	return match ~= nil and match.connectedHumanSet[userId] == true
end

function RunningMatchService:JoinQueue(
	player: Player,
	eventType: EventType,
	instantSolo: boolean?
): JoinRaceQueueResponse
	if VALID_EVENT_TYPES[eventType] ~= true then
		return {
			ok = false,
			reason = "InvalidEventType",
			lobbyId = nil,
		}
	end

	local userId = player.UserId

	-- Izinkan pemain solo yang sudah berada di antrean untuk menekan "Mulai Sekarang" (skip sisa countdown)
	local existingLobby = waitingLobbyByUserId[userId]
	if existingLobby ~= nil then
		if instantSolo == true and existingLobby.eventType == eventType and #existingLobby.humanUserIds == 1 then
			existingLobby.instantRequested = true
			existingLobby.countdownSec = 0
			broadcastLobbyUpdated(existingLobby)
			task.defer(tryLaunchReadyLobby)
			return {
				ok = true,
				reason = nil,
				lobbyId = existingLobby.lobbyId,
			}
		end
		return {
			ok = false,
			reason = "AlreadyInLobby",
			lobbyId = existingLobby.lobbyId,
		}
	end

	local match = activeMatch
	if match ~= nil and match.connectedHumanSet[userId] then
		return {
			ok = false,
			reason = "AlreadyInMatch",
			lobbyId = match.lobbyId,
		}
	end

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {
			ok = false,
			reason = "ProfileNotReady",
			lobbyId = nil,
		}
	end

	local canJoin, condReason = ConditionService:CanJoinRace(player)
	if not canJoin then
		return {
			ok = false,
			reason = condReason or "Injured",
			lobbyId = nil,
		}
	end

	if not PlayerStateService:IsInEverydayATDC(player) then
		return {
			ok = false,
			reason = "InvalidState",
			lobbyId = nil,
		}
	end

	local anchorId = getRegistrationAnchorId(eventType)
	local inRange, distReason = ZoneValidationSystem.ValidateAnchorDistance(player, anchorId)
	if not inRange then
		return {
			ok = false,
			reason = distReason or "TooFar",
			lobbyId = nil,
		}
	end

	local targetLobby = waitingLobbiesByEvent[eventType]
	if targetLobby ~= nil and #targetLobby.humanUserIds >= RunningMatchConfig.MaxLanes then
		return {
			ok = false,
			reason = "LobbyFull",
			lobbyId = nil,
		}
	end

	local transitioned =
		PlayerStateService:TryTransition(player, "EverydayATDC", "InMatchLobby", "RaceQueue_" .. eventType)
	if not transitioned then
		return {
			ok = false,
			reason = "InvalidState",
			lobbyId = nil,
		}
	end

	if targetLobby == nil then
		local isSoloNow = instantSolo == true
		targetLobby = {
			lobbyId = HttpService:GenerateGUID(false),
			eventType = eventType,
			humanUserIds = { userId },
			countdownSec = if isSoloNow then 0 else RunningMatchConfig.LobbyWaitSec,
			instantRequested = isSoloNow,
			createdAt = os.clock(),
		}
		waitingLobbiesByEvent[eventType] = targetLobby
	else
		table.insert(targetLobby.humanUserIds, userId)
	end

	waitingLobbyByUserId[userId] = targetLobby
	broadcastLobbyUpdated(targetLobby)

	if
		activeMatch == nil
		and (targetLobby.instantRequested or #targetLobby.humanUserIds >= RunningMatchConfig.MaxLanes)
	then
		task.defer(tryLaunchReadyLobby)
	end

	return {
		ok = true,
		reason = nil,
		lobbyId = targetLobby.lobbyId,
	}
end

function RunningMatchService:LeaveQueue(player: Player): LeaveRaceQueueResponse
	local userId = player.UserId
	if waitingLobbyByUserId[userId] ~= nil then
		removeUserFromWaitingLobby(userId, true, "LeftRaceQueue")
		return {
			ok = true,
			reason = nil,
		}
	end

	local match = activeMatch
	if match ~= nil and match.connectedHumanSet[userId] then
		return {
			ok = false,
			reason = "MatchAlreadyStarted",
		}
	end

	return {
		ok = false,
		reason = "NotInLobby",
	}
end

function RunningMatchService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	PlayerDataService:OnProfileReleasing(handleProfileReleasing)

	WorldTeleportAdapter:SetRaceRespawnResolver(function(player: Player)
		if PlayerStateService:GetState(player) ~= "InRunningMatch" then
			return nil
		end
		local match = activeMatch
		if match == nil then
			return nil
		end
		local userId = player.UserId
		if not match.connectedHumanSet[userId] then
			return nil
		end
		local lane = match.laneByUserId[userId]
		if lane == nil then
			return nil
		end
		local runner = match.runnersByLane[lane]
		if runner == nil then
			return nil
		end
		return {
			eventType = match.eventType,
			lane = runner.lane,
			distanceMeters = runner.distanceMeters,
		}
	end)

	local joinFn = Remotes.GetFunction("JoinRaceQueue")
	joinFn.OnServerInvoke = function(player: Player, payload: any): JoinRaceQueueResponse
		if not Remotes.CheckRateLimit(player, "JoinRaceQueue") then
			return {
				ok = false,
				reason = "RateLimited",
				lobbyId = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.eventType) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
				lobbyId = nil,
			}
		end

		if VALID_EVENT_TYPES[payload.eventType] ~= true then
			return {
				ok = false,
				reason = "InvalidEventType",
				lobbyId = nil,
			}
		end

		local instantSolo: boolean? = if type(payload.instantSolo) == "boolean" then payload.instantSolo else nil
		return self:JoinQueue(player, payload.eventType :: EventType, instantSolo)
	end

	local leaveFn = Remotes.GetFunction("LeaveRaceQueue")
	leaveFn.OnServerInvoke = function(player: Player): LeaveRaceQueueResponse
		if not Remotes.CheckRateLimit(player, "LeaveRaceQueue") then
			return {
				ok = false,
				reason = "RateLimited",
			}
		end
		return self:LeaveQueue(player)
	end

	Remotes.GetEvent("RaceStartReaction").OnServerEvent:Connect(handleRaceStartReaction)
	Remotes.GetEvent("SetRunMode").OnServerEvent:Connect(handleSetRunMode)
	Remotes.GetEvent("TriggerChestLean").OnServerEvent:Connect(handleTriggerChestLean)
	Remotes.GetEvent("RequestReturnFromMatch").OnServerEvent:Connect(handleRequestReturnFromMatch)
end

function RunningMatchService:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerRemoving:Connect(handlePlayerRemoving)

	RunService.Heartbeat:Connect(function(dt: number)
		stepWaitingLobbies(dt)
		local match = activeMatch
		if match ~= nil and match.phase == "Running" then
			stepActiveMatch(match, dt)
		end
	end)
end

return RunningMatchService
