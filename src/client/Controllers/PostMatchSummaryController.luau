--!strict

-- Panel Ringkasan Pasca-Lomba (Backlog M7.3):
--  * Menampilkan hasil lomba (100m Sprint / 400m Satu Putaran), peringkat, badge NEW PERSONAL BEST!,
--    tabel photo-finish 8 jalur presisi 0.001s, hadiah Cash, kenaikan 3 atribut lari + OverallRating/CareerStage,
--    perubahan kondisi + badge ConditionTier, dan banner peringatan cedera bila terjadi.
--  * Menggunakan UDim2.fromScale + UIAspectRatioConstraint + ScreenInsets.DeviceSafeInsets agar responsif di PC & Mobile.
--  * Seluruh Instance & koneksi event dikelola CleanupUtil tanpa kebocoran memori.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local DrillUiUtil = require(script.Parent.TrainingDrills.DrillUiUtil)

type CleanupScope = CleanupUtil.CleanupScope
type ConditionTier = PlayerProfileTypes.ConditionTier
type EventType = RunningMatchTypes.EventType
type RaceStandingEntry = RunningMatchTypes.RaceStandingEntry
type MatchPersonalResult = NetworkTypes.MatchPersonalResult
type MatchStateChangedPayload = NetworkTypes.MatchStateChangedPayload

type TierDisplayInfo = {
	label: string,
	color: Color3,
}

local Palette = DrillUiUtil.Palette

local COLOR_GOLD = Color3.fromRGB(250, 204, 21)
local COLOR_GOLD_DARK = Color3.fromRGB(113, 63, 18)
local COLOR_LOCAL_ROW = Color3.fromRGB(30, 58, 138)
local COLOR_BOT_NAME = Color3.fromRGB(203, 213, 225)
local COLOR_INJURY_BG = Color3.fromRGB(127, 29, 29)
local COLOR_RETURN_BTN = Color3.fromRGB(14, 116, 144)

local DEFAULT_RETURN_TIMEOUT_SEC = 3
local PORTRAIT_WIDTH_THRESHOLD_PX = 410
local CLOSE_ACTION_NAME = "ProAthlete_PostMatchSummaryClose"
local CLOSE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value + 120

local TIER_DISPLAY: { [ConditionTier]: TierDisplayInfo } = table.freeze({
	SangatBaik = table.freeze({ label = "Sangat Baik", color = Palette.Green }),
	CukupBaik = table.freeze({ label = "Cukup Baik", color = Palette.Cyan }),
	Lelah = table.freeze({ label = "Lelah", color = Palette.Amber }),
	SangatLelah = table.freeze({ label = "Sangat Lelah", color = Palette.Orange }),
	Cedera = table.freeze({ label = "Cedera", color = Palette.Red }),
})

local localPlayer = Players.LocalPlayer

local panelScope: CleanupScope = CleanupUtil.New()
local isPanelOpen = false
local hasLeftInitialMatch = false
local panelToken = 0
local isInitialized = false
local isStarted = false

local function formatEventTitle(eventType: EventType): string
	if eventType == "400m" then
		return "400m Satu Putaran"
	end
	return "100m Sprint"
end

local function closePanel()
	isPanelOpen = false
	hasLeftInitialMatch = false
	panelToken += 1
	panelScope:Clean()
end

local function isInRunningMatchState(): boolean
	return localPlayer:GetAttribute("ActivityState") == "InRunningMatch"
end

local function getViewportSize(fallbackContainer: GuiObject?): Vector2
	if fallbackContainer ~= nil and fallbackContainer.AbsoluteSize.X > 0 and fallbackContainer.AbsoluteSize.Y > 0 then
		return fallbackContainer.AbsoluteSize
	end
	local camera = Workspace.CurrentCamera
	if camera ~= nil and camera.ViewportSize.X > 0 and camera.ViewportSize.Y > 0 then
		return camera.ViewportSize
	end
	return Vector2.new(1280, 720)
end

