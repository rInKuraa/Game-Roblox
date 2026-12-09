--!strict

-- Layanan Bot Cerminan Otonom (SRS FR-BOT-01 & FR-BOT-02, GDD §9, Backlog M7.1):
--  * Generasi profil Stat-Mirrored (±6%) dalam 3 arketipe: ExplosiveStarter, RhythmCruiser, KickFinisher.
--  * Pembuatan & pembersihan rig NPC pelari ringan di Workspace.ActiveRaceBots (tanpa tabrakan fisika).
--  * BotBrain otonom (taktik 4 Hz + refleks start/lean 20 Hz) yang 100% melewati RunnerPhysicsSimulator
--    tanpa rubber-banding dan tanpa mutasi langsung kecepatan/jarak/waktu finis.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local MathUtil = require(Shared.Util.MathUtil)
local TrackSplineUtil = require(Shared.Util.TrackSplineUtil)

local RunnerPhysicsSimulator = require(script.Parent.Parent.Systems.RunnerPhysicsSimulator)
local RunningMatchService = require(script.Parent.RunningMatchService)

type CleanupScope = CleanupUtil.CleanupScope
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type MainAttributes = PlayerProfileTypes.MainAttributes
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type RunningSportAttributes = PlayerProfileTypes.RunningSportAttributes
type ActiveRunMode = RunningMatchTypes.ActiveRunMode
type BotArchetype = RunningMatchTypes.BotArchetype
type EventType = RunningMatchTypes.EventType
type RunnerRuntimeState = RunningMatchTypes.RunnerRuntimeState
type RunnerPhysicsProfile = RunnerPhysicsSimulator.RunnerPhysicsProfile
type BotSpawnEntry = RunningMatchService.BotSpawnEntry

export type GeneratedBot = {
	lane: number,
	archetype: BotArchetype,
	displayName: string,
	mainAttributes: MainAttributes,
	runningAttributes: RunningSportAttributes,
	profile: RunnerPhysicsProfile,
	runner: RunnerRuntimeState,
	plannedReactionSec: number,
	plannedLeanRemainingM: number,
}

type BotAgent = {
	lane: number,
	archetype: BotArchetype,
	displayName: string,
	plannedReactionSec: number,
	plannedLeanRemainingM: number,
	isFlushing: boolean,
	rig: Model?,
	hipOffset: number,
}

type MatchBotState = {
	lobbyId: string,
	eventType: EventType,
	agentsByLane: { [number]: BotAgent },
	scope: CleanupScope,
}

local BotConfig = RunningMatchConfig.BotConfig
local ModeParams = RunningMatchConfig.ModeParams

local BOT_FOLDER_NAME = "ActiveRaceBots"
local DEFAULT_HIP_OFFSET_STUDS = 3.0
local R6_LEG_HEIGHT_STUDS = 2.0
local FINAL_KICK_REMAINING_M = 55
local FINAL_KICK_MAX_LACTIC = 92

-- Kondisi setara CukupBaik (ConditionMod = 1.00, StartRaceStaminaRatio = 1.00, LacticRateMult = 1.00)
local BOT_CONDITION: ConditionSnapshot = table.freeze({
	energy = 65,
	fatigue = 35,
	fitness = 50,
	hunger = 100,
	injuryRisk = 0,
	activeInjury = nil,
})

local ARCHETYPE_ORDER: { BotArchetype } = table.freeze({
	"ExplosiveStarter",
	"RhythmCruiser",
	"KickFinisher",
})

local MAIN_ATTRIBUTE_KEYS: { string } = table.freeze({
	"Strength",
	"Speed",
	"Stamina",
	"Agility",
	"Coordination",
})

local RUNNING_ATTRIBUTE_KEYS: { string } = table.freeze({
	"SprintTechnique",
	"EnduranceRunning",
	"RunningEfficiency",
})

