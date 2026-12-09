--!strict

-- Core Mini-Game 4: Lateral Cone Weave (Agility — Movement + Reflex, durasi tetap 22.0 detik).
--  * Gelombang panah arah cepat (UP / DOWN / LEFT / RIGHT) selama tepat 22.0 detik (tidak bisa selesai < 20s).
--  * Input PC: W/A/S/D atau Arrow Keys; Input Mobile: 4 tombol arah besar (D-Pad) di sisi kanan area bermain.
--  * Skor 0..1000 dari rasio ketepatan arah, kecepatan respons tiap kerucut, dan combo streak tertinggi.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DrillUiUtil = require(script.Parent.DrillUiUtil)

type CleanupScope = DrillUiUtil.CleanupScope
type DrillCompleteCallback = DrillUiUtil.DrillCompleteCallback
type DrillModule = DrillUiUtil.DrillModule
type DrillStartContext = DrillUiUtil.DrillStartContext
type TrainingTelemetrySummary = DrillUiUtil.TrainingTelemetrySummary

type DirectionId = "Up" | "Down" | "Left" | "Right"

type DirectionSpec = {
	id: DirectionId,
	symbol: string,
	shortLabel: string,
	color: Color3,
	offset: Vector2,
}

local Palette = DrillUiUtil.Palette

local TOTAL_DURATION_SEC = 22.0
local CONE_TIMEOUT_SEC = 1.35
local STEP_CADENCE_LOCK_SEC = 0.15
local STUMBLE_LOCK_SEC = 0.28
local MIN_CONES_FOR_FULL_ACCURACY = 16
local MAX_SPEED_POINTS = 400
local MAX_COMBO_TARGET = 15

local DIRECTIONS_ORDER: { DirectionId } = table.freeze({
	"Up",
	"Down",
	"Left",
	"Right",
})

local DIRECTION_SPECS: { [string]: DirectionSpec } = table.freeze({
	Up = table.freeze({
		id = "Up" :: DirectionId,
		symbol = "▲",
		shortLabel = "UP",
		color = Palette.Cyan,
		offset = Vector2.new(0, -1),
	}),
	Down = table.freeze({
		id = "Down" :: DirectionId,
		symbol = "▼",
		shortLabel = "DOWN",
		color = Palette.Amber,
		offset = Vector2.new(0, 1),
	}),
	Left = table.freeze({
		id = "Left" :: DirectionId,
		symbol = "◀",
		shortLabel = "LEFT",
		color = Palette.GreenBright,
		offset = Vector2.new(-1, 0),
	}),
	Right = table.freeze({
		id = "Right" :: DirectionId,
		symbol = "▶",
		shortLabel = "RIGHT",
		color = Palette.Purple,
		offset = Vector2.new(1, 0),
	}),
})

