--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local MathUtil = require(Shared.Util.MathUtil)

type CleanupScope = CleanupUtil.CleanupScope
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type ProfileUpdateKind = NetworkTypes.ProfileUpdateKind
type ProfileUpdatedPayload = NetworkTypes.ProfileUpdatedPayload
type RequestProfileSnapshotResponse = NetworkTypes.RequestProfileSnapshotResponse

export type ProfileListener = (profile: PlayerProfile, kind: ProfileUpdateKind) -> ()

local DEFAULT_WAIT_TIMEOUT_SEC = 15

local cachedProfile: PlayerProfile? = nil
local listeners: { ProfileListener } = {}
local connectionScope: CleanupScope = CleanupUtil.New()
local pendingAttributeNotify = false
local isInitialized = false
local isStarted = false
local hasLoggedHydration = false

local function notifyListeners(profile: PlayerProfile, kind: ProfileUpdateKind)
	for _, listener in listeners do
		task.spawn(listener, profile, kind)
	end
end

local function applyProfileUpdate(profile: PlayerProfile, kind: ProfileUpdateKind)
	cachedProfile = profile
	pendingAttributeNotify = false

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

	notifyListeners(profile, kind)
end

local function applyConditionAttributePatch(field: "energy" | "hunger", rawValue: any)
	local profile = cachedProfile
	if profile == nil then
		return
	end
	if type(rawValue) ~= "number" or rawValue ~= rawValue or rawValue == math.huge or rawValue == -math.huge then
		return
	end

	local nextValue = MathUtil.clampCondition(rawValue)
	if field == "energy" then
		if profile.condition.energy == nextValue then
			return
		end
		profile.condition.energy = nextValue
	else
		if profile.condition.hunger == nextValue then
			return
		end
		profile.condition.hunger = nextValue
	end

	if not pendingAttributeNotify then
		pendingAttributeNotify = true
		task.defer(function()
			if not pendingAttributeNotify then
				return
			end
			pendingAttributeNotify = false
			local currentProfile = cachedProfile
			if currentProfile ~= nil then
				notifyListeners(currentProfile, "Updated")
			end
		end)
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

	connectionScope:Clean()

	local profileUpdatedEvent = Remotes.GetEvent("ProfileUpdated")
	connectionScope:Connect(profileUpdatedEvent.OnClientEvent, function(payload: any)
		if type(payload) ~= "table" or type(payload.profile) ~= "table" then
			return
		end
		local typedPayload = payload :: ProfileUpdatedPayload
		local kind: ProfileUpdateKind = if typedPayload.kind == "Hydrated" then "Hydrated" else "Updated"
		applyProfileUpdate(typedPayload.profile, kind)
	end)

	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil then
		connectionScope:Connect(localPlayer:GetAttributeChangedSignal("ConditionEnergy"), function()
			applyConditionAttributePatch("energy", localPlayer:GetAttribute("ConditionEnergy"))
		end)
		connectionScope:Connect(localPlayer:GetAttributeChangedSignal("ConditionHunger"), function()
			applyConditionAttributePatch("hunger", localPlayer:GetAttribute("ConditionHunger"))
		end)
	end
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
