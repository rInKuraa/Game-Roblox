--!strict

-- Kontroler terpusat untuk pemutaran SFX non-blocking (Milestone 8.3):
--  * Membaca seluruh konfigurasi & SoundId dari AudioVisualConfig.
--  * Fallback aman ke audio lokal engine (`rbxasset://sounds/...`) jika SoundId belum diisi
--    atau tidak valid, sehingga tidak pernah memunculkan asset error di Output Console.
--  * Menerapkan cooldown anti-spam, batas suara konkuren untuk menjaga performa Mobile,
--    serta pembersihan seluruh Sound sementara dan koneksi lewat CleanupUtil.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage.Shared
local AudioVisualConfig = require(Shared.Config.AudioVisualConfig)
local CleanupUtil = require(Shared.Util.CleanupUtil)

export type SoundCueId = AudioVisualConfig.SoundCueId
type SoundCueConfig = AudioVisualConfig.SoundCueConfig
type CleanupScope = CleanupUtil.CleanupScope

local VALID_ASSET_ID_PATTERN = "^rbxassetid://%d+$"
local VALID_LOCAL_ASSET_PATTERN = "^rbxasset://[%w%-%._/]+$"

local soundGroup: SoundGroup? = nil
local activeSounds: { [Sound]: boolean } = {}
local activeSoundCount = 0
local lastPlayedAtByCue: { [string]: number } = {}

local activeLoops: { [string]: { token: number, scope: CleanupScope } } = {}
local nextLoopToken = 0

local isMuted = false
local masterVolumeOverride: number? = nil
local isInitialized = false
local isStarted = false

local function isValidSoundId(rawId: any): boolean
	if type(rawId) ~= "string" or rawId == "" then
		return false
	end
	if string.match(rawId, VALID_ASSET_ID_PATTERN) ~= nil then
		return true
	end
	if string.match(rawId, VALID_LOCAL_ASSET_PATTERN) ~= nil then
		return true
	end
	return false
end

local function ensureSoundGroup(): SoundGroup
	local existingGroup = soundGroup
	if existingGroup ~= nil and existingGroup.Parent == SoundService then
		return existingGroup
	end

	local found = SoundService:FindFirstChild(AudioVisualConfig.SoundGroupName)
	if found ~= nil and found:IsA("SoundGroup") then
		soundGroup = found
		return found
	end

	local created = Instance.new("SoundGroup")
	created.Name = AudioVisualConfig.SoundGroupName
	created.Volume = if isMuted then 0 else (masterVolumeOverride or AudioVisualConfig.MasterVolume)
	created.Parent = SoundService
	soundGroup = created
	return created
end

local function releaseSound(sound: Sound)
	if activeSounds[sound] then
		activeSounds[sound] = nil
		activeSoundCount = math.max(0, activeSoundCount - 1)
	end
	if sound.Parent ~= nil then
		pcall(function()
			sound:Stop()
			sound:Destroy()
		end)
	end
end

local function playSingleInstance(
	assetId: string,
	volume: number,
	playbackSpeed: number,
	timePosition: number?,
	maxDurationSec: number
)
	if isMuted or activeSoundCount >= AudioVisualConfig.MaxConcurrentSounds then
		return
	end
	if not isValidSoundId(assetId) then
		return
	end

	local group = ensureSoundGroup()
	local sound = Instance.new("Sound")
	sound.Name = "SFX_OneShot"
	sound.SoundId = assetId
	sound.Volume = math.clamp(volume, 0, 2)
	sound.PlaybackSpeed = math.clamp(playbackSpeed, 0.25, 4.0)
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.SoundGroup = group
	if timePosition ~= nil and timePosition > 0 then
		sound.TimePosition = timePosition
	end
	sound.Parent = group

	activeSounds[sound] = true
	activeSoundCount += 1

	local cleaned = false
	local endedConn: RBXScriptConnection? = nil
	local function cleanupOnce()
		if cleaned then
			return
		end
		cleaned = true
		if endedConn ~= nil then
			endedConn:Disconnect()
			endedConn = nil
		end
		releaseSound(sound)
	end

	endedConn = sound.Ended:Connect(cleanupOnce)

	local playOk = pcall(function()
		sound:Play()
	end)
	if not playOk then
		cleanupOnce()
		return
	end

	task.delay(maxDurationSec, cleanupOnce)
end

local function resolveEffectiveVolume(cue: SoundCueConfig, usingFallback: boolean, volumeScale: number?): number
	local baseVol = if usingFallback and cue.fallbackVolume ~= nil then cue.fallbackVolume else cue.volume
	local catMult = AudioVisualConfig.CategoryVolumes[cue.category] or 1.0
	local extraScale = if type(volumeScale) == "number" then math.clamp(volumeScale, 0, 2) else 1.0
	return baseVol * catMult * extraScale
end

local FeedbackController = {
	Name = "FeedbackController",
}

function FeedbackController:SetMuted(muted: boolean)
	isMuted = muted
	local group = ensureSoundGroup()
	group.Volume = if isMuted then 0 else (masterVolumeOverride or AudioVisualConfig.MasterVolume)
	if isMuted then
		self:StopAll()
	end
