--!strict

-- Utilitas UI & tipe seragam untuk 5 Core Mini-Games di TrainingDrills/.
-- Seluruh elemen menggunakan koordinat Scale agar responsif di PC maupun Mobile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local NetworkTypes = require(Shared.Types.NetworkTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)
local FeedbackController = require(script.Parent.Parent.FeedbackController)

export type CleanupScope = CleanupUtil.CleanupScope
export type TrainingTelemetrySummary = NetworkTypes.TrainingTelemetrySummary

export type DrillStartContext = {
	isPaused: () -> boolean,
}

export type DrillCompleteCallback = (rawScore: number, telemetry: TrainingTelemetrySummary) -> ()

export type DrillModule = {
	Id: string,
	Start: (
		container: Frame,
		cleanup: CleanupScope,
		onComplete: DrillCompleteCallback,
		context: DrillStartContext?
	) -> (),
}

export type JudgmentTone = "Perfect" | "Excellent" | "Good" | "Hit" | "Miss" | "Info"

export type HudStripRefs = {
	headerFrame: Frame,
	phaseLabel: TextLabel,
	scoreLabel: TextLabel,
	timerLabel: TextLabel,
	timeBarFill: Frame,
	judgmentLabel: TextLabel,
}

local Palette = table.freeze({
	BgDark = Color3.fromRGB(15, 23, 42),
	BgCard = Color3.fromRGB(23, 33, 52),
	BgTrack = Color3.fromRGB(30, 41, 59),
	TextPrimary = Color3.fromRGB(241, 245, 249),
	TextMuted = Color3.fromRGB(148, 163, 184),
	Cyan = Color3.fromRGB(56, 189, 248),
	Green = Color3.fromRGB(34, 197, 94),
	GreenBright = Color3.fromRGB(74, 222, 128),
	Amber = Color3.fromRGB(251, 191, 36),
	Orange = Color3.fromRGB(251, 146, 60),
	Red = Color3.fromRGB(239, 68, 68),
	Purple = Color3.fromRGB(168, 85, 247),
})

local JUDGMENT_COLORS: { [string]: Color3 } = table.freeze({
	Perfect = Palette.GreenBright,
	Excellent = Palette.Cyan,
	Good = Palette.Green,
	Hit = Palette.Amber,
	Miss = Palette.Red,
	Info = Palette.TextPrimary,
})

local function addCorner(parent: Instance, scaleRadius: number, pixelRadius: number?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scaleRadius, pixelRadius or 0)
	corner.Parent = parent
	return corner
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function addAspectRatio(parent: Instance, ratio: number): UIAspectRatioConstraint
	local constraint = Instance.new("UIAspectRatioConstraint")
	constraint.AspectRatio = ratio
	constraint.AspectType = Enum.AspectType.FitWithinMaxSize
	constraint.DominantAxis = Enum.DominantAxis.Width
	constraint.Parent = parent
	return constraint
end

local function addSizeConstraint(parent: Instance, minSize: Vector2?, maxSize: Vector2?): UISizeConstraint
	local constraint = Instance.new("UISizeConstraint")
	if minSize ~= nil then
		constraint.MinSize = minSize
	end
	if maxSize ~= nil then
		constraint.MaxSize = maxSize
	end
	constraint.Parent = parent
	return constraint
end

local function addTextSizeConstraint(label: GuiObject, minSize: number, maxSize: number): UITextSizeConstraint
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	return constraint
end

