--!strict

-- Pemetaan geometri lintasan stadion 100m (lurus) & 400m (oval 8 jalur staggered start).
-- Konsisten 100% dengan ATDCZoneConfig.StadiumTrack & ATDCWorldBuilder.buildTrack (1m = 3.5 studs).
-- Arah lari standar atletik: berlawanan arah jarum jam (counter-clockwise, infield selalu di kiri pelari):
--   * Home Straight (Utara, Z = center.Z - R): X = +halfStraight -> -halfStraight (s ∈ [0, 100], menghadap -X)
--   * Tikungan Barat (pusat X = -halfStraight): -pi/2 -> -3*pi/2 (panjang busur = pi * R_lane)
--   * Back Straight (Selatan, Z = center.Z + R): X = -halfStraight -> +halfStraight (menghadap +X)
--   * Tikungan Timur (pusat X = +halfStraight): +pi/2 -> -pi/2 (panjang busur = pi * R_lane)
-- Lomba 100m: start di s = 0 (X = +halfStraight, StartFinishLine_1) dan finis lurus di s = 100 (X = -halfStraight, StartFinishLine_-1).
-- Lomba 400m: Jalur 1 start di s = 100 (X = -halfStraight) dan Jalur 2..8 staggered maju sepanjang Tikungan Barat;
-- pada distanceMeters ∈ [300, 400], seluruh 8 jalur berlari lurus di Home Straight (s ∈ [0, 100]) menuju finis bersama di X = -halfStraight (StartFinishLine_-1).

local ATDCZoneConfig = require(script.Parent.Parent.Config.ATDCZoneConfig)
local RunningMatchConfig = require(script.Parent.Parent.Config.RunningMatchConfig)
local RunningMatchTypes = require(script.Parent.Parent.Types.RunningMatchTypes)

type EventType = RunningMatchTypes.EventType

local StadiumTrack = ATDCZoneConfig.StadiumTrack
local Elevation = ATDCZoneConfig.Elevation

local DEFAULT_RUNNER_HIP_OFFSET_STUDS = 3.0

local function clampLane(lane: number): number
	return math.clamp(math.floor(lane + 0.5), 1, StadiumTrack.LaneCount)
end

local function getLaneRadiusMeters(lane: number): number
	local validLane = clampLane(lane)
	return StadiumTrack.Lane1RadiusMeters + (validLane - 1) * StadiumTrack.LaneWidthMeters
end

local function getLaneRadiusStuds(lane: number): number
	return getLaneRadiusMeters(lane) * StadiumTrack.StudsPerMeter
end

local function getCurveArcLengthMeters(lane: number): number
	return math.pi * getLaneRadiusMeters(lane)
end

local function getOvalPerimeterMeters(lane: number): number
	return 2 * StadiumTrack.StraightLengthMeters + 2 * getCurveArcLengthMeters(lane)
end

local function getEventDistanceMeters(eventType: EventType): number
	local eventCfg = RunningMatchConfig.Events[eventType]
	if eventCfg ~= nil then
		return eventCfg.distanceMeters
	end
	return 100
end

-- Offset stagger jalur pada lintasan oval 400m agar jarak tempuh garis tengah setiap jalur tepat 400m
-- dan seluruh 8 jalur finis serentak pada garis lurus StartFinishLine_-1 (X = -halfStraight).
local function getStaggerOffsetMeters(eventType: EventType, lane: number): number
	if eventType ~= "400m" then
		return 0
	end
	local validLane = clampLane(lane)
	return 2 * math.pi * (validLane - 1) * StadiumTrack.LaneWidthMeters
end

-- Penentu sektor tikungan yang adil antar jalur sesuai SRS FR-RACE-02 & RunningMatchConfig.
local function isCurve(eventType: EventType, distanceMeters: number): boolean
	local eventCfg = RunningMatchConfig.Events[eventType]
	if eventCfg == nil or not eventCfg.hasCurves then
		return false
	end
	for _, range in eventCfg.curveRangesMeters do
		if distanceMeters >= range.startM and distanceMeters < range.endM then
			return true
		end
	end
	return false
end

-- Konversi jarak tempuh (distanceMeters) ke koordinat busur s [0, perimeter) sepanjang jalur oval.
-- Untuk 400m, offset dasar dimulai pada s = straightM (ujung barat Home Straight) + stagger di Tikungan Barat
-- sehingga 100m terakhir [300, 400] berada di Home Straight s ∈ [0, 100] bagi seluruh 8 jalur.
local function toOvalArcMeters(eventType: EventType, lane: number, distanceMeters: number): (number, number)
	local perimeter = getOvalPerimeterMeters(lane)
	local stagger = getStaggerOffsetMeters(eventType, lane)
	local startArcOffset = if eventType == "400m" then StadiumTrack.StraightLengthMeters else 0
	local s = (startArcOffset + stagger + distanceMeters) % perimeter
	if s < 0 then
		s += perimeter
	end
	if s < 1e-6 or (perimeter - s) < 1e-6 then
		s = 0
	end
	return s, perimeter
end

local function isGeometricallyOnCurve(eventType: EventType, lane: number, distanceMeters: number): boolean
	if eventType == "100m" then
		return false
	end
	local raceDistance = getEventDistanceMeters(eventType)
	if distanceMeters >= raceDistance then
		return false
	end
	local validLane = clampLane(lane)
	local straightM = StadiumTrack.StraightLengthMeters
	local curveArcM = getCurveArcLengthMeters(validLane)
	local s = toOvalArcMeters(eventType, validLane, distanceMeters)
	local seg1End = straightM
	local seg2End = seg1End + curveArcM
	local seg3End = seg2End + straightM
	return (s >= seg1End and s < seg2End) or (s >= seg3End)