local ATHLETE_NAME_POOL: { string } = table.freeze({
	"Rizky Pratama",
	"Dimas Saputra",
	"Bayu Hartono",
	"Fajar Nugroho",
	"Gilang Ramadhan",
	"Aditya Kusuma",
	"Teguh Prakoso",
	"Yusuf Rahman",
	"Marcus Hale",
	"Leo Tanaka",
	"Diego Alvarez",
	"Samuel Okoro",
	"Jonas Berg",
	"Ethan Cole",
	"Arjun Mehta",
	"Mateo Rossi",
	"Hiro Sato",
	"Noah Fischer",
	"Lucas Moreau",
	"Oliver Grant",
	"Kofi Mensah",
	"Rafael Costa",
	"Kevin Santoso",
	"Andre Wijaya",
})

local LANE_JERSEY_COLORS: { [number]: Color3 } = table.freeze({
	[1] = Color3.fromRGB(220, 38, 38),
	[2] = Color3.fromRGB(37, 99, 235),
	[3] = Color3.fromRGB(22, 163, 74),
	[4] = Color3.fromRGB(234, 88, 12),
	[5] = Color3.fromRGB(147, 51, 234),
	[6] = Color3.fromRGB(8, 145, 178),
	[7] = Color3.fromRGB(202, 138, 4),
	[8] = Color3.fromRGB(219, 39, 119),
})

local ARCHETYPE_ACCENT_COLORS: { [BotArchetype]: Color3 } = table.freeze({
	ExplosiveStarter = Color3.fromRGB(251, 146, 60),
	RhythmCruiser = Color3.fromRGB(56, 189, 248),
	KickFinisher = Color3.fromRGB(168, 85, 247),
})

local ARCHETYPE_SHORT_LABELS: { [BotArchetype]: string } = table.freeze({
	ExplosiveStarter = "EXPLOSIVE",
	RhythmCruiser = "CRUISER",
	KickFinisher = "KICKER",
})

local SKIN_TONE_COLOR = Color3.fromRGB(234, 192, 158)
local SHORTS_COLOR = Color3.fromRGB(30, 41, 59)

local rng = Random.new()
local matchStates: { [string]: MatchBotState } = {}
local isInitialized = false
local isStarted = false

local function ensureBotFolder(): Folder
	local existing = Workspace:FindFirstChild(BOT_FOLDER_NAME)
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	if existing ~= nil then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = BOT_FOLDER_NAME
	folder.Parent = Workspace
	return folder
end

local function computeAverageTotals(humanProfiles: { PlayerProfile }): (number, number)
	local count = #humanProfiles
	if count == 0 then
		return 5 * AttributeConfig.DefaultMainValue, 3 * AttributeConfig.DefaultSportValue
	end

	local sumMain = 0
	local sumSport = 0
	for _, profile in ipairs(humanProfiles) do
		local m = profile.attributes
		sumMain += m.Strength + m.Speed + m.Stamina + m.Agility + m.Coordination
		local s = profile.sportAttributes.Athletics_Running
		sumSport += s.SprintTechnique + s.EnduranceRunning + s.RunningEfficiency
	end

	return sumMain / count, sumSport / count
end

-- Redistribusi anggaran stat secara proporsional & deterministik pada rentang [minValue, maxValue]
-- agar sisa anggaran yang terpotong cap/floor tetap terdistribusi ke stat lain hingga anggaran habis atau seluruh stat mentok.
local function allocateWeightedBudget(
	totalBudget: number,
	keys: { string },
	weights: { [string]: number },
	minValue: number,
	maxValue: number
): { [string]: number }
	local count = #keys
	local result: { [string]: number } = {}
	if count == 0 then
		return result
	end

	local remainingBudget = math.clamp(totalBudget, count * minValue, count * maxValue)
	local locked: { [string]: boolean } = {}
	local unlockedCount = count

	while unlockedCount > 0 do
		local unlockedWeightSum = 0
		for _, key in ipairs(keys) do
			if not locked[key] then
				unlockedWeightSum += math.max(0, weights[key] or 0)
			end
		end

		local overflowSum = 0
		local underflowSum = 0
		for _, key in ipairs(keys) do
			if not locked[key] then
				local share = if unlockedWeightSum > 0
					then (math.max(0, weights[key] or 0) / unlockedWeightSum)
					else (1 / unlockedCount)
				local rawValue = remainingBudget * share
				result[key] = rawValue
				if rawValue > maxValue then
					overflowSum += rawValue - maxValue
				elseif rawValue < minValue then
					underflowSum += minValue - rawValue
				end
			end
		end

		if overflowSum <= 1e-9 and underflowSum <= 1e-9 then
			break
		end

		local lockedAny = false
		if overflowSum >= underflowSum then
			for _, key in ipairs(keys) do
				if not locked[key] and result[key] > maxValue then
					result[key] = maxValue
					locked[key] = true
					remainingBudget -= maxValue
					unlockedCount -= 1
					lockedAny = true
				end
			end
		else
			for _, key in ipairs(keys) do
				if not locked[key] and result[key] < minValue then
					result[key] = minValue
					locked[key] = true
					remainingBudget -= minValue
					unlockedCount -= 1
					lockedAny = true
				end
			end
		end

		if not lockedAny then
			break
		end
	end

	for _, key in ipairs(keys) do
		result[key] = math.clamp(MathUtil.round2(result[key] or minValue), minValue, maxValue)
	end

	return result
