--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)

local ATDCWorldBuilder = require(script.Systems.ATDCWorldBuilder)
local ZoneValidationSystem = require(script.Systems.ZoneValidationSystem)

local PlayerDataService = require(script.Services.PlayerDataService)
local PlayerStateService = require(script.Services.PlayerStateService)
local CharacterClockService = require(script.Services.CharacterClockService)
local EconomyService = require(script.Services.EconomyService)
local AttributeService = require(script.Services.AttributeService)
local ConditionService = require(script.Services.ConditionService)
local InventoryService = require(script.Services.InventoryService)
local FoodCourtService = require(script.Services.FoodCourtService)
local TrainingService = require(script.Services.TrainingService)
local WorldTeleportAdapter = require(script.Services.WorldTeleportAdapter)
local RunningMatchService = require(script.Services.RunningMatchService)
local BotRunnerService = require(script.Services.BotRunnerService)

type ServiceModule = {
	Name: string,
	Init: ((self: any) -> ())?,
	Start: ((self: any) -> ())?,
}

-- 1. Inisialisasi seluruh RemoteFunction & RemoteEvent sebelum service mendaftarkan handler
Remotes.InitServer()

-- 2. Bangun (bila belum ada) graybox Kompleks ATDC lalu daftarkan anchor zona untuk validasi jarak server
local worldRoot = ATDCWorldBuilder.EnsureWorld()
ZoneValidationSystem.Init()
ZoneValidationSystem.ScanWorld(worldRoot)

-- 3. Daftar Service deterministik sesuai urutan dependensi
local services: { ServiceModule } = {
	PlayerDataService,
	PlayerStateService,
	CharacterClockService,
	EconomyService,
	AttributeService,
	ConditionService,
	InventoryService,
	FoodCourtService,
	TrainingService,
	WorldTeleportAdapter,
	RunningMatchService,
	BotRunnerService,
}

-- 4. Fase Init() secara berurutan
for _, service in services do
	if service.Init ~= nil then
		service:Init()
	end
end

-- 5. Fase Start() secara berurutan (non-blocking)
for _, service in services do
	if service.Start ~= nil then
		task.spawn(function()
			service:Start()
		end)
	end
end

print("[Server] Bootstrap selesai — Milestone 7 (Bot Cerminan Otonom & Loop Pasca-Lomba) aktif.")
