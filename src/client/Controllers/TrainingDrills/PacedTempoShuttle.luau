--!strict

-- Core Mini-Game 3: Paced Tempo Shuttle (Stamina — Control + Pacing, durasi tepat 22.0 detik).
--  * Indikator detak jantung / pace naik saat pemain MENAHAN Space / tombol sentuh HOLD PACE, dan turun saat dilepas.
--  * Pita zona target hijau bergerak mulus (gelombang sinus + variasi ritme) selama 22.0 detik.
--  * Skor 0..1000 dihitung dari rasio waktu indikator berada di dalam pita target.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DrillUiUtil = require(script.Parent.DrillUiUtil)

type CleanupScope = DrillUiUtil.CleanupScope
type DrillCompleteCallback = DrillUiUtil.DrillCompleteCallback
type DrillModule = DrillUiUtil.DrillModule
type DrillStartContext = DrillUiUtil.DrillStartContext
type TrainingTelemetrySummary = DrillUiUtil.TrainingTelemetrySummary

local Palette = DrillUiUtil.Palette

local TOTAL_DURATION_SEC = 22.0
local CORE_HALF_BAND = 11.0 -- +-11 dari pusat target (skala 0..100)
local EDGE_HALF_BAND = 17.0 -- +-17 zona tepi (kredit parsial)
local FULL_SCORE_RATIO = 0.90