end

local function buildShuffledNames(): { string }
	local list: { string } = table.clone(ATHLETE_NAME_POOL)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

local function sampleApproxNormalReactionSec(): number
	local minSec = BotConfig.ReactionMinSec
	local maxSec = BotConfig.ReactionMaxSec
	local avg = (rng:NextNumber(minSec, maxSec) + rng:NextNumber(minSec, maxSec) + rng:NextNumber(minSec, maxSec)) / 3
	return math.clamp(MathUtil.round3(avg), minSec, maxSec)
end

local function formatShortName(fullName: string): string
	local first, rest = string.match(fullName, "^(%S+)%s+(.+)$")
	if first ~= nil and rest ~= nil then
		return string.format("%s. %s", string.sub(first, 1, 1), rest)
	end
	return fullName
end

local function computeRigHipOffset(model: Model): number
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local rootPart = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or rootPart == nil or not rootPart:IsA("BasePart") then
		return DEFAULT_HIP_OFFSET_STUDS
	end
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return math.max(1.5, humanoid.HipHeight + R6_LEG_HEIGHT_STUDS + rootPart.Size.Y * 0.5)
	end
	if humanoid.HipHeight > 0 then
		return humanoid.HipHeight + rootPart.Size.Y * 0.5
	end
	return DEFAULT_HIP_OFFSET_STUDS
end

local function createFallbackBlockyRig(jerseyColor: Color3): Model
	local model = Instance.new("Model")

	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2, 2, 1)
	rootPart.Transparency = 1
	rootPart.Anchored = true
	rootPart.CFrame = CFrame.new(0, 3, 0)
	rootPart.Parent = model

	local function attachLimb(name: string, size: Vector3, offset: Vector3, color: Color3): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.CFrame = rootPart.CFrame * CFrame.new(offset)
		part.Parent = model

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = rootPart
		weld.Part1 = part
		weld.Parent = rootPart

		return part
	end

	attachLimb("Torso", Vector3.new(2, 2, 1), Vector3.new(0, 0, 0), jerseyColor)
	attachLimb("Head", Vector3.new(2, 1, 1), Vector3.new(0, 1.5, 0), SKIN_TONE_COLOR)
	attachLimb("Left Arm", Vector3.new(1, 2, 1), Vector3.new(-1.5, 0, 0), SKIN_TONE_COLOR)
	attachLimb("Right Arm", Vector3.new(1, 2, 1), Vector3.new(1.5, 0, 0), SKIN_TONE_COLOR)
	attachLimb("Left Leg", Vector3.new(1, 2, 1), Vector3.new(-0.5, -2, 0), SHORTS_COLOR)
	attachLimb("Right Leg", Vector3.new(1, 2, 1), Vector3.new(0.5, -2, 0), SHORTS_COLOR)

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.HipHeight = 0
	humanoid.Parent = model

	model.PrimaryPart = rootPart
	return model
end