local function buildRewardRow(
	parent: Instance,
	name: string,
	posY: number,
	height: number,
	title: string,
	gain: number
): Frame
	local row = DrillUiUtil.newFrame(
		parent,
		name,
		UDim2.fromScale(0.92, height),
		UDim2.fromScale(0.04, posY),
		Palette.BgTrack,
		0.35
	)
	DrillUiUtil.addCorner(row, 0.25, 0)

	DrillUiUtil.newLabel(
		row,
		"Title",
		title,
		UDim2.fromScale(0.64, 0.84),
		UDim2.fromScale(0.04, 0.08),
		Palette.TextPrimary,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		14
	)

	DrillUiUtil.newLabel(
		row,
		"Gain",
		string.format("%+.2f", gain),
		UDim2.fromScale(0.28, 0.84),
		UDim2.fromScale(0.68, 0.08),
		if gain > 0 then Palette.GreenBright else Palette.TextMuted,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Right,
		10,
		15
	)
	return row
end

local function buildConditionDeltaChip(
	parent: Instance,
	name: string,
	posX: number,
	width: number,
	labelText: string,
	delta: number,
	isHigherBetter: boolean
)
	local chip = DrillUiUtil.newFrame(
		parent,
		name,
		UDim2.fromScale(width, 0.44),
		UDim2.fromScale(posX, 0.48),
		Palette.BgTrack,
		0.25
	)
	DrillUiUtil.addCorner(chip, 0.22, 0)

	DrillUiUtil.newLabel(
		chip,
		"Name",
		labelText,
		UDim2.fromScale(0.90, 0.42),
		UDim2.fromScale(0.05, 0.06),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		9,
		12
	)

	local isPositiveEffect = if isHigherBetter then (delta >= 0) else (delta <= 0)
	local valueColor = if delta == 0
		then Palette.TextPrimary
		elseif isPositiveEffect then Palette.GreenBright
		else Palette.Red

	DrillUiUtil.newLabel(
		chip,
		"Value",
		string.format("%+.1f", delta),
		UDim2.fromScale(0.90, 0.48),
		UDim2.fromScale(0.05, 0.48),
		valueColor,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center,
		11,
		16
	)
end