local PacedTempoShuttle: DrillModule = {
	Id = "PacedTempoShuttle",
	Start = function(
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	)
		local function isPaused(): boolean
			return context ~= nil and context.isPaused()
		end
		local accent = Palette.Cyan
		local hud = DrillUiUtil.createHudStrip(container, cleanup, accent)

		local arena = DrillUiUtil.newFrame(
			container,
			"ShuttleArena",
			UDim2.fromScale(0.96, 0.49),
			UDim2.fromScale(0.02, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(arena, 0.06, 0)
		DrillUiUtil.addStroke(arena, accent, 1, 0.55)
		cleanup:AddInstance(arena)

		-- Info BPM & persentase In-Zone
		local bpmLabel = DrillUiUtil.newLabel(
			arena,
			"BpmLabel",
			"DETAK JANTUNG: 145 BPM",
			UDim2.fromScale(0.48, 0.14),
			UDim2.fromScale(0.04, 0.05),
			Palette.TextPrimary,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			11,
			18
		)

		local zoneStatLabel = DrillUiUtil.newLabel(
			arena,
			"ZoneStatLabel",
			"RITME STABIL: 100%",
			UDim2.fromScale(0.44, 0.14),
			UDim2.fromScale(0.52, 0.05),
			Palette.GreenBright,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Right,
			11,
			18
		)

		-- Visual lari bolak-balik (20m Shuttle Run)
		local shuttleLane = DrillUiUtil.newFrame(
			arena,
			"ShuttleLane",
			UDim2.fromScale(0.92, 0.20),
			UDim2.fromScale(0.04, 0.22),
			Color3.fromRGB(30, 58, 138),
			0
		)
		DrillUiUtil.addCorner(shuttleLane, 0.25, 0)
		DrillUiUtil.addStroke(shuttleLane, accent, 1, 0.5)

		local leftCone = DrillUiUtil.newFrame(
			shuttleLane,
			"ConeA",
			UDim2.fromScale(0.015, 0.8),
			UDim2.fromScale(0.05, 0.1),
			Palette.Amber,
			0
		)
		local rightCone = DrillUiUtil.newFrame(
			shuttleLane,
			"ConeB",
			UDim2.fromScale(0.015, 0.8),
			UDim2.fromScale(0.935, 0.1),
			Palette.Amber,
			0
		)
		local _ = leftCone
		local _ = rightCone

		local shuttleRunner = DrillUiUtil.newFrame(
			shuttleLane,
			"ShuttleRunner",
			UDim2.fromScale(0.045, 0.72),
			UDim2.fromScale(0.5, 0.5),
			Palette.GreenBright,
			0
		)
		shuttleRunner.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addCorner(shuttleRunner, 0.4, 0)
		DrillUiUtil.addStroke(shuttleRunner, Palette.TextPrimary, 1.5, 0.1)

		-- Pita Target Bergerak & Indikator Pace (0..100)
		local gaugeHint = DrillUiUtil.newLabel(
			arena,
			"GaugeHint",
			"TAHAN TOMBOL UNTUK NAIK · LEPAS UNTUK TURUN — JAGA DI PITA HIJAU!",
			UDim2.fromScale(0.92, 0.12),
			UDim2.fromScale(0.04, 0.47),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			10,
			16
		)
		local _ = gaugeHint

		local paceGauge = DrillUiUtil.newFrame(
			arena,
			"PaceGauge",
			UDim2.fromScale(0.92, 0.26),
			UDim2.fromScale(0.04, 0.64),
			Palette.BgTrack,
			0
		)
		DrillUiUtil.addCorner(paceGauge, 0.32, 0)
		DrillUiUtil.addStroke(paceGauge, Palette.TextMuted, 1, 0.5)

		local edgeBand = DrillUiUtil.newFrame(
			paceGauge,
			"EdgeTargetBand",
			UDim2.fromScale((EDGE_HALF_BAND * 2) / 100, 1),
			UDim2.fromScale(0.5, 0.5),
			Palette.Amber,
			0.58
		)
		edgeBand.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addCorner(edgeBand, 0.32, 0)

		local coreBand = DrillUiUtil.newFrame(
			paceGauge,
			"CoreTargetBand",
			UDim2.fromScale((CORE_HALF_BAND * 2) / 100, 1),
			UDim2.fromScale(0.5, 0.5),
			Palette.Green,
			0.2
		)
		coreBand.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addCorner(coreBand, 0.32, 0)
		DrillUiUtil.addStroke(coreBand, Palette.GreenBright, 1.2, 0.25)

		local paceMarker = DrillUiUtil.newFrame(
			paceGauge,
			"PaceMarker",
			UDim2.fromScale(0.024, 1.26),
			UDim2.fromScale(0.5, 0.5),
			Palette.TextPrimary,
			0
		)
		paceMarker.AnchorPoint = Vector2.new(0.5, 0.5)
		paceMarker.ZIndex = 6
		DrillUiUtil.addCorner(paceMarker, 0.45, 0)
		local markerStroke = DrillUiUtil.addStroke(paceMarker, Palette.GreenBright, 2, 0)

		-- Tombol HOLD PACE besar ramah jempol Mobile & Mouse PC
		local holdButton = DrillUiUtil.newActionButton(
			container,
			"HoldPaceButton",
			"HOLD PACE  [TAHAN SPACE / SENTUH]",
			UDim2.fromScale(0.76, 0.22),
			UDim2.fromScale(0.5, 0.88),
			Color3.fromRGB(3, 105, 161),
			accent
		)
		holdButton.AutoButtonColor = false
		DrillUiUtil.addSizeConstraint(holdButton, Vector2.new(180, 48), Vector2.new(640, 110))
		cleanup:AddInstance(holdButton)

		-- Pelacakan status tahan independen (PC multi-key + Mobile multi-touch / slide-out bebas stuck)
		local heldKeys: { [Enum.KeyCode]: boolean } = {}
		local isPointerHeld = false

		local function isHolding(): boolean
			return isPointerHeld or next(heldKeys) ~= nil
		end

		DrillUiUtil.bindHoldInput(cleanup, holdButton, function(isHeld: boolean)
			if isHeld and isPaused() then
				return
			end
			isPointerHeld = isHeld
		end)

		cleanup:Connect(UserInputService.InputBegan, function(input: InputObject)
			if DrillUiUtil.isTypingInTextBox() or isPaused() then
				return
			end
			if
				input.KeyCode == Enum.KeyCode.Space
				or input.KeyCode == Enum.KeyCode.W
				or input.KeyCode == Enum.KeyCode.Up
			then
				heldKeys[input.KeyCode] = true
			end
		end)

		cleanup:Connect(UserInputService.InputEnded, function(input: InputObject)
			if heldKeys[input.KeyCode] then
				heldKeys[input.KeyCode] = nil
			end
		end)

		cleanup:Connect(UserInputService.WindowFocusReleased, function()
			table.clear(heldKeys)
		end)

		cleanup:AddCallback(function()
			table.clear(heldKeys)
			isPointerHeld = false
		end)

		local elapsedSec = 0
		local activeDurationSec = 0
		local currentPace = 50.0
		local paceVelocity = 0.0
		local shuttlePhase = 0.0
		local weightedInZoneSec = 0.0
		local feedbackTimer = 0.0
		local lastZoneState = ""
		local inputCount = 0
		local hitCount = 0
		local missCount = 0
		local combo = 0
		local maxCombo = 0
		local wasHolding = false
		local pendingCorrectionInput = false
		local wasPausedLastFrame = false
		local finished = false

		local function sampleTargetCenter(t: number): number
			local waveA = math.sin(t * 1.12) * 22.0
			local waveB = math.sin(t * 2.28) * 8.5
			return math.clamp(50.0 + waveA + waveB, 19.0, 81.0)
		end

		local function computeCurrentScore(): number
			if elapsedSec <= 0.001 then
				return 0
			end
			local timeProgress = math.clamp(elapsedSec / TOTAL_DURATION_SEC, 0, 1)
			local ratio = math.clamp(weightedInZoneSec / elapsedSec, 0, 1)
			local normalized = math.clamp(ratio / FULL_SCORE_RATIO, 0, 1)
			return math.clamp(math.floor(normalized * timeProgress * 1000 + 0.5), 0, 1000)
		end

		local function computeFinalScore(): number
			local ratio = math.clamp(weightedInZoneSec / TOTAL_DURATION_SEC, 0, 1)
			local normalized = math.clamp(ratio / FULL_SCORE_RATIO, 0, 1)
			return math.clamp(math.floor(normalized * 1000 + 0.5), 0, 1000)
		end

		cleanup:Connect(RunService.RenderStepped, function(dt: number)
			if finished then
				return
			end
			if isPaused() then
				if not wasPausedLastFrame then
					wasPausedLastFrame = true
					table.clear(heldKeys)
					isPointerHeld = false
					wasHolding = false
				end
				return
			end
			wasPausedLastFrame = false

			local clampedDt = math.min(dt, 0.1)
			elapsedSec += clampedDt
			activeDurationSec += clampedDt
			feedbackTimer += clampedDt

			local holding = isHolding()
			local targetVel = if holding then 54.0 else -49.0
			local accel = 260.0
			if paceVelocity < targetVel then
				paceVelocity = math.min(targetVel, paceVelocity + accel * clampedDt)
			else
				paceVelocity = math.max(targetVel, paceVelocity - accel * clampedDt)
			end

			currentPace = math.clamp(currentPace + paceVelocity * clampedDt, 0, 100)
			if currentPace <= 0.01 or currentPace >= 99.99 then
				paceVelocity = 0
			end

			local targetCenter = sampleTargetCenter(elapsedSec)
			local diff = math.abs(currentPace - targetCenter)
			local inZone = diff <= EDGE_HALF_BAND

			if holding ~= wasHolding then
				wasHolding = holding
				if pendingCorrectionInput then
					pendingCorrectionInput = false
					missCount += 1
					combo = 0
				end
				inputCount += 1
				if inZone then
					hitCount += 1
					combo += 1
					if combo > maxCombo then
						maxCombo = combo
					end
				else
					pendingCorrectionInput = true
				end
			elseif pendingCorrectionInput and inZone then
				pendingCorrectionInput = false
				hitCount += 1
				combo += 1
				if combo > maxCombo then
					maxCombo = combo
				end
			end

			local zoneState: string
			if diff <= CORE_HALF_BAND then
				weightedInZoneSec += clampedDt * 1.0
				zoneState = "Core"
				markerStroke.Color = Palette.GreenBright
				shuttleRunner.BackgroundColor3 = Palette.GreenBright
			elseif diff <= EDGE_HALF_BAND then
				weightedInZoneSec += clampedDt * 0.55
				zoneState = "Edge"
				markerStroke.Color = Palette.Amber
				shuttleRunner.BackgroundColor3 = Palette.Amber
			else
				zoneState = "Out"
				markerStroke.Color = Palette.Red
				shuttleRunner.BackgroundColor3 = Palette.Red
			end

			if zoneState ~= lastZoneState or feedbackTimer >= 1.1 then
				local isSilentReminder = zoneState == lastZoneState
				lastZoneState = zoneState
				feedbackTimer = 0
				if zoneState == "Core" then
					DrillUiUtil.flashJudgment(hud, "PERFECT PACE! JAGA TERUS!", "Perfect", isSilentReminder)
				elseif zoneState == "Edge" then
					DrillUiUtil.flashJudgment(hud, "TEPI ZONA — SESUAIKAN TEKANAN", "Hit", isSilentReminder)
				else
					local hintDir = if currentPace < targetCenter
						then "TERLALU RENDAH! TAHAN!"
						else "TERLALU TINGGI! LEPAS!"
					DrillUiUtil.flashJudgment(hud, hintDir, "Miss", isSilentReminder)
				end
			end

			-- Posisi visual pita target & penanda pace
			local centerScale = targetCenter / 100
			edgeBand.Position = UDim2.fromScale(centerScale, 0.5)
			coreBand.Position = UDim2.fromScale(centerScale, 0.5)
			paceMarker.Position = UDim2.fromScale(currentPace / 100, 0.5)

			-- Animasi pelari shuttle bolak-balik sesuai pace saat ini
			shuttlePhase += clampedDt * (0.9 + (currentPace / 100) * 1.6)
			local shuttlePos = 0.5 + 0.42 * math.sin(shuttlePhase)
			shuttleRunner.Position = UDim2.fromScale(shuttlePos, 0.5)

			local bpm = math.floor(115 + currentPace * 0.70 + 0.5)
			local stabilityPct =
				math.clamp(math.floor((weightedInZoneSec / math.max(elapsedSec, 0.01)) * 100 + 0.5), 0, 100)
			bpmLabel.Text = string.format("DETAK JANTUNG: %d BPM", bpm)
			zoneStatLabel.Text = string.format("DALAM ZONA: %d%%", stabilityPct)

			if holding then
				hud.phaseLabel.Text = "MENAIKKAN PACE ▲"
				holdButton.Text = "MENAHAN PACE ▲  [LEPAS UNTUK TURUN]"
				holdButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
			else
				hud.phaseLabel.Text = "MENURUNKAN PACE ▼"
				holdButton.Text = "HOLD PACE  [TAHAN SPACE / SENTUH]"
				holdButton.BackgroundColor3 = Color3.fromRGB(3, 105, 161)
			end

			if elapsedSec >= TOTAL_DURATION_SEC then
				finished = true
				if pendingCorrectionInput then
					pendingCorrectionInput = false
					missCount += 1
					combo = 0
				end
				local finalScore = if inputCount > 0 and hitCount > 0 then computeFinalScore() else 0
				DrillUiUtil.updateHudStrip(hud, finalScore, 0, TOTAL_DURATION_SEC)
				local telemetry: TrainingTelemetrySummary = {
					inputCount = inputCount,
					hitCount = hitCount,
					missCount = missCount,
					activeDurationSec = activeDurationSec,
					maxCombo = maxCombo,
				}
				onComplete(finalScore, telemetry)
				return
			end

			DrillUiUtil.updateHudStrip(hud, computeCurrentScore(), TOTAL_DURATION_SEC - elapsedSec, TOTAL_DURATION_SEC)
		end)
	end,
}

return PacedTempoShuttle
