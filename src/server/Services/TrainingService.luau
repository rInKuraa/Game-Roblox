--!strict

-- Otoritas sesi latihan interaktif di server (SRS FR-TRN-01..03 & Backlog M5.1):
--  * Validasi jarak stasiun TrainingZone (<= 14 studs), kondisi bebas cedera, Energy >= 12, dan saldo Cash >= 25.
--  * Pemotongan atomik 25 Cash di awal sesi + penerbitan TrainingSessionToken sekali pakai + jeda jam/decay.
--  * Pemutus timeout otoritatif 47 detik (maxDurationSec + 2s) tanpa refund Cash maupun potong Energy/Fatigue.
--  * Anti-cheat SubmitTrainingResult: kepemilikan token, durasi [15s, 47s], skor [0, 1000], rumus StatGain + DiminishingFactor.
--  * Pembatalan sesi (CancelTraining): kembali ke EverydayATDC tanpa refund Cash dan tanpa menyentuh Energy/Fatigue/streak.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local AttributeConfig = require(Shared.Config.AttributeConfig)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local FormulaPreviewUtil = require(Shared.Util.FormulaPreviewUtil)
local MathUtil = require(Shared.Util.MathUtil)

local ZoneValidationSystem = require(script.Parent.Parent.Systems.ZoneValidationSystem)
local AttributeService = require(script.Parent.AttributeService)
local ConditionService = require(script.Parent.ConditionService)
local EconomyService = require(script.Parent.EconomyService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type DrillDefinition = TrainingConfig.DrillDefinition
type MainAttributeId = PlayerProfileTypes.MainAttributeId
type PlayerProfile = PlayerProfileTypes.PlayerProfile
type TrainingSessionToken = RunningMatchTypes.TrainingSessionToken
type RequestStartTrainingResponse = NetworkTypes.RequestStartTrainingResponse
type SubmitTrainingResultResponse = NetworkTypes.SubmitTrainingResultResponse
type CancelTrainingResponse = NetworkTypes.CancelTrainingResponse

local TIMEOUT_GRACE_SEC = 2

local activeTokensByUser: { [number]: TrainingSessionToken } = {}

local isInitialized = false
local isStarted = false

local function isFiniteNonNegativeNumber(value: any): boolean
	return typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge and value >= 0
end

local function isNonNegativeInteger(value: any): boolean
	return isFiniteNonNegativeNumber(value) and math.floor(value :: number) == value
end

local function isValidRawScore(value: any): boolean
	return typeof(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value >= TrainingConfig.MinRawScore
		and value <= TrainingConfig.MaxRawScore
end

local function validateTrainingTelemetry(
	token: TrainingSessionToken,
	validScore: number,
	elapsed: number,
	telemetry: any
): boolean
	if type(telemetry) ~= "table" then
		return false
	end

	local inputCount = telemetry.inputCount
	local hitCount = telemetry.hitCount
	local missCount = telemetry.missCount
	local activeDurationSec = telemetry.activeDurationSec
	local maxCombo = telemetry.maxCombo

	if
		not isNonNegativeInteger(inputCount)
		or not isNonNegativeInteger(hitCount)
		or not isNonNegativeInteger(missCount)
		or not isFiniteNonNegativeNumber(activeDurationSec)
		or not isNonNegativeInteger(maxCombo)
	then
		return false
	end

	local drillDef = TrainingConfig.Drills[token.drillId]
	if drillDef == nil or drillDef.telemetryBounds == nil then
		return false
	end
	local bounds = drillDef.telemetryBounds

	local inputs = inputCount :: number
	local hits = hitCount :: number
	local misses = missCount :: number
	local activeDur = activeDurationSec :: number
	local combo = maxCombo :: number

	if combo > hits then
		return false
	end

	-- Toleransi jeda eksplisit: durasi aktif >= minActiveDurationSec dan <= elapsed + 2.0s
	if activeDur < bounds.minActiveDurationSec then
		return false
	end
	if activeDur > (elapsed + TrainingConfig.TelemetryDurationGraceSec) then
		return false
	end
	if activeDur > (token.maxDurationSec + TIMEOUT_GRACE_SEC) then
		return false
	end

	local maxAllowedInputs = bounds.maxInputsPerSec * math.max(activeDur, 1) + TrainingConfig.TelemetryInputMargin
	if inputs > maxAllowedInputs then
		return false
	end

	if (hits + misses) > (inputs + TrainingConfig.TelemetryHitMissMargin) then
		return false
	end

	if validScore > 0 then
		if inputs < bounds.minInputsForAnyScore or hits <= 0 then
			return false
		end
		if validScore > (hits * bounds.maxScorePerHitCap) then
			return false
		end
	end

	return true
end

local function resolveDrillForAttribute(attributeId: MainAttributeId, requestedDrillId: any): DrillDefinition?
	local targetDrillId: string? = nil
	if requestedDrillId ~= nil then
		if type(requestedDrillId) ~= "string" then
			return nil
		end
		targetDrillId = requestedDrillId
	else
		targetDrillId = TrainingConfig.CoreDrillByAttribute[attributeId]
	end

	if targetDrillId == nil then
		return nil
	end

	local drillDef = TrainingConfig.Drills[targetDrillId]
	if drillDef == nil or drillDef.attributeId ~= attributeId or not drillDef.enabledInMvp then
		return nil
	end

	return drillDef
end

local function ensureDailyTrackerSynced(player: Player, profile: PlayerProfile)
	if profile.trainingTracker.lastResetDay == profile.clock.careerDaysElapsed then
		return
	end

	PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
		targetProfile.trainingTracker.lastResetDay = targetProfile.clock.careerDaysElapsed
		for _, attrId in AttributeConfig.MainAttributesOrder do
			targetProfile.trainingTracker.dailyStreakByAttr[attrId] = 0
		end
	end)
end

local function clearPlayerToken(userId: number)
	activeTokensByUser[userId] = nil
end

local TrainingService = {
	Name = "TrainingService",
}

function TrainingService:HasActiveSession(player: Player): boolean
	return activeTokensByUser[player.UserId] ~= nil
end

function TrainingService:GetActiveToken(player: Player): TrainingSessionToken?
	return activeTokensByUser[player.UserId]
end

function TrainingService:StartSession(
	player: Player,
	attributeId: MainAttributeId,
	requestedDrillId: any
): RequestStartTrainingResponse
	-- a. Validasi attributeId & definisi drill di TrainingConfig
	if not AttributeService:IsValidMainAttribute(attributeId) then
		return {
			ok = false,
			reason = "InvalidAttribute",
			sessionId = nil,
			drillId = nil,
		}
	end

	local drillDef = resolveDrillForAttribute(attributeId, requestedDrillId)
	if drillDef == nil then
		return {
			ok = false,
			reason = "InvalidDrill",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- b. Profil termuat, state == EverydayATDC, dan tidak memiliki token sesi aktif
	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		return {
			ok = false,
			reason = "ProfileNotReady",
			sessionId = nil,
			drillId = nil,
		}
	end

	local userId = player.UserId
	if activeTokensByUser[userId] ~= nil then
		return {
			ok = false,
			reason = "AlreadyInTraining",
			sessionId = nil,
			drillId = nil,
		}
	end

	if not PlayerStateService:IsInEverydayATDC(player) then
		return {
			ok = false,
			reason = "InvalidState",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- c. Validasi jarak pemain <= 14 studs dari anchor stasiun latihan terkait
	local inRange, distanceReason = ZoneValidationSystem.ValidateTrainingStation(player, attributeId)
	if not inRange then
		return {
			ok = false,
			reason = distanceReason or "TooFar",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- d. Tidak sedang mengalami cedera aktif
	if profile.condition.activeInjury ~= nil then
		return {
			ok = false,
			reason = "Injured",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- e. Energy mencukupi (>= 12)
	if profile.condition.energy < TrainingConfig.EnergyCost then
		return {
			ok = false,
			reason = "InsufficientEnergy",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- f. Saldo Cash mencukupi (>= 25)
	if not EconomyService:CanAfford(player, TrainingConfig.SessionFeeCash) then
		return {
			ok = false,
			reason = "InsufficientCash",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- Transisi atomik ke InTrainingMiniGame (menjeda CharacterClockService & decay pasif ConditionService)
	local transitioned =
		PlayerStateService:TryTransition(player, "EverydayATDC", "InTrainingMiniGame", "Training_" .. attributeId)
	if not transitioned then
		return {
			ok = false,
			reason = "InvalidState",
			sessionId = nil,
			drillId = nil,
		}
	end

	-- Potong 25 Cash secara atomik (SpendCash juga mencatat transactionLog & mengirim ProfileUpdated)
	local spendOk, _newCash, spendReason =
		EconomyService:SpendCash(player, TrainingConfig.SessionFeeCash, "Training_" .. attributeId)
	if not spendOk then
		PlayerStateService:ResetToATDC(player, "TrainingSpendFailed")
		return {
			ok = false,
			reason = spendReason or "InsufficientCash",
			sessionId = nil,
			drillId = nil,
		}
	end

	local sessionId = HttpService:GenerateGUID(false)
	local minDurationSec = drillDef.minDurationSec
	local maxDurationSec = drillDef.maxDurationSec

	local token: TrainingSessionToken = {
		sessionId = sessionId,
		userId = userId,
		attributeId = attributeId,
		drillId = drillDef.id,
		startedAt = os.clock(),
		minDurationSec = minDurationSec,
		maxDurationSec = maxDurationSec,
	}
	activeTokensByUser[userId] = token

	-- Pemutus timeout otoritatif (45 + 2 = 47 detik grace period): tanpa refund Cash & tanpa potong Energy/Fatigue
	task.delay(maxDurationSec + TIMEOUT_GRACE_SEC, function()
		local currentToken = activeTokensByUser[userId]
		if currentToken == nil or currentToken.sessionId ~= sessionId then
			return
		end

		activeTokensByUser[userId] = nil
		if player.Parent == Players and PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingTimeout")
		end
	end)

	return {
		ok = true,
		reason = nil,
		sessionId = sessionId,
		drillId = drillDef.id,
	}
end

function TrainingService:SubmitResult(
	player: Player,
	sessionId: string,
	rawScore: any,
	telemetry: any
): SubmitTrainingResultResponse
	local userId = player.UserId
	local token = activeTokensByUser[userId]

	if token == nil or token.sessionId ~= sessionId then
		if token == nil and PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingSessionExpired")
		end
		return {
			ok = false,
			reason = "SessionExpired",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	-- Validasi anti-cheat tipe & rentang rawScore [0, 1000]
	if not isValidRawScore(rawScore) then
		activeTokensByUser[userId] = nil
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingInvalidScore")
		end
		return {
			ok = false,
			reason = "InvalidScore",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	local validScore =
		math.clamp(math.floor((rawScore :: number) + 0.5), TrainingConfig.MinRawScore, TrainingConfig.MaxRawScore)
	local elapsed = os.clock() - token.startedAt

	-- Validasi durasi minimal (15s) & batas atas grace period (47s)
	if elapsed < token.minDurationSec then
		activeTokensByUser[userId] = nil
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingDurationTooShort")
		end
		return {
			ok = false,
			reason = "DurationTooShort",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	if elapsed > (token.maxDurationSec + TIMEOUT_GRACE_SEC) then
		activeTokensByUser[userId] = nil
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingSessionExpired")
		end
		return {
			ok = false,
			reason = "SessionExpired",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	-- Cross-check telemetri anti-cheat terhadap batas kewajaran drill & toleransi jeda modal batal
	if not validateTrainingTelemetry(token, validScore, elapsed, telemetry) then
		activeTokensByUser[userId] = nil
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingInvalidTelemetry")
		end
		return {
			ok = false,
			reason = "InvalidTelemetry",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	-- Hapus token sekali pakai segera sebelum mutasi data untuk mencegah double submit / race condition
	activeTokensByUser[userId] = nil

	local profile = PlayerDataService:GetProfile(player)
	if profile == nil then
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingProfileMissing")
		end
		return {
			ok = false,
			reason = "ProfileNotReady",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	-- Sinkronisasi defensif Diminishing Returns terhadap hari karakter saat ini
	ensureDailyTrackerSynced(player, profile)

	local refreshedProfile = PlayerDataService:GetProfile(player)
	if refreshedProfile == nil then
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingProfileMissing")
		end
		return {
			ok = false,
			reason = "ProfileNotReady",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	local attributeId = token.attributeId :: MainAttributeId
	local tierResult = FormulaPreviewUtil.resolveTrainingPerformanceTier(validScore)
	local streakCount = refreshedProfile.trainingTracker.dailyStreakByAttr[attributeId] or 0
	local clampedStreakIdx = math.min(math.max(0, math.floor(streakCount)), TrainingConfig.MaxDiminishingStreakIndex)
	local diminishingFactor = TrainingConfig.DiminishingMultipliers[clampedStreakIdx] or 0.40

	local conditionModifiers = ConditionService:GetConditionModifiers(player)
	local conditionMod = if conditionModifiers ~= nil then conditionModifiers.conditionMod else 1.00
	local hungerMod = ConditionService:GetHungerTrainingModifier(player)

	local scoreNorm = TrainingConfig.ScoreNormBase
		+ TrainingConfig.ScoreNormScale * (validScore / TrainingConfig.MaxRawScore)
	local rawStatGain = TrainingConfig.BaseGain
		* scoreNorm
		* tierResult.multiplier
		* conditionMod
		* diminishingFactor
		* hungerMod
		* TrainingConfig.DefaultFacilityMod
	local computedGain = MathUtil.round2(math.max(0, rawStatGain))

	local attrOk = false
	local appliedGain: number? = nil
	local newAttrValue: number? = nil
	local attrReason: string? = nil

	PlayerDataService:RunBatch(player, function()
		-- 1. Naikkan atribut utama via AttributeService (clamp [1, 100], hitung ulang OverallRating & CareerStage)
		attrOk, appliedGain, newAttrValue, attrReason =
			AttributeService:AddMainAttribute(player, attributeId, computedGain)
		if not attrOk or newAttrValue == nil then
			return
		end

		-- 2. Terapkan biaya kondisi via ConditionService (Energy -= 12, Fatigue += 10, Fitness += 0.5)
		ConditionService:ApplyTrainingCost(player)

		-- 3. Tambah streak harian atribut & total sesi latihan (sekaligus push ProfileUpdated terbaru)
		PlayerDataService:ModifyProfile(player, function(targetProfile: PlayerProfile)
			local currentStreak = targetProfile.trainingTracker.dailyStreakByAttr[attributeId] or 0
			targetProfile.trainingTracker.dailyStreakByAttr[attributeId] = currentStreak + 1
			targetProfile.statsSummary.totalTrainingSessions += 1
		end)
	end)

	if not attrOk or newAttrValue == nil then
		if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingAttrFailed")
		end
		return {
			ok = false,
			reason = attrReason or "AttributeUpdateFailed",
			tier = nil,
			statGain = nil,
			newValue = nil,
		}
	end

	-- 4. Kembalikan state pemain ke EverydayATDC
	PlayerStateService:ResetToATDC(player, "TrainingCompleted_" .. attributeId)

	return {
		ok = true,
		reason = nil,
		tier = tierResult.name,
		statGain = appliedGain or computedGain,
		newValue = newAttrValue,
	}
end

function TrainingService:CancelSession(player: Player, sessionId: string): CancelTrainingResponse
	local userId = player.UserId
	local token = activeTokensByUser[userId]

	if token == nil or token.sessionId ~= sessionId then
		if token == nil and PlayerStateService:GetState(player) == "InTrainingMiniGame" then
			PlayerStateService:ResetToATDC(player, "TrainingCancelRecover")
		end
		return {
			ok = false,
			reason = "SessionNotFound",
		}
	end

	-- Hapus token & kembalikan ke EverydayATDC; 25 Cash hangus dan Energy/Fatigue/streak tidak disentuh
	activeTokensByUser[userId] = nil
	if PlayerStateService:GetState(player) == "InTrainingMiniGame" then
		PlayerStateService:ResetToATDC(player, "TrainingCancelled")
	end

	return {
		ok = true,
		reason = nil,
	}
end

function TrainingService:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	PlayerDataService:OnProfileReleasing(function(player: Player, _profile: PlayerProfile)
		clearPlayerToken(player.UserId)
	end)

	local startRemote = Remotes.GetFunction("RequestStartTraining")
	startRemote.OnServerInvoke = function(player: Player, payload: any): RequestStartTrainingResponse
		if not Remotes.CheckRateLimit(player, "RequestStartTraining") then
			return {
				ok = false,
				reason = "RateLimited",
				sessionId = nil,
				drillId = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.attributeId) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
				sessionId = nil,
				drillId = nil,
			}
		end

		if not AttributeService:IsValidMainAttribute(payload.attributeId) then
			return {
				ok = false,
				reason = "InvalidAttribute",
				sessionId = nil,
				drillId = nil,
			}
		end

		return self:StartSession(player, payload.attributeId :: MainAttributeId, payload.drillId)
	end

	local submitRemote = Remotes.GetFunction("SubmitTrainingResult")
	submitRemote.OnServerInvoke = function(player: Player, payload: any): SubmitTrainingResultResponse
		if not Remotes.CheckRateLimit(player, "SubmitTrainingResult") then
			return {
				ok = false,
				reason = "RateLimited",
				tier = nil,
				statGain = nil,
				newValue = nil,
			}
		end

		if type(payload) ~= "table" or type(payload.sessionId) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
				tier = nil,
				statGain = nil,
				newValue = nil,
			}
		end

		return self:SubmitResult(player, payload.sessionId, payload.rawScore, payload.telemetry)
	end

	local cancelRemote = Remotes.GetFunction("CancelTraining")
	cancelRemote.OnServerInvoke = function(player: Player, payload: any): CancelTrainingResponse
		if not Remotes.CheckRateLimit(player, "CancelTraining") then
			return {
				ok = false,
				reason = "RateLimited",
			}
		end

		if type(payload) ~= "table" or type(payload.sessionId) ~= "string" then
			return {
				ok = false,
				reason = "InvalidPayload",
			}
		end

		return self:CancelSession(player, payload.sessionId)
	end
end

function TrainingService:Start()
	if isStarted then
		return
	end
	isStarted = true

	Players.PlayerRemoving:Connect(function(player: Player)
		clearPlayerToken(player.UserId)
	end)
end

return TrainingService
