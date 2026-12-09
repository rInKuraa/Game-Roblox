--!strict

-- Simulator fisika lari 3-tombol interdependen (Slow / Run / Sprint) murni di server (SRS FR-RACE-03..07):
--  * Persamaan diskrit 20 Hz (dt = 0.05s), bebas dependensi Roblox Instance sehingga mudah diuji & dipakai ulang Bot (M7).
--  * Reaksi pistol start (FalseStart / PerfectStart / NormalStart / AutoStartFallback 0.60s).
--  * Coupling antar mode: Slow (Drive 0-15m / Lactic Flush -18/dtk), Run (Momentum +22/dtk),
--    Sprint (Lactic +14..22/dtk), SlingshotSurge (>= 85), OverStride (< 50), Tie-Up (>= 100 -> pulih < 65).
--  * Penalti tikungan 400m berbasis Agility & aksi Chest Lean dengan interpolasi finis sub-tick (0.001s).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local RunningMatchConfig = require(Shared.Config.RunningMatchConfig)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)
local TrackSplineUtil = require(Shared.Util.TrackSplineUtil)

type MainAttributes = PlayerProfileTypes.MainAttributes
type RunningSportAttributes = PlayerProfileTypes.RunningSportAttributes
type ConditionSnapshot = PlayerProfileTypes.ConditionSnapshot
type ActiveRunMode = RunningMatchTypes.ActiveRunMode
type BotArchetype = RunningMatchTypes.BotArchetype
type EventType = RunningMatchTypes.EventType
type RunnerRuntimeState = RunningMatchTypes.RunnerRuntimeState
type RunnerSnapshot = RunningMatchTypes.RunnerSnapshot

export type RunnerPhysicsProfile = {
	Strength: number,
	Speed: number,
	Stamina: number,
	Agility: number,
	Coordination: number,
	SprintTechnique: number,
	EnduranceRunning: number,
	RunningEfficiency: number,
	conditionMod: number,
	startRaceStaminaRatio: number,
	conditionLacticMult: number,
	baseTopSpeed: number,
	effectiveMaxSpeed: number,
	baseAccel: number,
	transitionResponsiveness: number,
	momentumChargeBonus: number,
	lacticResistance: number,
}

export type StartReactionOutcome = "PerfectStart" | "NormalStart" | "FalseStart" | "Ignored"

export type ModeTransitionTag =
	"SlingshotSurge"
	| "OverStride"
	| "HighSprintDrop"
	| "TiedUpRejected"
	| "Locked"
	| "Finished"

export type ChestLeanOutcome = "IdealLean" | "Stumble" | "EarlyNeutral" | "Ignored"

export type StepRunnerResult = {
	enteredTieUp: boolean,
	exitedTieUp: boolean,
	justFinished: boolean,
	autoStarted: boolean,
	isCurve: boolean,
}

local StatScaling = RunningMatchConfig.RunnerStatScaling
local StartReactionCfg = RunningMatchConfig.StartReaction
local ModeParams = RunningMatchConfig.ModeParams
local SlowCfg = ModeParams.Slow
local RunCfg = ModeParams.Run
local SprintCfg = ModeParams.Sprint
local CouplingCfg = ModeParams.Coupling
local ChestLeanCfg = RunningMatchConfig.ChestLean

local POST_FINISH_RUNOUT_METERS = 10.0
local POST_FINISH_DECEL_MULT = 1.45
local TIMER_EPSILON = 1e-6

local function round1(value: number): number
	return math.floor(value * 10 + 0.5) / 10
end

local function decayTimer(value: number, dt: number): number
	local remaining = value - dt
	if remaining <= TIMER_EPSILON then
		return 0
	end
	return remaining
end

local function getSlingshotCooldownTimer(runner: RunnerRuntimeState): number
	local internal = runner :: any
	local value = internal.slingshotCooldownTimer
	return if type(value) == "number" then value else 0
end

local function setSlingshotCooldownTimer(runner: RunnerRuntimeState, value: number)
	local internal = runner :: any
	internal.slingshotCooldownTimer = value
end

local function computeCurvePenalty(
	onCurve: boolean,
	basePenalty: number,
	agilityBonusScale: number,
	efficiencyBonusScale: number,
	profile: RunnerPhysicsProfile
): number
	if not onCurve then
		return 1.00
	end
	return math.min(
		1.00,
		basePenalty
			+ (profile.Agility / 100) * agilityBonusScale
			+ (profile.RunningEfficiency / 100) * efficiencyBonusScale
	)
