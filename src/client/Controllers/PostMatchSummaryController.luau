--!strict

-- Panel Ringkasan Pasca-Lomba (Backlog M7.3):
--  * Menampilkan hasil lomba (100m Sprint / 400m Satu Putaran), peringkat, badge NEW PERSONAL BEST!,
--    tabel photo-finish 8 jalur presisi 0.001s, hadiah Cash, kenaikan 3 atribut lari + OverallRating/CareerStage,
--    perubahan kondisi + badge ConditionTier, dan banner peringatan cedera bila terjadi.
--  * Menggunakan UDim2.fromScale + UIAspectRatioConstraint + ScreenInsets.DeviceSafeInsets agar responsif di PC & Mobile.
--  * Seluruh Instance & koneksi event dikelola CleanupUtil tanpa kebocoran memori.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)
local NetworkTypes = require(Shared.Types.NetworkTypes)
local PlayerProfileTypes = require(Shared.Types.PlayerProfileTypes)
local RunningMatchTypes = require(Shared.Types.RunningMatchTypes)
local CleanupUtil = require(Shared.Util.CleanupUtil)

local FeedbackController = require(script.Parent.FeedbackController)
local RunningMatchController = require(script.Parent.RunningMatchController)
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
local COLOR_DISABLED_BTN = Color3.fromRGB(51, 65, 85)

local DEFAULT_RETURN_TIMEOUT_SEC = 25
local RETURN_FALLBACK_CLOSE_SEC = 2.5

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
	panelToken += 1
	panelScope:Clean()
end

