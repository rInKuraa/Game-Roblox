--!strict

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local ConditionConfig = require(Shared.Config.ConditionConfig)
local EconomyConfig = require(Shared.Config.EconomyConfig)
local TimeConfig = require(Shared.Config.TimeConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)

type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ActiveInjuryData = PlayerProfileTypes.ActiveInjuryData
type TransactionEntry = PlayerProfileTypes.TransactionEntry
type ProfileUpdateKind = NetworkTypes.ProfileUpdateKind
type ProfileUpdatedPayload = NetworkTypes.ProfileUpdatedPayload
type RequestProfileSnapshotResponse = NetworkTypes.RequestProfileSnapshotResponse

type ProfileLoadedCallback = (player: Player, profile: PlayerProfile) -> ()
type ProfileReleasingCallback = (player: Player, profile: PlayerProfile) -> ()

local STORE_NAME = "ProAthleteLife_PlayerProfiles_v1"
local KEY_PREFIX = "Player_"
local CURRENT_SCHEMA_VERSION = 1
local SESSION_LOCK_EXPIRY_SEC = 300
local MAX_LOAD_RETRIES = 3
local MAX_SAVE_RETRIES = 3
local SAVE_RETRY_BASE_BACKOFF_SEC = 0.5
local REJOIN_WAIT_TIMEOUT_SEC = 20
local AUTO_SAVE_INTERVAL_SEC = 120
local AUTO_SAVE_JITTER_MAX_SEC = 15
local AUTO_SAVE_POLL_SEC = 5
local BIND_TO_CLOSE_TIMEOUT_SEC = 24
local DEFAULT_WAIT_TIMEOUT_SEC = 15

local SERVER_SESSION_ID = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

local dataStore: DataStore? = nil
local useMockStore = false
local mockStoreData: { [string]: any } = {}
local mockNoticeLogged = false

local loadedProfiles: { [number]: PlayerProfile } = {}
local loadedPlayers: { [number]: Player } = {}
local loadingUsers: { [number]: boolean } = {}
local loadingPlayers: { [number]: Player } = {}
local savingUsers: { [number]: boolean } = {}
local releasingUsers: { [number]: boolean } = {}
local lastPlayTimeSyncClock: { [number]: number } = {}
local nextAutoSaveClock: { [number]: number } = {}
local batchDepthByUser: { [number]: number } = {}
local batchDirtyByUser: { [number]: boolean } = {}

local profileLoadedListeners: { ProfileLoadedCallback } = {}
local profileReleasingListeners: { ProfileReleasingCallback } = {}

local isInitialized = false
local isStarted = false
local isShuttingDown = false

