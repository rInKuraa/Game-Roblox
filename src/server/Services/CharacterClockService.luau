--!strict

-- Jam karakter individual (SRS FR-TIME-01..05):
--  * 1 detik nyata = 48 detik karakter, hanya maju saat pemain online & berstatus EverydayATDC.
--  * Rollover hari: careerDaysElapsed += 1 dan penghitung diminishing returns latihan harian di-reset.
--  * Sama sekali tidak memakai jam dunia nyata (os.date).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local TimeConfig = require(Shared.Config.TimeConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)

local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type PlayerProfile = PlayerProfileTypes.PlayerProfile
type PlayerActivityState = PlayerProfileTypes.PlayerActivityState

type ClockRuntime = {
	player: Player,
	fractionalCharSec: number,
	lastProfilePushClock: number,
	paused: boolean,
}

export type ClockSnapshot = {
	clockSecondsInDay: number,
	careerDaysElapsed: number,
	isPaused: boolean,
}

type DayRolledCallback = (player: Player, newCareerDays: number, daysAdded: number) -> ()

local PROFILE_PUSH_INTERVAL_SEC = 30
local MAX_HEARTBEAT_DT_SEC = 0.5

local clockStates: { [number]: ClockRuntime } = {}
local dayRolledListeners: { DayRolledCallback } = {}

local isInitialized = false
local isStarted = false

local function resetDailyTrainingTracker(profile: PlayerProfile)
	profile.trainingTracker.lastResetDay = profile.clock.careerDaysElapsed
	for _, attributeId in AttributeConfig.MainAttributesOrder do
		profile.trainingTracker.dailyStreakByAttr[attributeId] = 0
	end
end

local function syncClockAttributes(player: Player, profile: PlayerProfile, isPaused: boolean)
	player:SetAttribute("ClockSecondsInDay", profile.clock.clockSecondsInDay)
	player:SetAttribute("CareerDaysElapsed", profile.clock.careerDaysElapsed)
	player:SetAttribute("ClockPaused", isPaused)
end

local function applyCharacterSeconds(
	player: Player,
	profile: PlayerProfile,
	wholeCharSeconds: number,
	forcePushProfile: boolean
): number
	local secondsPerDay = TimeConfig.SecondsPerDay
	local total = profile.clock.clockSecondsInDay + wholeCharSeconds
	local daysRolled = math.floor(total / secondsPerDay)

	profile.clock.clockSecondsInDay = total - daysRolled * secondsPerDay
	if daysRolled > 0 then
		profile.clock.careerDaysElapsed += daysRolled
		resetDailyTrainingTracker(profile)
	end

	local runtime = clockStates[player.UserId]
	local isPaused = if runtime ~= nil then runtime.paused else false
	syncClockAttributes(player, profile, isPaused)

	if daysRolled > 0 then
		local newCareerDays = profile.clock.careerDaysElapsed
		for _, callback in dayRolledListeners do
			task.spawn(callback, player, newCareerDays, daysRolled)
		end
	end

	if daysRolled > 0 or forcePushProfile then
		if runtime ~= nil then
			runtime.lastProfilePushClock = os.clock()
		end
		PlayerDataService:PushProfileUpdate(player, "Updated")
	end

	return daysRolled
end

-- Menerapkan seluruh detik karakter utuh yang sudah terkumpul; sisa pecahan (< 1 detik) dipertahankan.
local function flushPending(player: Player, runtime: ClockRuntime, profile: PlayerProfile, forcePushProfile: boolean)
	local wholeSec = math.floor(runtime.fractionalCharSec)
	if wholeSec <= 0 then
		if forcePushProfile then
			PlayerDataService:PushProfileUpdate(player, "Updated")
			runtime.lastProfilePushClock = os.clock()
		end
		return
	end
	runtime.fractionalCharSec -= wholeSec
	applyCharacterSeconds(player, profile, wholeSec, forcePushProfile)
end

local function handleProfileLoaded(player: Player, profile: PlayerProfile)
	if profile.trainingTracker.lastResetDay < profile.clock.careerDaysElapsed then
		resetDailyTrainingTracker(profile)
	end

	local isPaused = PlayerStateService:GetState(player) ~= "EverydayATDC"
	clockStates[player.UserId] = {
		player = player,
		fractionalCharSec = 0,
		lastProfilePushClock = os.clock(),
		paused = isPaused,
	}
	syncClockAttributes(player, profile, isPaused)
