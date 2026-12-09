--!strict

-- Adapter perpindahan dunia ke arena pertandingan (TECHNICAL_ARCHITECTURE.md §6 & Backlog M6.1).
-- MVP Fase 1 (1 Place Terpadu): teleport lokal CFrame ke blok start lintasan StadiumZone dan
-- penguncian gerak karakter selama lomba agar pergerakan lintasan 100% otoritatif di server.
-- Fase 2+ (Multi-Place): cukup ganti implementasi MovePlayerToEvent / ReturnPlayerToATDC dengan
-- PlayerDataService:SaveNow(player) + TeleportService:TeleportAsync tanpa merombak service lain.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local TrackSplineUtil = require(Shared.Util.TrackSplineUtil)

local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)

type CleanupScope = CleanupUtil.CleanupScope
type EventType = RunningMatchTypes.EventType

export type ReturnDestination = "Stadium" | "Dorm"

export type RaceRespawnTarget = {
	eventType: EventType,
	lane: number,
	distanceMeters: number,
}

export type RaceRespawnResolver = (player: Player) -> RaceRespawnTarget?

type SavedMovementState = {
	walkSpeed: number,
	jumpPower: number,
	jumpHeight: number,
	useJumpPower: boolean,
	autoRotate: boolean,
}

local DEFAULT_HIP_OFFSET_STUDS = 3.0
local R6_LEG_HEIGHT_STUDS = 2.0
local DEFAULT_WALK_SPEED = 16
local DEFAULT_JUMP_POWER = 50
local DEFAULT_JUMP_HEIGHT = 7.2
local CHARACTER_PART_WAIT_SEC = 5
local FORCED_RESPAWN_COOLDOWN_SEC = 0.5

local savedMovementByUser: { [number]: SavedMovementState } = {}
local lockedUsers: { [number]: boolean } = {}
local activeRaceContextByUser: { [number]: RaceRespawnTarget } = {}
local pendingReturnByUser: { [number]: ReturnDestination } = {}
local playerScopes: { [number]: CleanupScope } = {}
local characterDeathScopes: { [number]: CleanupScope } = {}
local lastForcedRespawnClockByUser: { [number]: number } = {}
local raceRespawnResolver: RaceRespawnResolver? = nil
local isInitialized = false
local isStarted = false

local function getCharacterParts(player: Player): (Model?, Humanoid?, BasePart?)
	local character = player.Character
	if character == nil then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil, nil, nil
	end
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if rootPart == nil or not rootPart:IsA("BasePart") then
		return nil, nil, nil
	end
	return character, humanoid, rootPart
end

local function computeCharacterHipOffset(humanoid: Humanoid, rootPart: BasePart): number
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return math.max(1.5, humanoid.HipHeight + R6_LEG_HEIGHT_STUDS + rootPart.Size.Y * 0.5)
	end
	if humanoid.HipHeight > 0 then
		return humanoid.HipHeight + rootPart.Size.Y * 0.5
	end
	return DEFAULT_HIP_OFFSET_STUDS
end

local function zeroCharacterVelocity(rootPart: BasePart)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
end

local function applyLockToParts(userId: number, humanoid: Humanoid, rootPart: BasePart)
	if savedMovementByUser[userId] == nil then
		savedMovementByUser[userId] = {
			walkSpeed = if humanoid.WalkSpeed > 0 then humanoid.WalkSpeed else DEFAULT_WALK_SPEED,
			jumpPower = if humanoid.JumpPower > 0 then humanoid.JumpPower else DEFAULT_JUMP_POWER,
			jumpHeight = if humanoid.JumpHeight > 0 then humanoid.JumpHeight else DEFAULT_JUMP_HEIGHT,
			useJumpPower = humanoid.UseJumpPower,
			autoRotate = true,
		}
	end

	humanoid.Sit = false
	humanoid.PlatformStand = false
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	humanoid.AutoRotate = false
	rootPart.Anchored = true
	zeroCharacterVelocity(rootPart)
end