local function deepCopyAny(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, item in pairs(value) do
		copy[deepCopyAny(key)] = deepCopyAny(item)
	end
	return copy
end

local function cloneProfile(profile: PlayerProfile): PlayerProfile
	return deepCopyAny(profile) :: PlayerProfile
end

local function getStoreKey(userId: number): string
	return KEY_PREFIX .. tostring(userId)
end

local function isStudioApiUnavailableError(errText: string): boolean
	local lower = string.lower(errText)
	return string.find(lower, "403", 1, true) ~= nil
		or string.find(lower, "502", 1, true) ~= nil
		or string.find(lower, "api services", 1, true) ~= nil
		or string.find(lower, "studio access", 1, true) ~= nil
		or string.find(lower, "must be published", 1, true) ~= nil
		or string.find(lower, "not enabled", 1, true) ~= nil
		or string.find(lower, "access forbidden", 1, true) ~= nil
end

local function activateMockStore(reason: string)
	useMockStore = true
	if not mockNoticeLogged then
		mockNoticeLogged = true
		print(string.format("[PlayerDataService] %s — menggunakan Mock Memory Store untuk sesi Studio.", reason))
	end
end

local function initStorageBackend()
	if RunService:IsStudio() and game.GameId == 0 then
		activateMockStore("Place belum dipublikasikan (GameId == 0)")
		return
	end

	local ok, storeOrErr = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok and storeOrErr ~= nil then
		dataStore = storeOrErr
	elseif RunService:IsStudio() then
		activateMockStore("DataStoreService tidak tersedia di Studio")
	else
		error(string.format("[PlayerDataService] Gagal mengakses DataStore '%s': %s", STORE_NAME, tostring(storeOrErr)))
	end
end

local function updateStoreAsync(key: string, transformFn: (any) -> any?): (boolean, any)
	if useMockStore or dataStore == nil then
		local existingCopy = deepCopyAny(mockStoreData[key])
		local ok, transformed = pcall(transformFn, existingCopy)
		if not ok then
			return false, transformed
		end
		if transformed ~= nil then
			mockStoreData[key] = deepCopyAny(transformed)
			return true, deepCopyAny(transformed)
		end
		return true, deepCopyAny(mockStoreData[key])
	end

	local activeStore = dataStore
	local ok, result = pcall(function()
		return activeStore:UpdateAsync(key, transformFn)
	end)

	if not ok then
		local errStr = tostring(result)
		if RunService:IsStudio() and isStudioApiUnavailableError(errStr) then
			activateMockStore("Studio API Services tidak aktif")
			return updateStoreAsync(key, transformFn)
		end
		return false, errStr
	end

	return true, result
end

local function readNumber(source: any, fallback: number): number
	if type(source) == "number" and source == source and source ~= math.huge and source ~= -math.huge then
		return source
	end
	return fallback
end

local function readOptionalNumber(source: any): number?
	if type(source) == "number" and source == source and source ~= math.huge and source ~= -math.huge then
		return source
	end
	return nil
end

local function readString(source: any, fallback: string): string
	if type(source) == "string" then
		return source
	end
	return fallback
end

local function readOptionalString(source: any): string?
	if type(source) == "string" then
		return source
	end
	return nil
end

local function readBoolean(source: any, fallback: boolean): boolean
	if type(source) == "boolean" then
		return source
	end
	return fallback
end

local function refreshDerivedCareerFields(profile: PlayerProfile)
	local rating =
		FormulaPreviewUtil.computeOverallRating(profile.attributes, profile.sportAttributes.Athletics_Running)
	profile.career.overallRating = rating
	profile.career.stage = FormulaPreviewUtil.resolveCareerStage(rating)
end

local function trimTransactionLog(profile: PlayerProfile)
	local maxEntries = EconomyConfig.MaxTransactionLogEntries
	local logList = profile.transactionLog
	while #logList > maxEntries do
		table.remove(logList, 1)
	end
end

local function createDefaultProfile(nowTimestamp: number): PlayerProfile
	local mainAttributes = {
		Strength = AttributeConfig.DefaultMainValue,
		Speed = AttributeConfig.DefaultMainValue,
		Stamina = AttributeConfig.DefaultMainValue,
		Agility = AttributeConfig.DefaultMainValue,
		Coordination = AttributeConfig.DefaultMainValue,
	}
	local runningAttributes = {
		SprintTechnique = AttributeConfig.DefaultSportValue,
		EnduranceRunning = AttributeConfig.DefaultSportValue,
		RunningEfficiency = AttributeConfig.DefaultSportValue,
	}
	local initialRating = FormulaPreviewUtil.computeOverallRating(mainAttributes, runningAttributes)
	local initialStage = FormulaPreviewUtil.resolveCareerStage(initialRating)

	local profile: PlayerProfile = {
		schemaVersion = CURRENT_SCHEMA_VERSION,
		meta = {
			createdAt = nowTimestamp,
			lastLoginAt = nowTimestamp,
			totalPlayTimeSec = 0,
			sessionLockId = nil,
			sessionLockTime = nil,
		},
		clock = {
			clockSecondsInDay = TimeConfig.DefaultStartClockSec,
			careerDaysElapsed = 0,
		},
		career = {
			stage = initialStage,
			overallRating = initialRating,
			characterAgeYears = TimeConfig.DefaultCharacterAgeYears,
			activeSports = { "Athletics_Running" },
		},
		attributes = mainAttributes,
		sportAttributes = {
			Athletics_Running = runningAttributes,
		},
		condition = {
			energy = ConditionConfig.DefaultEnergy,
			fatigue = ConditionConfig.DefaultFatigue,
			fitness = ConditionConfig.DefaultFitness,
			hunger = ConditionConfig.DefaultHunger,
			injuryRisk = ConditionConfig.DefaultInjuryRisk,
			activeInjury = nil,
		},
		trainingTracker = {
			lastResetDay = 0,
			dailyStreakByAttr = {
				Strength = 0,
				Speed = 0,
				Stamina = 0,
				Agility = 0,
				Coordination = 0,
			},
		},
		wallet = {
			cash = EconomyConfig.StartingCash,
		},
		inventory = {
			consumables = {},
		},
		statsSummary = {
			racesCompleted100m = 0,
			racesCompleted400m = 0,
			wins100m = 0,
			wins400m = 0,
			personalBest100mSec = nil,
			personalBest400mSec = nil,
			totalTrainingSessions = 0,
		},
		transactionLog = {},
		phase2Hooks = {
			disciplineMetrics = {
				trainingConsistencyDays = 0,
				sleepSessionsCount = 0,
				recoverySessionsCount = 0,
			},
			isRetired = false,
		},
	}

	return profile
end

local function migrateProfile(rawData: any, nowTimestamp: number): PlayerProfile
	local profile = createDefaultProfile(nowTimestamp)
	if type(rawData) ~= "table" then
		return profile
	end

	-- Versi skema: pertahankan hook migrasi bertahap untuk Fase 2+
	local rawVersion = readNumber(rawData.schemaVersion, 0)
	if rawVersion < CURRENT_SCHEMA_VERSION then
		profile.schemaVersion = CURRENT_SCHEMA_VERSION
	else
		profile.schemaVersion = math.floor(rawVersion)
	end

	if type(rawData.meta) == "table" then
		profile.meta.createdAt = math.max(0, math.floor(readNumber(rawData.meta.createdAt, nowTimestamp)))
		profile.meta.lastLoginAt = math.max(0, math.floor(readNumber(rawData.meta.lastLoginAt, nowTimestamp)))
		profile.meta.totalPlayTimeSec = math.max(0, MathUtil.round2(readNumber(rawData.meta.totalPlayTimeSec, 0)))
		profile.meta.sessionLockId = readOptionalString(rawData.meta.sessionLockId)
		profile.meta.sessionLockTime = readOptionalNumber(rawData.meta.sessionLockTime)
	end

	if type(rawData.clock) == "table" then
		local rawClock = readNumber(rawData.clock.clockSecondsInDay, TimeConfig.DefaultStartClockSec)
		local wrappedClock = math.floor(rawClock) % TimeConfig.SecondsPerDay
		if wrappedClock < 0 then
			wrappedClock += TimeConfig.SecondsPerDay
		end
		profile.clock.clockSecondsInDay = wrappedClock
		profile.clock.careerDaysElapsed = math.max(0, math.floor(readNumber(rawData.clock.careerDaysElapsed, 0)))
	end

	if type(rawData.career) == "table" then
		profile.career.characterAgeYears = MathUtil.round2(
			math.max(12.0, readNumber(rawData.career.characterAgeYears, TimeConfig.DefaultCharacterAgeYears))
		)
		if type(rawData.career.activeSports) == "table" and #rawData.career.activeSports > 0 then
			local sports: { string } = {}
			local seen: { [string]: boolean } = {}
			for _, sportName in ipairs(rawData.career.activeSports) do
				if type(sportName) == "string" and not seen[sportName] then
					seen[sportName] = true
					table.insert(sports, sportName)
				end
			end
			if #sports > 0 then
				profile.career.activeSports = sports
			end
		end
	end

	if type(rawData.attributes) == "table" then
		profile.attributes.Strength =
			MathUtil.clampAttribute(readNumber(rawData.attributes.Strength, AttributeConfig.DefaultMainValue))
		profile.attributes.Speed =
			MathUtil.clampAttribute(readNumber(rawData.attributes.Speed, AttributeConfig.DefaultMainValue))
		profile.attributes.Stamina =
			MathUtil.clampAttribute(readNumber(rawData.attributes.Stamina, AttributeConfig.DefaultMainValue))
		profile.attributes.Agility =
			MathUtil.clampAttribute(readNumber(rawData.attributes.Agility, AttributeConfig.DefaultMainValue))
		profile.attributes.Coordination =
			MathUtil.clampAttribute(readNumber(rawData.attributes.Coordination, AttributeConfig.DefaultMainValue))
	end

	if type(rawData.sportAttributes) == "table" and type(rawData.sportAttributes.Athletics_Running) == "table" then
		local rawRunning = rawData.sportAttributes.Athletics_Running
		local targetRunning = profile.sportAttributes.Athletics_Running
		targetRunning.SprintTechnique =
			MathUtil.clampAttribute(readNumber(rawRunning.SprintTechnique, AttributeConfig.DefaultSportValue))
		targetRunning.EnduranceRunning =
			MathUtil.clampAttribute(readNumber(rawRunning.EnduranceRunning, AttributeConfig.DefaultSportValue))
		targetRunning.RunningEfficiency =
			MathUtil.clampAttribute(readNumber(rawRunning.RunningEfficiency, AttributeConfig.DefaultSportValue))
	end

	if type(rawData.condition) == "table" then
		profile.condition.energy =
			MathUtil.clampCondition(readNumber(rawData.condition.energy, ConditionConfig.DefaultEnergy))
		profile.condition.fatigue =
			MathUtil.clampCondition(readNumber(rawData.condition.fatigue, ConditionConfig.DefaultFatigue))
		profile.condition.fitness =
			MathUtil.clampCondition(readNumber(rawData.condition.fitness, ConditionConfig.DefaultFitness))
		profile.condition.hunger =
			MathUtil.clampCondition(readNumber(rawData.condition.hunger, ConditionConfig.DefaultHunger))
		profile.condition.injuryRisk =
			MathUtil.clampCondition(readNumber(rawData.condition.injuryRisk, ConditionConfig.DefaultInjuryRisk))
		if type(rawData.condition.activeInjury) == "table" then
			local rawInjury = rawData.condition.activeInjury
			local injuryData: ActiveInjuryData = {
				injuryId = readString(rawInjury.injuryId, ConditionConfig.PostMatchInjury.DefaultInjury.injuryId),
				severity = math.clamp(math.floor(readNumber(rawInjury.severity, 1)), 1, 3),
				remainingSec = math.max(0, MathUtil.round2(readNumber(rawInjury.remainingSec, 0))),
			}
			profile.condition.activeInjury = injuryData
		else
			profile.condition.activeInjury = nil
		end
	end

	if type(rawData.trainingTracker) == "table" then
		profile.trainingTracker.lastResetDay =
			math.max(0, math.floor(readNumber(rawData.trainingTracker.lastResetDay, profile.clock.careerDaysElapsed)))
		if type(rawData.trainingTracker.dailyStreakByAttr) == "table" then
			for _, attrId in AttributeConfig.MainAttributesOrder do
				local rawStreak = readNumber(rawData.trainingTracker.dailyStreakByAttr[attrId], 0)
				profile.trainingTracker.dailyStreakByAttr[attrId] = math.max(0, math.floor(rawStreak))
			end
		end
	end

	if type(rawData.wallet) == "table" then
		profile.wallet.cash = math.max(0, math.floor(readNumber(rawData.wallet.cash, EconomyConfig.StartingCash)))
	end

	if type(rawData.inventory) == "table" and type(rawData.inventory.consumables) == "table" then
		for itemId, rawQty in pairs(rawData.inventory.consumables) do
			if type(itemId) == "string" then
				local qty = math.floor(readNumber(rawQty, 0))
				if qty > 0 then
					profile.inventory.consumables[itemId] = qty
				end
			end
		end
	end

	if type(rawData.statsSummary) == "table" then
		local rawStats = rawData.statsSummary
		profile.statsSummary.racesCompleted100m = math.max(0, math.floor(readNumber(rawStats.racesCompleted100m, 0)))
		profile.statsSummary.racesCompleted400m = math.max(0, math.floor(readNumber(rawStats.racesCompleted400m, 0)))
		profile.statsSummary.wins100m = math.max(0, math.floor(readNumber(rawStats.wins100m, 0)))
		profile.statsSummary.wins400m = math.max(0, math.floor(readNumber(rawStats.wins400m, 0)))
		local pb100 = readOptionalNumber(rawStats.personalBest100mSec)
		profile.statsSummary.personalBest100mSec = if pb100 ~= nil and pb100 > 0 then MathUtil.round3(pb100) else nil
		local pb400 = readOptionalNumber(rawStats.personalBest400mSec)
		profile.statsSummary.personalBest400mSec = if pb400 ~= nil and pb400 > 0 then MathUtil.round3(pb400) else nil
		profile.statsSummary.totalTrainingSessions =
			math.max(0, math.floor(readNumber(rawStats.totalTrainingSessions, 0)))
	end

	if type(rawData.transactionLog) == "table" then
		local sanitizedLog: { TransactionEntry } = {}
		for _, entry in ipairs(rawData.transactionLog) do
			if type(entry) == "table" then
				local rawKind = entry.kind
				local kind: PlayerProfileTypes.TransactionKind = if rawKind == "Income" then "Income" else "Expense"
				table.insert(sanitizedLog, {
					timestamp = math.max(0, math.floor(readNumber(entry.timestamp, nowTimestamp))),
					kind = kind,
					amount = math.max(0, math.floor(readNumber(entry.amount, 0))),
					balanceAfter = math.max(0, math.floor(readNumber(entry.balanceAfter, 0))),
					reason = readString(entry.reason, "Unknown"),
				})
			end
		end
		profile.transactionLog = sanitizedLog
		trimTransactionLog(profile)
	end

	if type(rawData.phase2Hooks) == "table" then
		profile.phase2Hooks.isRetired = readBoolean(rawData.phase2Hooks.isRetired, false)
		if type(rawData.phase2Hooks.disciplineMetrics) == "table" then
			local rawDisc = rawData.phase2Hooks.disciplineMetrics
			profile.phase2Hooks.disciplineMetrics.trainingConsistencyDays =
				math.max(0, math.floor(readNumber(rawDisc.trainingConsistencyDays, 0)))
			profile.phase2Hooks.disciplineMetrics.sleepSessionsCount =
				math.max(0, math.floor(readNumber(rawDisc.sleepSessionsCount, 0)))
			profile.phase2Hooks.disciplineMetrics.recoverySessionsCount =
				math.max(0, math.floor(readNumber(rawDisc.recoverySessionsCount, 0)))
		end
	end

	refreshDerivedCareerFields(profile)
	return profile
end

local function syncPlayTimeDelta(userId: number, profile: PlayerProfile)
	local nowClock = os.clock()
	local lastClock = lastPlayTimeSyncClock[userId]
	if lastClock ~= nil then
		local delta = math.max(0, nowClock - lastClock)
		profile.meta.totalPlayTimeSec = MathUtil.round2(profile.meta.totalPlayTimeSec + delta)
	end
	lastPlayTimeSyncClock[userId] = nowClock
end

local function releaseLockOnly(userId: number)
	local key = getStoreKey(userId)
	updateStoreAsync(key, function(rawOld: any): any?
		if type(rawOld) ~= "table" or type(rawOld.meta) ~= "table" then
			return nil
		end
		if rawOld.meta.sessionLockId ~= SERVER_SESSION_ID then
			return nil
		end
		rawOld.meta.sessionLockId = nil
		rawOld.meta.sessionLockTime = nil
		return rawOld
	end)
end

local function saveProfileInternal(userId: number, isReleasing: boolean): boolean
	if loadedProfiles[userId] == nil then
		return false
	end
	if not isReleasing and (releasingUsers[userId] or isShuttingDown) then
		return false
	end

	local waitDeadline = os.clock() + 10
	while savingUsers[userId] and os.clock() < waitDeadline do
		task.wait(0.05)
	end
	if savingUsers[userId] then
		return false
	end

	-- Baca ulang profil setelah keluar dari antrean mutex agar AutoSave tidak menulis sesi yang sudah dilepas.
	local profile = loadedProfiles[userId]
	if profile == nil then
		return false
	end
	if not isReleasing then
		local ownerPlayer = loadedPlayers[userId]
		if releasingUsers[userId] or isShuttingDown or ownerPlayer == nil or ownerPlayer.Parent ~= Players then
			return false
		end
	end

	savingUsers[userId] = true
	local key = getStoreKey(userId)

	local saveSucceeded = false
	local lockStolen = false
	local stolenByLockId: string? = nil
	local abortedByRelease = false
	local lastErr: any = nil

	for attempt = 1, MAX_SAVE_RETRIES do
		if not isReleasing then
			local ownerPlayer = loadedPlayers[userId]
			if
				releasingUsers[userId]
				or isShuttingDown
				or loadedProfiles[userId] ~= profile
				or ownerPlayer == nil
				or ownerPlayer.Parent ~= Players
			then
				abortedByRelease = true
				break
			end
		end

		syncPlayTimeDelta(userId, profile)
		refreshDerivedCareerFields(profile)
		trimTransactionLog(profile)

		local attemptTimestamp = os.time()
		if isReleasing then
			profile.meta.sessionLockId = nil
			profile.meta.sessionLockTime = nil
		else
			profile.meta.sessionLockId = SERVER_SESSION_ID
			profile.meta.sessionLockTime = attemptTimestamp
		end

		local snapshotToWrite = cloneProfile(profile)
		lockStolen = false
		stolenByLockId = nil

		local ok, resultOrErr = updateStoreAsync(key, function(rawOld: any): any?
			lockStolen = false
			stolenByLockId = nil
			if type(rawOld) == "table" and type(rawOld.meta) == "table" then
				local existingLockId = readOptionalString(rawOld.meta.sessionLockId)
				local existingLockTime = readOptionalNumber(rawOld.meta.sessionLockTime) or 0
				if
					existingLockId ~= nil
					and existingLockId ~= SERVER_SESSION_ID
					and (attemptTimestamp - existingLockTime) < SESSION_LOCK_EXPIRY_SEC
				then
					-- Server lain sedang memegang lock aktif; batalkan penimpaan.
					lockStolen = true
					stolenByLockId = existingLockId
					return nil
				end
			end
			return snapshotToWrite
		end)

		if lockStolen then
			warn(
				string.format(
					"[PlayerDataService] Lock theft terdeteksi saat menyimpan profil UserId %d (lock aktif dipegang server '%s'); penyimpanan dibatalkan.",
					userId,
					tostring(stolenByLockId)
				)
			)
			break
		end

		if ok then
			saveSucceeded = true
			break
		end

		lastErr = resultOrErr
		if attempt < MAX_SAVE_RETRIES then
			task.wait(SAVE_RETRY_BASE_BACKOFF_SEC * attempt)
		end
	end

	savingUsers[userId] = nil

	if abortedByRelease or lockStolen then
		return false
	end

	if not saveSucceeded then
		warn(
			string.format(
				"[PlayerDataService] Gagal menyimpan profil UserId %d setelah %d percobaan: %s",
				userId,
				MAX_SAVE_RETRIES,
				tostring(lastErr)
			)
		)
		return false
	end

	return true
end

local PlayerDataService = {
	Name = "PlayerDataService",
}

function PlayerDataService:CreateDefaultProfile(nowTimestamp: number?): PlayerProfile
	return createDefaultProfile(nowTimestamp or os.time())
end

function PlayerDataService:MigrateProfile(rawData: any, nowTimestamp: number?): PlayerProfile
	return migrateProfile(rawData, nowTimestamp or os.time())
end

function PlayerDataService:CloneProfile(profile: PlayerProfile): PlayerProfile
	return cloneProfile(profile)
end

function PlayerDataService:GetProfile(player: Player): PlayerProfile?
	local userId = player.UserId
	if loadedPlayers[userId] ~= player then
		return nil
	end
	return loadedProfiles[userId]
end

function PlayerDataService:WaitForProfile(player: Player, timeoutSec: number?): PlayerProfile?
	local userId = player.UserId
	if loadedPlayers[userId] == player and loadedProfiles[userId] ~= nil then
		return loadedProfiles[userId]
	end

	local deadline = os.clock() + (timeoutSec or DEFAULT_WAIT_TIMEOUT_SEC)
	while
		(loadedPlayers[userId] ~= player or loadedProfiles[userId] == nil)
		and player.Parent == Players
		and not isShuttingDown
		and os.clock() < deadline
	do
		task.wait(0.05)
	end

	if loadedPlayers[userId] ~= player then
		return nil
	end
	return loadedProfiles[userId]
end

function PlayerDataService:PushProfileUpdate(player: Player, kind: ProfileUpdateKind?)
	local userId = player.UserId
	if player.Parent ~= Players or loadedPlayers[userId] ~= player then
		return
	end
	local profile = loadedProfiles[userId]
	if profile == nil then
		return
	end
	if (batchDepthByUser[userId] or 0) > 0 then
		batchDirtyByUser[userId] = true
		return
	end

	local payload: ProfileUpdatedPayload = {
		kind = kind or "Updated",
		profile = cloneProfile(profile),
	}
	Remotes.GetEvent("ProfileUpdated"):FireClient(player, payload)
end

function PlayerDataService:ModifyProfile(player: Player, mutator: (profile: PlayerProfile) -> ()): boolean
	local userId = player.UserId
	if loadedPlayers[userId] ~= player then
		return false
	end
	local profile = loadedProfiles[userId]
	if profile == nil then
		return false
	end

	mutator(profile)
	refreshDerivedCareerFields(profile)
	trimTransactionLog(profile)
	if (batchDepthByUser[userId] or 0) > 0 then
		batchDirtyByUser[userId] = true
	else
		self:PushProfileUpdate(player, "Updated")
	end
	return true
end

function PlayerDataService:ModifyProfileSilent(player: Player, mutator: (profile: PlayerProfile) -> ()): boolean
	local userId = player.UserId
	if loadedPlayers[userId] ~= player then
		return false
	end
	local profile = loadedProfiles[userId]
	if profile == nil then
		return false
	end

	mutator(profile)
	return true
end

function PlayerDataService:RunBatch(player: Player, callback: () -> ())
	local userId = player.UserId
	batchDepthByUser[userId] = (batchDepthByUser[userId] or 0) + 1

	local ok, err = pcall(callback)

	local nextDepth = (batchDepthByUser[userId] or 1) - 1
	if nextDepth <= 0 then
		batchDepthByUser[userId] = nil
		local wasDirty = batchDirtyByUser[userId] == true
		batchDirtyByUser[userId] = nil
		if wasDirty and player.Parent ~= nil and loadedProfiles[userId] ~= nil then
			self:PushProfileUpdate(player, "Updated")
		end
	else
		batchDepthByUser[userId] = nextDepth
	end

	if not ok then
		warn(string.format("[PlayerDataService] Error pada RunBatch userId=%d: %s", userId, tostring(err)))
		error(tostring(err), 0)
	end
end

function PlayerDataService:SaveNow(player: Player): boolean
	if loadedPlayers[player.UserId] ~= player then
		return false
	end
	return saveProfileInternal(player.UserId, false)
end

function PlayerDataService:OnProfileLoaded(callback: ProfileLoadedCallback): () -> ()
	table.insert(profileLoadedListeners, callback)
	for _, player in Players:GetPlayers() do
		local profile = loadedProfiles[player.UserId]
		if profile ~= nil and loadedPlayers[player.UserId] == player then
			task.spawn(callback, player, profile)
		end
	end

	return function()
		local idx = table.find(profileLoadedListeners, callback)
		if idx ~= nil then
			table.remove(profileLoadedListeners, idx)
		end
	end
end

function PlayerDataService:OnProfileReleasing(callback: ProfileReleasingCallback): () -> ()
	table.insert(profileReleasingListeners, callback)
	return function()
		local idx = table.find(profileReleasingListeners, callback)
		if idx ~= nil then
			table.remove(profileReleasingListeners, idx)
		end
	end
end

local function releaseAndSavePlayer(userId: number, playerOpt: Player?)
	if releasingUsers[userId] then
		return
	end

	local profile = loadedProfiles[userId]
	if profile == nil then
		return
	end

	releasingUsers[userId] = true

	local targetPlayer = playerOpt or loadedPlayers[userId] or Players:GetPlayerByUserId(userId)
	if targetPlayer ~= nil then
		for _, callback in profileReleasingListeners do
			local ok, err = pcall(callback, targetPlayer, profile)
			if not ok then
				warn(string.format("[PlayerDataService] Error pada OnProfileReleasing: %s", tostring(err)))
			end
		end
	end

	saveProfileInternal(userId, true)

	if loadedProfiles[userId] == profile then
		loadedProfiles[userId] = nil
		loadedPlayers[userId] = nil
		lastPlayTimeSyncClock[userId] = nil
		nextAutoSaveClock[userId] = nil
		batchDepthByUser[userId] = nil
		batchDirtyByUser[userId] = nil
	end

	releasingUsers[userId] = nil
end

local function loadPlayerProfile(player: Player)
	local userId = player.UserId
	if isShuttingDown or player.Parent ~= Players then
		return
	end
	if loadedPlayers[userId] == player and loadedProfiles[userId] ~= nil then
		return
	end
	if loadingPlayers[userId] == player then
		return
	end

	-- Antrekan rapid rejoin hingga proses load/save/cleanup sesi sebelumnya untuk userId ini selesai.
	local waitDeadline = os.clock() + REJOIN_WAIT_TIMEOUT_SEC
	while
		(
			loadingUsers[userId]
			or releasingUsers[userId]
			or savingUsers[userId]
			or (loadedProfiles[userId] ~= nil and loadedPlayers[userId] ~= player)
		)
		and player.Parent == Players
		and not isShuttingDown
		and os.clock() < waitDeadline
	do
		task.wait(0.05)
	end

	if player.Parent ~= Players or isShuttingDown then
		return
	end
	if loadedPlayers[userId] == player and loadedProfiles[userId] ~= nil then
		return
	end
	if loadingPlayers[userId] == player then
		return
	end
	if loadingUsers[userId] or releasingUsers[userId] or savingUsers[userId] or loadedProfiles[userId] ~= nil then
		if player.Parent == Players then
			player:Kick(
				"Sesi sebelumnya masih dalam proses penyimpanan. Silakan masuk kembali beberapa saat lagi."
			)
		end
		return
	end

	loadingUsers[userId] = true
	loadingPlayers[userId] = player
	local key = getStoreKey(userId)
	local loadedProfile: PlayerProfile? = nil

	for attempt = 1, MAX_LOAD_RETRIES do
		if player.Parent ~= Players or isShuttingDown then
			break
		end

		local lockConflict = false
		local nowTimestamp = os.time()

		local ok, result = updateStoreAsync(key, function(rawOld: any): any?
			lockConflict = false
			if type(rawOld) == "table" and type(rawOld.meta) == "table" then
				local existingLockId = readOptionalString(rawOld.meta.sessionLockId)
				local existingLockTime = readOptionalNumber(rawOld.meta.sessionLockTime) or 0
				if
					existingLockId ~= nil
					and existingLockId ~= SERVER_SESSION_ID
					and (nowTimestamp - existingLockTime) < SESSION_LOCK_EXPIRY_SEC
				then
					lockConflict = true
					return nil
				end
			end

			local migrated = migrateProfile(rawOld, nowTimestamp)
			migrated.meta.lastLoginAt = nowTimestamp
			migrated.meta.sessionLockId = SERVER_SESSION_ID
			migrated.meta.sessionLockTime = nowTimestamp
			return migrated
		end)

		if ok and not lockConflict and type(result) == "table" then
			loadedProfile = result :: PlayerProfile
			break
		end

		if attempt < MAX_LOAD_RETRIES then
			local backoffSec = math.pow(2, attempt - 1)
			task.wait(backoffSec)
		end
	end

	if loadedProfile == nil then
		loadingUsers[userId] = nil
		loadingPlayers[userId] = nil
		if player.Parent == Players then
			player:Kick(
				"Gagal memuat profil atlet (sesi masih terkunci di server lain atau DataStore sibuk). Silakan masuk kembali beberapa saat lagi."
			)
		end
		return
	end

	if player.Parent ~= Players or isShuttingDown then
		releaseLockOnly(userId)
		loadingUsers[userId] = nil
		loadingPlayers[userId] = nil
		return
	end

	loadedProfiles[userId] = loadedProfile
	loadedPlayers[userId] = player
	lastPlayTimeSyncClock[userId] = os.clock()
	nextAutoSaveClock[userId] = os.clock() + AUTO_SAVE_INTERVAL_SEC + math.random(0, AUTO_SAVE_JITTER_MAX_SEC)
	loadingUsers[userId] = nil
	loadingPlayers[userId] = nil

	PlayerDataService:PushProfileUpdate(player, "Hydrated")

	for _, callback in profileLoadedListeners do
		task.spawn(callback, player, loadedProfile)
	end
end

local function handlePlayerRemoving(player: Player)
	local userId = player.UserId
	local activePlayer = loadedPlayers[userId]
	if activePlayer ~= nil and activePlayer ~= player then
		return
	end

	Remotes.ClearPlayerRateLimits(userId)
	releaseAndSavePlayer(userId, player)
	if loadedPlayers[userId] == nil then
		batchDepthByUser[userId] = nil
		batchDirtyByUser[userId] = nil
	end
end

local function handleBindToClose()
	isShuttingDown = true

	local userIdSet: { [number]: boolean } = {}
	local activeUserIds: { number } = {}
	local function collectUserId(userId: number)
		if not userIdSet[userId] then
			userIdSet[userId] = true
			table.insert(activeUserIds, userId)
		end
	end

	for userId in pairs(loadedProfiles) do
		collectUserId(userId)
	end
	for userId in pairs(releasingUsers) do
		collectUserId(userId)
	end
	for userId in pairs(savingUsers) do
		collectUserId(userId)
	end

	if #activeUserIds == 0 then
		return
	end

	local deadline = os.clock() + BIND_TO_CLOSE_TIMEOUT_SEC
	local remaining = #activeUserIds
	for _, userId in activeUserIds do
		task.spawn(function()
			if loadedProfiles[userId] ~= nil and not releasingUsers[userId] then
				releaseAndSavePlayer(userId, loadedPlayers[userId] or Players:GetPlayerByUserId(userId))
			else
				while (releasingUsers[userId] or savingUsers[userId]) and os.clock() < deadline do
					task.wait(0.05)
				end
			end
			remaining -= 1
		end)
	end

	while remaining > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end

local function startAutoSaveLoop()
	task.spawn(function()
		while not isShuttingDown do
			task.wait(AUTO_SAVE_POLL_SEC)
			if isShuttingDown then
				break
			end

			local nowClock = os.clock()
			for userId in pairs(loadedProfiles) do
				local scheduledAt = nextAutoSaveClock[userId]
				if scheduledAt ~= nil and nowClock >= scheduledAt then
					nextAutoSaveClock[userId] = nowClock
						+ AUTO_SAVE_INTERVAL_SEC
						+ math.random(0, AUTO_SAVE_JITTER_MAX_SEC)
					task.spawn(function()
						if loadedProfiles[userId] ~= nil and not releasingUsers[userId] and not isShuttingDown then
							saveProfileInternal(userId, false)
						end
					end)
				end
			end
		end
	end)
end

function PlayerDataService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	initStorageBackend()

	local snapshotRemote = Remotes.GetFunction("RequestProfileSnapshot")
	snapshotRemote.OnServerInvoke = function(player: Player): RequestProfileSnapshotResponse
		if not Remotes.CheckRateLimit(player, "RequestProfileSnapshot") then
			return {
				ok = false,
				reason = "RateLimited",
				profile = nil,
			}
		end

		local profile = self:WaitForProfile(player, 10)
		if profile == nil then
			return {
				ok = false,
				reason = "ProfileNotReady",
				profile = nil,
			}
		end

		return {
			ok = true,
			reason = nil,
			profile = cloneProfile(profile),
		}
	end
end

function PlayerDataService:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(loadPlayerProfile, player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		handlePlayerRemoving(player)
	end)

	-- Tangani pemain yang sudah masuk sebelum Start() berjalan (umum pada Studio Play Solo)
	for _, player in Players:GetPlayers() do
		task.spawn(loadPlayerProfile, player)
	end

	game:BindToClose(handleBindToClose)
	startAutoSaveLoop()
end

return PlayerDataService
