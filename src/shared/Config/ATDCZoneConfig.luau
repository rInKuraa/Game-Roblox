--!strict

local RunningMatchConfig = require(script.Parent.RunningMatchConfig)

export type ZoneId = "DormZone" | "TrainingZone" | "FoodCourtZone" | "MedicalZone" | "StadiumZone"
export type InteractionType = "Recovery" | "Training" | "FoodCourt" | "RaceRegistration" | "PortalPlaceholder"

export type ZoneDefinition = {
	id: ZoneId,
	displayName: string,
	subtitle: string,
	center: Vector3,
	accentColor: Color3,
}

-- Parameter geometri lintasan oval 400m. Dibagikan dengan TrackSplineUtil (Milestone 6).
-- Lane1RadiusMeters = radius garis tengah jalur 1; tepi dalam = Lane1Radius - LaneWidth / 2.
export type StadiumTrackConfig = {
	Center: Vector3,
	StudsPerMeter: number,
	LaneCount: number,
	LaneWidthMeters: number,
	LaneWidthStuds: number,
	StraightLengthMeters: number,
	StraightLengthStuds: number,
	HalfStraightStuds: number,
	CurveArcLengthMeters: number,
	Lane1RadiusMeters: number,
	Lane1RadiusStuds: number,
	InnerEdgeRadiusStuds: number,
	OuterEdgeRadiusStuds: number,
}

export type SpawnPointsConfig = {
	DormSpawnPosition: Vector3,
	DormSpawnCFrame: CFrame,
	StadiumReturnCFrame: CFrame,
	SpawnLiftStuds: number,
	InitialSpawnToleranceStuds: number,
}

local StudsPerMeter: number = RunningMatchConfig.StudsPerMeter
local LaneWidthMeters: number = RunningMatchConfig.LaneWidthMeters
local LaneCount: number = RunningMatchConfig.MaxLanes
local StraightLengthMeters = 100
local CurveArcLengthMeters = 100
local Lane1RadiusMeters = CurveArcLengthMeters / math.pi
local LaneWidthStuds = LaneWidthMeters * StudsPerMeter
local InnerEdgeRadiusStuds = (Lane1RadiusMeters - LaneWidthMeters / 2) * StudsPerMeter

local StadiumTrack: StadiumTrackConfig = table.freeze({
	Center = Vector3.new(0, 0.4, 285),
	StudsPerMeter = StudsPerMeter,
	LaneCount = LaneCount,
	LaneWidthMeters = LaneWidthMeters,
	LaneWidthStuds = LaneWidthStuds,
	StraightLengthMeters = StraightLengthMeters,
	StraightLengthStuds = StraightLengthMeters * StudsPerMeter,
	HalfStraightStuds = (StraightLengthMeters * StudsPerMeter) / 2,
	CurveArcLengthMeters = CurveArcLengthMeters,
	Lane1RadiusMeters = Lane1RadiusMeters,
	Lane1RadiusStuds = Lane1RadiusMeters * StudsPerMeter,
	InnerEdgeRadiusStuds = InnerEdgeRadiusStuds,
	OuterEdgeRadiusStuds = InnerEdgeRadiusStuds + LaneCount * LaneWidthStuds,
})

local Elevation = table.freeze({
	CampusFloorTopY = 0.2,
	ZonePlatformTopY = 0.4,
	InfieldTopY = 0.35,
	TrackDeckTopY = 0.40,
	TrackMarkingTopY = 0.43,
})