end

local RunnerPhysicsSimulator = {}

-- Menyusun profil fisika terhitung dari 5 atribut utama, 3 atribut lari, dan ConditionTier saat lomba dimulai.
function RunnerPhysicsSimulator.BuildPhysicsProfile(
	mainAttrs: MainAttributes,
	runningAttrs: RunningSportAttributes,
	condition: ConditionSnapshot?
): RunnerPhysicsProfile
	local conditionMod = 1.00
	local startRaceStaminaRatio = 1.00
	local conditionLacticMult = 1.00

	if condition ~= nil then
		local mods = FormulaPreviewUtil.getConditionModifiers(condition)
		conditionMod = if mods.conditionMod > 0 then mods.conditionMod else 0.78
		startRaceStaminaRatio = if mods.startRaceStaminaRatio > 0 then mods.startRaceStaminaRatio else 0.70
		conditionLacticMult = if mods.lacticRateMult > 0 then mods.lacticRateMult else 1.50
	end

	local strength = math.clamp(mainAttrs.Strength, 1, 100)
	local speed = math.clamp(mainAttrs.Speed, 1, 100)
	local stamina = math.clamp(mainAttrs.Stamina, 1, 100)
	local agility = math.clamp(mainAttrs.Agility, 1, 100)
	local coordination = math.clamp(mainAttrs.Coordination, 1, 100)
	local sprintTech = math.clamp(runningAttrs.SprintTechnique, 1, 100)
	local enduranceRun = math.clamp(runningAttrs.EnduranceRunning, 1, 100)
	local runningEff = math.clamp(runningAttrs.RunningEfficiency, 1, 100)

	-- SRS FR-RACE-03
	local baseTopSpeed = StatScaling.BaseTopSpeedMin
		+ (speed / 100) * StatScaling.SpeedTopSpeedScale
		+ (sprintTech / 100) * StatScaling.SprintTechTopSpeedScale
	local effectiveMaxSpeed = baseTopSpeed * conditionMod
	local baseAccel = StatScaling.BaseAccelMin
		+ (strength / 100) * StatScaling.StrengthAccelScale
		+ (sprintTech / 100) * StatScaling.SprintTechAccelScale
	local transitionResponsiveness = StatScaling.TransitionRespBase
		+ (agility / 100) * StatScaling.AgilityTransitionScale
	local momentumChargeBonus = StatScaling.MomentumChargeBase
		+ (coordination / 100) * StatScaling.CoordinationMomentumScale
	local lacticResistance = math.clamp(
		StatScaling.LacticResistanceBase
			- (stamina / 100) * StatScaling.StaminaLacticMitigation
			- (enduranceRun / 100) * StatScaling.EnduranceLacticMitigation,
		0.50,
		1.00
	)

	return {
		Strength = strength,
		Speed = speed,
		Stamina = stamina,
		Agility = agility,
		Coordination = coordination,
		SprintTechnique = sprintTech,
		EnduranceRunning = enduranceRun,
		RunningEfficiency = runningEff,
		conditionMod = conditionMod,
		startRaceStaminaRatio = startRaceStaminaRatio,
		conditionLacticMult = conditionLacticMult,
		baseTopSpeed = baseTopSpeed,
		effectiveMaxSpeed = effectiveMaxSpeed,
		baseAccel = baseAccel,
		transitionResponsiveness = transitionResponsiveness,
		momentumChargeBonus = momentumChargeBonus,
		lacticResistance = lacticResistance,
	}
end

function RunnerPhysicsSimulator.CreateRunnerState(
	lane: number,
	displayName: string,
	isBot: boolean,
	userId: number?,
	archetype: BotArchetype?,
	profile: RunnerPhysicsProfile
): RunnerRuntimeState
	local state: RunnerRuntimeState = {
		lane = TrackSplineUtil.ClampLane(lane),
		isBot = isBot,
		userId = userId,
		displayName = displayName,
		archetype = archetype,
		distanceMeters = 0,
		currentSpeed = 0,
		currentMode = "Idle",
		raceStamina = MathUtil.round2(100 * profile.startRaceStaminaRatio),
		strideMomentum = 0,
		lacticStrain = 0,
		isTiedUp = false,
		didTieUp = false,
		wasFromHighSprint = false,
		slingshotTimer = 0,
		overStrideTimer = 0,
		leanStumbleTimer = 0,
		falseStartLockTimer = 0,
		hasReactedStart = false,
		hasLeaned = false,
		finishTimeSec = nil,
	}
	setSlingshotCooldownTimer(state, 0)
	return state
