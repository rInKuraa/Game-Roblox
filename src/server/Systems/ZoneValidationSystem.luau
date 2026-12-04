--!strict

-- Validasi jarak zona ATDC di server (SRS FR-COND-05, FR-TRN-01, FR-INV-01) + rate-limiter interaksi per pemain.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local ConditionConfig = require(Shared.Config.ConditionConfig)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)

type ZoneId = ATDCZoneConfig.ZoneId
type MainAttributeId = PlayerProfileTypes.MainAttributeId
type RecoveryActionType = PlayerProfileTypes.RecoveryActionType

type AnchorEntry = {
	zoneId: ZoneId,
	part: BasePart,
	maxDistanceStuds: number?,
}

local anchorsById: { [string]: { AnchorEntry } } = {}
local anchorsByZone: { [string]: { AnchorEntry } } = {}
local dormSpawnPart: BasePart? = nil
local stadiumReturnPart: BasePart? = nil
local cooldownsByUser: { [number]: { [string]: number } } = {}
local isInitialized = false

local function isValidZoneId(value: string): boolean
	return ATDCZoneConfig.Zones[value] ~= nil
end

local ZoneValidationSystem = {}

function ZoneValidationSystem.RegisterAnchor(
	anchorId: string,
	zoneId: ZoneId,
	part: BasePart,
	maxDistanceStuds: number?
)
	local entry: AnchorEntry = {
		zoneId = zoneId,
		part = part,
		maxDistanceStuds = maxDistanceStuds,
	}

	local byId = anchorsById[anchorId]
	if byId == nil then
		byId = {}
		anchorsById[anchorId] = byId
	end
	table.insert(byId, entry)

	local byZone = anchorsByZone[zoneId]
	if byZone == nil then
		byZone = {}
		anchorsByZone[zoneId] = byZone
	end
	table.insert(byZone, entry)
end

function ZoneValidationSystem.ScanWorld(worldRoot: Instance)
	table.clear(anchorsById)
	table.clear(anchorsByZone)
	dormSpawnPart = nil
	stadiumReturnPart = nil

	local anchorCount = 0
	for _, descendant in worldRoot:GetDescendants() do
		if descendant:IsA("BasePart") then
			if descendant.Name == ATDCZoneConfig.DormSpawnName then
				dormSpawnPart = descendant
			elseif descendant.Name == ATDCZoneConfig.StadiumReturnAnchorName then
				stadiumReturnPart = descendant
			end

			local anchorId = descendant:GetAttribute("AnchorId")
			local zoneId = descendant:GetAttribute("ZoneId")
			if type(anchorId) == "string" and type(zoneId) == "string" and isValidZoneId(zoneId) then
				local rawMax = descendant:GetAttribute("MaxDistanceStuds")
				local maxDistance: number? = if type(rawMax) == "number" then rawMax else nil
				ZoneValidationSystem.RegisterAnchor(anchorId, zoneId :: ZoneId, descendant, maxDistance)
				anchorCount += 1
			end
		end
	end

	print(string.format("[ZoneValidationSystem] %d anchor zona terdaftar dari '%s'.", anchorCount, worldRoot.Name))
end

function ZoneValidationSystem.GetCharacterPosition(player: Player): Vector3?
	local character = player.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end
	return rootPart.Position
end

local function validateAgainstEntries(
	player: Player,
	entries: { AnchorEntry }?,
	maxDistanceOverrideStuds: number?
): (boolean, string?, number?)
	local position = ZoneValidationSystem.GetCharacterPosition(player)
	if position == nil then
		return false, "NoCharacter", nil
	end
	if entries == nil or #entries == 0 then
		return false, "UnknownAnchor", nil
	end

	local bestDistance = math.huge
	local bestLimit = ATDCZoneConfig.DefaultAnchorMaxDistanceStuds
	for _, entry in entries do
		if entry.part.Parent ~= nil then
			local distance = (entry.part.Position - position).Magnitude
			if distance < bestDistance then
				bestDistance = distance
				bestLimit = maxDistanceOverrideStuds
					or entry.maxDistanceStuds
					or ATDCZoneConfig.DefaultAnchorMaxDistanceStuds
			end
		end
	end

	if bestDistance == math.huge then
		return false, "UnknownAnchor", nil
	end
	if bestDistance > bestLimit then
		return false, "TooFar", bestDistance
	end
	return true, nil, bestDistance
end

function ZoneValidationSystem.ValidateAnchorDistance(
	player: Player,
	anchorId: string,
	maxDistanceOverrideStuds: number?
): (boolean, string?, number?)
	return validateAgainstEntries(player, anchorsById[anchorId], maxDistanceOverrideStuds)
end

function ZoneValidationSystem.ValidateZoneDistance(
	player: Player,
	zoneId: ZoneId,
	maxDistanceOverrideStuds: number?
): (boolean, string?, number?)
	return validateAgainstEntries(player, anchorsByZone[zoneId], maxDistanceOverrideStuds)
end

function ZoneValidationSystem.ValidateTrainingStation(
	player: Player,
	attributeId: MainAttributeId
): (boolean, string?, number?)
	return ZoneValidationSystem.ValidateAnchorDistance(
		player,
		"Training_" .. attributeId,
		TrainingConfig.MaxStationDistanceStuds
	)
end

function ZoneValidationSystem.ValidateRecoveryAnchor(
	player: Player,
	actionType: RecoveryActionType
): (boolean, string?, number?)
	local actionConfig = ConditionConfig.RecoveryActions[actionType]
	if actionConfig == nil then
		return false, "UnknownAction", nil
	end
	return ZoneValidationSystem.ValidateAnchorDistance(player, actionType, actionConfig.maxInteractionDistanceStuds)
end

function ZoneValidationSystem.GetDormSpawnCFrame(): CFrame
	local spawnPart = dormSpawnPart
	if spawnPart ~= nil and spawnPart.Parent ~= nil then
		return spawnPart.CFrame * CFrame.new(0, ATDCZoneConfig.SpawnPoints.SpawnLiftStuds, 0)
	end
	return ATDCZoneConfig.SpawnPoints.DormSpawnCFrame
end

function ZoneValidationSystem.GetStadiumReturnCFrame(): CFrame
	local returnPart = stadiumReturnPart
	if returnPart ~= nil and returnPart.Parent ~= nil then
		return returnPart.CFrame
	end
	return ATDCZoneConfig.SpawnPoints.StadiumReturnCFrame
end

-- Mengembalikan true bila aksi boleh diproses; false bila masih dalam cooldown.
function ZoneValidationSystem.CheckInteractionCooldown(player: Player, actionKey: string, cooldownSec: number): boolean
	local userId = player.UserId
	local buckets = cooldownsByUser[userId]
	if buckets == nil then
		buckets = {}
		cooldownsByUser[userId] = buckets
	end

	local now = os.clock()
	local lastTime = buckets[actionKey]
	if lastTime ~= nil and (now - lastTime) < cooldownSec then
		return false
	end
	buckets[actionKey] = now
	return true
end

function ZoneValidationSystem.ClearPlayer(userId: number)
	cooldownsByUser[userId] = nil
end

function ZoneValidationSystem.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Players.PlayerRemoving:Connect(function(player: Player)
		ZoneValidationSystem.ClearPlayer(player.UserId)
	end)
end

return table.freeze(ZoneValidationSystem)