local function buildRewardRow(parent: Instance, name: string, posY: number, height: number, title: string, gain: number)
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
	DrillUiUtil.addAspectRatio(card, 1.6)
	DrillUiUtil.addSizeConstraint(card, nil, Vector2.new(1100, 690))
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

	DrillUiUtil.newLabel(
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

	DrillUiUtil.newLabel(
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

	if personal ~= nil and personal.isNewPersonalBest and personal.personalBestSec ~= nil then
		local pbBadge = DrillUiUtil.newFrame(
			header,
			"PersonalBestBadge",
			UDim2.fromScale(0.38, 0.62),
			UDim2.fromScale(0.595, 0.19),
			COLOR_GOLD_DARK,
			0.1
		)
		DrillUiUtil.addCorner(pbBadge, 0.28, 0)
		DrillUiUtil.addStroke(pbBadge, COLOR_GOLD, 2, 0.1)

		DrillUiUtil.newLabel(
			pbBadge,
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
	end

	-- -----------------------------------------------------------------------
	-- 2. BODY: Tabel Klasemen Photo-Finish (Kiri) + Hadiah & Kondisi (Kanan)
	-- -----------------------------------------------------------------------
	local body =
		DrillUiUtil.newFrame(card, "Body", UDim2.fromScale(0.94, 0.66), UDim2.fromScale(0.03, 0.185), Palette.BgDark, 1)

	local leftWidth = if personal ~= nil then 0.56 else 1.0
	local standingsPanel = DrillUiUtil.newFrame(
		body,
		"StandingsPanel",
		UDim2.fromScale(leftWidth, 1.0),
		UDim2.fromScale(0, 0),
		Palette.BgCard,
		0.15
	)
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

	-- Baris 8 Jalur Klasemen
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

	-- Kolom Kanan: Kartu Hadiah & Progres + Kartu Kondisi & Cedera
	if personal ~= nil then
		local rightCol = DrillUiUtil.newFrame(
			body,
			"RightColumn",
			UDim2.fromScale(0.415, 1.0),
			UDim2.fromScale(0.585, 0),
			Palette.BgDark,
			1
		)

		local hasInjury = personal.didSustainInjury
		local rewardHeight = if hasInjury then 0.42 else 0.54
		local condPosY = if hasInjury then 0.45 else 0.58
		local condHeight = if hasInjury then 0.30 else 0.42

		-- Kartu Hadiah & Progres
		local rewardCard = DrillUiUtil.newFrame(
			rightCol,
			"RewardCard",
			UDim2.fromScale(1, rewardHeight),
			UDim2.fromScale(0, 0),
			Palette.BgCard,
			0.15
		)
		DrillUiUtil.addCorner(rewardCard, 0.06, 0)
		DrillUiUtil.addStroke(rewardCard, Palette.BgTrack, 1.5, 0.25)

		DrillUiUtil.newLabel(
			rewardCard,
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
			rewardCard,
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

		buildRewardRow(rewardCard, "RowSprint", 0.25, 0.16, "Sprint Technique", personal.sportGains.SprintTechnique)
		buildRewardRow(
			rewardCard,
			"RowEndurance",
			0.43,
			0.16,
			"Endurance Running",
			personal.sportGains.EnduranceRunning
		)
		buildRewardRow(
			rewardCard,
			"RowEfficiency",
			0.61,
			0.16,
			"Running Efficiency",
			personal.sportGains.RunningEfficiency
		)

		DrillUiUtil.newLabel(
			rewardCard,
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
		local conditionCard = DrillUiUtil.newFrame(
			rightCol,
			"ConditionCard",
			UDim2.fromScale(1, condHeight),
			UDim2.fromScale(0, condPosY),
			Palette.BgCard,
			0.15
		)
		DrillUiUtil.addCorner(conditionCard, 0.06, 0)
		DrillUiUtil.addStroke(conditionCard, Palette.BgTrack, 1.5, 0.25)

		DrillUiUtil.newLabel(
			conditionCard,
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
			conditionCard,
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
		buildConditionDeltaChip(conditionCard, "EnergyChip", 0.04, 0.29, "ENERGY", delta.energy, true)
		buildConditionDeltaChip(conditionCard, "FatigueChip", 0.355, 0.29, "FATIGUE", delta.fatigue, false)
		buildConditionDeltaChip(conditionCard, "FitnessChip", 0.67, 0.29, "FITNESS", delta.fitness, true)

		-- Banner Peringatan Cedera (hanya muncul bila pemain mengalami cedera)
		if hasInjury then
			local injuryBanner = DrillUiUtil.newFrame(
				rightCol,
				"InjuryBanner",
				UDim2.fromScale(1, 0.22),
				UDim2.fromScale(0, 0.78),
				COLOR_INJURY_BG,
				0.08
			)
			DrillUiUtil.addCorner(injuryBanner, 0.1, 0)
			DrillUiUtil.addStroke(injuryBanner, Palette.Red, 2, 0.05)

			local injuryLabel = DrillUiUtil.newLabel(
				injuryBanner,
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
		end
	end

	-- -----------------------------------------------------------------------
	-- 3. FOOTER: Countdown Otomatis + Tombol Kembali ke ATDC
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
		string.format("Kembali otomatis dalam %ds", math.ceil(returnAfterSec)),
		UDim2.fromScale(0.56, 0.70),
		UDim2.fromScale(0.01, 0.15),
		Palette.TextMuted,
		Enum.Font.GothamMedium,
		Enum.TextXAlignment.Left,
		10,
		15
	)

	local returnButton = DrillUiUtil.newActionButton(
		footer,
		"ReturnButton",
		"Kembali ke ATDC",
		UDim2.fromScale(0.36, 0.86),
		UDim2.fromScale(0.82, 0.50),
		COLOR_RETURN_BTN,
		Palette.Cyan
	)

	local openedClock = os.clock()
	local lastShownSec = -1
	panelScope:Connect(RunService.Heartbeat, function()
		local remaining = math.max(0, math.ceil(returnAfterSec - (os.clock() - openedClock)))
		if remaining ~= lastShownSec then
			lastShownSec = remaining
			countdownLabel.Text = string.format("Kembali otomatis dalam %ds", remaining)
		end
	end)

	local hasRequestedReturn = false
	DrillUiUtil.bindInstantPress(panelScope, returnButton, function()
		if hasRequestedReturn then
			return
		end
		hasRequestedReturn = true
		returnButton.Active = false
		returnButton.AutoButtonColor = false
		returnButton.Text = "Kembali..."
		returnButton.BackgroundColor3 = COLOR_DISABLED_BTN

		Remotes.GetEvent("RequestReturnFromMatch"):FireServer()

		task.delay(RETURN_FALLBACK_CLOSE_SEC, function()
			if isPanelOpen and panelToken == currentToken then
				closePanel()
			end
		end)
	end)
end

local PostMatchSummaryController = {
	Name = "PostMatchSummaryController",
}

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

	RunningMatchController:SetCustomFinishHandler(showSummary)

	localPlayer:GetAttributeChangedSignal("ActivityState"):Connect(function()
		if isPanelOpen and localPlayer:GetAttribute("ActivityState") ~= "InRunningMatch" then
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