end

-- Memproses reaksi tombol start terhadap pistol (SRS FR-RACE-04).
function RunnerPhysicsSimulator.ApplyStartReaction(
	runner: RunnerRuntimeState,
	profile: RunnerPhysicsProfile,
	reactionTimeSec: number,
	isBeforeGun: boolean
): StartReactionOutcome
	if runner.hasReactedStart or runner.finishTimeSec ~= nil then
		return "Ignored"
	end

	runner.hasReactedStart = true

	if isBeforeGun or reactionTimeSec < StartReactionCfg.FalseStartThresholdSec then
		runner.falseStartLockTimer = StartReactionCfg.FalseStartLockSec
		runner.currentSpeed = 0
		runner.currentMode = "Idle"
		return "FalseStart"
	end

	local agilityBonus = (profile.Agility / 100) * StartReactionCfg.AgilityWindowBonusMaxSec
	local minPerfect =
		math.max(StartReactionCfg.FalseStartThresholdSec, StartReactionCfg.PerfectStartMinSec - agilityBonus)
	local maxPerfect = StartReactionCfg.PerfectStartMaxSec + agilityBonus

	if reactionTimeSec >= minPerfect and reactionTimeSec <= maxPerfect then
		runner.currentSpeed =
			math.min(profile.effectiveMaxSpeed, runner.currentSpeed + StartReactionCfg.PerfectStartSpeedImpulse)
		runner.strideMomentum = math.clamp(runner.strideMomentum + StartReactionCfg.PerfectStartMomentumBonus, 0, 100)
		runner.currentMode = "Slow"
		return "PerfectStart"
	end

	runner.currentMode = "Slow"
	return "NormalStart"
end

-- Memproses pergantian mode Slow / Run / Sprint beserta aturan coupling (SRS FR-RACE-05).
function RunnerPhysicsSimulator.SetRunMode(
	runner: RunnerRuntimeState,
	profile: RunnerPhysicsProfile,
	targetMode: ActiveRunMode,
	elapsedRaceSec: number
): (boolean, ModeTransitionTag?)
	if runner.finishTimeSec ~= nil then
		return false, "Finished"
	end

	if runner.falseStartLockTimer > 0 then
		return false, "Locked"
	end

	-- Jika pemain langsung menekan tombol mode setelah jendela false-start tanpa menekan START!, lakukan start normal.
	if not runner.hasReactedStart then
		if elapsedRaceSec < StartReactionCfg.FalseStartThresholdSec then
			return false, "Locked"
		end
		runner.hasReactedStart = true
		runner.currentMode = "Slow"
	end

	if targetMode == "Sprint" and runner.isTiedUp then
		if runner.currentMode == "Sprint" then
			runner.currentMode = "Run"
		end
		return false, "TiedUpRejected"
	end

	local prevMode = runner.currentMode
	if prevMode == targetMode then
		return true, nil
	end

	local transitionTag: ModeTransitionTag? = nil

	if targetMode == "Sprint" then
		runner.wasFromHighSprint = false
		if
			prevMode == "Run"
			and runner.strideMomentum >= CouplingCfg.slingshotMomentumThreshold
			and getSlingshotCooldownTimer(runner) <= 0
		then
			runner.slingshotTimer = CouplingCfg.slingshotDurationSec
			runner.strideMomentum = math.max(0, runner.strideMomentum - CouplingCfg.slingshotMomentumCost)
			setSlingshotCooldownTimer(runner, CouplingCfg.slingshotCooldownSec)
			runner.overStrideTimer = 0
			transitionTag = "SlingshotSurge"
		elseif runner.strideMomentum < CouplingCfg.overStrideMomentumBelow then
			runner.overStrideTimer = CouplingCfg.overStrideDurationSec
			runner.slingshotTimer = 0
			transitionTag = "OverStride"
		end
	elseif targetMode == "Slow" then
		local highSprintThreshold = SlowCfg.highSprintDropThresholdRatio * profile.effectiveMaxSpeed
		if runner.currentSpeed > highSprintThreshold then
			runner.wasFromHighSprint = true
			transitionTag = "HighSprintDrop"
		else
			runner.wasFromHighSprint = false
		end
	else
		-- Transisi ke Run membersihkan penanda jatuh mendadak dari Sprint ke Slow
		runner.wasFromHighSprint = false
	end

	runner.currentMode = targetMode
	return true, transitionTag