end

local function handleProfileReleasing(player: Player, profile: PlayerProfile)
	local runtime = clockStates[player.UserId]
	if runtime == nil then
		return
	end
	-- Simpan sisa waktu aktif ke profil SEBELUM PlayerDataService menulis ke DataStore.
	if not runtime.paused then
		flushPending(player, runtime, profile, false)
	end
	clockStates[player.UserId] = nil
end

local function handleStateChanged(
	player: Player,
	newState: PlayerActivityState,
	_oldState: PlayerActivityState,
	_reason: string?
)
	local runtime = clockStates[player.UserId]
	if runtime == nil then
		return
	end
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return
	end

	local shouldRun = newState == "EverydayATDC"
	if not shouldRun and not runtime.paused then
		-- Berhenti: selesaikan detik utuh hingga batas jeda.
		flushPending(player, runtime, profile, false)
	end
	runtime.paused = not shouldRun
	-- Melanjutkan jam tidak pernah memberi lompatan susulan.
	syncClockAttributes(player, profile, runtime.paused)
end

local function stepHeartbeat(dt: number)
	local clampedDt = math.min(dt, MAX_HEARTBEAT_DT_SEC)
	local charSecondsPerReal = TimeConfig.CharacterSecondsPerRealSecond
	local nowClock = os.clock()

	for _, runtime in clockStates do
		local player = runtime.player
		if not runtime.paused and player.Parent == Players then
			runtime.fractionalCharSec += clampedDt * charSecondsPerReal
			if runtime.fractionalCharSec >= charSecondsPerReal then
				local profile = PlayerDataService:GetProfile(player)
				if profile ~= nil then
					local forcePush = (nowClock - runtime.lastProfilePushClock) >= PROFILE_PUSH_INTERVAL_SEC
					flushPending(player, runtime, profile, forcePush)
				end
			end
		end
	end
end

local CharacterClockService = {
	Name = "CharacterClockService",
}

-- Memajukan jam secara langsung (misal DormRest +21600s), tetap berlaku walau jam sedang dijeda
-- oleh status aktivitas (aksi pemulihan sendiri memakai status InRecovery).
function CharacterClockService:AdvanceClock(
	player: Player,
	deltaCharSeconds: number,
	_reason: string?
): (boolean, number)
	local runtime = clockStates[player.UserId]
	local profile = PlayerDataService:GetProfile(player)
	if runtime == nil or profile == nil then
		return false, 0
	end

	local wholeSec = math.floor(deltaCharSeconds)
	if wholeSec <= 0 then
		return false, 0
	end

	local daysRolled = applyCharacterSeconds(player, profile, wholeSec, true)
	return true, daysRolled
end

function CharacterClockService:GetClockSnapshot(player: Player): ClockSnapshot?
	local runtime = clockStates[player.UserId]
	local profile = PlayerDataService:GetProfile(player)
	if runtime == nil or profile == nil then
		return nil
	end
	return {
		clockSecondsInDay = profile.clock.clockSecondsInDay,
		careerDaysElapsed = profile.clock.careerDaysElapsed,
		isPaused = runtime.paused,
	}
end

function CharacterClockService:IsPaused(player: Player): boolean
	local runtime = clockStates[player.UserId]
	if runtime == nil then
		return true
	end
	return runtime.paused
end

function CharacterClockService:OnDayRolledOver(callback: DayRolledCallback): () -> ()
	table.insert(dayRolledListeners, callback)
	return function()
		local idx = table.find(dayRolledListeners, callback)
		if idx ~= nil then
			table.remove(dayRolledListeners, idx)
		end
	end
end

function CharacterClockService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	PlayerDataService:OnProfileLoaded(handleProfileLoaded)
	PlayerDataService:OnProfileReleasing(handleProfileReleasing)
	PlayerStateService:OnStateChanged(handleStateChanged)
end

function CharacterClockService:Start()
	if isStarted then
		return
	end
	isStarted = true

	RunService.Heartbeat:Connect(stepHeartbeat)
end

return CharacterClockService