end

-- Menghitung posisi permukaan lintasan (Y = TrackDeckTopY) & vektor tangen maju untuk (eventType, lane, distanceMeters).
local function sampleOvalPointAndTangent(eventType: EventType, lane: number, distanceMeters: number): (Vector3, Vector3)
	local validLane = clampLane(lane)
	local center = StadiumTrack.Center
	local studsPerMeter = StadiumTrack.StudsPerMeter
	local straightM = StadiumTrack.StraightLengthMeters
	local halfStraightStuds = StadiumTrack.HalfStraightStuds
	local radiusM = getLaneRadiusMeters(validLane)
	local radiusStuds = radiusM * studsPerMeter
	local curveArcM = math.pi * radiusM
	local surfaceY = Elevation.TrackDeckTopY

	-- Guard titik batas modulo & ekstensi lurus ujung barat Home Straight (menghadap -X) saat >= garis finis.
	local raceDistance = getEventDistanceMeters(eventType)
	if distanceMeters >= raceDistance then
		local overrunMeters = distanceMeters - raceDistance
		local posX = center.X - halfStraightStuds - overrunMeters * studsPerMeter
		local posZ = center.Z - radiusStuds
		return Vector3.new(posX, surfaceY, posZ), Vector3.new(-1, 0, 0)
	end

	local s = toOvalArcMeters(eventType, validLane, distanceMeters)

	local seg1End = straightM
	local seg2End = seg1End + curveArcM
	local seg3End = seg2End + straightM

	if s <= seg1End then
		-- Sektor 1: Home Straight (Utara), bergerak ke Barat (-X)
		local posX = center.X + halfStraightStuds - s * studsPerMeter
		local posZ = center.Z - radiusStuds
		return Vector3.new(posX, surfaceY, posZ), Vector3.new(-1, 0, 0)
	elseif s <= seg2End then
		-- Sektor 2: Tikungan Barat (pusat di X = center.X - halfStraightStuds), -pi/2 -> -3*pi/2
		local u = s - seg1End
		local theta = -math.pi / 2 - u / radiusM
		local bendCenterX = center.X - halfStraightStuds
		local cosT = math.cos(theta)
		local sinT = math.sin(theta)
		local posX = bendCenterX + radiusStuds * cosT
		local posZ = center.Z + radiusStuds * sinT
		return Vector3.new(posX, surfaceY, posZ), Vector3.new(sinT, 0, -cosT)
	elseif s <= seg3End then
		-- Sektor 3: Back Straight (Selatan), bergerak ke Timur (+X)
		local u = s - seg2End
		local posX = center.X - halfStraightStuds + u * studsPerMeter
		local posZ = center.Z + radiusStuds
		return Vector3.new(posX, surfaceY, posZ), Vector3.new(1, 0, 0)
	else
		-- Sektor 4: Tikungan Timur (pusat di X = center.X + halfStraightStuds), +pi/2 -> -pi/2
		local u = s - seg3End
		local theta = math.pi / 2 - u / radiusM
		local bendCenterX = center.X + halfStraightStuds
		local cosT = math.cos(theta)
		local sinT = math.sin(theta)
		local posX = bendCenterX + radiusStuds * cosT
		local posZ = center.Z + radiusStuds * sinT
		return Vector3.new(posX, surfaceY, posZ), Vector3.new(sinT, 0, -cosT)
	end
end

local function getTrackSurfaceCFrame(eventType: EventType, lane: number, distanceMeters: number): CFrame
	local position, tangent = sampleOvalPointAndTangent(eventType, lane, distanceMeters)
	return CFrame.lookAt(position, position + tangent, Vector3.yAxis)
end

local function getRunnerCFrame(
	eventType: EventType,
	lane: number,
	distanceMeters: number,
	hipOffsetStuds: number?
): CFrame
	local position, tangent = sampleOvalPointAndTangent(eventType, lane, distanceMeters)
	local lift = if hipOffsetStuds ~= nil then hipOffsetStuds else DEFAULT_RUNNER_HIP_OFFSET_STUDS
	local liftedPos = position + Vector3.new(0, lift, 0)
	return CFrame.lookAt(liftedPos, liftedPos + tangent, Vector3.yAxis)
end

local function getStartBlockCFrame(eventType: EventType, lane: number, hipOffsetStuds: number?): CFrame
	return getRunnerCFrame(eventType, lane, 0, hipOffsetStuds)
end

local function getFinishLineCFrame(eventType: EventType, lane: number?): CFrame
	local validLane = if lane ~= nil then lane else 1
	return getTrackSurfaceCFrame(eventType, validLane, getEventDistanceMeters(eventType))
end

local TrackSplineUtil = table.freeze({
	GetLaneCount = function(): number
		return StadiumTrack.LaneCount
	end,
	ClampLane = clampLane,
	GetEventDistanceMeters = getEventDistanceMeters,
	GetLaneRadiusMeters = getLaneRadiusMeters,
	GetLaneRadiusStuds = getLaneRadiusStuds,
	GetCurveArcLengthMeters = getCurveArcLengthMeters,
	GetOvalPerimeterMeters = getOvalPerimeterMeters,
	GetStaggerOffsetMeters = getStaggerOffsetMeters,
	IsCurve = isCurve,
	IsGeometricallyOnCurve = isGeometricallyOnCurve,
	GetTrackSurfaceCFrame = getTrackSurfaceCFrame,
	GetLaneCFrame = getTrackSurfaceCFrame,
	GetRunnerCFrame = getRunnerCFrame,
	GetStartBlockCFrame = getStartBlockCFrame,
	GetFinishLineCFrame = getFinishLineCFrame,
})

return TrackSplineUtil