local function attachBotBillboard(head: BasePart, agent: BotAgent)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "BotNameTag"
	billboard.Adornee = head
	billboard.Size = UDim2.fromScale(5, 1.4)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.4, 0)
	billboard.MaxDistance = 150
	billboard.LightInfluence = 0
	billboard.AlwaysOnTop = false
	billboard.Parent = head

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "DisplayName"
	nameLabel.BackgroundTransparency = 1
	nameLabel.Size = UDim2.fromScale(1, 0.6)
	nameLabel.Position = UDim2.fromScale(0, 0)
	nameLabel.Text = formatShortName(agent.displayName)
	nameLabel.TextColor3 = Color3.fromRGB(248, 250, 252)
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextScaled = true
	nameLabel.TextStrokeTransparency = 0.25
	nameLabel.Parent = billboard

	local subLabel = Instance.new("TextLabel")
	subLabel.Name = "LaneTag"
	subLabel.BackgroundTransparency = 1
	subLabel.Size = UDim2.fromScale(1, 0.4)
	subLabel.Position = UDim2.fromScale(0, 0.6)
	subLabel.Text = string.format("JALUR %d · %s", agent.lane, ARCHETYPE_SHORT_LABELS[agent.archetype])
	subLabel.TextColor3 = ARCHETYPE_ACCENT_COLORS[agent.archetype]
	subLabel.Font = Enum.Font.GothamBold
	subLabel.TextScaled = true
	subLabel.TextStrokeTransparency = 0.25
	subLabel.Parent = billboard
end

local DEFAULT_R15_RUN_ANIM_ID = "rbxassetid://507767714"
local DEFAULT_R15_IDLE_ANIM_ID = "rbxassetid://507766388"
local DEFAULT_R6_RUN_ANIM_ID = "rbxassetid://180426354"
local DEFAULT_R6_IDLE_ANIM_ID = "rbxassetid://180435571"

local function attachBotRaceAnimations(rig: Model, rigType: Enum.HumanoidRigType)
	local existing = rig:FindFirstChild("RaceAnimations")
	if existing ~= nil then
		existing:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = "RaceAnimations"
	folder.Parent = rig

	local isR6 = rigType == Enum.HumanoidRigType.R6

	local runAnim = Instance.new("Animation")
	runAnim.Name = "Run"
	runAnim.AnimationId = if isR6 then DEFAULT_R6_RUN_ANIM_ID else DEFAULT_R15_RUN_ANIM_ID
	runAnim.Parent = folder

	local idleAnim = Instance.new("Animation")
	idleAnim.Name = "Idle"
	idleAnim.AnimationId = if isR6 then DEFAULT_R6_IDLE_ANIM_ID else DEFAULT_R15_IDLE_ANIM_ID
	idleAnim.Parent = folder
end

