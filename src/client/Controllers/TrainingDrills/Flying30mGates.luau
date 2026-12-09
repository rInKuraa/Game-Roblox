--!strict

-- Core Mini-Game 2: Flying 30m Optical Gates (Speed — Reflex + Timing, durasi alami ~21.5s..23.5s).
--  * Fase 1 (Start Light): lampu Merah -> Kuning -> Hijau acak, uji waktu reaksi tekan Space / GO!.
--  * Fase 2 (5 Optical Gates berurutan makin cepat, total durasi tetap 18.35s): tekan Space / STEP! tepat saat
--    penanda pelari melintasi garis laser tiap gerbang optik (6m, 12m, 18m, 24m, 30m).

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DrillUiUtil = require(script.Parent.DrillUiUtil)

type CleanupScope = DrillUiUtil.CleanupScope
type DrillCompleteCallback = DrillUiUtil.DrillCompleteCallback
type DrillModule = DrillUiUtil.DrillModule
type DrillStartContext = DrillUiUtil.DrillStartContext
type TrainingTelemetrySummary = DrillUiUtil.TrainingTelemetrySummary

local Palette = DrillUiUtil.Palette

local RED_LIGHT_SEC = 1.20
local YELLOW_BASE_SEC = 1.20
local YELLOW_JITTER_SEC = 0.80
local REACTION_TIMEOUT_SEC = 1.40
local POST_REACTION_TRANSITION_SEC = 0.60

-- 5 segmen gerbang optik dengan tempo makin cepat (total = 18.35 detik >= 18s)
local GATE_DURATIONS_SEC: { number } = table.freeze({
	4.30,
	3.95,
	3.65,
	3.35,
	3.10,
})

local GATE_LASER_RATIO = 0.82
local ACTIVE_PRESS_MIN_RATIO = 0.22
local TRACK_START_X = 0.05
local TRACK_SPAN_X = 0.90

local function ratioToTrackX(ratio: number): number
	return TRACK_START_X + ratio * TRACK_SPAN_X
end

