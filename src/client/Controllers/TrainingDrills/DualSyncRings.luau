--!strict

-- Core Mini-Game 5: Dual-Sync Rhythm Rings (Coordination — Dual Timing, durasi tepat 22.0 detik).
--  * Dua lintasan cincin (Kiri & Kanan) mengecil menuju cincin target pusat secara bergantian maupun serentak (Dual Sync).
--  * Input PC: A / Left (Kiri) dan D / Right (Kanan) mendukung penekanan bersamaan.
--  * Input Mobile: dua tombol jempol besar LEFT & RIGHT yang terikat pada InputBegan untuk multi-touch instan.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DrillUiUtil = require(script.Parent.DrillUiUtil)

type CleanupScope = DrillUiUtil.CleanupScope
type DrillCompleteCallback = DrillUiUtil.DrillCompleteCallback
type DrillModule = DrillUiUtil.DrillModule
type DrillStartContext = DrillUiUtil.DrillStartContext
type TrainingTelemetrySummary = DrillUiUtil.TrainingTelemetrySummary

type RingSide = "Left" | "Right"

type RingNote = {
	side: RingSide,
	hitTime: number,
	isDual: boolean,
	judged: boolean,
	ringFrame: Frame?,
	ringStroke: UIStroke?,
}

type BeatEventSpec = {
	hitTime: number,
	mode: "Left" | "Right" | "Dual",
}

local Palette = DrillUiUtil.Palette

local TOTAL_DURATION_SEC = 22.0
local APPROACH_SEC = 1.30
local PERFECT_ERR_SEC = 0.095
local GOOD_ERR_SEC = 0.195
local HIT_ERR_SEC = 0.305
local AUTO_MISS_LATE_SEC = 0.285

local TARGET_RING_SCALE = 0.44
local START_RING_MULT = 2.15

-- Pola ritme 18 ketukan (6 Kiri, 6 Kanan, 6 Dual Sync = 24 cincin target) sepanjang 22.0 detik
local BEAT_PATTERN: { BeatEventSpec } = table.freeze({
	table.freeze({ hitTime = 1.85, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 2.95, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 4.05, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 5.15, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 6.35, mode = "Dual" :: "Dual" }),
	table.freeze({ hitTime = 7.65, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 8.60, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 9.60, mode = "Dual" :: "Dual" }),
	table.freeze({ hitTime = 10.75, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 11.70, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 12.70, mode = "Dual" :: "Dual" }),
	table.freeze({ hitTime = 13.90, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 14.80, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 15.70, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 16.60, mode = "Right" :: "Right" }),
	table.freeze({ hitTime = 17.65, mode = "Dual" :: "Dual" }),
	table.freeze({ hitTime = 18.85, mode = "Dual" :: "Dual" }),
	table.freeze({ hitTime = 19.90, mode = "Left" :: "Left" }),
	table.freeze({ hitTime = 20.85, mode = "Dual" :: "Dual" }),
})