local Zones: { [string]: ZoneDefinition } = table.freeze({
	FoodCourtZone = table.freeze({
		id = "FoodCourtZone" :: ZoneId,
		displayName = "Food Court",
		subtitle = "Nutrisi Atlet",
		center = Vector3.new(0, 0.4, 0),
		accentColor = Color3.fromRGB(251, 146, 60),
	}),
	DormZone = table.freeze({
		id = "DormZone" :: ZoneId,
		displayName = "Dorm Zone",
		subtitle = "Asrama ATDC",
		center = Vector3.new(-95, 0.4, 0),
		accentColor = Color3.fromRGB(129, 140, 248),
	}),
	TrainingZone = table.freeze({
		id = "TrainingZone" :: ZoneId,
		displayName = "Training Zone",
		subtitle = "5 Core Drills",
		center = Vector3.new(0, 0.4, -98),
		accentColor = Color3.fromRGB(239, 68, 68),
	}),
	MedicalZone = table.freeze({
		id = "MedicalZone" :: ZoneId,
		displayName = "Medical & Recovery Zone",
		subtitle = "Klinik & Peregangan",
		center = Vector3.new(95, 0.4, 0),
		accentColor = Color3.fromRGB(45, 212, 191),
	}),
	StadiumZone = table.freeze({
		id = "StadiumZone" :: ZoneId,
		displayName = "ATDC Stadium",
		subtitle = "100m & 400m",
		center = Vector3.new(0, 0.4, 104),
		accentColor = Color3.fromRGB(56, 189, 248),
	}),
})

local ZoneOrder: { ZoneId } = table.freeze({
	"DormZone",
	"TrainingZone",
	"FoodCourtZone",
	"MedicalZone",
	"StadiumZone",
})

local DormSpawnPosition = Vector3.new(-76, 0.7, 0)

local SpawnPoints: SpawnPointsConfig = table.freeze({
	DormSpawnPosition = DormSpawnPosition,
	DormSpawnCFrame = CFrame.lookAt(DormSpawnPosition, Vector3.new(0, 0.7, 0)),
	StadiumReturnCFrame = CFrame.lookAt(Vector3.new(0, 3.5, 96), Vector3.new(0, 3.5, 0)),
	SpawnLiftStuds = 3.5,
	InitialSpawnToleranceStuds = 18,
})

local DefaultAnchorMaxDistanceStuds = 14

-- Jarak validasi server maksimum per anchor (SRS FR-COND-05, FR-TRN-01, FR-INV-01).
local AnchorDefaults: { [string]: number } = table.freeze({
	DormRest = DefaultAnchorMaxDistanceStuds,
	GymRecovery = DefaultAnchorMaxDistanceStuds,
	MedicalPaid = DefaultAnchorMaxDistanceStuds,
	MedicalFree = DefaultAnchorMaxDistanceStuds,
	Training_Strength = DefaultAnchorMaxDistanceStuds,
	Training_Speed = DefaultAnchorMaxDistanceStuds,
	Training_Stamina = DefaultAnchorMaxDistanceStuds,
	Training_Agility = DefaultAnchorMaxDistanceStuds,
	Training_Coordination = DefaultAnchorMaxDistanceStuds,
	FoodCourtCounter = DefaultAnchorMaxDistanceStuds,
	StadiumRegister100m = DefaultAnchorMaxDistanceStuds,
	StadiumRegister400m = DefaultAnchorMaxDistanceStuds,
	PortalHub = DefaultAnchorMaxDistanceStuds,
})

-- Jarak aktivasi ProximityPrompt harus selalu lebih kecil dari jarak validasi server.
local PromptActivationDistances: { [string]: number } = table.freeze({
	DormRest = 10,
})
local DefaultPromptActivationDistance = 11

local function getAnchorMaxDistance(anchorId: string): number
	return AnchorDefaults[anchorId] or DefaultAnchorMaxDistanceStuds
end

local function getPromptActivationDistance(anchorId: string): number
	return PromptActivationDistances[anchorId] or DefaultPromptActivationDistance
end

local ATDCZoneConfig = table.freeze({
	WorldFolderName = "ATDCComplex",
	DormSpawnName = "DormSpawn",
	StadiumReturnAnchorName = "StadiumReturnAnchor",
	StadiumTrack = StadiumTrack,
	Elevation = Elevation,
	Zones = Zones,
	ZoneOrder = ZoneOrder,
	SpawnPoints = SpawnPoints,
	AnchorDefaults = AnchorDefaults,
	PromptActivationDistances = PromptActivationDistances,
	DefaultPromptActivationDistance = DefaultPromptActivationDistance,
	DefaultAnchorMaxDistanceStuds = DefaultAnchorMaxDistanceStuds,
	GetAnchorMaxDistance = getAnchorMaxDistance,
	GetPromptActivationDistance = getPromptActivationDistance,
})

return ATDCZoneConfig