local Flying30mGates: DrillModule = {
	Id = "Flying30mGates",
	Start = function(
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	)
		local function isPaused(): boolean
			return context ~= nil and context.isPaused()
		end
		local accent = Color3.fromRGB(250, 204, 21)
		local hud = DrillUiUtil.createHudStrip(container, cleanup, accent)

		local gatesTotalSec = 0
		for _, dur in GATE_DURATIONS_SEC do
			gatesTotalSec += dur
		end

		local yellowDurationSec = YELLOW_BASE_SEC + math.random() * YELLOW_JITTER_SEC
		local greenAppearAt = RED_LIGHT_SEC + yellowDurationSec
		local estimatedTotalSec = greenAppearAt + 0.30 + POST_REACTION_TRANSITION_SEC + gatesTotalSec

		local arena = DrillUiUtil.newFrame(
			container,
			"SpeedArena",
			UDim2.fromScale(0.96, 0.49),
			UDim2.fromScale(0.02, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(arena, 0.06, 0)
		DrillUiUtil.addStroke(arena, accent, 1, 0.55)
		cleanup:AddInstance(arena)

		-- Bar lampu Start Light (Merah - Kuning - Hijau) + 5 indikator gerbang optik
		local topRow = DrillUiUtil.newFrame(
			arena,
			"TopIndicators",
			UDim2.fromScale(0.92, 0.24),
			UDim2.fromScale(0.04, 0.06),
			Palette.BgTrack,
			0.35
		)
		DrillUiUtil.addCorner(topRow, 0.22, 0)

		local lightsHolder = DrillUiUtil.newFrame(
			topRow,
			"StartLights",
			UDim2.fromScale(0.36, 0.80),
			UDim2.fromScale(0.03, 0.10),
			Palette.BgDark,
			1
		)

		local lightBulbs: { Frame } = {}
		for idx = 1, 3 do
			local bulb = DrillUiUtil.newFrame(
				lightsHolder,
				"Bulb_" .. idx,
				UDim2.fromScale(0.24, 0.86),
				UDim2.fromScale(0.06 + (idx - 1) * 0.33, 0.07),
				Color3.fromRGB(51, 65, 85),
				0.1
			)
			DrillUiUtil.addAspectRatio(bulb, 1)
			DrillUiUtil.addCorner(bulb, 0.5, 0)
			DrillUiUtil.addStroke(bulb, Palette.TextMuted, 1.2, 0.4)
			table.insert(lightBulbs, bulb)
		end

		local gateChipsHolder = DrillUiUtil.newFrame(
			topRow,
			"GateChips",
			UDim2.fromScale(0.56, 0.80),
			UDim2.fromScale(0.41, 0.10),
			Palette.BgDark,
			1
		)

		local gateChips: { TextLabel } = {}
		for gateIdx = 1, #GATE_DURATIONS_SEC do
			local chipFrame = DrillUiUtil.newFrame(
				gateChipsHolder,
				"GateChip_" .. gateIdx,
				UDim2.fromScale(0.18, 0.84),
				UDim2.fromScale((gateIdx - 1) * 0.20, 0.08),
				Palette.BgTrack,
				0
			)
			DrillUiUtil.addCorner(chipFrame, 0.28, 0)
			DrillUiUtil.addStroke(chipFrame, Palette.TextMuted, 1, 0.5)
			local chipLabel = DrillUiUtil.newLabel(
				chipFrame,
				"Label",
				string.format("G%d\n%dm", gateIdx, gateIdx * 6),
				UDim2.fromScale(0.9, 0.9),
				UDim2.fromScale(0.05, 0.05),
				Palette.TextMuted,
				Enum.Font.GothamBold,
				Enum.TextXAlignment.Center,
				9,
				14
			)
			table.insert(gateChips, chipLabel)
		end

		-- Lintasan Gerbang Optik
		local statusSubLabel = DrillUiUtil.newLabel(
			arena,
			"StatusSubLabel",
			"TUNGGU LAMPU HIJAU MENYALA!",
			UDim2.fromScale(0.92, 0.14),
			UDim2.fromScale(0.04, 0.34),
			Palette.TextPrimary,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			11,
			18
		)

		local sprintTrack = DrillUiUtil.newFrame(
			arena,
			"SprintTrack",
			UDim2.fromScale(0.92, 0.36),
			UDim2.fromScale(0.04, 0.54),
			Color3.fromRGB(127, 45, 34),
			0
		)
		DrillUiUtil.addCorner(sprintTrack, 0.18, 0)
		DrillUiUtil.addStroke(sprintTrack, accent, 1.2, 0.45)

		-- Zona toleransi dan sinar laser gerbang optik dipetakan lewat ratioToTrackX agar sinkron 1:1 dengan runnerMarker
		local laserTrackX = ratioToTrackX(GATE_LASER_RATIO)
		local laserWindowBand = DrillUiUtil.newFrame(
			sprintTrack,
			"LaserWindow",
			UDim2.fromScale(0.09, 1),
			UDim2.fromScale(laserTrackX, 0),
			Palette.Cyan,
			0.72
		)
		laserWindowBand.AnchorPoint = Vector2.new(0.5, 0)

		local laserBeam = DrillUiUtil.newFrame(
			sprintTrack,
			"OpticalLaserBeam",
			UDim2.fromScale(0.014, 1.12),
			UDim2.fromScale(laserTrackX, 0.5),
			Palette.Cyan,
			0
		)
		laserBeam.AnchorPoint = Vector2.new(0.5, 0.5)
		laserBeam.ZIndex = 4
		DrillUiUtil.addCorner(laserBeam, 0.5, 0)

		local gateTag = DrillUiUtil.newLabel(
			sprintTrack,
			"GateTag",
			"OPTICAL GATE 1",
			UDim2.fromScale(0.28, 0.30),
			UDim2.fromScale(laserTrackX - 0.14, 0.04),
			Palette.Cyan,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			9,
			14
		)

		local runnerMarker = DrillUiUtil.newFrame(
			sprintTrack,
			"RunnerMarker",
			UDim2.fromScale(0.055, 0.68),
			UDim2.fromScale(ratioToTrackX(0), 0.5),
			accent,
			0
		)
		runnerMarker.AnchorPoint = Vector2.new(0.5, 0.5)
		runnerMarker.ZIndex = 6
		DrillUiUtil.addCorner(runnerMarker, 0.35, 0)
		DrillUiUtil.addStroke(runnerMarker, Palette.TextPrimary, 1.8, 0.1)

		local actionButton = DrillUiUtil.newActionButton(
			container,
			"GateActionButton",
			"TUNGGU HIJAU...",
			UDim2.fromScale(0.76, 0.22),
			UDim2.fromScale(0.5, 0.88),
			Palette.BgTrack,
			accent
		)
		DrillUiUtil.addSizeConstraint(actionButton, Vector2.new(180, 48), Vector2.new(640, 110))
		cleanup:AddInstance(actionButton)

		-- State internal mini-game
		local phase: "StartLight" | "Transition" | "Gates" = "StartLight"
		local phaseClock = 0
		local totalElapsed = 0
		local activeDurationSec = 0
		local hasFalseStarted = false
		local reactionScore = 0
		local reactionLocked = false

		local currentGateIndex = 1
		local gateElapsed = 0
		local gatePressed = false
		local gateScoreTotal = 0
		local inputCount = 0
		local hitCount = 0
		local missCount = 0
		local combo = 0
		local maxCombo = 0
		local finished = false

		local function getRunningScore(): number
			return math.clamp(math.floor(reactionScore + gateScoreTotal + 0.5), 0, 1000)
		end

		local function colorGateChip(index: number, bgColor: Color3, textColor: Color3)
			local label = gateChips[index]
			if label ~= nil and label.Parent ~= nil and label.Parent:IsA("Frame") then
				label.Parent.BackgroundColor3 = bgColor
				label.TextColor3 = textColor
			end
		end

		local function handleInputTrigger()
			if finished or isPaused() then
				return
			end

			if phase == "StartLight" then
				if reactionLocked then
					return
				end

				if phaseClock < greenAppearAt then
					-- Menekan sebelum lampu hijau = False Start!
					hasFalseStarted = true
					reactionLocked = true
					inputCount += 1
					missCount += 1
					combo = 0
					reactionScore = 45
					DrillUiUtil.flashJudgment(hud, "FALSE START! (+45)", "Miss")
					statusSubLabel.Text = "TERLALU CEPAT! TUNGGU TRANSISI KE LINTASAN..."
					actionButton.Text = "FALSE START!"
					actionButton.BackgroundColor3 = Color3.fromRGB(153, 27, 27)
					return
				end

				reactionLocked = true
				inputCount += 1
				hitCount += 1
				combo += 1
				if combo > maxCombo then
					maxCombo = combo
				end
				local rt = phaseClock - greenAppearAt
				if rt <= 0.22 then
					reactionScore = 200
					DrillUiUtil.flashJudgment(hud, string.format("PERFECT START! %.3fs (+200)", rt), "Perfect")
				elseif rt <= 0.35 then
					reactionScore = 170
					DrillUiUtil.flashJudgment(hud, string.format("EXCELLENT START! %.3fs (+170)", rt), "Excellent")
				elseif rt <= 0.55 then
					reactionScore = 135
					DrillUiUtil.flashJudgment(hud, string.format("GOOD START! %.3fs (+135)", rt), "Good")
				else
					reactionScore = 95
					DrillUiUtil.flashJudgment(hud, string.format("SLOW REACTION %.3fs (+95)", rt), "Hit")
				end

				estimatedTotalSec = totalElapsed + POST_REACTION_TRANSITION_SEC + gatesTotalSec
				phase = "Transition"
				phaseClock = 0
				actionButton.Text = "MELESAT..."
				actionButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
				return
			elseif phase == "Gates" then
				if gatePressed then
					return
				end

				local gateDur = GATE_DURATIONS_SEC[currentGateIndex]
				local progress = gateElapsed / gateDur
				if progress < ACTIVE_PRESS_MIN_RATIO then
					return
				end

				gatePressed = true
				inputCount += 1
				local laserTime = gateDur * GATE_LASER_RATIO
				local timeErr = math.abs(gateElapsed - laserTime)

				if timeErr <= 0.085 then
					gateScoreTotal += 160
					hitCount += 1
					combo += 1
					if combo > maxCombo then
						maxCombo = combo
					end
					colorGateChip(currentGateIndex, Palette.Green, Palette.BgDark)
					DrillUiUtil.flashJudgment(
						hud,
						string.format("GATE %d PERFECT! (%.0fms · +160)", currentGateIndex, timeErr * 1000),
						"Perfect"
					)
				elseif timeErr <= 0.175 then
					gateScoreTotal += 132
					hitCount += 1
					combo += 1
					if combo > maxCombo then
						maxCombo = combo
					end
					colorGateChip(currentGateIndex, Palette.Cyan, Palette.BgDark)
					DrillUiUtil.flashJudgment(
						hud,
						string.format("GATE %d EXCELLENT! (+132)", currentGateIndex),
						"Excellent"
					)
				elseif timeErr <= 0.285 then
					gateScoreTotal += 100
					hitCount += 1
					combo += 1
					if combo > maxCombo then
						maxCombo = combo
					end
					colorGateChip(currentGateIndex, Palette.Amber, Palette.BgDark)
					DrillUiUtil.flashJudgment(hud, string.format("GATE %d GOOD! (+100)", currentGateIndex), "Good")
				elseif timeErr <= 0.43 then
					gateScoreTotal += 60
					hitCount += 1
					combo += 1
					if combo > maxCombo then
						maxCombo = combo
					end
					colorGateChip(currentGateIndex, Palette.Orange, Palette.BgDark)
					DrillUiUtil.flashJudgment(hud, string.format("GATE %d EARLY/LATE (+60)", currentGateIndex), "Hit")
				else
					gateScoreTotal += 15
					missCount += 1
					combo = 0
					colorGateChip(currentGateIndex, Palette.Red, Palette.TextPrimary)
					DrillUiUtil.flashJudgment(hud, string.format("GATE %d MISS! (+15)", currentGateIndex), "Miss")
				end
			end
		end

		DrillUiUtil.bindInstantPress(cleanup, actionButton, handleInputTrigger)

		cleanup:Connect(UserInputService.InputBegan, function(input: InputObject)
			if DrillUiUtil.isTypingInTextBox() or isPaused() then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return then
				handleInputTrigger()
			end
		end)

		cleanup:Connect(RunService.RenderStepped, function(dt: number)
			if finished or isPaused() then
				return
			end

			local clampedDt = math.min(dt, 0.1)
			totalElapsed += clampedDt
			activeDurationSec += clampedDt
			phaseClock += clampedDt

			if phase == "StartLight" then
				hud.phaseLabel.Text = "FASE 1 · REAKSI LAMPU START"
				gateTag.Text = "START BLOCK"
				runnerMarker.Position = UDim2.fromScale(ratioToTrackX(0), 0.5)

				if phaseClock < RED_LIGHT_SEC then
					lightBulbs[1].BackgroundColor3 = Palette.Red
					lightBulbs[2].BackgroundColor3 = Color3.fromRGB(51, 65, 85)
					lightBulbs[3].BackgroundColor3 = Color3.fromRGB(51, 65, 85)
					if not hasFalseStarted then
						statusSubLabel.Text = "ON YOUR MARKS... (MERAH)"
						actionButton.Text = "TAHAN..."
						actionButton.BackgroundColor3 = Palette.BgTrack
					end
				elseif phaseClock < greenAppearAt then
					lightBulbs[1].BackgroundColor3 = Palette.Red
					lightBulbs[2].BackgroundColor3 = Palette.Amber
					lightBulbs[3].BackgroundColor3 = Color3.fromRGB(51, 65, 85)
					if not hasFalseStarted then
						statusSubLabel.Text = "SET... SIAP BEREAKSI (KUNING)"
						actionButton.Text = "SIAP..."
						actionButton.BackgroundColor3 = Color3.fromRGB(161, 98, 7)
					end
				else
					lightBulbs[1].BackgroundColor3 = Color3.fromRGB(51, 65, 85)
					lightBulbs[2].BackgroundColor3 = Color3.fromRGB(51, 65, 85)
					lightBulbs[3].BackgroundColor3 = Palette.GreenBright

					if hasFalseStarted then
						-- Setelah lampu hijau menyala, lanjutkan ke transisi usai jeda singkat
						if (phaseClock - greenAppearAt) >= 0.35 then
							estimatedTotalSec = totalElapsed + POST_REACTION_TRANSITION_SEC + gatesTotalSec
							phase = "Transition"
							phaseClock = 0
						end
					elseif not reactionLocked then
						statusSubLabel.Text = "GO!! TEKAN SEKARANG!"
						actionButton.Text = "GO!!  [SPACE / TAP]"
						actionButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)

						if (phaseClock - greenAppearAt) >= REACTION_TIMEOUT_SEC then
							reactionLocked = true
							combo = 0
							reactionScore = 50
							DrillUiUtil.flashJudgment(hud, "TERLAMBAT START! (+50)", "Miss")
							estimatedTotalSec = totalElapsed + POST_REACTION_TRANSITION_SEC + gatesTotalSec
							phase = "Transition"
							phaseClock = 0
						end
					end
				end
			elseif phase == "Transition" then
				hud.phaseLabel.Text = "AKSELERASI FLYING ZONE..."
				statusSubLabel.Text = "BERSIAP MEMASUKI 5 GERBANG OPTIK!"
				actionButton.Text = "BERSIAP GERBANG 1..."
				actionButton.BackgroundColor3 = Palette.BgTrack
				local warmRatio = math.clamp(phaseClock / POST_REACTION_TRANSITION_SEC, 0, 1)
				runnerMarker.Position = UDim2.fromScale(ratioToTrackX(0) + warmRatio * 0.04, 0.5)

				if phaseClock >= POST_REACTION_TRANSITION_SEC then
					phase = "Gates"
					phaseClock = 0
					currentGateIndex = 1
					gateElapsed = 0
					gatePressed = false
					colorGateChip(1, accent, Palette.BgDark)
				end
			elseif phase == "Gates" then
				local gateDur = GATE_DURATIONS_SEC[currentGateIndex]
				gateElapsed += clampedDt

				hud.phaseLabel.Text = string.format("FASE 2 · GERBANG %d / %d", currentGateIndex, #GATE_DURATIONS_SEC)
				gateTag.Text = string.format("GATE %d · %dm", currentGateIndex, currentGateIndex * 6)

				local ratio = math.clamp(gateElapsed / gateDur, 0, 1)
				runnerMarker.Position = UDim2.fromScale(ratioToTrackX(ratio), 0.5)

				if gatePressed then
					statusSubLabel.Text =
						string.format("GERBANG %d TERCATAT — BERSIAP GERBANG BERIKUTNYA...", currentGateIndex)
					actionButton.Text = "TERCATAT!"
					actionButton.BackgroundColor3 = Palette.BgTrack
				elseif ratio < ACTIVE_PRESS_MIN_RATIO then
					statusSubLabel.Text = "PERHATIKAN LAJU PELARI MENUJU SINAR BIRU..."
					actionButton.Text = "TUNGGU GARIS LASER..."
					actionButton.BackgroundColor3 = Color3.fromRGB(161, 98, 7)
				else
					statusSubLabel.Text = "TEKAN TEPAT SAAT PELARI MENYENTUH SINAR LASER!"
					actionButton.Text = "STEP!  [SPACE / TAP]"
					actionButton.BackgroundColor3 = Color3.fromRGB(2, 132, 199)
				end

				if gateElapsed >= gateDur then
					if not gatePressed then
						combo = 0
						gateScoreTotal += 15
						colorGateChip(currentGateIndex, Palette.Red, Palette.TextPrimary)
						DrillUiUtil.flashJudgment(
							hud,
							string.format("GATE %d TERLEWAT! (+15)", currentGateIndex),
							"Miss"
						)
					end

					if currentGateIndex < #GATE_DURATIONS_SEC then
						currentGateIndex += 1
						gateElapsed = 0
						gatePressed = false
						colorGateChip(currentGateIndex, accent, Palette.BgDark)
					else
						finished = true
						local finalScore = if inputCount > 0 and hitCount > 0 then getRunningScore() else 0
						DrillUiUtil.updateHudStrip(hud, finalScore, 0, estimatedTotalSec)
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
				end
			end

			local remainingEst = math.max(0, estimatedTotalSec - totalElapsed)
			DrillUiUtil.updateHudStrip(hud, getRunningScore(), remainingEst, estimatedTotalSec)
		end)
	end,
}

return Flying30mGates