local LateralConeWeave: DrillModule = {
	Id = "LateralConeWeave",
	Start = function(
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	)
		local function isPaused(): boolean
			return context ~= nil and context.isPaused()
		end
		local accent = Palette.Green
		local hud = DrillUiUtil.createHudStrip(container, cleanup, accent)

		-- Sisi Kiri: Panggung Kerucut & Panah Aktif
		local stageFrame = DrillUiUtil.newFrame(
			container,
			"ConeStage",
			UDim2.fromScale(0.51, 0.72),
			UDim2.fromScale(0.02, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(stageFrame, 0.06, 0)
		DrillUiUtil.addStroke(stageFrame, accent, 1, 0.55)
		cleanup:AddInstance(stageFrame)

		local comboLabel = DrillUiUtil.newLabel(
			stageFrame,
			"ComboLabel",
			"COMBO: x0",
			UDim2.fromScale(0.46, 0.12),
			UDim2.fromScale(0.05, 0.04),
			Palette.Amber,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Left,
			11,
			18
		)

		local accuracyLabel = DrillUiUtil.newLabel(
			stageFrame,
			"AccuracyLabel",
			"AKURASI: 100%",
			UDim2.fromScale(0.44, 0.12),
			UDim2.fromScale(0.51, 0.04),
			Palette.TextPrimary,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Right,
			11,
			18
		)

		-- Kartu panah utama di tengah panggung
		local activeCard = DrillUiUtil.newFrame(
			stageFrame,
			"ActiveArrowCard",
			UDim2.fromScale(0.52, 0.50),
			UDim2.fromScale(0.5, 0.44),
			Palette.BgTrack,
			0
		)
		activeCard.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addAspectRatio(activeCard, 1.0)
		DrillUiUtil.addCorner(activeCard, 0.18, 0)
		local activeCardStroke = DrillUiUtil.addStroke(activeCard, accent, 2.2, 0.1)

		local activeArrowSymbol = DrillUiUtil.newLabel(
			activeCard,
			"Symbol",
			"▲",
			UDim2.fromScale(0.84, 0.62),
			UDim2.fromScale(0.08, 0.06),
			Palette.Cyan,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			22,
			64
		)

		local activeArrowName = DrillUiUtil.newLabel(
			activeCard,
			"DirName",
			"UP",
			UDim2.fromScale(0.84, 0.24),
			UDim2.fromScale(0.08, 0.68),
			Palette.TextPrimary,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			12,
			22
		)

		-- Bar batas waktu respons per kerucut
		local promptTimerBg = DrillUiUtil.newFrame(
			stageFrame,
			"PromptTimerBg",
			UDim2.fromScale(0.76, 0.05),
			UDim2.fromScale(0.12, 0.74),
			Palette.BgTrack,
			0
		)
		DrillUiUtil.addCorner(promptTimerBg, 0.5, 0)

		local promptTimerFill = DrillUiUtil.newFrame(
			promptTimerBg,
			"PromptTimerFill",
			UDim2.fromScale(1, 1),
			UDim2.fromScale(0, 0),
			accent,
			0
		)
		DrillUiUtil.addCorner(promptTimerFill, 0.5, 0)

		-- Antrean 3 panah berikutnya
		local nextPreviewLabel = DrillUiUtil.newLabel(
			stageFrame,
			"NextQueueLabel",
			"BERIKUTNYA: ▶  ·  ▲  ·  ◀",
			UDim2.fromScale(0.90, 0.12),
			UDim2.fromScale(0.05, 0.83),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			10,
			17
		)

		-- Sisi Kanan: 4 Tombol Arah Besar (D-Pad Ramah Mobile + Petunjuk WASD/Arrow PC)
		local padPanel = DrillUiUtil.newFrame(
			container,
			"DirectionPadPanel",
			UDim2.fromScale(0.43, 0.72),
			UDim2.fromScale(0.55, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(padPanel, 0.06, 0)
		DrillUiUtil.addStroke(padPanel, Palette.TextMuted, 1, 0.6)
		cleanup:AddInstance(padPanel)

		local padHint = DrillUiUtil.newLabel(
			padPanel,
			"PadHint",
			"WASD / PANAH / SENTUH ARAH",
			UDim2.fromScale(0.92, 0.10),
			UDim2.fromScale(0.04, 0.02),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			9,
			15
		)
		local _ = padHint

		local dpadHolder = DrillUiUtil.newFrame(
			padPanel,
			"DPadHolder",
			UDim2.fromScale(0.94, 0.86),
			UDim2.fromScale(0.5, 0.56),
			Palette.BgDark,
			1
		)
		dpadHolder.AnchorPoint = Vector2.new(0.5, 0.5)

		local function makeDirButton(dirId: DirectionId, labelStr: string, pos: UDim2, color: Color3): TextButton
			local btn = DrillUiUtil.newActionButton(
				dpadHolder,
				"Btn_" .. dirId,
				labelStr,
				UDim2.fromScale(0.31, 0.31),
				pos,
				Palette.BgTrack,
				color
			)
			btn.AutoButtonColor = false
			DrillUiUtil.addAspectRatio(btn, 1.0)
			DrillUiUtil.addSizeConstraint(btn, Vector2.new(48, 48))
			return btn
		end

		local upBtn = makeDirButton("Up", "▲\nW", UDim2.fromScale(0.50, 0.17), Palette.Cyan)
		local leftBtn = makeDirButton("Left", "◀ A", UDim2.fromScale(0.18, 0.50), Palette.GreenBright)
		local rightBtn = makeDirButton("Right", "D ▶", UDim2.fromScale(0.82, 0.50), Palette.Purple)
		local downBtn = makeDirButton("Down", "▼\nS", UDim2.fromScale(0.50, 0.83), Palette.Amber)

		-- State antrean kerucut & skor
		local queue: { DirectionId } = {}
		local lastGenerated: DirectionId? = nil

		local function pickNextDirection(): DirectionId
			-- Variasi lincah: hindari 3 arah identik beruntun agar terasa seperti zig-zag kerucut nyata
			local idx = math.random(1, #DIRECTIONS_ORDER)
			local chosen = DIRECTIONS_ORDER[idx]
			if chosen == lastGenerated and math.random() < 0.72 then
				local altIdx = (idx % #DIRECTIONS_ORDER) + 1
				chosen = DIRECTIONS_ORDER[altIdx]
			end
			lastGenerated = chosen
			return chosen
		end

		for _ = 1, 5 do
			table.insert(queue, pickNextDirection())
		end

		local elapsedSec = 0
		local activeDurationSec = 0
		local coneElapsedSec = 0
		local lockRemainingSec = 0
		local stumbleFlashRemainingSec = 0
		local correctCount = 0
		local totalResolved = 0
		local inputCount = 0
		local hitCount = 0
		local missCount = 0
		local combo = 0
		local maxCombo = 0
		local speedPoints = 0
		local finished = false

		local function refreshPromptVisual()
			local currentDir = queue[1]
			local spec = DIRECTION_SPECS[currentDir]
			activeArrowSymbol.Text = spec.symbol
			activeArrowSymbol.TextColor3 = spec.color
			activeArrowName.Text = spec.shortLabel
			activeCardStroke.Color = if stumbleFlashRemainingSec > 0 then Palette.Red else spec.color
			promptTimerFill.BackgroundColor3 = spec.color

			local p1 = DIRECTION_SPECS[queue[2]].symbol
			local p2 = DIRECTION_SPECS[queue[3]].symbol
			local p3 = DIRECTION_SPECS[queue[4]].symbol
			nextPreviewLabel.Text = string.format("BERIKUTNYA:  %s   ·   %s   ·   %s", p1, p2, p3)

			comboLabel.Text = string.format("COMBO: x%d  (MAX x%d)", combo, maxCombo)
			local accPct = if totalResolved > 0 then math.floor((correctCount / totalResolved) * 100 + 0.5) else 100
			accuracyLabel.Text = string.format("AKURASI: %d%%", accPct)
		end

		local function advanceQueue()
			table.remove(queue, 1)
			table.insert(queue, pickNextDirection())
			coneElapsedSec = 0
			refreshPromptVisual()
		end

		local function computeCurrentRawScore(): number
			local accDenom = math.max(totalResolved, MIN_CONES_FOR_FULL_ACCURACY)
			local accuracyScore = (correctCount / accDenom) * 450
			local clampedSpeed = math.clamp(speedPoints, 0, MAX_SPEED_POINTS)
			local comboScore = math.clamp(maxCombo / MAX_COMBO_TARGET, 0, 1) * 150
			return math.clamp(math.floor(accuracyScore + clampedSpeed + comboScore + 0.5), 0, 1000)
		end

		local function handleDirectionInput(inputDir: DirectionId)
			if finished or isPaused() or lockRemainingSec > 0 then
				return
			end

			local expectedDir = queue[1]
			totalResolved += 1
			inputCount += 1

			if inputDir == expectedDir then
				correctCount += 1
				hitCount += 1
				combo += 1
				if combo > maxCombo then
					maxCombo = combo
				end

				if coneElapsedSec <= 0.42 then
					speedPoints += 16.0
					DrillUiUtil.flashJudgment(hud, string.format("SHARP CUT! (x%d)", combo), "Perfect")
				elseif coneElapsedSec <= 0.78 then
					speedPoints += 12.5
					DrillUiUtil.flashJudgment(hud, string.format("GOOD WEAVE! (x%d)", combo), "Good")
				else
					speedPoints += 9.0
					DrillUiUtil.flashJudgment(hud, string.format("CLEAR (x%d)", combo), "Hit")
				end

				-- Efek geser lincah pada kartu panah
				local spec = DIRECTION_SPECS[inputDir]
				activeCard.Position = UDim2.fromScale(0.5 + spec.offset.X * 0.04, 0.44 + spec.offset.Y * 0.04)
				lockRemainingSec = STEP_CADENCE_LOCK_SEC
				advanceQueue()
			else
				missCount += 1
				combo = 0
				lockRemainingSec = STUMBLE_LOCK_SEC
				stumbleFlashRemainingSec = STUMBLE_LOCK_SEC
				activeCardStroke.Color = Palette.Red
				DrillUiUtil.flashJudgment(hud, "SALAH ARAH! STUMBLE!", "Miss")
				advanceQueue()
			end
		end

		local function bindDirectionButton(button: TextButton, dirId: DirectionId, accentColor: Color3)
			DrillUiUtil.bindInstantPress(cleanup, button, function()
				handleDirectionInput(dirId)
			end, function(isPressed: boolean)
				button.BackgroundColor3 = if isPressed then accentColor else Palette.BgTrack
			end)
		end

		bindDirectionButton(upBtn, "Up", Palette.Cyan)
		bindDirectionButton(downBtn, "Down", Palette.Amber)
		bindDirectionButton(leftBtn, "Left", Palette.GreenBright)
		bindDirectionButton(rightBtn, "Right", Palette.Purple)

		cleanup:Connect(UserInputService.InputBegan, function(input: InputObject)
			if DrillUiUtil.isTypingInTextBox() or isPaused() then
				return
			end
			local code = input.KeyCode
			if code == Enum.KeyCode.W or code == Enum.KeyCode.Up then
				handleDirectionInput("Up")
			elseif code == Enum.KeyCode.S or code == Enum.KeyCode.Down then
				handleDirectionInput("Down")
			elseif code == Enum.KeyCode.A or code == Enum.KeyCode.Left then
				handleDirectionInput("Left")
			elseif code == Enum.KeyCode.D or code == Enum.KeyCode.Right then
				handleDirectionInput("Right")
			end
		end)

		hud.phaseLabel.Text = "IKUTI ARAH PANAH SECEPAT MUNGKIN!"
		refreshPromptVisual()

		cleanup:Connect(RunService.RenderStepped, function(dt: number)
			if finished or isPaused() then
				return
			end

			local clampedDt = math.min(dt, 0.1)
			elapsedSec += clampedDt
			activeDurationSec += clampedDt
			coneElapsedSec += clampedDt
			lockRemainingSec = math.max(0, lockRemainingSec - clampedDt)
			if stumbleFlashRemainingSec > 0 then
				stumbleFlashRemainingSec = math.max(0, stumbleFlashRemainingSec - clampedDt)
				if stumbleFlashRemainingSec <= 0 then
					local activeSpec = DIRECTION_SPECS[queue[1]]
					if activeSpec ~= nil then
						activeCardStroke.Color = activeSpec.color
					end
				else
					activeCardStroke.Color = Palette.Red
				end
			end

			-- Kembalikan posisi kartu ke tengah secara mulus
			activeCard.Position = activeCard.Position:Lerp(UDim2.fromScale(0.5, 0.44), math.min(1, clampedDt * 18))

			if coneElapsedSec >= CONE_TIMEOUT_SEC then
				totalResolved += 1
				combo = 0
				DrillUiUtil.flashJudgment(hud, "TERLAMBAT! KERUCUT TERLEWAT!", "Miss")
				advanceQueue()
			end

			local promptRatio = math.clamp(1 - (coneElapsedSec / CONE_TIMEOUT_SEC), 0, 1)
			promptTimerFill.Size = UDim2.fromScale(promptRatio, 1)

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

return LateralConeWeave