end

-- Aksi Chest Lean 1x per lomba pada meter terakhir (SRS FR-RACE-07).
function RunnerPhysicsSimulator.ApplyChestLean(
	runner: RunnerRuntimeState,
	profile: RunnerPhysicsProfile,
	eventType: EventType,
	currentRaceSec: number
): (ChestLeanOutcome, number)
	if runner.hasLeaned or runner.finishTimeSec ~= nil then
		return "Ignored", 0
	end
	if not runner.hasReactedStart or runner.falseStartLockTimer > 0 then
		return "Ignored", 0
	end

	runner.hasLeaned = true

	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)
	local remaining = raceDistance - runner.distanceMeters
	local idealMax = ChestLeanCfg.IdealMaxBaseMeters
		+ (profile.Coordination / 100) * ChestLeanCfg.CoordinationIdealBonusMeters

	if remaining > 0 and remaining <= idealMax then
		local optimalPoint = idealMax * 0.45
		local timingQuality = 1 - math.clamp(math.abs(remaining - optimalPoint) / math.max(0.01, idealMax), 0, 1)
		local coordQuality = profile.Coordination / 100
		local blend = math.clamp(0.55 * timingQuality + 0.45 * coordQuality, 0, 1)
		local reachBonus =
			MathUtil.round2(MathUtil.lerp(ChestLeanCfg.ReachBonusMinMeters, ChestLeanCfg.ReachBonusMaxMeters, blend))

		runner.distanceMeters += reachBonus
		if runner.distanceMeters >= raceDistance then
			runner.finishTimeSec = MathUtil.round3(math.max(0.001, currentRaceSec))
		end
		return "IdealLean", reachBonus
	elseif remaining > ChestLeanCfg.StumbleDistanceAboveMeters then
		runner.leanStumbleTimer = ChestLeanCfg.StumbleDurationSec
		return "Stumble", 0
	end

	return "EarlyNeutral", 0
end