local function buildBotRig(agent: BotAgent, eventType: EventType, lobbyId: string): (Model, number)
	local jerseyColor = LANE_JERSEY_COLORS[agent.lane] or Color3.fromRGB(100, 116, 139)

	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = SKIN_TONE_COLOR
	desc.LeftArmColor = SKIN_TONE_COLOR
	desc.RightArmColor = SKIN_TONE_COLOR
	desc.TorsoColor = jerseyColor
	desc.LeftLegColor = SHORTS_COLOR
	desc.RightLegColor = SHORTS_COLOR

	local model: Model? = nil
	local ok, createdOrErr = pcall(Players.CreateHumanoidModelFromDescription, Players, desc, Enum.HumanoidRigType.R15)
	desc:Destroy()

	if ok and typeof(createdOrErr) == "Instance" and createdOrErr:IsA("Model") then
		model = createdOrErr
	else
		model = createFallbackBlockyRig(jerseyColor)
	end

	local rig = model :: Model
	rig.Name = string.format("Bot_%s_%d", lobbyId, agent.lane)
	rig.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local rootPart = rig:FindFirstChild("HumanoidRootPart")
	if rootPart ~= nil and rootPart:IsA("BasePart") then
		rig.PrimaryPart = rootPart
	end

	for _, descendant in ipairs(rig:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.Massless = true
		end
	end

	if rootPart ~= nil and rootPart:IsA("BasePart") then
		rootPart.Anchored = true
		rootPart.Transparency = 1
	end

	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
		humanoid.EvaluateStateMachine = false
		if humanoid:FindFirstChildOfClass("Animator") == nil then
			local animator = Instance.new("Animator")
			animator.Parent = humanoid
		end
		attachBotRaceAnimations(rig, humanoid.RigType)
	end

	local animateScript = rig:FindFirstChild("Animate")
	if animateScript ~= nil and animateScript:IsA("BaseScript") then
		animateScript.Enabled = false
	end

	local head = rig:FindFirstChild("Head")
	if head ~= nil and head:IsA("BasePart") then
		attachBotBillboard(head, agent)
	elseif rootPart ~= nil and rootPart:IsA("BasePart") then
		attachBotBillboard(rootPart, agent)
	end

	local hipOffset = computeRigHipOffset(rig)
	local startCFrame = TrackSplineUtil.GetStartBlockCFrame(eventType, agent.lane, hipOffset)
	rig:PivotTo(startCFrame)

	return rig, hipOffset
end

local BotRunnerService = {
	Name = "BotRunnerService",
}

function BotRunnerService:GenerateMirroredBots(
	humanProfiles: { PlayerProfile },
	emptyLanes: { number },
	_eventType: EventType
): { GeneratedBot }
	local avgMainTotal, avgSportTotal = computeAverageTotals(humanProfiles)
	local shuffledNames = buildShuffledNames()
	local archetypeOffset = rng:NextInteger(0, #ARCHETYPE_ORDER - 1)
	local generated: { GeneratedBot } = table.create(#emptyLanes)

	for index, lane in ipairs(emptyLanes) do
		local archetypeIndex = ((archetypeOffset + index - 1) % #ARCHETYPE_ORDER) + 1
		local archetype = ARCHETYPE_ORDER[archetypeIndex]
		local archetypeCfg = BotConfig.Archetypes[archetype]

		local displayName = shuffledNames[index] or string.format("Atlet #%d", lane)
		local scale = 1 + rng:NextNumber(BotConfig.StatJitterMin, BotConfig.StatJitterMax)
		local mainBudget = avgMainTotal * scale
		local sportBudget = avgSportTotal * scale

		local allocatedMain = allocateWeightedBudget(mainBudget, MAIN_ATTRIBUTE_KEYS, {
			Strength = archetypeCfg.mainWeights.Strength,
			Speed = archetypeCfg.mainWeights.Speed,
			Stamina = archetypeCfg.mainWeights.Stamina,
			Agility = archetypeCfg.mainWeights.Agility,
			Coordination = archetypeCfg.mainWeights.Coordination,
		}, 1, 100)

		local mainAttributes: MainAttributes = {
			Strength = allocatedMain.Strength,
			Speed = allocatedMain.Speed,
			Stamina = allocatedMain.Stamina,
			Agility = allocatedMain.Agility,
			Coordination = allocatedMain.Coordination,
		}

		local allocatedSport = allocateWeightedBudget(sportBudget, RUNNING_ATTRIBUTE_KEYS, {
			SprintTechnique = archetypeCfg.sportWeights.SprintTechnique,
			EnduranceRunning = archetypeCfg.sportWeights.EnduranceRunning,
			RunningEfficiency = archetypeCfg.sportWeights.RunningEfficiency,
		}, 1, 100)

		local runningAttributes: RunningSportAttributes = {
			SprintTechnique = allocatedSport.SprintTechnique,
			EnduranceRunning = allocatedSport.EnduranceRunning,
			RunningEfficiency = allocatedSport.RunningEfficiency,
		}

		local physicsProfile =
			RunnerPhysicsSimulator.BuildPhysicsProfile(mainAttributes, runningAttributes, BOT_CONDITION)
		local runnerState =
			RunnerPhysicsSimulator.CreateRunnerState(lane, displayName, true, nil, archetype, physicsProfile)

		local plannedReactionSec = sampleApproxNormalReactionSec()
		local coordNorm = mainAttributes.Coordination / 100
		local leanSpread = 0.3 + 0.9 * (1 - coordNorm)
		local plannedLeanRemainingM = math.clamp(
			MathUtil.round2(1.2 + rng:NextNumber(-1, 1) * leanSpread),
			0.5,
			BotConfig.LeanTriggerRemainingMeters
		)

		table.insert(generated, {
			lane = lane,
			archetype = archetype,
			displayName = displayName,
			mainAttributes = mainAttributes,
			runningAttributes = runningAttributes,
			profile = physicsProfile,
			runner = runnerState,
			plannedReactionSec = plannedReactionSec,
			plannedLeanRemainingM = plannedLeanRemainingM,
		})
	end

	return generated
end

function BotRunnerService:SpawnMatchBots(
	lobbyId: string,
	eventType: EventType,
	humanProfiles: { PlayerProfile },
	emptyLanes: { number }
): { BotSpawnEntry }
	self:CleanupMatchBots(lobbyId)

	local generated = self:GenerateMirroredBots(humanProfiles, emptyLanes, eventType)
	local state: MatchBotState = {
		lobbyId = lobbyId,
		eventType = eventType,
		agentsByLane = {},
		scope = CleanupUtil.New(),
	}
	matchStates[lobbyId] = state

	local spawnEntries: { BotSpawnEntry } = table.create(#generated)
	local botFolder = ensureBotFolder()

	for _, botData in ipairs(generated) do
		local agent: BotAgent = {
			lane = botData.lane,
			archetype = botData.archetype,
			displayName = botData.displayName,
			plannedReactionSec = botData.plannedReactionSec,
			plannedLeanRemainingM = botData.plannedLeanRemainingM,
			isFlushing = false,
			rig = nil,
			hipOffset = DEFAULT_HIP_OFFSET_STUDS,
		}
		state.agentsByLane[botData.lane] = agent

		table.insert(spawnEntries, {
			lane = botData.lane,
			runner = botData.runner,
			profile = botData.profile,
		})

		-- Pembuatan rig R15 (CreateHumanoidModelFromDescription) bisa yield; jalankan asinkron dan cek validitas state sebelum parent.
		task.spawn(function()
			local rig, hipOffset = buildBotRig(agent, eventType, lobbyId)
			if matchStates[lobbyId] ~= state then
				rig:Destroy()
				return
			end
			agent.rig = rig
			agent.hipOffset = hipOffset
			rig.Parent = botFolder
			state.scope:AddInstance(rig)
		end)
	end

	return spawnEntries
end

-- Refleks presisi 20 Hz untuk reaksi pistol start & Chest Lean agar tidak meleset oleh interval keputusan taktis 4 Hz.
function BotRunnerService:StepBotReflexes(
	lobbyId: string,
	eventType: EventType,
	runnersByLane: { [number]: RunnerRuntimeState },
	profilesByLane: { [number]: RunnerPhysicsProfile },
	tickStartSec: number
)
	local state = matchStates[lobbyId]
	if state == nil then
		return
	end

	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)

	for lane, agent in pairs(state.agentsByLane) do
		local runner = runnersByLane[lane]
		local profile = profilesByLane[lane]
		if runner == nil or profile == nil or runner.finishTimeSec ~= nil then
			continue
		end

		if not runner.hasReactedStart and tickStartSec >= agent.plannedReactionSec then
			RunnerPhysicsSimulator.ApplyStartReaction(runner, profile, agent.plannedReactionSec, false)
		end

		if runner.hasReactedStart and not runner.hasLeaned and runner.falseStartLockTimer <= 0 then
			local remaining = raceDistance - runner.distanceMeters
			if remaining > 0 and remaining <= agent.plannedLeanRemainingM then
				RunnerPhysicsSimulator.ApplyChestLean(runner, profile, eventType, tickStartSec)
			end
		end
	end
end

-- AI Taktis BotBrain 4 Hz (dt = 0.25s) memakai data lokal setara HUD pemain; bebas rubber-banding.
function BotRunnerService:StepBotDecisions(
	lobbyId: string,
	eventType: EventType,
	runnersByLane: { [number]: RunnerRuntimeState },
	profilesByLane: { [number]: RunnerPhysicsProfile },
	elapsedRaceSec: number,
	_dt: number
)
	local state = matchStates[lobbyId]
	if state == nil then
		return
	end

	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)
	local driveEndMeters = ModeParams.Slow.drivePhaseEndMeters
	local tieUpReleaseLactic = ModeParams.Coupling.tieUpReleaseLacticBelow
	local overStrideMinMomentum = ModeParams.Coupling.overStrideMomentumBelow

	for lane, agent in pairs(state.agentsByLane) do
		local runner = runnersByLane[lane]
		local profile = profilesByLane[lane]
		if
			runner == nil
			or profile == nil
			or runner.finishTimeSec ~= nil
			or not runner.hasReactedStart
			or runner.falseStartLockTimer > 0
		then
			continue
		end

		local dist = runner.distanceMeters
		local remaining = raceDistance - dist
		local isCurve = TrackSplineUtil.IsGeometricallyOnCurve(eventType, lane, dist)
		local archetypeCfg = BotConfig.Archetypes[agent.archetype]

		local desired: ActiveRunMode
		if dist < driveEndMeters then
			agent.isFlushing = false
			desired = "Slow"
		elseif runner.isTiedUp or (agent.isFlushing and runner.lacticStrain >= tieUpReleaseLactic) then
			agent.isFlushing = true
			desired = "Slow"
		else
			agent.isFlushing = false
			local shouldBackoffLactic = runner.lacticStrain > BotConfig.LacticBackoffThreshold
				and remaining > BotConfig.LacticBackoffMinRemainingMeters
			local inFinalKick = remaining <= FINAL_KICK_REMAINING_M and runner.lacticStrain < FINAL_KICK_MAX_LACTIC
			local blockedByCurve = eventType == "400m"
				and isCurve
				and not archetypeCfg.sprintsOnCurveEarly
				and remaining >= BotConfig.CurveFinalKickRemainingMeters
			local hasMomentumOrHoldingSprint = runner.currentMode == "Sprint"
				or runner.strideMomentum >= archetypeCfg.momentumSprintThreshold
			local canSprintInFinalKick = runner.currentMode == "Sprint"
				or runner.strideMomentum >= overStrideMinMomentum
			local shouldSprint = not shouldBackoffLactic
				and if inFinalKick
					then canSprintInFinalKick
					else (not blockedByCurve and hasMomentumOrHoldingSprint)
			desired = if shouldSprint then "Sprint" else "Run"
		end

		if desired ~= runner.currentMode then
			RunnerPhysicsSimulator.SetRunMode(runner, profile, desired, elapsedRaceSec)
		end
	end
end

function BotRunnerService:SyncBotRigs(
	lobbyId: string,
	eventType: EventType,
	runnersByLane: { [number]: RunnerRuntimeState }
)
	local state = matchStates[lobbyId]
	if state == nil then
		return
	end

	for lane, agent in pairs(state.agentsByLane) do
		local rig = agent.rig
		local runner = runnersByLane[lane]
		if rig ~= nil and rig.Parent ~= nil and runner ~= nil then
			local targetCFrame =
				TrackSplineUtil.GetRunnerCFrame(eventType, lane, runner.distanceMeters, agent.hipOffset)
			rig:PivotTo(targetCFrame)
		end
	end
end

function BotRunnerService:CleanupMatchBots(lobbyId: string)
	local state = matchStates[lobbyId]
	if state == nil then
		return
	end
	matchStates[lobbyId] = nil
	state.scope:Clean()
	table.clear(state.agentsByLane)
end

function BotRunnerService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	ensureBotFolder()

	RunningMatchService:SetBotProvider({
		PopulateBots = function(
			matchId: string,
			eventType: EventType,
			humanProfiles: { PlayerProfile },
			emptyLanes: { number }
		): { BotSpawnEntry }
			return self:SpawnMatchBots(matchId, eventType, humanProfiles, emptyLanes)
		end,
		StepBotReflexes = function(
			matchId: string,
			eventType: EventType,
			runnersByLane: { [number]: RunnerRuntimeState },
			profilesByLane: { [number]: RunnerPhysicsProfile },
			tickStartSec: number
		)
			self:StepBotReflexes(matchId, eventType, runnersByLane, profilesByLane, tickStartSec)
		end,
		StepBots = function(
			matchId: string,
			eventType: EventType,
			runnersByLane: { [number]: RunnerRuntimeState },
			profilesByLane: { [number]: RunnerPhysicsProfile },
			elapsedRaceSec: number,
			dt: number
		)
			self:StepBotDecisions(matchId, eventType, runnersByLane, profilesByLane, elapsedRaceSec, dt)
		end,
		SyncBotRigs = function(matchId: string, eventType: EventType, runnersByLane: { [number]: RunnerRuntimeState })
			self:SyncBotRigs(matchId, eventType, runnersByLane)
		end,
		CleanupBots = function(matchId: string)
			self:CleanupMatchBots(matchId)
		end,
	})
end

function BotRunnerService:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return BotRunnerService
