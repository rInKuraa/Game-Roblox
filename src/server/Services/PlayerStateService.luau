--!strict

-- State machine aktivitas pemain (EverydayATDC / InTrainingMiniGame / InMatchLobby / InRunningMatch / InRecovery)
-- + penjamin spawn awal di DormZone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)

type PlayerActivityState = PlayerProfileTypes.PlayerActivityState
type StateChangedCallback = (
	player: Player,
	newState: PlayerActivityState,
	oldState: PlayerActivityState,
	reason: string?
) -> ()

local DEFAULT_STATE: PlayerActivityState = "EverydayATDC"
local CHARACTER_WAIT_TIMEOUT_SEC = 10

local VALID_STATES: { [string]: boolean } = table.freeze({
	EverydayATDC = true,
	InTrainingMiniGame = true,
	InMatchLobby = true,
	InRunningMatch = true,
	InRecovery = true,
})

local activityStateByUser: { [number]: PlayerActivityState } = {}
local hasInitialDormSpawned: { [number]: boolean } = {}
local stateChangedListeners: { StateChangedCallback } = {}

local isInitialized = false
local isStarted = false

local function ensureState(player: Player): PlayerActivityState
	local existing = activityStateByUser[player.UserId]
	if existing ~= nil then
		return existing
	end
	if player.Parent ~= Players then
		return DEFAULT_STATE
	end
	activityStateByUser[player.UserId] = DEFAULT_STATE
	player:SetAttribute("ActivityState", DEFAULT_STATE)
	return DEFAULT_STATE
end

local function pivotToDormIfNeeded(player: Player, character: Model)
	local rootPart = character:WaitForChild("HumanoidRootPart", CHARACTER_WAIT_TIMEOUT_SEC)
	if rootPart == nil or not rootPart:IsA("BasePart") or player.Parent ~= Players then
		return
	end

	local dormCFrame = ZoneValidationSystem.GetDormSpawnCFrame()
	local distance = (rootPart.Position - dormCFrame.Position).Magnitude
	if distance > ATDCZoneConfig.SpawnPoints.InitialSpawnToleranceStuds then
		character:PivotTo(dormCFrame)
	end
end

local function handleCharacterAdded(player: Player, character: Model)
	local userId = player.UserId
	if hasInitialDormSpawned[userId] then
		return
	end
	hasInitialDormSpawned[userId] = true
	pivotToDormIfNeeded(player, character)
end

local function handlePlayerAdded(player: Player)
	ensureState(player)

	player.CharacterAdded:Connect(function(character: Model)
		handleCharacterAdded(player, character)
	end)

	local existingCharacter = player.Character
	if existingCharacter ~= nil then
		task.spawn(handleCharacterAdded, player, existingCharacter)
	end
end

local function handlePlayerRemoving(player: Player)
	local userId = player.UserId
	activityStateByUser[userId] = nil
	hasInitialDormSpawned[userId] = nil
end

local PlayerStateService = {
	Name = "PlayerStateService",
}

function PlayerStateService:GetState(player: Player): PlayerActivityState
	return ensureState(player)
end

function PlayerStateService:IsInEverydayATDC(player: Player): boolean
	return ensureState(player) == "EverydayATDC"
end

function PlayerStateService:IsBusy(player: Player): boolean
	return ensureState(player) ~= "EverydayATDC"
end

-- Jam karakter hanya maju ketika pemain online dan berada di status EverydayATDC (FR-TIME-02/03).
function PlayerStateService:CanAdvanceCharacterClock(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	return ensureState(player) == "EverydayATDC"
end

function PlayerStateService:SetState(player: Player, newState: PlayerActivityState, reason: string?): boolean
	if VALID_STATES[newState] ~= true then
		warn(string.format("[PlayerStateService] State tidak valid: %s", tostring(newState)))
		return false
	end
	if player.Parent ~= Players then
		return false
	end

	local oldState = ensureState(player)
	if oldState == newState then
		return true
	end

	activityStateByUser[player.UserId] = newState
	player:SetAttribute("ActivityState", newState)

	for _, callback in stateChangedListeners do
		local ok, err = pcall(callback, player, newState, oldState, reason)
		if not ok then
			warn(string.format("[PlayerStateService] Error pada OnStateChanged: %s", tostring(err)))
		end
	end
	return true
end

function PlayerStateService:TryTransition(
	player: Player,
	expectedState: PlayerActivityState,
	newState: PlayerActivityState,
	reason: string?
): boolean
	if ensureState(player) ~= expectedState then
		return false
	end
	return self:SetState(player, newState, reason)
end

function PlayerStateService:ResetToATDC(player: Player, reason: string?)
	self:SetState(player, DEFAULT_STATE, reason)
end

function PlayerStateService:OnStateChanged(callback: StateChangedCallback): () -> ()
	table.insert(stateChangedListeners, callback)
	return function()
		local idx = table.find(stateChangedListeners, callback)
		if idx ~= nil then
			table.remove(stateChangedListeners, idx)
		end
	end
end

function PlayerStateService:Init()
	if isInitialized then
		return
	end
	isInitialized = true
end

function PlayerStateService:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerAdded:Connect(handlePlayerAdded)
	Players.PlayerRemoving:Connect(handlePlayerRemoving)

	-- Pemain yang sudah masuk sebelum Start() berjalan (umum pada Studio Play Solo)
	for _, player in Players:GetPlayers() do
		task.spawn(handlePlayerAdded, player)
	end
end

return PlayerStateService