local function showSummary(payload: MatchStateChangedPayload)
	closePanel()

	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 5)
	if playerGui == nil then
		return
	end

	panelToken += 1
	local currentToken = panelToken
	isPanelOpen = true
	hasLeftInitialMatch = not isInRunningMatchState()

	local eventType: EventType = payload.eventType
	local standings: { RaceStandingEntry } = payload.standings or {}
	local personal: MatchPersonalResult? = payload.personal
	if personal ~= nil then
		if personal.isNewPersonalBest then
			FeedbackController:Play("RaceNewPersonalBest")
			if personal.cashEarned > 0 then
				task.delay(0.45, function()
					if isPanelOpen and panelToken == currentToken then
						FeedbackController:Play("CashTransaction")
					end
				end)
			end
		elseif personal.cashEarned > 0 then
			FeedbackController:Play("CashTransaction")
		end
	end
	local returnAfterSec = if type(payload.returnAfterSec) == "number" and payload.returnAfterSec > 0
		then payload.returnAfterSec
		else DEFAULT_RETURN_TIMEOUT_SEC

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PostMatchSummaryGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	screenGui.DisplayOrder = 30
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui
	panelScope:AddInstance(screenGui)

	local backdrop = DrillUiUtil.newFrame(
		screenGui,
		"Backdrop",
		UDim2.fromScale(1, 1),
		UDim2.fromScale(0, 0),
		Color3.fromRGB(2, 6, 23),
		0.35
	)
	backdrop.Active = true

	local card = DrillUiUtil.newFrame(
		backdrop,
		"SummaryCard",
		UDim2.fromScale(0.94, 0.92),
		UDim2.fromScale(0.5, 0.5),
		Palette.BgDark,
		0.04
	)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	local cardAspect = DrillUiUtil.addAspectRatio(card, 1.6)
	local cardSizeConstraint = DrillUiUtil.addSizeConstraint(card, nil, Vector2.new(1100, 690))
	DrillUiUtil.addCorner(card, 0.03, 0)
	DrillUiUtil.addStroke(card, Palette.Cyan, 2, 0.35)

	-- -----------------------------------------------------------------------
	-- 1. HEADER: Nomor Lomba, Peringkat Pemain, & Badge NEW PERSONAL BEST!
	-- -----------------------------------------------------------------------
	local header = DrillUiUtil.newFrame(
		card,
		"Header",
		UDim2.fromScale(0.94, 0.14),
		UDim2.fromScale(0.03, 0.025),
		Palette.BgCard,
		0.25
	)
	DrillUiUtil.addCorner(header, 0.14, 0)
	DrillUiUtil.addStroke(header, Palette.BgTrack, 1.5, 0.25)

	local eventTitleLabel = DrillUiUtil.newLabel(
		header,
		"EventTitle",
		string.upper(formatEventTitle(eventType)),
		UDim2.fromScale(0.52, 0.44),
		UDim2.fromScale(0.025, 0.08),
		Palette.Cyan,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		11,
		16
	)

	local rankText = "HASIL PERTANDINGAN"
	local rankColor = Palette.TextPrimary
	if personal ~= nil then
		if personal.rank == 1 and personal.didFinish then
			rankText = string.format("#1 JUARA!  ·  Jalur %d", personal.lane)
			rankColor = COLOR_GOLD
		else
			rankText = string.format("#%d  ·  Jalur %d", personal.rank, personal.lane)
			rankColor = Palette.TextPrimary
		end
	end

	local rankTitleLabel = DrillUiUtil.newLabel(
		header,
		"RankTitle",
		rankText,
		UDim2.fromScale(0.54, 0.48),
		UDim2.fromScale(0.025, 0.48),
		rankColor,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Left,
		14,
		26
	)

	local pbBadge: Frame? = nil
	if personal ~= nil and personal.isNewPersonalBest and personal.personalBestSec ~= nil then
		local createdPbBadge = DrillUiUtil.newFrame(
			header,
			"PersonalBestBadge",
			UDim2.fromScale(0.38, 0.62),
			UDim2.fromScale(0.595, 0.19),
			COLOR_GOLD_DARK,
			0.1
		)
		DrillUiUtil.addCorner(createdPbBadge, 0.28, 0)
		DrillUiUtil.addStroke(createdPbBadge, COLOR_GOLD, 2, 0.1)

		DrillUiUtil.newLabel(
			createdPbBadge,
			"Label",
			string.format("NEW PERSONAL BEST!  %.3fs", personal.personalBestSec),
			UDim2.fromScale(0.92, 0.80),
			UDim2.fromScale(0.04, 0.10),
			COLOR_GOLD,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			10,
			17
		)
		pbBadge = createdPbBadge
	end

	-- -----------------------------------------------------------------------
	-- 2. BODY: Scroll adaptif (2-kolom Landscape / vertikal Portrait < 410px)
	-- -----------------------------------------------------------------------
	local bodyScroll = Instance.new("ScrollingFrame")
	bodyScroll.Name = "Body"
	bodyScroll.Size = UDim2.fromScale(0.94, 0.66)
	bodyScroll.Position = UDim2.fromScale(0.03, 0.185)
	bodyScroll.BackgroundTransparency = 1
	bodyScroll.BorderSizePixel = 0
	bodyScroll.CanvasSize = UDim2.fromOffset(0, 0)
	bodyScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	bodyScroll.ScrollBarThickness = 0
	bodyScroll.ScrollBarImageColor3 = Palette.Cyan
	bodyScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	bodyScroll.ScrollingEnabled = false
	bodyScroll.ClipsDescendants = true
	bodyScroll.Parent = card

	local bodyPortraitLayout = Instance.new("UIListLayout")
	bodyPortraitLayout.Name = "PortraitStackLayout"
	bodyPortraitLayout.FillDirection = Enum.FillDirection.Vertical
	bodyPortraitLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bodyPortraitLayout.Padding = UDim.new(0, 10)

	local bodyPortraitPadding = Instance.new("UIPadding")
	bodyPortraitPadding.Name = "PortraitScrollPadding"
	bodyPortraitPadding.PaddingRight = UDim.new(0, 8)
	bodyPortraitPadding.PaddingBottom = UDim.new(0, 8)

	local leftWidth = if personal ~= nil then 0.56 else 1.0
	local standingsPanel = DrillUiUtil.newFrame(
		bodyScroll,
		"StandingsPanel",
		UDim2.fromScale(leftWidth, 1.0),
		UDim2.fromScale(0, 0),
		Palette.BgCard,
		0.15
	)
	standingsPanel.LayoutOrder = 1
	DrillUiUtil.addCorner(standingsPanel, 0.04, 0)
	DrillUiUtil.addStroke(standingsPanel, Palette.BgTrack, 1.5, 0.25)

	local tableContainer = DrillUiUtil.newFrame(
		standingsPanel,
		"TableContainer",
		UDim2.fromScale(0.95, 0.94),
		UDim2.fromScale(0.025, 0.03),
		Palette.BgCard,
		1
	)

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0.01, 0)
	listLayout.Parent = tableContainer

	-- Baris Header Klasemen
	local headerRow = DrillUiUtil.newFrame(
		tableContainer,
		"HeaderRow",
		UDim2.fromScale(1, 0.095),
		UDim2.fromScale(0, 0),
		Palette.BgTrack,
		0.2
	)
	headerRow.LayoutOrder = 0
	DrillUiUtil.addCorner(headerRow, 0.2, 0)

	DrillUiUtil.newLabel(
		headerRow,
		"ColPos",
		"POS",
		UDim2.fromScale(0.12, 0.80),
		UDim2.fromScale(0.02, 0.10),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		9,
		13
	)
	DrillUiUtil.newLabel(
		headerRow,
		"ColLane",
		"JALUR",
		UDim2.fromScale(0.14, 0.80),
		UDim2.fromScale(0.14, 0.10),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center,
		9,
		13
	)
	DrillUiUtil.newLabel(
		headerRow,
		"ColName",
		"ATLET",
		UDim2.fromScale(0.46, 0.80),
		UDim2.fromScale(0.29, 0.10),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Left,
		9,
		13
	)
	DrillUiUtil.newLabel(
		headerRow,
		"ColTime",
		"WAKTU",
		UDim2.fromScale(0.22, 0.80),
		UDim2.fromScale(0.76, 0.10),
		Palette.TextMuted,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Right,
		9,
		13
	)

	local standingRowFrames: { Frame } = {}

	-- Baris Klasemen Photo-Finish
	for index, entry in ipairs(standings) do
		local rank = if type(entry.rank) == "number" then entry.rank else entry.placement
		local isMe = not entry.isBot and entry.userId == localPlayer.UserId
		local didFinish = entry.didFinish ~= false

		local rowBg = if isMe then COLOR_LOCAL_ROW elseif index % 2 == 0 then Palette.BgTrack else Palette.BgDark

		local row = DrillUiUtil.newFrame(
			tableContainer,
			"Row_" .. tostring(index),
			UDim2.fromScale(1, 0.096),
			UDim2.fromScale(0, 0),
			rowBg,
			if isMe then 0.08 else 0.3
		)
		row.LayoutOrder = index
		DrillUiUtil.addCorner(row, 0.22, 0)
		if isMe then
			DrillUiUtil.addStroke(row, Palette.Cyan, 1.5, 0.15)
		end
		table.insert(standingRowFrames, row)

		DrillUiUtil.newLabel(
			row,
			"Pos",
			"#" .. tostring(rank),
			UDim2.fromScale(0.12, 0.82),
			UDim2.fromScale(0.02, 0.09),
			if rank == 1 and didFinish then COLOR_GOLD else Palette.TextPrimary,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Left,
			10,
			16
		)

		DrillUiUtil.newLabel(
			row,
			"Lane",
			"L" .. tostring(entry.lane),
			UDim2.fromScale(0.14, 0.82),
			UDim2.fromScale(0.14, 0.09),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center,
			10,
			14
		)

		local nameLabelText = if isMe
			then (entry.displayName .. " (Anda)")
			elseif entry.isBot then (entry.displayName .. " [BOT]")
			else entry.displayName

		DrillUiUtil.newLabel(
			row,
			"Name",
			nameLabelText,
			UDim2.fromScale(0.46, 0.82),
			UDim2.fromScale(0.29, 0.09),
			if isMe then Palette.TextPrimary elseif entry.isBot then COLOR_BOT_NAME else Palette.TextPrimary,
			if isMe then Enum.Font.GothamBlack else Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			10,
			15
		)

		local timeText = if didFinish then string.format("%.3fs", entry.finishTimeSec) else "DNF"
		local timeColor = if not didFinish then Palette.Red elseif rank == 1 then COLOR_GOLD else Palette.Cyan

		DrillUiUtil.newLabel(
			row,
			"Time",
			timeText,
			UDim2.fromScale(0.22, 0.82),
			UDim2.fromScale(0.76, 0.09),
			timeColor,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Right,
			10,
			16
		)
	end

	local rightCol: Frame? = nil
	local rewardCard: Frame? = nil
	local conditionCard: Frame? = nil
	local injuryBanner: Frame? = nil
	local hasInjury = false

	-- Kolom Kanan: Kartu Hadiah & Progres + Kartu Kondisi & Cedera
	if personal ~= nil then
		local createdRightCol = DrillUiUtil.newFrame(
			bodyScroll,
			"RightColumn",
			UDim2.fromScale(0.415, 1.0),
			UDim2.fromScale(0.585, 0),
			Palette.BgDark,
			1
		)
		createdRightCol.LayoutOrder = 2
		rightCol = createdRightCol

		hasInjury = personal.didSustainInjury
		local rewardHeight = if hasInjury then 0.42 else 0.54
		local condPosY = if hasInjury then 0.45 else 0.58
		local condHeight = if hasInjury then 0.30 else 0.42

		-- Kartu Hadiah & Progres
		local createdRewardCard = DrillUiUtil.newFrame(
			createdRightCol,
			"RewardCard",
			UDim2.fromScale(1, rewardHeight),
			UDim2.fromScale(0, 0),
			Palette.BgCard,
			0.15
		)
		DrillUiUtil.addCorner(createdRewardCard, 0.06, 0)
		DrillUiUtil.addStroke(createdRewardCard, Palette.BgTrack, 1.5, 0.25)
		rewardCard = createdRewardCard

		DrillUiUtil.newLabel(
			createdRewardCard,
			"Title",
			"HADIAH & PROGRES",
			UDim2.fromScale(0.54, 0.14),
			UDim2.fromScale(0.04, 0.05),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			9,
			13
		)

		DrillUiUtil.newLabel(
			createdRewardCard,
			"CashValue",
			string.format("+%d Cash", personal.cashEarned),
			UDim2.fromScale(0.42, 0.18),
			UDim2.fromScale(0.54, 0.04),
			Palette.GreenBright,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Right,
			12,
			20
		)

		buildRewardRow(createdRewardCard, "RowSprint", 0.25, 0.16, "Sprint Technique", personal.sportGains.SprintTechnique)
		buildRewardRow(
			createdRewardCard,
			"RowEndurance",
			0.43,
			0.16,
			"Endurance Running",
			personal.sportGains.EnduranceRunning
		)
		buildRewardRow(
			createdRewardCard,
			"RowEfficiency",
			0.61,
			0.16,
			"Running Efficiency",
			personal.sportGains.RunningEfficiency
		)

		DrillUiUtil.newLabel(
			createdRewardCard,
			"OverallLabel",
			string.format("Overall %.1f  ·  %s", personal.newOverallRating, personal.careerStage),
			UDim2.fromScale(0.92, 0.16),
			UDim2.fromScale(0.04, 0.81),
			COLOR_GOLD,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			11,
			16
		)

		-- Kartu Kondisi Fisik
		local createdConditionCard = DrillUiUtil.newFrame(
			createdRightCol,
			"ConditionCard",
			UDim2.fromScale(1, condHeight),
			UDim2.fromScale(0, condPosY),
			Palette.BgCard,
			0.15
		)
		DrillUiUtil.addCorner(createdConditionCard, 0.06, 0)
		DrillUiUtil.addStroke(createdConditionCard, Palette.BgTrack, 1.5, 0.25)
		conditionCard = createdConditionCard

		DrillUiUtil.newLabel(
			createdConditionCard,
			"Title",
			"KONDISI PASCA-LOMBA",
			UDim2.fromScale(0.56, 0.26),
			UDim2.fromScale(0.04, 0.09),
			Palette.TextMuted,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Left,
			9,
			13
		)

		local tierInfo = TIER_DISPLAY[personal.newConditionTier] or TIER_DISPLAY.CukupBaik
		local tierPill = DrillUiUtil.newFrame(
			createdConditionCard,
			"TierBadge",
			UDim2.fromScale(0.36, 0.26),
			UDim2.fromScale(0.60, 0.09),
			tierInfo.color,
			0.18
		)
		DrillUiUtil.addCorner(tierPill, 0.35, 0)
		DrillUiUtil.addStroke(tierPill, tierInfo.color, 1.5, 0.1)

		DrillUiUtil.newLabel(
			tierPill,
			"Label",
			tierInfo.label,
			UDim2.fromScale(0.90, 0.80),
			UDim2.fromScale(0.05, 0.10),
			Palette.TextPrimary,
			Enum.Font.GothamBlack,
			Enum.TextXAlignment.Center,
			9,
			13
		)

		local delta = personal.conditionDelta
		buildConditionDeltaChip(createdConditionCard, "EnergyChip", 0.04, 0.29, "ENERGY", delta.energy, true)
		buildConditionDeltaChip(createdConditionCard, "FatigueChip", 0.355, 0.29, "FATIGUE", delta.fatigue, false)
		buildConditionDeltaChip(createdConditionCard, "FitnessChip", 0.67, 0.29, "FITNESS", delta.fitness, true)

		-- Banner Peringatan Cedera (hanya muncul bila pemain mengalami cedera)
		if hasInjury then
			local createdInjuryBanner = DrillUiUtil.newFrame(
				createdRightCol,
				"InjuryBanner",
				UDim2.fromScale(1, 0.22),
				UDim2.fromScale(0, 0.78),
				COLOR_INJURY_BG,
				0.08
			)
			DrillUiUtil.addCorner(createdInjuryBanner, 0.1, 0)
			DrillUiUtil.addStroke(createdInjuryBanner, Palette.Red, 2, 0.05)

			local injuryLabel = DrillUiUtil.newLabel(
				createdInjuryBanner,
				"WarningText",
				"CEDERA: Hamstring Strain — Pergi ke MedicalZone untuk perawatan cepat 60 Cash atau Subsidi Gratis 30 detik",
				UDim2.fromScale(0.92, 0.84),
				UDim2.fromScale(0.04, 0.08),
				Palette.TextPrimary,
				Enum.Font.GothamBold,
				Enum.TextXAlignment.Center,
				9,
				14
			)
			injuryLabel.TextWrapped = true
			injuryBanner = createdInjuryBanner
		end
	end

	-- -----------------------------------------------------------------------
	-- 3. FOOTER: Status Kepulangan ke Stadion/ATDC + Tombol Tutup Instan
	-- -----------------------------------------------------------------------
	local footer = DrillUiUtil.newFrame(
		card,
		"Footer",
		UDim2.fromScale(0.94, 0.11),
		UDim2.fromScale(0.03, 0.865),
		Palette.BgDark,
		1
	)

	local countdownLabel = DrillUiUtil.newLabel(
		footer,
		"CountdownLabel",
		string.format("Kembali ke stadion dalam %ds...", math.ceil(returnAfterSec)),
		UDim2.fromScale(0.58, 0.72),
		UDim2.fromScale(0.01, 0.14),
		Palette.TextMuted,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		15
	)
	countdownLabel.TextWrapped = true

	local returnButton = DrillUiUtil.newActionButton(
		footer,
		"ReturnButton",
		"Tutup",
		UDim2.fromScale(0.34, 0.86),
		UDim2.fromScale(0.83, 0.50),
		COLOR_RETURN_BTN,
		Palette.Cyan
	)

	local function applyResponsiveLayout()
		local viewport = getViewportSize(backdrop)
		local isPortrait = viewport.X < PORTRAIT_WIDTH_THRESHOLD_PX or viewport.Y > viewport.X

		if isPortrait then
			cardAspect.Parent = nil
			cardSizeConstraint.MinSize = Vector2.new(0, 0)
			cardSizeConstraint.MaxSize = Vector2.new(520, 920)
			card.Size = UDim2.fromScale(0.95, 0.94)

			local headerHeightPx = if pbBadge ~= nil then 90 else 64
			header.Position = UDim2.new(0.03, 0, 0, 10)
			header.Size = UDim2.new(0.94, 0, 0, headerHeightPx)
			eventTitleLabel.Size = UDim2.new(0.94, 0, 0, 18)
			eventTitleLabel.Position = UDim2.new(0.03, 0, 0, 6)
			rankTitleLabel.Size = UDim2.new(0.94, 0, 0, 26)
			rankTitleLabel.Position = UDim2.new(0.03, 0, 0, 26)
			if pbBadge ~= nil then
				pbBadge.Size = UDim2.new(0.94, 0, 0, 26)
				pbBadge.Position = UDim2.new(0.03, 0, 0, 56)
			end

			local footerHeightPx = 84
			footer.Position = UDim2.new(0.03, 0, 1, -(footerHeightPx + 8))
			footer.Size = UDim2.new(0.94, 0, 0, footerHeightPx)
			countdownLabel.Position = UDim2.new(0, 0, 0, 0)
			countdownLabel.Size = UDim2.new(1, 0, 0, 30)
			countdownLabel.TextXAlignment = Enum.TextXAlignment.Center
			returnButton.AnchorPoint = Vector2.new(0.5, 0)
			returnButton.Position = UDim2.new(0.5, 0, 0, 36)
			returnButton.Size = UDim2.new(1, 0, 0, 44)

			local bodyTopPx = 10 + headerHeightPx + 8
			local bodyBottomReservePx = footerHeightPx + 14
			bodyScroll.Position = UDim2.new(0.03, 0, 0, bodyTopPx)
			bodyScroll.Size = UDim2.new(0.94, 0, 1, -(bodyTopPx + bodyBottomReservePx))
			bodyScroll.ScrollingEnabled = true
			bodyScroll.ScrollBarThickness = 5
			bodyScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
			bodyScroll.CanvasSize = UDim2.fromOffset(0, 0)
			bodyPortraitLayout.Parent = bodyScroll
			bodyPortraitPadding.Parent = bodyScroll

			local rowCount = #standingRowFrames
			local standingsHeightPx = 16 + 28 + (rowCount * 32) + (rowCount * 4)
			standingsPanel.Size = UDim2.new(1, 0, 0, standingsHeightPx)
			standingsPanel.Position = UDim2.fromOffset(0, 0)
			tableContainer.Position = UDim2.fromOffset(8, 8)
			tableContainer.Size = UDim2.new(1, -16, 1, -16)
			listLayout.Padding = UDim.new(0, 4)
			headerRow.Size = UDim2.new(1, 0, 0, 28)
			for _, row in ipairs(standingRowFrames) do
				row.Size = UDim2.new(1, 0, 0, 32)
			end

			if rightCol ~= nil and rewardCard ~= nil and conditionCard ~= nil then
				local rightColHeightPx = 178 + 10 + 116 + (if injuryBanner ~= nil then 86 else 0)
				rightCol.Size = UDim2.new(1, 0, 0, rightColHeightPx)
				rightCol.Position = UDim2.fromOffset(0, 0)

				rewardCard.Size = UDim2.new(1, 0, 0, 178)
				rewardCard.Position = UDim2.fromOffset(0, 0)

				conditionCard.Size = UDim2.new(1, 0, 0, 116)
				conditionCard.Position = UDim2.fromOffset(0, 188)

				if injuryBanner ~= nil then
					injuryBanner.Size = UDim2.new(1, 0, 0, 76)
					injuryBanner.Position = UDim2.fromOffset(0, 314)
				end
			end
		else
			cardAspect.Parent = card
			cardSizeConstraint.MinSize = Vector2.new(0, 0)
			cardSizeConstraint.MaxSize = Vector2.new(1100, 690)
			card.Size = UDim2.fromScale(0.94, 0.92)

			header.Position = UDim2.fromScale(0.03, 0.025)
			header.Size = UDim2.fromScale(0.94, 0.14)
			eventTitleLabel.Size = UDim2.fromScale(0.52, 0.44)
			eventTitleLabel.Position = UDim2.fromScale(0.025, 0.08)
			rankTitleLabel.Size = UDim2.fromScale(0.54, 0.48)
			rankTitleLabel.Position = UDim2.fromScale(0.025, 0.48)
			if pbBadge ~= nil then
				pbBadge.Size = UDim2.fromScale(0.38, 0.62)
				pbBadge.Position = UDim2.fromScale(0.595, 0.19)
			end

			footer.Position = UDim2.fromScale(0.03, 0.865)
			footer.Size = UDim2.fromScale(0.94, 0.11)
			countdownLabel.Position = UDim2.fromScale(0.01, 0.14)
			countdownLabel.Size = UDim2.fromScale(0.58, 0.72)
			countdownLabel.TextXAlignment = Enum.TextXAlignment.Left
			returnButton.AnchorPoint = Vector2.new(0.5, 0.5)
			returnButton.Position = UDim2.fromScale(0.83, 0.50)
			returnButton.Size = UDim2.fromScale(0.34, 0.86)

			bodyPortraitLayout.Parent = nil
			bodyPortraitPadding.Parent = nil
			bodyScroll.Position = UDim2.fromScale(0.03, 0.185)
			bodyScroll.Size = UDim2.fromScale(0.94, 0.66)
			bodyScroll.ScrollingEnabled = false
			bodyScroll.ScrollBarThickness = 0
			bodyScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
			bodyScroll.CanvasSize = UDim2.fromOffset(0, 0)
			bodyScroll.CanvasPosition = Vector2.zero

			standingsPanel.Size = UDim2.fromScale(leftWidth, 1.0)
			standingsPanel.Position = UDim2.fromScale(0, 0)
			tableContainer.Position = UDim2.fromScale(0.025, 0.03)
			tableContainer.Size = UDim2.fromScale(0.95, 0.94)
			listLayout.Padding = UDim.new(0.01, 0)
			headerRow.Size = UDim2.fromScale(1, 0.095)
			for _, row in ipairs(standingRowFrames) do
				row.Size = UDim2.fromScale(1, 0.096)
			end

			if rightCol ~= nil and rewardCard ~= nil and conditionCard ~= nil then
				local rewardHeight = if hasInjury then 0.42 else 0.54
				local condPosY = if hasInjury then 0.45 else 0.58
				local condHeight = if hasInjury then 0.30 else 0.42

				rightCol.Size = UDim2.fromScale(0.415, 1.0)
				rightCol.Position = UDim2.fromScale(0.585, 0)

				rewardCard.Size = UDim2.fromScale(1, rewardHeight)
				rewardCard.Position = UDim2.fromScale(0, 0)

				conditionCard.Size = UDim2.fromScale(1, condHeight)
				conditionCard.Position = UDim2.fromScale(0, condPosY)

				if injuryBanner ~= nil then
					injuryBanner.Size = UDim2.fromScale(1, 0.22)
					injuryBanner.Position = UDim2.fromScale(0, 0.78)
				end
			end
		end
	end

	applyResponsiveLayout()
	panelScope:Connect(backdrop:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveLayout)
	local activeCam = Workspace.CurrentCamera
	if activeCam ~= nil then
		panelScope:Connect(activeCam:GetPropertyChangedSignal("ViewportSize"), applyResponsiveLayout)
	end

	local openedClock = os.clock()
	local lastFooterText = ""
	local function updateFooterStatus()
		local nextText: string
		if isInRunningMatchState() then
			local remaining = math.max(0, math.ceil(returnAfterSec - (os.clock() - openedClock)))
			nextText = string.format("Kembali ke stadion dalam %ds...", remaining)
		else
			nextText = "Karakter telah kembali ke ATDC · Klik Tutup kapan saja"
		end
		if nextText ~= lastFooterText then
			lastFooterText = nextText
			countdownLabel.Text = nextText
		end
		returnButton.Text = "Tutup"
	end

	updateFooterStatus()
	panelScope:Connect(RunService.Heartbeat, updateFooterStatus)
	panelScope:Connect(localPlayer:GetAttributeChangedSignal("ActivityState"), updateFooterStatus)

	local function handleCloseAction()
		if not isPanelOpen or panelToken ~= currentToken then
			return
		end
		if isInRunningMatchState() then
			Remotes.GetEvent("RequestReturnFromMatch"):FireServer()
		end
		closePanel()
	end

	DrillUiUtil.bindInstantPress(panelScope, returnButton, handleCloseAction)

	panelScope:Connect(UserInputService.InputBegan, function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or not isPanelOpen then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			handleCloseAction()
		end
	end)

	ContextActionService:BindActionAtPriority(
		CLOSE_ACTION_NAME,
		function(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
			if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if not isPanelOpen then
				return Enum.ContextActionResult.Pass
			end
			handleCloseAction()
			return Enum.ContextActionResult.Sink
		end,
		false,
		CLOSE_ACTION_PRIORITY,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	panelScope:AddCallback(function()
		ContextActionService:UnbindAction(CLOSE_ACTION_NAME)
		bodyPortraitLayout:Destroy()
		bodyPortraitPadding:Destroy()
	end)
end

local PostMatchSummaryController = {
	Name = "PostMatchSummaryController",
}

function PostMatchSummaryController:Show(payload: MatchStateChangedPayload)
	showSummary(payload)
end

function PostMatchSummaryController:Close()
	closePanel()
end

function PostMatchSummaryController:IsOpen(): boolean
	return isPanelOpen
end

function PostMatchSummaryController:Init()
	if isInitialized then
		return
	end
	isInitialized = true

	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		if not isPanelOpen then
			return
		end
		local state = localPlayer:GetAttribute("ActivityState")
		if state == "EverydayATDC" or state == nil then
			hasLeftInitialMatch = true
			return
		end
		if
			state == "InTrainingMiniGame"
			or state == "InRecovery"
			or state == "InMatchLobby"
			or (state == "InRunningMatch" and hasLeftInitialMatch)
		then
			closePanel()
		end
	end)
end

function PostMatchSummaryController:Start()
	if isStarted then
		return
	end
	isStarted = true
end

return PostMatchSummaryController