-- Satu langkah diskrit fisika (dt = 0.05s) untuk satu pelari (SRS FR-RACE-06 & FR-RACE-07).
function RunnerPhysicsSimulator.StepRunner(
	runner: RunnerRuntimeState,
	profile: RunnerPhysicsProfile,
	eventType: EventType,
	tickStartSec: number,
	dt: number
): StepRunnerResult
	local raceDistance = TrackSplineUtil.GetEventDistanceMeters(eventType)
	local result: StepRunnerResult = {
		enteredTieUp = false,
		exitedTieUp = false,
		justFinished = false,
		autoStarted = false,
		isCurve = false,
	}

	-- Pelari yang sudah finis tetap melambat mulus di area run-out tanpa mengubah finishTimeSec
	if runner.finishTimeSec ~= nil then
		if runner.currentSpeed > 0 then
			runner.currentSpeed =
				MathUtil.approach(runner.currentSpeed, 0, StatScaling.NaturalDecelPerSec * POST_FINISH_DECEL_MULT * dt)
			runner.distanceMeters =
				math.min(raceDistance + POST_FINISH_RUNOUT_METERS, runner.distanceMeters + runner.currentSpeed * dt)
		end
		return result
	end

	-- Kunci False Start (kecepatan 0 selama 0.35s lalu otomatis masuk Slow)
	if runner.falseStartLockTimer > 0 then
		runner.falseStartLockTimer = decayTimer(runner.falseStartLockTimer, dt)
		runner.currentSpeed = 0
		if runner.falseStartLockTimer <= 0 and runner.currentMode == "Idle" then
			runner.currentMode = "Slow"
		end
		return result
	end

	-- Fallback start otomatis 0.60s agar pelari yang tidak menekan tombol tetap keluar dari blok
	if not runner.hasReactedStart then
		if (tickStartSec + dt) >= StartReactionCfg.AutoStartFallbackSec then
			runner.hasReactedStart = true
			runner.currentMode = "Slow"
			result.autoStarted = true
		else
			runner.currentSpeed = 0
			return result
		end
	end

	if runner.currentMode == "Idle" then
		runner.currentMode = "Slow"
	end

	-- Pengaman agar status Tied-Up tidak pernah menjalankan persamaan Sprint
	if runner.currentMode == "Sprint" and runner.isTiedUp then
		runner.currentMode = "Run"
	end

	local onCurve = TrackSplineUtil.IsGeometricallyOnCurve(eventType, runner.lane, runner.distanceMeters)
	result.isCurve = onCurve

	local hasSlingshot = runner.slingshotTimer > 0
	local hasOverStride = runner.overStrideTimer > 0
	local hasLeanStumble = runner.leanStumbleTimer > 0

	local targetSpeed = 0
	local accel = profile.baseAccel
	local curvePenalty = 1.00

	if runner.currentMode == "Slow" then
		if runner.distanceMeters <= SlowCfg.drivePhaseEndMeters then
			targetSpeed = SlowCfg.driveTargetSpeedRatio * profile.effectiveMaxSpeed
			accel = profile.baseAccel * SlowCfg.driveAccelMult
			if runner.strideMomentum < SlowCfg.driveMomentumCap then
				runner.strideMomentum =
					math.min(SlowCfg.driveMomentumCap, runner.strideMomentum + SlowCfg.driveMomentumGainPerSec * dt)
			end
		else
			targetSpeed = SlowCfg.cruiseTargetSpeedRatio * profile.effectiveMaxSpeed
			accel = profile.baseAccel * SlowCfg.cruiseAccelMult
			local decayPerSec = if runner.wasFromHighSprint
				then SlowCfg.momentumDecayFromHighSprintPerSec
				else SlowCfg.momentumDecayNormalPerSec
			runner.strideMomentum = math.max(0, runner.strideMomentum - decayPerSec * dt)
		end

		runner.raceStamina = math.max(0, runner.raceStamina - SlowCfg.staminaDrainPerSec * dt)
		runner.lacticStrain = math.max(0, runner.lacticStrain - SlowCfg.lacticFlushPerSec * dt)
		curvePenalty = SlowCfg.curvePenalty
	elseif runner.currentMode == "Run" then
		local tieUpMod = if runner.isTiedUp then RunCfg.tiedUpSpeedMult else 1.00
		targetSpeed = RunCfg.targetSpeedRatio * profile.effectiveMaxSpeed * tieUpMod
		accel = profile.baseAccel * RunCfg.accelMult * profile.transitionResponsiveness
		runner.strideMomentum =
			math.min(100, runner.strideMomentum + RunCfg.momentumGainPerSec * profile.momentumChargeBonus * dt)
		runner.raceStamina =
			math.max(0, runner.raceStamina - (RunCfg.staminaDrainPerSec * profile.lacticResistance) * dt)

		local lacticDelta = if runner.lacticStrain < RunCfg.lacticFlushThreshold and not runner.isTiedUp
			then RunCfg.lacticDecayBelowThresholdPerSec
			else RunCfg.lacticCreepAboveThresholdPerSec
		runner.lacticStrain = math.clamp(runner.lacticStrain + lacticDelta * dt, 0, 100)

		curvePenalty = computeCurvePenalty(
			onCurve,
			RunCfg.curvePenaltyBase,
			RunCfg.curveAgilityBonusScale,
			RunCfg.curveEfficiencyBonusScale,
			profile
		)
	elseif runner.currentMode == "Sprint" then
		targetSpeed = (
			SprintCfg.baseTargetSpeedRatio + SprintCfg.sprintTechBonusScale * (profile.SprintTechnique / 100)
		) * profile.effectiveMaxSpeed
		if runner.raceStamina <= 0 then
			local zeroStaminaMult = math.min(
				1.00,
				SprintCfg.zeroStaminaSpeedMult
					+ (profile.RunningEfficiency / 100) * SprintCfg.zeroStaminaEfficiencyBonusScale
			)
			targetSpeed *= zeroStaminaMult
		end

		local accelCoupling = if hasSlingshot
			then CouplingCfg.slingshotAccelMult
			elseif hasOverStride then CouplingCfg.overStrideAccelMult
			else 1.00
		local staminaDrainMod = if hasSlingshot
			then CouplingCfg.slingshotStaminaDrainMult
			elseif hasOverStride then CouplingCfg.overStrideStaminaDrainMult
			else 1.00
		local lacticGainMod = if hasOverStride then CouplingCfg.overStrideLacticGainMult else 1.00

		accel = profile.baseAccel * SprintCfg.accelMult * accelCoupling * profile.transitionResponsiveness
		runner.raceStamina = math.max(
			0,
			runner.raceStamina - (SprintCfg.staminaDrainPerSec * profile.lacticResistance * staminaDrainMod) * dt
		)

		local baseLacticRate = SprintCfg.baseLacticMinPerSec
			+ SprintCfg.baseLacticStaminaSpanPerSec * (1 - profile.Stamina / 100)
		runner.lacticStrain = math.clamp(
			runner.lacticStrain
				+ (baseLacticRate * profile.lacticResistance * profile.conditionLacticMult * lacticGainMod) * dt,
			0,
			100
		)

		curvePenalty = computeCurvePenalty(
			onCurve,
			SprintCfg.curvePenaltyBase,
			SprintCfg.curveAgilityBonusScale,
			SprintCfg.curveEfficiencyBonusScale,
			profile
		)
		runner.strideMomentum = math.max(0, runner.strideMomentum - SprintCfg.momentumDecayPerSec * dt)
	end

	-- Evaluasi transisi status Tie-Up (SRS FR-RACE-05.3)
	if not runner.isTiedUp and runner.lacticStrain >= CouplingCfg.tieUpLacticThreshold then
		runner.isTiedUp = true
		runner.didTieUp = true
		runner.slingshotTimer = 0
		runner.overStrideTimer = 0
		if runner.currentMode == "Sprint" then
			runner.currentMode = "Run"
			-- Terapkan penalti Run -30% segera pada tick saat Tie-Up terpicu
			targetSpeed = RunCfg.targetSpeedRatio * profile.effectiveMaxSpeed * RunCfg.tiedUpSpeedMult
			curvePenalty = computeCurvePenalty(
				onCurve,
				RunCfg.curvePenaltyBase,
				RunCfg.curveAgilityBonusScale,
				RunCfg.curveEfficiencyBonusScale,
				profile
			)
		end
		result.enteredTieUp = true
	elseif runner.isTiedUp and runner.lacticStrain < CouplingCfg.tieUpReleaseLacticBelow then
		runner.isTiedUp = false
		result.exitedTieUp = true
	end

	-- Integrasi kecepatan & jarak dengan interpolasi finis sub-tick 0.001s (SRS FR-RACE-07)
	local stumbleMod = if hasLeanStumble then ChestLeanCfg.StumbleSpeedMult else 1.00
	local effectiveTarget = targetSpeed * curvePenalty * stumbleMod

	if runner.currentSpeed < effectiveTarget then
		runner.currentSpeed = math.min(effectiveTarget, runner.currentSpeed + accel * dt)
	elseif runner.currentSpeed > effectiveTarget then
		runner.currentSpeed = math.max(effectiveTarget, runner.currentSpeed - StatScaling.NaturalDecelPerSec * dt)
	end

	local prevDist = runner.distanceMeters
	local nextDist = prevDist + runner.currentSpeed * dt
	runner.distanceMeters = nextDist

	if nextDist >= raceDistance then
		local deltaDist = nextDist - prevDist
		local frac = if deltaDist > 1e-6 then math.clamp((raceDistance - prevDist) / deltaDist, 0, 1) else 1
		runner.finishTimeSec = MathUtil.round3(math.max(0.001, tickStartSec + frac * dt))
		result.justFinished = true
	end

	-- Kurangi sisa durasi efek aktif pada akhir tick
	if runner.slingshotTimer > 0 then
		runner.slingshotTimer = decayTimer(runner.slingshotTimer, dt)
	end
	local slingshotCooldown = getSlingshotCooldownTimer(runner)
	if slingshotCooldown > 0 then
		setSlingshotCooldownTimer(runner, decayTimer(slingshotCooldown, dt))
	end
	if runner.overStrideTimer > 0 then
		runner.overStrideTimer = decayTimer(runner.overStrideTimer, dt)
	end
	if runner.leanStumbleTimer > 0 then
		runner.leanStumbleTimer = decayTimer(runner.leanStumbleTimer, dt)
	end

	return result
end

function RunnerPhysicsSimulator.BuildRunnerSnapshot(runner: RunnerRuntimeState): RunnerSnapshot
	return {
		lane = runner.lane,
		dist = MathUtil.round2(runner.distanceMeters),
		speed = MathUtil.round2(runner.currentSpeed),
		mode = runner.currentMode,
		stamina = round1(runner.raceStamina),
		momentum = round1(runner.strideMomentum),
		lactic = round1(runner.lacticStrain),
		tiedUp = runner.isTiedUp,
		finished = runner.finishTimeSec ~= nil,
		finishTimeSec = runner.finishTimeSec,
	}
end

return table.freeze(RunnerPhysicsSimulator)
