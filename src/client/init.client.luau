--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Pastikan modul Shared & folder Remotes dari server sudah tereplikasi sebelum Controller berjalan
ReplicatedStorage:WaitForChild("Shared")
ReplicatedStorage:WaitForChild("Remotes")

local ProfileSyncController = require(script.Controllers.ProfileSyncController)
local FeedbackController = require(script.Controllers.FeedbackController)
local HudController = require(script.Controllers.HudController)
local InteractionController = require(script.Controllers.InteractionController)
local InventoryGuiController = require(script.Controllers.InventoryGuiController)
local FoodCourtGuiController = require(script.Controllers.FoodCourtGuiController)
local RecoveryGuiController = require(script.Controllers.RecoveryGuiController)
local TrainingMiniGameController = require(script.Controllers.TrainingMiniGameController)
local RunningMatchController = require(script.Controllers.RunningMatchController)
local PostMatchSummaryController = require(script.Controllers.PostMatchSummaryController)

type ControllerModule = {
	Name: string,
	Init: ((self: any) -> ())?,
	Start: ((self: any) -> ())?,
}

-- Daftar Controller deterministik sesuai urutan dependensi
local controllers: { ControllerModule } = {
	ProfileSyncController,
	FeedbackController,
	HudController,
	InteractionController,
	InventoryGuiController,
	FoodCourtGuiController,
	RecoveryGuiController,
	TrainingMiniGameController,
	RunningMatchController,
	PostMatchSummaryController,
}

-- 1. Fase Init() secara berurutan
for _, controller in controllers do
	if controller.Init ~= nil then
		controller:Init()
	end
end

-- 2. Fase Start() secara berurutan (non-blocking)
for _, controller in controllers do
	if controller.Start ~= nil then
		task.spawn(function()
			controller:Start()
		end)
	end
end

print("[Client] Bootstrap selesai — Milestone 8 (Audio/Visual Polish, Bot Cerminan Otonom & Lomba 3-Tombol) aktif.")