local DualSyncRings: DrillModule = {
	Id = "DualSyncRings",
	Start = function(
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	)
		local function isPaused(): boolean
			return context ~= nil and context.isPaused()
		end
		local accent = Palette.Purple
		local leftColor = Palette.Cyan
		local rightColor = Color3.fromRGB(217, 70, 239)
		local dualColor = Palette.Amber

		local hud = DrillUiUtil.createHudStrip(container, cleanup, accent)

		local arena = DrillUiUtil.newFrame(
			container,
			"RingsArena",
			UDim2.fromScale(0.96, 0.49),
			UDim2.fromScale(0.02, 0.25),
			Palette.BgCard,
			0.1
		)
		DrillUiUtil.addCorner(arena, 0.06, 0)
		DrillUiUtil.addStroke(arena, accent, 1, 0.55)
		cleanup:AddInstance(arena)

		local syncBadge = DrillUiUtil.newLabel(
			arena,
			"SyncHintBadge",
			"KETUK TEPAT SAAT CINCIN LUAR MENYATU DENGAN CINCIN TARGET!",
			UDim2.fromScale(0.92, 0.13),
			UDim2.fromScale(0.04, 0.03),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			10,
			16
		)

		local function buildRingStage(name: string, posX: number, color: Color3): (Frame, Frame, UIStroke)
			local stage = DrillUiUtil.newFrame(
				arena,
				name,
				UDim2.fromScale(0.42, 0.80),
				UDim2.fromScale(posX, 0.56),
				Palette.BgTrack,
				0.25
			)
			stage.AnchorPoint = Vector2.new(0.5, 0.5)
			stage.ClipsDescendants = true
			DrillUiUtil.addAspectRatio(stage, 1.0)
			DrillUiUtil.addCorner(stage, 0.14, 0)
			DrillUiUtil.addStroke(stage, color, 1, 0.55)

			local targetRing = DrillUiUtil.newFrame(
				stage,
				"TargetRing",
				UDim2.fromScale(TARGET_RING_SCALE, TARGET_RING_SCALE),
				UDim2.fromScale(0.5, 0.5),
				color,
				0.84
			)
			targetRing.AnchorPoint = Vector2.new(0.5, 0.5)
			DrillUiUtil.addAspectRatio(targetRing, 1.0)
			DrillUiUtil.addCorner(targetRing, 0.5, 0)
			local targetStroke = DrillUiUtil.addStroke(targetRing, color, 3, 0.1)

			local centerDot = DrillUiUtil.newFrame(
				stage,
				"CenterDot",
				UDim2.fromScale(0.08, 0.08),
				UDim2.fromScale(0.5, 0.5),
				color,
				0.2
			)
			centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
			DrillUiUtil.addAspectRatio(centerDot, 1.0)
			DrillUiUtil.addCorner(centerDot, 0.5, 0)

			return stage, targetRing, targetStroke
		end

		local leftStage, leftTargetRing, leftTargetStroke = buildRingStage("LeftRingStage", 0.27, leftColor)
		local rightStage, rightTargetRing, rightTargetStroke = buildRingStage("RightRingStage", 0.73, rightColor)

		-- Jembatan indikator DUAL SYNC di tengah
		local dualBridge = DrillUiUtil.newFrame(
			arena,
			"DualBridge",
			UDim2.fromScale(0.12, 0.14),
			UDim2.fromScale(0.5, 0.56),
			dualColor,
			0.85
		)
		dualBridge.AnchorPoint = Vector2.new(0.5, 0.5)
		DrillUiUtil.addCorner(dualBridge, 0.35, 0)
		local dualBridgeLabel = DrillUiUtil.newLabel(
			dualBridge,
			"Label",
			"SYNC",
			UDim2.fromScale(0.9, 0.8),
			UDim2.fromScale(0.05, 0.1),
			Palette.TextMuted,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			9,
			14
		)

		-- Dua area tombol sentuh besar untuk jempol Kiri & jempol Kanan (Mobile Multi-Touch + PC A/D)
		local leftPadDefaultBg = Color3.fromRGB(14, 116, 144)
		local leftPadPressedBg = Color3.fromRGB(8, 145, 178)
		local leftPad = DrillUiUtil.newActionButton(
			container,
			"LeftThumbButton",
			"◀ LEFT RING  [A / ◀]",
			UDim2.fromScale(0.47, 0.22),
			UDim2.fromScale(0.245, 0.88),
			leftPadDefaultBg,
			leftColor
		)
		leftPad.AutoButtonColor = false
		DrillUiUtil.addSizeConstraint(leftPad, Vector2.new(120, 48))
		cleanup:AddInstance(leftPad)

		local rightPadDefaultBg = Color3.fromRGB(134, 25, 143)
		local rightPadPressedBg = Color3.fromRGB(192, 38, 211)
		local rightPad = DrillUiUtil.newActionButton(
			container,
			"RightThumbButton",
			"RIGHT RING ▶  [D / ▶]",
			UDim2.fromScale(0.47, 0.22),
			UDim2.fromScale(0.755, 0.88),
			rightPadDefaultBg,
			rightColor
		)
		rightPad.AutoButtonColor = false
		DrillUiUtil.addSizeConstraint(rightPad, Vector2.new(120, 48))
		cleanup:AddInstance(rightPad)

		-- Bangun daftar seluruh cincin dari pola ketukan
		local notes: { RingNote } = {}
		for _, spec in BEAT_PATTERN do
			if spec.mode == "Left" then
				table.insert(notes, {
					side = "Left",
					hitTime = spec.hitTime,
					isDual = false,
					judged = false,
					ringFrame = nil,
					ringStroke = nil,
				})
			elseif spec.mode == "Right" then
				table.insert(notes, {
					side = "Right",
					hitTime = spec.hitTime,
					isDual = false,
					judged = false,
					ringFrame = nil,
					ringStroke = nil,
				})
			else
				table.insert(notes, {
					side = "Left",
					hitTime = spec.hitTime,
					isDual = true,
					judged = false,
					ringFrame = nil,
					ringStroke = nil,
				})
				table.insert(notes, {
					side = "Right",
					hitTime = spec.hitTime,
					isDual = true,
					judged = false,
					ringFrame = nil,
					ringStroke = nil,
				})
			end
		end

		local totalNotesCount = #notes
		local elapsedSec = 0
		local activeDurationSec = 0
		local earnedWeight = 0
		local misfirePenalty = 0
		local inputCount = 0
		local hitCount = 0
		local missCount = 0
		local combo = 0
		local maxCombo = 0
		local finished = false

		local function destroyNoteVisual(note: RingNote)
			if note.ringFrame ~= nil then
				note.ringFrame:Destroy()
				note.ringFrame = nil
				note.ringStroke = nil
			end
		end

		local function computeCurrentRawScore(): number
			if totalNotesCount == 0 then
				return 0
			end
			local raw = (earnedWeight / totalNotesCount) * 1000 - misfirePenalty
			return math.clamp(math.floor(raw + 0.5), 0, 1000)
		end

		local function pulseTargetRing(side: RingSide, color: Color3)
			local ring = if side == "Left" then leftTargetRing else rightTargetRing
			local stroke = if side == "Left" then leftTargetStroke else rightTargetStroke
			ring.Size = UDim2.fromScale(TARGET_RING_SCALE * 1.14, TARGET_RING_SCALE * 1.14)
			stroke.Color = color
		end

		local function triggerSide(side: RingSide)
			if finished or isPaused() then
				return
			end
			inputCount += 1

			-- Cari cincin terdekat yang belum dinilai pada sisi terkait dalam jendela aktif
			local candidate: RingNote? = nil
			local bestAbsErr = math.huge
			for _, note in notes do
				if not note.judged and note.side == side then
					local absErr = math.abs(elapsedSec - note.hitTime)
					if absErr <= HIT_ERR_SEC and absErr < bestAbsErr then
						bestAbsErr = absErr
						candidate = note
					end
				end
			end

			if candidate == nil then
				missCount += 1
				combo = 0
				misfirePenalty = math.min(250, misfirePenalty + 12)
				pulseTargetRing(side, Palette.Red)
				DrillUiUtil.flashJudgment(hud, side:upper() .. " TERLALU CEPAT / KOSONG!", "Miss")
				return
			end

			candidate.judged = true
			hitCount += 1
			destroyNoteVisual(candidate)

			local sidePrefix = if candidate.isDual then "SYNC " .. side:upper() else side:upper()
			if bestAbsErr <= PERFECT_ERR_SEC then
				earnedWeight += 1.00
				combo += 1
				if combo > maxCombo then
					maxCombo = combo
				end
				pulseTargetRing(side, Palette.GreenBright)
				DrillUiUtil.flashJudgment(hud, string.format("%s PERFECT! (x%d)", sidePrefix, combo), "Perfect")
			elseif bestAbsErr <= GOOD_ERR_SEC then
				earnedWeight += 0.75
				combo += 1
				if combo > maxCombo then
					maxCombo = combo
				end
				pulseTargetRing(side, Palette.Cyan)
				DrillUiUtil.flashJudgment(hud, string.format("%s GOOD! (x%d)", sidePrefix, combo), "Good")
			else
				earnedWeight += 0.42
				combo = 0
				pulseTargetRing(side, Palette.Amber)
				DrillUiUtil.flashJudgment(hud, sidePrefix .. " HIT", "Hit")
			end
		end

		DrillUiUtil.bindInstantPress(cleanup, leftPad, function()
			triggerSide("Left")
		end, function(isPressed: boolean)
			leftPad.BackgroundColor3 = if isPressed then leftPadPressedBg else leftPadDefaultBg
		end)
		DrillUiUtil.bindInstantPress(cleanup, rightPad, function()
			triggerSide("Right")
		end, function(isPressed: boolean)
			rightPad.BackgroundColor3 = if isPressed then rightPadPressedBg else rightPadDefaultBg
		end)

		cleanup:Connect(UserInputService.InputBegan, function(input: InputObject)
			if DrillUiUtil.isTypingInTextBox() or isPaused() then
				return
			end
			local code = input.KeyCode
			if code == Enum.KeyCode.A or code == Enum.KeyCode.Left then
				triggerSide("Left")
			elseif code == Enum.KeyCode.D or code == Enum.KeyCode.Right then
				triggerSide("Right")
			end
		end)

		hud.phaseLabel.Text = "SINKRONISASI KIRI & KANAN"

		cleanup:Connect(RunService.RenderStepped, function(dt: number)
			if finished or isPaused() then
				return
			end

			local clampedDt = math.min(dt, 0.1)
			elapsedSec += clampedDt
			activeDurationSec += clampedDt

			-- Pulihkan ukuran cincin target secara mulus usai ketukan
			local targetDefaultSize = UDim2.fromScale(TARGET_RING_SCALE, TARGET_RING_SCALE)
			leftTargetRing.Size = leftTargetRing.Size:Lerp(targetDefaultSize, math.min(1, clampedDt * 14))
			rightTargetRing.Size = rightTargetRing.Size:Lerp(targetDefaultSize, math.min(1, clampedDt * 14))
			leftTargetStroke.Color = leftTargetStroke.Color:Lerp(leftColor, math.min(1, clampedDt * 8))
			rightTargetStroke.Color = rightTargetStroke.Color:Lerp(rightColor, math.min(1, clampedDt * 8))

			local hasActiveDualSoon = false

			for _, note in notes do
				if not note.judged then
					local timeUntilHit = note.hitTime - elapsedSec

					if timeUntilHit < -AUTO_MISS_LATE_SEC then
						note.judged = true
						combo = 0
						destroyNoteVisual(note)
						DrillUiUtil.flashJudgment(hud, note.side:upper() .. " RING MISS!", "Miss")
					elseif timeUntilHit <= APPROACH_SEC then
						if note.isDual and timeUntilHit > -0.15 then
							hasActiveDualSoon = true
						end

						if note.ringFrame == nil then
							local stage = if note.side == "Left" then leftStage else rightStage
							local ringColor = if note.isDual
								then dualColor
								elseif note.side == "Left" then leftColor
								else rightColor

							local approachRing = DrillUiUtil.newFrame(
								stage,
								"ApproachRing",
								UDim2.fromScale(
									TARGET_RING_SCALE * START_RING_MULT,
									TARGET_RING_SCALE * START_RING_MULT
								),
								UDim2.fromScale(0.5, 0.5),
								ringColor,
								1
							)
							approachRing.AnchorPoint = Vector2.new(0.5, 0.5)
							approachRing.ZIndex = 5
							DrillUiUtil.addAspectRatio(approachRing, 1.0)
							DrillUiUtil.addCorner(approachRing, 0.5, 0)
							local stroke = DrillUiUtil.addStroke(approachRing, ringColor, 3.2, 0.05)
							cleanup:AddInstance(approachRing)

							note.ringFrame = approachRing
							note.ringStroke = stroke
						end

						local ringInst = note.ringFrame
						if ringInst ~= nil then
							local alpha = math.clamp(timeUntilHit / APPROACH_SEC, -0.22, 1)
							local scaleMult = 1.0 + (START_RING_MULT - 1.0) * math.max(0, alpha)
							if alpha < 0 then
								scaleMult = math.max(0.75, 1.0 + alpha * 0.8)
							end
							local finalScale = TARGET_RING_SCALE * scaleMult
							ringInst.Size = UDim2.fromScale(finalScale, finalScale)
						end
					end
				end
			end

			if hasActiveDualSoon then
				dualBridge.BackgroundTransparency = 0.15
				dualBridgeLabel.TextColor3 = Palette.BgDark
				syncBadge.Text = "⚡ DUAL SYNC! TEKAN KIRI + KANAN BERSAMAAN! ⚡"
				syncBadge.TextColor3 = dualColor
			else
				dualBridge.BackgroundTransparency = 0.85
				dualBridgeLabel.TextColor3 = Palette.TextMuted
				syncBadge.Text = "KETUK SAAT CINCIN LUAR MENYATU DENGAN CINCIN TARGET!"
				syncBadge.TextColor3 = Palette.TextMuted
			end

			local currentScore = computeCurrentRawScore()
			if elapsedSec >= TOTAL_DURATION_SEC then
				finished = true
				for _, note in notes do
					destroyNoteVisual(note)
				end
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

return DualSyncRings