end

function FeedbackController:IsMuted(): boolean
	return isMuted
end

function FeedbackController:SetMasterVolume(volume: number)
	masterVolumeOverride = math.clamp(volume, 0, 1)
	if not isMuted then
		ensureSoundGroup().Volume = masterVolumeOverride :: number
	end
end

function FeedbackController:Play(cueId: SoundCueId, volumeScale: number?, pitchScale: number?)
	if isMuted then
		return
	end

	local cue = AudioVisualConfig.Cues[cueId]
	if cue == nil then
		return
	end

	local now = os.clock()
	local lastPlayed = lastPlayedAtByCue[cueId]
	if lastPlayed ~= nil and (now - lastPlayed) < cue.cooldownSec then
		return
	end
	lastPlayedAtByCue[cueId] = now

	local hasCustomSound = isValidSoundId(cue.soundId)
	local usingFallback = not hasCustomSound
	local assetId = if hasCustomSound then cue.soundId else cue.fallbackSoundId
	if not isValidSoundId(assetId) then
		-- Placeholder kosong tanpa fallback: diam dengan aman tanpa error/warning.
		return
	end

	local effectiveVolume = resolveEffectiveVolume(cue, usingFallback, volumeScale)
	local baseSpeed = if usingFallback and cue.fallbackPlaybackSpeed ~= nil
		then cue.fallbackPlaybackSpeed
		else cue.playbackSpeed
	local speedMult = if type(pitchScale) == "number" then math.clamp(pitchScale, 0.5, 2.0) else 1.0
	local maxDur = cue.maxDurationSec or AudioVisualConfig.DefaultMaxDurationSec

	if usingFallback and cue.fallbackNotes ~= nil and #cue.fallbackNotes > 0 then
		for _, note in ipairs(cue.fallbackNotes) do
			local noteVol = effectiveVolume * (note.volumeScale or 1.0)
			local noteSpeed = note.playbackSpeed * speedMult
			if note.delaySec <= 0 then
				playSingleInstance(assetId, noteVol, noteSpeed, cue.timePosition, maxDur)
			else
				task.delay(note.delaySec, function()
					playSingleInstance(assetId, noteVol, noteSpeed, cue.timePosition, maxDur)
				end)
			end
		end
		return
	end

	playSingleInstance(assetId, effectiveVolume, baseSpeed * speedMult, cue.timePosition, maxDur)
end

-- Memainkan nada periodik non-blocking (misal detak rendah peringatan Tie-Up) dan mengembalikan pembersih aman.
function FeedbackController:StartPeriodicCue(loopKey: string, cueId: SoundCueId, intervalSec: number): () -> ()
	self:StopPeriodicCue(loopKey)

	nextLoopToken += 1
	local token = nextLoopToken
	local scope = CleanupUtil.New()
	local safeInterval = math.max(0.25, intervalSec)

	activeLoops[loopKey] = {
		token = token,
		scope = scope,
	}

	task.spawn(function()
		while true do
			local current = activeLoops[loopKey]
			if current == nil or current.token ~= token then
				break
			end
			self:Play(cueId)
			task.wait(safeInterval)
		end
	end)

	return function()
		local current = activeLoops[loopKey]
		if current ~= nil and current.token == token then
			self:StopPeriodicCue(loopKey)
		end
	end
end

function FeedbackController:StopPeriodicCue(loopKey: string)
	local entry = activeLoops[loopKey]
	if entry == nil then
		return
	end
	activeLoops[loopKey] = nil
	entry.scope:Clean()
end

function FeedbackController:StopAll()
	for loopKey in pairs(activeLoops) do
		self:StopPeriodicCue(loopKey)
	end

	local toRelease: { Sound } = {}
	for sound in pairs(activeSounds) do
		table.insert(toRelease, sound)
	end
	for _, sound in ipairs(toRelease) do
		releaseSound(sound)
	end
end

function FeedbackController:Init()
	if isInitialized then
		return
	end
	isInitialized = true
	ensureSoundGroup()
end

function FeedbackController:Start()
	if isStarted then
		return
	end
	isStarted = true

	-- Preload ringan secara asinkron hanya untuk ID audio yang tervalidasi (bebas blocking & bebas error).
	task.spawn(function()
		local uniqueIds: { [string]: boolean } = {}
		local preloadTargets: { Instance } = {}

		for _, cue in pairs(AudioVisualConfig.Cues) do
			local candidateId = if isValidSoundId(cue.soundId) then cue.soundId else cue.fallbackSoundId
			if isValidSoundId(candidateId) and not uniqueIds[candidateId] then
				uniqueIds[candidateId] = true
				local probe = Instance.new("Sound")
				probe.SoundId = candidateId
				table.insert(preloadTargets, probe)
			end
		end

		if #preloadTargets > 0 then
			pcall(function()
				ContentProvider:PreloadAsync(preloadTargets)
			end)
			for _, probe in ipairs(preloadTargets) do
				probe:Destroy()
			end
		end
	end)
end

return FeedbackController
