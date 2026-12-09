--!strict

-- Core Mini-Game 1: Power Sled Drive (Strength — Timing + Control, durasi tepat 22.0 detik).
--  * Fase 1 (Launch, 0.0s..4.0s): jarum daya berayun; tekan Space / tombol PUSH! di zona hijau untuk ledakan awal.
--  * Fase 2 (Sustained Drive, 4.0s..22.0s): dorong berirama saat jarum melewati zona hijau/kuning untuk melaju 0m -> 20m.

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
local LAUNCH_WARMUP_SEC = 0.8
local LAUNCH_END_SEC = 4.0
local TARGET_DISTANCE_M = 20.0
local DRIVE_STROKE_COOLDOWN_SEC = 0.52
local TARGET_QUALITY_STROKES = 9

-- Zona akurasi pada power bar [0..1] berpusat di 0.50
local PERFECT_HALF_WIDTH = 0.085
local GOOD_HALF_WIDTH = 0.185
local HIT_HALF_WIDTH = 0.275

local PowerSledDrive: DrillModule = {
	Id = "PowerSledDrive",
	Start = function(
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	)
		local function isPaused(): boolean
			return context ~= nil and context.isPaused()
		end
		local accent = Color3.fromRGB(239, 68, 68)
		local hud = DrillUiUtil.createHudStrip(container, cleanup, accent)

		local arena = DrillUiUtil.newFrame(
			container,
			"SledArena",
			UDim2.fromScale(0.96, 0.49),
			UDim2.fromScale(0.02, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(arena, 0.06, 0)
		DrillUiUtil.addStroke(arena, accent, 1, 0.55)
		cleanup:AddInstance(arena)

		-- Visual jalur dorongan kereta beban 0m..20m
		local distanceHeader = DrillUiUtil.newLabel(
			arena,
			"DistanceHeader",
			"JARAK KERETA: 0.0m / 20.0m",
			UDim2.fromScale(0.55, 0.14),
			UDim2.fromScale(0.04, 0.05),
			Palette.TextPrimary,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			11,
			18
		)

		local velocityLabel = DrillUiUtil.newLabel(
			arena,
			"VelocityLabel",
			"LAJU: 0.0 m/s",
			UDim2.fromScale(0.36, 0.14),
			UDim2.fromScale(0.60, 0.05),
			Palette.Cyan,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Right,
			11,
			18
		)

		local turfTrack = DrillUiUtil.newFrame(
			arena,
			"TurfTrack",
			UDim2.fromScale(0.92, 0.24),
			UDim2.fromScale(0.04, 0.22),
			Color3.fromRGB(22, 58, 36),
			0
		)
		DrillUiUtil.addCorner(turfTrack, 0.22, 0)
		DrillUiUtil.addStroke(turfTrack, Palette.Green, 1, 0.5)

		for markIdx = 1, 3 do
			local markScale = markIdx * 0.25
			local tickLine = DrillUiUtil.newFrame(
				turfTrack,
				"Mark_" .. markIdx,
				UDim2.fromScale(0.004, 1),
				UDim2.fromScale(markScale, 0),
				Palette.TextPrimary,
				0.72
			)
			local _ = tickLine
		end

		local finishLine = DrillUiUtil.newFrame(
			turfTrack,
			"FinishLine20m",
			UDim2.fromScale(0.015, 1),
			UDim2.fromScale(0.94, 0),
			Palette.Amber,
			0.1
		)
		local _ = finishLine

		local sledFill = DrillUiUtil.newFrame(
			turfTrack,
			"SledProgressFill",
			UDim2.fromScale(0, 1),
			UDim2.fromScale(0, 0),
			accent,
			0.55
		)
		DrillUiUtil.addCorner(sledFill, 0.22, 0)

		local sledIcon = DrillUiUtil.newFrame(
			turfTrack,
			"SledBlock",
			UDim2.fromScale(0.07, 0.76),
			UDim2.fromScale(0.035, 0.5),
			accent,
			0
		)
		sledIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addCorner(sledIcon, 0.25, 0)
		DrillUiUtil.addStroke(sledIcon, Palette.TextPrimary, 1.5, 0.2)

		-- Oscillating Power Bar
		local powerHint = DrillUiUtil.newLabel(
			arena,
			"PowerHint",
			"TEKAN SAAT JARUM DI ZONA HIJAU TENGAH!",
			UDim2.fromScale(0.92, 0.12),
			UDim2.fromScale(0.04, 0.52),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			10,
			16
		)

		local barTrack = DrillUiUtil.newFrame(
			arena,
			"PowerBarTrack",
			UDim2.fromScale(0.92, 0.22),
			UDim2.fromScale(0.04, 0.68),
			Palette.BgTrack,
			0
		)
		DrillUiUtil.addCorner(barTrack, 0.35, 0)
		DrillUiUtil.addStroke(barTrack, Palette.TextMuted, 1, 0.55)

		local hitBand = DrillUiUtil.newFrame(
			barTrack,
			"HitZone",
			UDim2.fromScale(HIT_HALF_WIDTH * 2, 1),
			UDim2.fromScale(0.5 - HIT_HALF_WIDTH, 0),
			Palette.Orange,
			0.62
		)
		DrillUiUtil.addCorner(hitBand, 0.35, 0)

		local goodBand = DrillUiUtil.newFrame(
			barTrack,
			"GoodZone",
			UDim2.fromScale(GOOD_HALF_WIDTH * 2, 1),
			UDim2.fromScale(0.5 - GOOD_HALF_WIDTH, 0),
			Palette.Amber,
			0.45
		)
		DrillUiUtil.addCorner(goodBand, 0.35, 0)

		local perfectBand = DrillUiUtil.newFrame(
			barTrack,
			"PerfectZone",
			UDim2.fromScale(PERFECT_HALF_WIDTH * 2, 1),
			UDim2.fromScale(0.5 - PERFECT_HALF_WIDTH, 0),
			Palette.Green,
			0.15
		)
		DrillUiUtil.addCorner(perfectBand, 0.35, 0)

		local centerTick = DrillUiUtil.newFrame(
			barTrack,
			"CenterTick",
			UDim2.fromScale(0.006, 1),
			UDim2.fromScale(0.497, 0),
			Palette.TextPrimary,
			0.2
		)
		local _ = centerTick

		local needle = DrillUiUtil.newFrame(
			barTrack,
			"PowerNeedle",
			UDim2.fromScale(0.022, 1.28),
			UDim2.fromScale(0.5, 0.5),
			Palette.TextPrimary,
			0
		)
		needle.AnchorPoint = Vector2.new(0.5, 0.5)
		needle.ZIndex = 5
		DrillUiUtil.addCorner(needle, 0.4, 0)
		DrillUiUtil.addStroke(needle, Palette.Cyan, 1.5, 0.1)

		-- Tombol kontrol besar ramah Mobile & PC
		local pushButton = DrillUiUtil.newActionButton(
			container,
			"PushActionButton",
			"BERSIAP...",
			UDim2.fromScale(0.76, 0.22),
			UDim2.fromScale(0.5, 0.88),
			Color3.fromRGB(185, 28, 28),
			accent
		)
		DrillUiUtil.addSizeConstraint(pushButton, Vector2.new(180, 48), Vector2.new(640, 110))
		cleanup:AddInstance(pushButton)

		local elapsedSec = 0
		local activeDurationSec = 0
		local needlePhase = 0
		local needlePos = 0.5
		local hasLaunched = false
		local launchScore = 40
		local distanceMeters = 0
		local sledVelocity = 0
		local strokeCooldown = 0
		local strokeCount = 0
		local strokeQualitySum = 0
		local rhythmStreak = 0
		local maxCombo = 0
		local inputCount = 0
		local hitCount = 0
		local missCount = 0
		local finished = false

		local function computeCurrentRawScore(): number
			local distRatio = math.clamp(distanceMeters / TARGET_DISTANCE_M, 0, 1)
			local distancePts = distRatio * 450

			local avgQuality = if strokeCount > 0 then (strokeQualitySum / strokeCount) else 0
			local volumeFactor = math.clamp(strokeCount / TARGET_QUALITY_STROKES, 0, 1)
			local accuracyPts = avgQuality * volumeFactor * 350

			local effectiveLaunch = if hasLaunched then launchScore else 0
			return math.clamp(math.floor(effectiveLaunch + distancePts + accuracyPts + 0.5), 0, 1000)
		end

		local function evaluateNeedleOffset(offset: number): (string, DrillUiUtil.JudgmentTone, number, number)
			if offset <= PERFECT_HALF_WIDTH then
				return "PERFECT DRIVE!", "Perfect", 1.00, 2.35
			elseif offset <= GOOD_HALF_WIDTH then
				return "GOOD PUSH!", "Good", 0.78, 1.75
			elseif offset <= HIT_HALF_WIDTH then
				return "OK PUSH", "Hit", 0.48, 1.05
			end
			return "SLIP / MISS!", "Miss", 0.05, -0.75
		end

		local function handlePress()
			if finished or isPaused() then
				return
			end

			-- Fase 1: Launch Window (0.8s .. 4.0s)
			if elapsedSec < LAUNCH_END_SEC then
				if elapsedSec < LAUNCH_WARMUP_SEC or hasLaunched then
					return
				end
				hasLaunched = true
				inputCount += 1
				local offset = math.abs(needlePos - 0.5)
				if offset <= PERFECT_HALF_WIDTH then
					launchScore = 200
					sledVelocity = 3.2
					hitCount += 1
					rhythmStreak += 1
					if rhythmStreak > maxCombo then
						maxCombo = rhythmStreak
					end
					DrillUiUtil.flashJudgment(hud, "EXPLOSIVE LAUNCH! (+200)", "Perfect")
				elseif offset <= GOOD_HALF_WIDTH then
					launchScore = 150
					sledVelocity = 2.4
					hitCount += 1
					rhythmStreak += 1
					if rhythmStreak > maxCombo then
						maxCombo = rhythmStreak
					end
					DrillUiUtil.flashJudgment(hud, "STRONG LAUNCH! (+150)", "Good")
				elseif offset <= HIT_HALF_WIDTH then
					launchScore = 100
					sledVelocity = 1.6
					hitCount += 1
					rhythmStreak += 1
					if rhythmStreak > maxCombo then
						maxCombo = rhythmStreak
					end
					DrillUiUtil.flashJudgment(hud, "DECENT LAUNCH (+100)", "Hit")
				else
					launchScore = 55
					sledVelocity = 0.9
					missCount += 1
					rhythmStreak = 0
					DrillUiUtil.flashJudgment(hud, "EARLY / LATE LAUNCH (+55)", "Miss")
				end
				pushButton.Text = "TERLUNCUR! TUNGGU FASE DRIVE..."
				pushButton.BackgroundColor3 = Palette.BgTrack
				return
			end

			-- Fase 2: Sustained Drive (4.0s .. 22.0s)
			if strokeCooldown > 0 then
				return
			end
			strokeCooldown = DRIVE_STROKE_COOLDOWN_SEC
			inputCount += 1

			local offset = math.abs(needlePos - 0.5)
			local labelText, tone, quality, impulse = evaluateNeedleOffset(offset)
			strokeCount += 1

			if impulse > 0 then
				hitCount += 1
				rhythmStreak += 1
				if rhythmStreak > maxCombo then
					maxCombo = rhythmStreak
				end
				local streakBonus = math.min(rhythmStreak, 6) * 0.02
				strokeQualitySum += math.min(1.0, quality + streakBonus)
				sledVelocity = math.clamp(sledVelocity + impulse, 0, 3.6)
				DrillUiUtil.flashJudgment(hud, string.format("%s  (x%d)", labelText, rhythmStreak), tone)
			else
				missCount += 1
				rhythmStreak = 0
				strokeQualitySum += quality
				sledVelocity = math.max(0, sledVelocity + impulse)
				DrillUiUtil.flashJudgment(hud, labelText, tone)
			end
		end

		DrillUiUtil.bindInstantPress(cleanup, pushButton, handlePress)

		cleanup:Connect(UserInputService.InputBegan, function(input: InputObject)
			if DrillUiUtil.isTypingInTextBox() or isPaused() then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return then
				handlePress()
			end
		end)

		cleanup:Connect(RunService.RenderStepped, function(dt: number)
			if finished or isPaused() then
				return
			end

			local clampedDt = math.min(dt, 0.1)
			local prevElapsed = elapsedSec
			elapsedSec += clampedDt
			activeDurationSec += clampedDt
			strokeCooldown = math.max(0, strokeCooldown - clampedDt)

			-- Transisi otomatis ke Fase 2 tepat di t = 4.0s bila pemain belum menekan saat Launch
			if prevElapsed < LAUNCH_END_SEC and elapsedSec >= LAUNCH_END_SEC then
				if not hasLaunched then
					hasLaunched = true
					rhythmStreak = 0
					launchScore = 40
					sledVelocity = 0.7
					DrillUiUtil.flashJudgment(hud, "TERLAMBAT START! DORONG SEKARANG!", "Miss")
				end
			end

			-- Kecepatan ayunan jarum meningkat sedikit seiring jarak kereta
			local progressRatio = math.clamp(distanceMeters / TARGET_DISTANCE_M, 0, 1)
			local oscSpeed = if elapsedSec < LAUNCH_END_SEC then 3.1 else (3.3 + progressRatio * 1.35)
			if not (elapsedSec < LAUNCH_END_SEC and hasLaunched) then
				needlePhase += clampedDt * oscSpeed
				needlePos = 0.5 + 0.46 * math.sin(needlePhase)
			end
			needle.Position = UDim2.fromScale(needlePos, 0.5)

			-- Fisika gesekan kereta beban
			if elapsedSec >= LAUNCH_WARMUP_SEC then
				local friction = if elapsedSec < LAUNCH_END_SEC then 1.35 else 1.85
				sledVelocity = math.max(0, sledVelocity - friction * clampedDt)
				distanceMeters = math.min(25.0, distanceMeters + sledVelocity * clampedDt)
			end

			-- Pembaruan visual fase & tombol
			if elapsedSec < LAUNCH_WARMUP_SEC then
				hud.phaseLabel.Text = "FASE 1 · BERSIAP LAUNCH"
				powerHint.Text = "TUNGGU ABA-ABA HIJAU..."
				pushButton.Text = "BERSIAP..."
				pushButton.BackgroundColor3 = Palette.BgTrack
			elseif elapsedSec < LAUNCH_END_SEC then
				hud.phaseLabel.Text = "FASE 1 · LEDAKAN AWAL!"
				if not hasLaunched then
					powerHint.Text = "TEKAN PUSH! SAAT JARUM DI TENGAH HIJAU!"
					pushButton.Text = "PUSH!  [SPACE / TAP]"
					pushButton.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
				end
			else
				hud.phaseLabel.Text = "FASE 2 · SUSTAINED DRIVE"
				if distanceMeters >= TARGET_DISTANCE_M then
					powerHint.Text = "GARIS 20M TERCAPAI! JAGA RITME HINGGA WAKTU HABIS!"
				else
					powerHint.Text = "DORONG BERIRAMA TIAP JARUM MASUK ZONA HIJAU!"
				end

				if strokeCooldown > 0 then
					pushButton.Text = string.format("SIAP DORONG... (%.1fs)", strokeCooldown)
					pushButton.BackgroundColor3 = Color3.fromRGB(127, 29, 29)
				else
					pushButton.Text = "PUSH!  [SPACE / TAP]"
					pushButton.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
				end
			end

			local trackScale = math.clamp(distanceMeters / TARGET_DISTANCE_M, 0, 1) * 0.905
			sledFill.Size = UDim2.fromScale(trackScale + 0.035, 1)
			sledIcon.Position = UDim2.fromScale(0.035 + trackScale, 0.5)

			distanceHeader.Text = string.format(
				"JARAK KERETA: %.1fm / %.1fm",
				math.min(distanceMeters, TARGET_DISTANCE_M),
				TARGET_DISTANCE_M
			)
			velocityLabel.Text = string.format("LAJU: %.1f m/s", sledVelocity)

			local currentScore = computeCurrentRawScore()
			if elapsedSec >= TOTAL_DURATION_SEC then
				finished = true
				local finalScore = if inputCount > 0 and hitCount > 0 then currentScore else 0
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

			DrillUiUtil.updateHudStrip(hud, currentScore, TOTAL_DURATION_SEC - elapsedSec, TOTAL_DURATION_SEC)
		end)
	end,
}

return PowerSledDrive
