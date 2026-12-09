--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local MathUtil = require(Shared.Util.MathUtil)

type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ProfileUpdateKind = NetworkTypes.ProfileUpdateKind
type ProfileUpdatedPayload = NetworkTypes.ProfileUpdatedPayload
type RequestProfileSnapshotResponse = NetworkTypes.RequestProfileSnapshotResponse

export type ProfileListener = (profile: PlayerProfile, kind: ProfileUpdateKind) -> ()

local DEFAULT_WAIT_TIMEOUT_SEC = 15

local cachedProfile: PlayerProfile? = nil
local listeners: { ProfileListener } = {}
local isInitialized = false
local isStarted = false
local hasLoggedHydration = false

local function applyProfileUpdate(profile: PlayerProfile, kind: ProfileUpdateKind)
	cachedProfile = profile

	if kind == "Hydrated" and not hasLoggedHydration then
		hasLoggedHydration = true
		local clockText = MathUtil.formatClock24h(profile.clock.clockSecondsInDay)
		print(
			string.format(
				"[ProfileSyncController] Profil terhidrasi — Cash: %d | Stage: %s (OVR %d) | Jam: %s",
				profile.wallet.cash,
				profile.career.stage,
				profile.career.overallRating,
				clockText
			)
		)
	end

	for _, listener in listeners do
		task.spawn(listener, profile, kind)
	end
end

local ProfileSyncController = {
	Name = "ProfileSyncController",
}

function ProfileSyncController:GetProfile(): PlayerProfile?
	return cachedProfile
end

function ProfileSyncController:WaitForProfile(timeoutSec: number?): PlayerProfile?
	if cachedProfile ~= nil then
		return cachedProfile
	end

	local deadline = os.clock() + (timeoutSec or DEFAULT_WAIT_TIMEOUT_SEC)
	while cachedProfile == nil and os.clock() < deadline do
		task.wait(0.05)
	end

	return cachedProfile
end

function ProfileSyncController:Subscribe(listener: ProfileListener): () -> ()
	table.insert(listeners, listener)

	if cachedProfile ~= nil then
		task.spawn(listener, cachedProfile, "Hydrated")
	end

	return function()
		local idx = table.find(listeners, listener)
		if idx ~= nil then
			table.remove(listeners, idx)
		end
	end
end

function ProfileSyncController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	local profileUpdatedEvent = Remotes.GetEvent("ProfileUpdated")
	profileUpdatedEvent.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" or type(payload.profile) ~= "table" then
			return
		end
		local typedPayload = payload :: ProfileUpdatedPayload
		local kind: ProfileUpdateKind = if typedPayload.kind == "Hydrated" then "Hydrated" else "Updated"
		applyProfileUpdate(typedPayload.profile, kind)
	end)
end

function ProfileSyncController:Start()
	if isStarted then
		return
	end
	isStarted = true

	if cachedProfile ~= nil then
		return
	end

	-- Tarik snapshot awal agar tidak kehilangan event jika server selesai memuat sebelum klien terhubung
	task.spawn(function()
		local ok, response = pcall(function()
			local snapshotFn = Remotes.GetFunction("RequestProfileSnapshot")
			return snapshotFn:InvokeServer()
		end)
		if not ok or type(response) ~= "table" then
			return
		end
		local typedResponse = response :: RequestProfileSnapshotResponse
		if typedResponse.ok and typedResponse.profile ~= nil and cachedProfile == nil then
			applyProfileUpdate(typedResponse.profile, "Hydrated")
		end
	end)
end

return ProfileSyncController