local function newFrame(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	color: Color3,
	transparency: number
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function newLabel(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	color: Color3,
	font: Enum.Font,
	xAlign: Enum.TextXAlignment,
	minText: number,
	maxText: number
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Text = text
	label.TextColor3 = color
	label.Font = font
	label.TextScaled = true
	label.TextXAlignment = xAlign
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = parent
	addTextSizeConstraint(label, minText, maxText)
	return label
end

local function newActionButton(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	bgColor: Color3,
	strokeColor: Color3
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Size = size
	button.Position = position
	button.BackgroundColor3 = bgColor
	button.BackgroundTransparency = 0.05
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Text = text
	button.TextColor3 = Palette.TextPrimary
	button.Font = Enum.Font.GothamBlack
	button.TextScaled = true
	button.Parent = parent
	addCorner(button, 0.22, 0)
	addStroke(button, strokeColor, 2, 0.2)
	addTextSizeConstraint(button, 13, 26)
	return button
end

-- Header standar di bagian atas area drill: fase/instruksi, skor berjalan, sisa waktu, bar waktu, & label judgment.
local function createHudStrip(container: Frame, cleanup: CleanupScope, accentColor: Color3): HudStripRefs
	local header = newFrame(
		container,
		"DrillHudStrip",
		UDim2.fromScale(0.96, 0.15),
		UDim2.fromScale(0.02, 0.01),
		Palette.BgCard,
		0.15
	)
	addCorner(header, 0.18, 0)
	addStroke(header, accentColor, 1.2, 0.45)
	cleanup:AddInstance(header)

	local phaseLabel = newLabel(
		header,
		"PhaseLabel",
		"BERSIAP",
		UDim2.fromScale(0.46, 0.48),
		UDim2.fromScale(0.03, 0.08),
		accentColor,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		11,
		20
	)

	local scoreLabel = newLabel(
		header,
		"ScoreLabel",
		"SKOR: 0",
		UDim2.fromScale(0.24, 0.48),
		UDim2.fromScale(0.50, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		12,
		22
	)

	local timerLabel = newLabel(
		header,
		"TimerLabel",
		"22.0s",
		UDim2.fromScale(0.21, 0.48),
		UDim2.fromScale(0.76, 0.08),
		Palette.Amber,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Right,
		12,
		22
	)

	local timeBarBg =
		newFrame(header, "TimeBarBg", UDim2.fromScale(0.94, 0.18), UDim2.fromScale(0.03, 0.68), Palette.BgTrack, 0)
	addCorner(timeBarBg, 0.5, 0)

	local timeBarFill = newFrame(timeBarBg, "TimeBarFill", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), accentColor, 0)
	addCorner(timeBarFill, 0.5, 0)

	local judgmentLabel = newLabel(
		container,
		"JudgmentBanner",
		"",
		UDim2.fromScale(0.76, 0.075),
		UDim2.fromScale(0.12, 0.168),
		Palette.GreenBright,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		12,
		24
	)
	judgmentLabel.ZIndex = 8
	cleanup:AddInstance(judgmentLabel)

	return {
		headerFrame = header,
		phaseLabel = phaseLabel,
		scoreLabel = scoreLabel,
		timerLabel = timerLabel,
		timeBarFill = timeBarFill,
		judgmentLabel = judgmentLabel,
	}
end

local function updateHudStrip(hud: HudStripRefs, currentScore: number, remainingSec: number, totalSec: number)
	local clampedScore = math.clamp(math.floor(currentScore + 0.5), 0, 1000)
	local clampedRem = math.max(0, remainingSec)
	hud.scoreLabel.Text = string.format("SKOR: %d", clampedScore)
	hud.timerLabel.Text = string.format("%.1fs", clampedRem)
	local ratio = if totalSec > 0 then math.clamp(clampedRem / totalSec, 0, 1) else 0
	hud.timeBarFill.Size = UDim2.fromScale(ratio, 1)
end

local function flashJudgment(hud: HudStripRefs, text: string, tone: JudgmentTone, silent: boolean?)
	local label = hud.judgmentLabel
	if label.Parent == nil then
		return
	end
	label.Text = text
	label.TextColor3 = JUDGMENT_COLORS[tone] or Palette.TextPrimary
	label.TextTransparency = 0
	label.Size = UDim2.fromScale(0.82, 0.088)
	label.Position = UDim2.fromScale(0.09, 0.162)
	TweenService:Create(label, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(0.76, 0.075),
		Position = UDim2.fromScale(0.12, 0.168),
	}):Play()

	if silent ~= true then
		if tone == "Perfect" or tone == "Excellent" then
			FeedbackController:Play("TrainingPerfect")
		elseif tone == "Good" or tone == "Hit" then
			FeedbackController:Play("TrainingGood")
		elseif tone == "Miss" then
			FeedbackController:Play("TrainingMiss")
		end
	end
end

local function isTypingInTextBox(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
end

local function isPointerPressInput(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
end

local function hasAnyActiveInput(activeInputs: { [InputObject]: boolean }): boolean
	return next(activeInputs) ~= nil
end

-- Mengikat klik kiri mouse & sentuhan layar dengan pelacakan InputObject independen per tombol
-- (InputBegan pada GuiObject + InputEnded pada UserInputService) agar multi-touch sejati & bebas stuck.
local function bindInstantPress(
	cleanup: CleanupScope,
	button: GuiButton,
	onPress: (input: InputObject) -> (),
	onStateChanged: ((isPressed: boolean) -> ())?
)
	local activeInputs: { [InputObject]: boolean } = {}
	local wasPressed = false

	local function syncPressedState()
		local isNowPressed = hasAnyActiveInput(activeInputs)
		if isNowPressed ~= wasPressed then
			wasPressed = isNowPressed
			if onStateChanged ~= nil then
				onStateChanged(isNowPressed)
			end
		end
	end

	cleanup:Connect(button.InputBegan, function(input: InputObject)
		if not isPointerPressInput(input) then
			return
		end
		if activeInputs[input] then
			return
		end
		activeInputs[input] = true
		syncPressedState()
		onPress(input)
	end)

	cleanup:Connect(UserInputService.InputEnded, function(input: InputObject)
		if activeInputs[input] then
			activeInputs[input] = nil
			syncPressedState()
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local cleared = false
			for trackedInput in activeInputs do
				if trackedInput.UserInputType == Enum.UserInputType.MouseButton1 then
					activeInputs[trackedInput] = nil
					cleared = true
				end
			end
			if cleared then
				syncPressedState()
			end
		end
	end)

	cleanup:Connect(UserInputService.WindowFocusReleased, function()
		if hasAnyActiveInput(activeInputs) then
			table.clear(activeInputs)
			syncPressedState()
		end
	end)

	cleanup:AddCallback(function()
		table.clear(activeInputs)
		wasPressed = false
	end)
end

-- Mengikat input tahan (hold) yang aman terhadap slide-out jari & multi-touch melalui pencocokan InputObject.
local function bindHoldInput(cleanup: CleanupScope, button: GuiButton, onHoldChanged: (isHeld: boolean) -> ())
	local activeInputs: { [InputObject]: boolean } = {}
	local wasHeld = false

	local function syncHoldState()
		local isNowHeld = hasAnyActiveInput(activeInputs)
		if isNowHeld ~= wasHeld then
			wasHeld = isNowHeld
			onHoldChanged(isNowHeld)
		end
	end

	cleanup:Connect(button.InputBegan, function(input: InputObject)
		if not isPointerPressInput(input) then
			return
		end
		if activeInputs[input] then
			return
		end
		activeInputs[input] = true
		syncHoldState()
	end)

	cleanup:Connect(UserInputService.InputEnded, function(input: InputObject)
		if activeInputs[input] then
			activeInputs[input] = nil
			syncHoldState()
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local cleared = false
			for trackedInput in activeInputs do
				if trackedInput.UserInputType == Enum.UserInputType.MouseButton1 then
					activeInputs[trackedInput] = nil
					cleared = true
				end
			end
			if cleared then
				syncHoldState()
			end
		end
	end)

	cleanup:Connect(UserInputService.WindowFocusReleased, function()
		if hasAnyActiveInput(activeInputs) then
			table.clear(activeInputs)
			syncHoldState()
		end
	end)

	cleanup:AddCallback(function()
		table.clear(activeInputs)
		if wasHeld then
			wasHeld = false
			onHoldChanged(false)
		end
	end)
end

local DrillUiUtil = table.freeze({
	Palette = Palette,
	addCorner = addCorner,
	addStroke = addStroke,
	addAspectRatio = addAspectRatio,
	addSizeConstraint = addSizeConstraint,
	addTextSizeConstraint = addTextSizeConstraint,
	newFrame = newFrame,
	newLabel = newLabel,
	newActionButton = newActionButton,
	createHudStrip = createHudStrip,
	updateHudStrip = updateHudStrip,
	flashJudgment = flashJudgment,
	isTypingInTextBox = isTypingInTextBox,
	bindInstantPress = bindInstantPress,
	bindHoldInput = bindHoldInput,
})

return DrillUiUtil