local function applyUnlockToCharacter(character: Model, saved: SavedMovementState?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")

	if rootPart ~= nil and rootPart:IsA("BasePart") then
		rootPart.Anchored = false
		zeroCharacterVelocity(rootPart)
	end

	if humanoid ~= nil then
		humanoid.Sit = false
		humanoid.PlatformStand = false
		if saved ~= nil then
			humanoid.UseJumpPower = saved.useJumpPower
			humanoid.WalkSpeed = if saved.walkSpeed > 0 then saved.walkSpeed else DEFAULT_WALK_SPEED
			if saved.useJumpPower then
				humanoid.JumpPower = if saved.jumpPower > 0 then saved.jumpPower else DEFAULT_JUMP_POWER
			else
				humanoid.JumpHeight = if saved.jumpHeight > 0 then saved.jumpHeight else DEFAULT_JUMP_HEIGHT
			end
			humanoid.AutoRotate = saved.autoRotate
		else
			humanoid.WalkSpeed = DEFAULT_WALK_SPEED
			if humanoid.UseJumpPower then
				humanoid.JumpPower = DEFAULT_JUMP_POWER
			else
				humanoid.JumpHeight = DEFAULT_JUMP_HEIGHT
			end
			humanoid.AutoRotate = true
		end
	end
end

local function resolveReturnCFrame(destination: ReturnDestination?): CFrame
	if destination == "Dorm" then
		return ZoneValidationSystem.GetDormSpawnCFrame()
	end
	return ZoneValidationSystem.GetStadiumReturnCFrame()
end

local WorldTeleportAdapter = {
	Name = "WorldTeleportAdapter",
}

function WorldTeleportAdapter:GetMode(): string
	return "LocalSinglePlace"
end

function WorldTeleportAdapter:SupportsMultiPlace(): boolean
	return false
end

function WorldTeleportAdapter:SetRaceRespawnResolver(resolver: RaceRespawnResolver?)
	raceRespawnResolver = resolver
end

function WorldTeleportAdapter:GetCharacterHipOffset(player: Player): number
	local _character, humanoid, rootPart = getCharacterParts(player)
	if humanoid == nil or rootPart == nil then
		return DEFAULT_HIP_OFFSET_STUDS
	end
	return computeCharacterHipOffset(humanoid, rootPart)
end

-- Memindahkan karakter secara lokal ke blok start lintasan 100m/400m sesuai nomor jalur.
function WorldTeleportAdapter:MovePlayerToEvent(
	player: Player,
	eventType: EventType,
	lane: number
): (boolean, CFrame?, string?)
	activeRaceContextByUser[player.UserId] = {
		eventType = eventType,
		lane = lane,
		distanceMeters = 0,
	}

	local character, humanoid, rootPart = getCharacterParts(player)
	if character == nil or humanoid == nil or rootPart == nil then
		return false, nil, "NoCharacter"
	end

	local hipOffset = computeCharacterHipOffset(humanoid, rootPart)
	local startCFrame = TrackSplineUtil.GetStartBlockCFrame(eventType, lane, hipOffset)

	humanoid.Sit = false
	zeroCharacterVelocity(rootPart)
	character:PivotTo(startCFrame)
	zeroCharacterVelocity(rootPart)

	return true, startCFrame, nil
end

-- Mengunci kontrol gerak bebas selama lomba (anti-speedhack/teleport di klien; posisi disinkronkan via TrackSplineUtil).
function WorldTeleportAdapter:LockCharacterForRace(player: Player, targetCFrame: CFrame?): boolean
	local userId = player.UserId
	lockedUsers[userId] = true
	pendingReturnByUser[userId] = nil

	local character, humanoid, rootPart = getCharacterParts(player)
	if character == nil or humanoid == nil or rootPart == nil then
		return false
	end

	applyLockToParts(userId, humanoid, rootPart)

	if targetCFrame ~= nil then
		character:PivotTo(targetCFrame)
		zeroCharacterVelocity(rootPart)
	end

	return true
end

-- Memperbarui posisi otoritatif karakter pada lintasan saat tick simulasi server berjalan.
function WorldTeleportAdapter:SetRaceCharacterCFrame(
	player: Player,
	eventType: EventType,
	lane: number,
	distanceMeters: number
): boolean
	local userId = player.UserId
	activeRaceContextByUser[userId] = {
		eventType = eventType,
		lane = lane,
		distanceMeters = distanceMeters,
	}

	local character, humanoid, rootPart = getCharacterParts(player)
	if character == nil or humanoid == nil or rootPart == nil then
		return false
	end

	if lockedUsers[userId] and not rootPart.Anchored then
		applyLockToParts(userId, humanoid, rootPart)
	end

	local hipOffset = computeCharacterHipOffset(humanoid, rootPart)
	local targetCFrame = TrackSplineUtil.GetRunnerCFrame(eventType, lane, distanceMeters, hipOffset)
	character:PivotTo(targetCFrame)
	return true
end

function WorldTeleportAdapter:UnlockCharacterAfterRace(player: Player): boolean
	local userId = player.UserId
	lockedUsers[userId] = nil
	activeRaceContextByUser[userId] = nil
	local saved = savedMovementByUser[userId]
	savedMovementByUser[userId] = nil

	local character = player.Character
	if character == nil then
		return false
	end

	applyUnlockToCharacter(character, saved)
	return true
end

-- Mengembalikan pemain dari lintasan ke gerbang StadiumZone (default) atau DormZone.
function WorldTeleportAdapter:ReturnPlayerToATDC(
	player: Player,
	destination: ReturnDestination?
): (boolean, CFrame?, string?)
	local userId = player.UserId
	local targetDestination: ReturnDestination = if destination == "Dorm" then "Dorm" else "Stadium"
	lockedUsers[userId] = nil
	activeRaceContextByUser[userId] = nil
	local saved = savedMovementByUser[userId]
	savedMovementByUser[userId] = nil

	local character, humanoid, rootPart = getCharacterParts(player)
	if character == nil or humanoid == nil or rootPart == nil then
		-- Jika karakter sedang mati/respawn saat Return dipanggil, selesaikan pemulangan saat CharacterAdded.
		pendingReturnByUser[userId] = targetDestination
		if player.Character ~= nil then
			applyUnlockToCharacter(player.Character, saved)
		end
		return false, nil, "NoCharacter"
	end

	pendingReturnByUser[userId] = nil
	local returnCFrame = resolveReturnCFrame(targetDestination)

	-- Pivot saat masih stabil (sebelum unanchor) lalu pulihkan seluruh properti Humanoid agar tidak pernah macet/beku.
	humanoid.Sit = false
	humanoid.PlatformStand = false
	zeroCharacterVelocity(rootPart)
	character:PivotTo(returnCFrame)
	applyUnlockToCharacter(character, saved)

	return true, returnCFrame, nil
end

local function handleCharacterRespawned(player: Player, character: Model)
	local userId = player.UserId
	if not lockedUsers[userId] and pendingReturnByUser[userId] == nil then
		return
	end

	local humanoid = character:WaitForChild("Humanoid", CHARACTER_PART_WAIT_SEC)
	local rootPart = character:WaitForChild("HumanoidRootPart", CHARACTER_PART_WAIT_SEC)
	if
		player.Parent ~= Players
		or player.Character ~= character
		or humanoid == nil
		or not humanoid:IsA("Humanoid")
		or rootPart == nil
		or not rootPart:IsA("BasePart")
	then
		return
	end

	if lockedUsers[userId] then
		local function placeAndLockOnTrack()
			if not lockedUsers[userId] or player.Parent ~= Players or player.Character ~= character then
				return
			end
			local respawnTarget = if raceRespawnResolver ~= nil
				then raceRespawnResolver(player)
				else activeRaceContextByUser[userId]
			if respawnTarget == nil then
				respawnTarget = activeRaceContextByUser[userId]
			end

			applyLockToParts(userId, humanoid, rootPart)

			if respawnTarget ~= nil then
				local hipOffset = computeCharacterHipOffset(humanoid, rootPart)
				local laneCFrame = TrackSplineUtil.GetLaneCFrame(
					respawnTarget.eventType,
					respawnTarget.lane,
					respawnTarget.distanceMeters
				)
				local targetCFrame = laneCFrame + Vector3.new(0, hipOffset, 0)
				character:PivotTo(targetCFrame)
				zeroCharacterVelocity(rootPart)
			end
		end

		placeAndLockOnTrack()
		-- Pastikan penempatan tidak tertimpa teleport bawaan SpawnLocation pada frame respawn berikutnya
		task.defer(function()
			task.wait()
			placeAndLockOnTrack()
		end)
		return
	end

	local pendingDest = pendingReturnByUser[userId]
	if pendingDest ~= nil then
		pendingReturnByUser[userId] = nil
		local returnCFrame = resolveReturnCFrame(pendingDest)
		zeroCharacterVelocity(rootPart)
		character:PivotTo(returnCFrame)
		applyUnlockToCharacter(character, nil)
	end
end

local function bindCharacterDeath(player: Player, character: Model)
	local userId = player.UserId
	local existingScope = characterDeathScopes[userId]
	if existingScope ~= nil then
		existingScope:Clean()
	end
	local scope = CleanupUtil.New()
	characterDeathScopes[userId] = scope

	task.spawn(function()
		local humanoid = character:FindFirstChildOfClass("Humanoid")
			or character:WaitForChild("Humanoid", CHARACTER_PART_WAIT_SEC)
		if
			player.Parent ~= Players
			or player.Character ~= character
			or humanoid == nil
			or not humanoid:IsA("Humanoid")
			or characterDeathScopes[userId] ~= scope
		then
			return
		end

		scope:Connect(humanoid.Died, function()
			if not lockedUsers[userId] or player.Parent ~= Players or player.Character ~= character then
				return
			end
			local now = os.clock()
			local lastRespawn = lastForcedRespawnClockByUser[userId] or 0
			if (now - lastRespawn) < FORCED_RESPAWN_COOLDOWN_SEC then
				return
			end
			lastForcedRespawnClockByUser[userId] = now
			-- Segera respawn tanpa menunggu 5 detik Players.RespawnTime agar tubuh mati yang ter-anchor tidak meluncur kaku di lintasan
			task.defer(function()
				if player.Parent == Players and lockedUsers[userId] and player.Character == character then
					pcall(function()
						player:LoadCharacter()
					end)
				end
			end)
		end)
	end)
end

local function trackPlayerRespawn(player: Player)
	local userId = player.UserId
	local existingScope = playerScopes[userId]
	if existingScope ~= nil then
		existingScope:Clean()
	end
	local scope = CleanupUtil.New()
	playerScopes[userId] = scope
	scope:Connect(player.CharacterAdded, function(character: Model)
		bindCharacterDeath(player, character)
		task.spawn(handleCharacterRespawned, player, character)
	end)
	if player.Character ~= nil then
		bindCharacterDeath(player, player.Character)
	end
end

function WorldTeleportAdapter:Init()
	if isInitialized then
		return
	end
	isInitialized = true
end

function WorldTeleportAdapter:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerAdded:Connect(trackPlayerRespawn)
	for _, player in Players:GetPlayers() do
		trackPlayerRespawn(player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		local userId = player.UserId
		savedMovementByUser[userId] = nil
		lockedUsers[userId] = nil
		activeRaceContextByUser[userId] = nil
		pendingReturnByUser[userId] = nil
		lastForcedRespawnClockByUser[userId] = nil
		local deathScope = characterDeathScopes[userId]
		if deathScope ~= nil then
			deathScope:Clean()
			characterDeathScopes[userId] = nil
		end
		local scope = playerScopes[userId]
		if scope ~= nil then
			scope:Clean()
			playerScopes[userId] = nil
		end
	end)
end

return WorldTeleportAdapter
