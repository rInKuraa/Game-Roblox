--!strict

-- Pembangun graybox Kompleks ATDC (1 Place). Idempoten: bila folder Workspace.ATDCComplex sudah ada
-- (misal peta kustom buatan manual di Studio), builder tidak menimpa apa pun.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local ATDCZoneConfig = require(Shared.Config.ATDCZoneConfig)
local AttributeConfig = require(Shared.Config.AttributeConfig)
local FoodCatalog = require(Shared.Config.FoodCatalog)
local TrainingConfig = require(Shared.Config.TrainingConfig)
local TrackSplineUtil = require(Shared.Util.TrackSplineUtil)

type ZoneId = ATDCZoneConfig.ZoneId
type InteractionType = ATDCZoneConfig.InteractionType

type PartOptions = {
	shape: Enum.PartType?,
	material: Enum.Material?,
	transparency: number?,
	canCollide: boolean?,
	canTouch: boolean?,
	canQuery: boolean?,
}

type AnchorSpec = {
	zoneId: ZoneId,
	anchorId: string,
	interactionType: InteractionType,
	actionText: string,
	objectText: string,
	extraAttributes: { [string]: string }?,
}

local Elevation = ATDCZoneConfig.Elevation
local PLATFORM_TOP_Y = Elevation.ZonePlatformTopY
local WALKWAY_TOP_Y = 0.3
local ANCHOR_Y = 3.0

local Palette = table.freeze({
	Concrete = Color3.fromRGB(148, 163, 184),
	ConcreteLight = Color3.fromRGB(203, 213, 225),
	Walkway = Color3.fromRGB(100, 116, 139),
	Wall = Color3.fromRGB(226, 232, 240),
	Dark = Color3.fromRGB(30, 41, 59),
	Darker = Color3.fromRGB(15, 23, 42),
	White = Color3.fromRGB(248, 250, 252),
	Grass = Color3.fromRGB(74, 140, 70),
	Track = Color3.fromRGB(178, 72, 54),
	Bleacher = Color3.fromRGB(113, 128, 150),
	Wood = Color3.fromRGB(161, 120, 80),
	Teal = Color3.fromRGB(45, 212, 191),
	Green = Color3.fromRGB(34, 197, 94),
	Cyan = Color3.fromRGB(56, 189, 248),
})

local STATION_COLORS: { [string]: Color3 } = table.freeze({
	Strength = Color3.fromRGB(239, 68, 68),
	Speed = Color3.fromRGB(250, 204, 21),
	Stamina = Color3.fromRGB(56, 189, 248),
	Agility = Color3.fromRGB(34, 197, 94),
	Coordination = Color3.fromRGB(168, 85, 247),
})

local ATDCWorldBuilder = {}

-- ---------------------------------------------------------------------------
-- Helper dasar
-- ---------------------------------------------------------------------------

local function newFolder(parent: Instance, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	options: PartOptions?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	if options ~= nil then
		if options.shape ~= nil then
			part.Shape = options.shape
		end
		if options.material ~= nil then
			part.Material = options.material
		end
		if options.transparency ~= nil then
			part.Transparency = options.transparency
		end
		if options.canCollide ~= nil then
			part.CanCollide = options.canCollide
		end
		if options.canTouch ~= nil then
			part.CanTouch = options.canTouch
		end
		if options.canQuery ~= nil then
			part.CanQuery = options.canQuery
		end
	end
	part.Size = size
	part.CFrame = cframe
	part.Parent = parent
	return part
end

-- Kotak yang alasnya duduk di baseY (posisi x/z = pusat).
local function groundBox(
	parent: Instance,
	name: string,
	x: number,
	baseY: number,
	z: number,
	sizeX: number,
	height: number,
	sizeZ: number,
	color: Color3,
	options: PartOptions?
): Part
	return makePart(
		parent,
		name,
		Vector3.new(sizeX, height, sizeZ),
		CFrame.new(x, baseY + height / 2, z),
		color,
		options
	)
end

local function addSurfaceLabel(
	part: Part,
	face: Enum.NormalId,
	text: string,
	textColor: Color3,
	pixelsPerStud: number
): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	gui.Parent = part

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = text
	label.TextColor3 = textColor
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = gui
	return label
end

local function addTwoLineSurface(
	part: Part,
	face: Enum.NormalId,
	header: string,
	subtitle: string,
	headerColor: Color3,
	pixelsPerStud: number
)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	gui.Parent = part

	local headerLabel = Instance.new("TextLabel")
	headerLabel.Name = "Header"
	headerLabel.BackgroundTransparency = 1
	headerLabel.Position = UDim2.fromScale(0.05, 0.08)
	headerLabel.Size = UDim2.fromScale(0.9, 0.5)
	headerLabel.Text = header
	headerLabel.TextColor3 = headerColor
	headerLabel.TextScaled = true
	headerLabel.Font = Enum.Font.GothamBlack
	headerLabel.Parent = gui

	local subLabel = Instance.new("TextLabel")
	subLabel.Name = "Subtitle"
	subLabel.BackgroundTransparency = 1
	subLabel.Position = UDim2.fromScale(0.05, 0.6)
	subLabel.Size = UDim2.fromScale(0.9, 0.3)
	subLabel.Text = subtitle
	subLabel.TextColor3 = Palette.White
	subLabel.TextScaled = true
	subLabel.Font = Enum.Font.GothamMedium
	subLabel.Parent = gui
end

-- Papan tanda dua sisi; sisi depan menghadap ke arah `facing`.
local function createSign(
	parent: Instance,
	name: string,
	position: Vector3,
	facing: Vector3,
	size: Vector3,
	text: string,
	backgroundColor: Color3,
	textColor: Color3
): Part
	local sign = makePart(parent, name, size, CFrame.lookAt(position, position + facing), backgroundColor, nil)
	addSurfaceLabel(sign, Enum.NormalId.Front, text, textColor, 40)
	addSurfaceLabel(sign, Enum.NormalId.Back, text, textColor, 40)
	return sign
end

local function createPillar(parent: Instance, name: string, x: number, z: number, topY: number, color: Color3): Part
	return groundBox(parent, name, x, PLATFORM_TOP_Y, z, 2, topY - PLATFORM_TOP_Y, 2, color, nil)
end

local function createRoof(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	sizeX: number,
	sizeZ: number,
	bottomY: number,
	color: Color3
): Part
	return makePart(parent, name, Vector3.new(sizeX, 1, sizeZ), CFrame.new(x, bottomY + 0.5, z), color, nil)
end

local function createPlatform(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	sizeX: number,
	sizeZ: number,
	color: Color3
): Part
	return makePart(
		parent,
		name,
		Vector3.new(sizeX, 1, sizeZ),
		CFrame.new(x, PLATFORM_TOP_Y - 0.5, z),
		color,
		{ material = Enum.Material.Concrete }
	)
end

-- Anchor tak terlihat + ProximityPrompt; Attributes dibaca ZoneValidationSystem (server) dan InteractionController (klien).
local function createAnchor(parent: Instance, name: string, position: Vector3, spec: AnchorSpec): Part
	local anchor = makePart(
		parent,
		name,
		Vector3.new(2, 2, 2),
		CFrame.new(position),
		Palette.White,
		{ transparency = 1, canCollide = false }
	)
	anchor.CanQuery = false
	anchor.CanTouch = false

	anchor:SetAttribute("ZoneId", spec.zoneId)
	anchor:SetAttribute("AnchorId", spec.anchorId)
	anchor:SetAttribute("InteractionType", spec.interactionType)
	anchor:SetAttribute("MaxDistanceStuds", ATDCZoneConfig.GetAnchorMaxDistance(spec.anchorId))
	if spec.extraAttributes ~= nil then
		for key, value in spec.extraAttributes do
			anchor:SetAttribute(key, value)
		end
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "InteractionPrompt"
	prompt.ActionText = spec.actionText
	prompt.ObjectText = spec.objectText
	prompt.MaxActivationDistance = ATDCZoneConfig.GetPromptActivationDistance(spec.anchorId)
	prompt.RequiresLineOfSight = false
	prompt.HoldDuration = 0
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = anchor
	return anchor
end

-- Kios berpapan nama (header + subjudul) yang menghadap ke arah `facing`.
local function createKiosk(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	facing: Vector3,
	accent: Color3,
	header: string,
	subtitle: string
): Part
	local height = 4.4
	local center = Vector3.new(x, PLATFORM_TOP_Y + height / 2, z)
	local kiosk = makePart(
		parent,
		name,
		Vector3.new(4.4, height, 1.6),
		CFrame.lookAt(center, center + facing),
		Palette.Darker,
		nil
	)
	addTwoLineSurface(kiosk, Enum.NormalId.Front, header, subtitle, accent, 50)
	return kiosk
end

local function createWalkway(
	parent: Instance,
	name: string,
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	width: number
)
	local minX = math.min(x1, x2)
	local maxX = math.max(x1, x2)
	local minZ = math.min(z1, z2)
	local maxZ = math.max(z1, z2)
	local sizeX = if x1 == x2 then width else maxX - minX
	local sizeZ = if z1 == z2 then width else maxZ - minZ
	makePart(
		parent,
		name,
		Vector3.new(sizeX, 1, sizeZ),
		CFrame.new((minX + maxX) / 2, WALKWAY_TOP_Y - 0.5, (minZ + maxZ) / 2),
		Palette.Walkway,
		{ material = Enum.Material.Concrete }
	)
end

-- ---------------------------------------------------------------------------
-- Tanah kampus & jalur penghubung
-- ---------------------------------------------------------------------------

local function buildGrounds(world: Folder)
	local grounds = newFolder(world, "Grounds")
	local floorTop = Elevation.CampusFloorTopY
	local thickness = 4

	-- Lantai kampus utama: X[-175, 175], Z[-165, 70]
	makePart(
		grounds,
		"CampusSlab",
		Vector3.new(350, thickness, 235),
		CFrame.new(0, floorTop - thickness / 2, -47.5),
		Palette.Concrete,
		{ material = Enum.Material.Concrete }
	)

	-- Lantai stadion (menopang oval 400m yang melewati batas Baseplate 512x512): X[-370, 370], Z[70, 480]
	makePart(
		grounds,
		"StadiumSlab",
		Vector3.new(740, thickness, 410),
		CFrame.new(0, floorTop - thickness / 2, 275),
		Palette.Concrete,
		{ material = Enum.Material.Concrete }
	)

	createWalkway(grounds, "WalkwayWest", -70, 0, -20, 0, 12)
	createWalkway(grounds, "WalkwayEast", 20, 0, 69, 0, 12)
	createWalkway(grounds, "WalkwayNorth", 0, -14, 0, -72, 12)
	createWalkway(grounds, "WalkwaySouth", 0, 14, 0, 100, 12)

	-- Tiang penunjuk arah di tengah plaza
	local pillarCenter = Vector3.new(0, 0, 3)
	groundBox(grounds, "SignPillar", pillarCenter.X, PLATFORM_TOP_Y, pillarCenter.Z, 1.6, 10.6, 1.6, Palette.Dark, nil)
	local panels: { { name: string, direction: Vector3, text: string } } = {
		{ name = "SignWest", direction = Vector3.new(-1, 0, 0), text = "< DORM" },
		{ name = "SignEast", direction = Vector3.new(1, 0, 0), text = "MEDICAL >" },
		{ name = "SignNorth", direction = Vector3.new(0, 0, -1), text = "TRAINING ^" },
		{ name = "SignSouth", direction = Vector3.new(0, 0, 1), text = "STADIUM v" },
	}
	for _, panel in panels do
		local position = Vector3.new(pillarCenter.X, 9, pillarCenter.Z) + panel.direction * 0.95
		local sign = makePart(
			grounds,
			panel.name,
			Vector3.new(4.6, 1.6, 0.3),
			CFrame.lookAt(position, position + panel.direction),
			Palette.Dark,
			nil
		)
		addSurfaceLabel(sign, Enum.NormalId.Front, panel.text, Palette.White, 40)
	end
end

-- ---------------------------------------------------------------------------
-- DormZone
-- ---------------------------------------------------------------------------

local function buildDormZone(world: Folder)
	local folder = newFolder(world, "DormZone")
	local zone = ATDCZoneConfig.Zones.DormZone
	local cx = zone.center.X
	local cz = zone.center.Z
	local sizeX = 54
	local sizeZ = 56
	local roofBottomY = 16
	local wallHeight = roofBottomY - PLATFORM_TOP_Y
	local wallColor = Palette.Wall

	createPlatform(folder, "Platform", cx, cz, sizeX, sizeZ, Palette.ConcreteLight)

	-- Dinding barat (belakang)
	groundBox(folder, "WallWest", cx - sizeX / 2 + 0.75, PLATFORM_TOP_Y, cz, 1.5, wallHeight, sizeZ, wallColor, nil)
	-- Dinding utara & selatan: bagian bawah + bagian atas, menyisakan pita jendela
	for _, side in { -1, 1 } do
		local wallZ = cz + side * (sizeZ / 2 - 0.75)
		groundBox(folder, "WallLower" .. side, cx, PLATFORM_TOP_Y, wallZ, sizeX, 4, 1.5, wallColor, nil)
		groundBox(folder, "WallUpper" .. side, cx, 11.4, wallZ, sizeX, roofBottomY - 11.4, 1.5, wallColor, nil)
	end

	createRoof(folder, "Roof", cx, cz, sizeX + 2, sizeZ + 2, roofBottomY, Palette.Dark)
	createPillar(folder, "PillarEntranceNorth", cx + sizeX / 2 - 1, cz - sizeZ / 2 + 1, roofBottomY, wallColor)
	createPillar(folder, "PillarEntranceSouth", cx + sizeX / 2 - 1, cz + sizeZ / 2 - 1, roofBottomY, wallColor)

	createSign(
		folder,
		"ZoneBanner",
		Vector3.new(cx + sizeX / 2, 13.2, cz),
		Vector3.new(1, 0, 0),
		Vector3.new(32, 3.6, 0.6),
		"DORM ZONE — ASRAMA ATDC",
		Palette.Darker,
		zone.accentColor
	)

	-- Karpet tengah
	makePart(
		folder,
		"Rug",
		Vector3.new(20, 0.1, 14),
		CFrame.new(cx + 2, PLATFORM_TOP_Y + 0.05, cz),
		Color3.fromRGB(99, 102, 241),
		nil
	)

	-- Titik spawn awal
	local spawnPosition = Vector3.new(-76, 0.45, 0)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = ATDCZoneConfig.DormSpawnName
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.AllowTeamChangeOnTouch = false
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.BottomSurface = Enum.SurfaceType.Smooth
	spawn.Color = zone.accentColor
	spawn.Material = Enum.Material.Neon
	spawn.Transparency = 0.5
	spawn.Size = Vector3.new(10, 0.2, 10)
	spawn.CFrame = CFrame.lookAt(spawnPosition, spawnPosition + Vector3.new(1, 0, 0))
	spawn.Parent = folder

	-- Dua kasur atlet
	for index, bedZ in { -12, 12 } do
		local bedX = -105
		groundBox(folder, "BedFrame_" .. index, bedX, PLATFORM_TOP_Y, bedZ, 10, 1.4, 5.2, Palette.Wood, nil)
		groundBox(
			folder,
			"BedMattress_" .. index,
			bedX,
			PLATFORM_TOP_Y + 1.4,
			bedZ,
			9.2,
			0.7,
			4.6,
			Color3.fromRGB(238, 242, 255),
			nil
		)
		groundBox(
			folder,
			"BedPillow_" .. index,
			bedX - 3.8,
			PLATFORM_TOP_Y + 2.1,
			bedZ,
			2,
			0.5,
			3.4,
			Color3.fromRGB(165, 180, 252),
			nil
		)
		createAnchor(folder, "DormBedAnchor_" .. index, Vector3.new(bedX, 2.6, bedZ), {
			zoneId = "DormZone",
			anchorId = "DormRest",
			interactionType = "Recovery",
			actionText = "Istirahat / Tidur (+6 Jam)",
			objectText = "Kasur Asrama (Gratis, 12s)",
			extraAttributes = { RecoveryActionType = "DormRest" },
		})
	end
end

-- ---------------------------------------------------------------------------
-- TrainingZone
-- ---------------------------------------------------------------------------

local function buildStationProps(folder: Folder, attributeId: string, x: number, color: Color3)
	local baseY = PLATFORM_TOP_Y
	if attributeId == "Strength" then
		groundBox(folder, "SledLane_" .. attributeId, x, baseY, -114, 8, 0.12, 22, Color3.fromRGB(63, 98, 18), nil)
		groundBox(folder, "SledBody_" .. attributeId, x, baseY + 0.12, -108, 5, 1.6, 3.4, color, nil)
		groundBox(folder, "SledWeightA_" .. attributeId, x - 1.2, baseY + 1.72, -108, 1.6, 1.2, 1.6, Palette.Dark, nil)
		groundBox(folder, "SledWeightB_" .. attributeId, x + 1.2, baseY + 1.72, -108, 1.6, 1.2, 1.6, Palette.Dark, nil)
		groundBox(folder, "SledBar_" .. attributeId, x, baseY + 2.4, -106.4, 4.4, 0.4, 0.4, Palette.ConcreteLight, nil)
	elseif attributeId == "Speed" then
		groundBox(folder, "GateLane_" .. attributeId, x, baseY, -114, 9, 0.12, 22, Palette.Dark, nil)
		for gateIndex = 1, 3 do
			local gateZ = -106 - (gateIndex - 1) * 7
			groundBox(folder, "GatePostL_" .. attributeId .. gateIndex, x - 4.2, baseY, gateZ, 0.7, 5, 0.7, color, nil)
			groundBox(folder, "GatePostR_" .. attributeId .. gateIndex, x + 4.2, baseY, gateZ, 0.7, 5, 0.7, color, nil)
			groundBox(
				folder,
				"GateBeam_" .. attributeId .. gateIndex,
				x,
				baseY + 5,
				gateZ,
				9.1,
				0.5,
				0.7,
				color,
				{ material = Enum.Material.Neon }
			)
		end
	elseif attributeId == "Stamina" then
		groundBox(folder, "ShuttleLane_" .. attributeId, x, baseY, -114, 8, 0.12, 22, Color3.fromRGB(30, 64, 175), nil)
		for markerIndex, markerZ in { -105, -114, -123 } do
			groundBox(
				folder,
				"ShuttleLine_" .. attributeId .. markerIndex,
				x,
				baseY + 0.12,
				markerZ,
				8,
				0.06,
				0.5,
				Palette.White,
				nil
			)
		end
		groundBox(folder, "ShuttleMarkerA_" .. attributeId, x - 3.4, baseY + 0.12, -105, 1, 1.4, 1, color, nil)
		groundBox(folder, "ShuttleMarkerB_" .. attributeId, x + 3.4, baseY + 0.12, -123, 1, 1.4, 1, color, nil)
	elseif attributeId == "Agility" then
		groundBox(folder, "ConeMat_" .. attributeId, x, baseY, -114, 9, 0.12, 22, Color3.fromRGB(21, 94, 60), nil)
		for coneIndex = 1, 5 do
			local coneX = x + (if coneIndex % 2 == 0 then 2.4 else -2.4)
			local coneZ = -106 - (coneIndex - 1) * 4.5
			makePart(
				folder,
				"Cone_" .. attributeId .. coneIndex,
				Vector3.new(1.8, 1.6, 1.8),
				CFrame.new(coneX, baseY + 0.12 + 0.8, coneZ) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(249, 115, 22),
				{ shape = Enum.PartType.Cylinder }
			)
		end
	elseif attributeId == "Coordination" then
		groundBox(folder, "RingMat_" .. attributeId, x, baseY, -114, 9, 0.12, 22, Color3.fromRGB(76, 29, 149), nil)
		for ringIndex, offsetX in { -2.8, 2.8 } do
			makePart(
				folder,
				"Ring_" .. attributeId .. ringIndex,
				Vector3.new(0.5, 5, 5),
				CFrame.new(x + offsetX, baseY + 3.6, -112) * CFrame.Angles(0, math.rad(90), 0),
				color,
				{ shape = Enum.PartType.Cylinder, material = Enum.Material.Neon, transparency = 0.25 }
			)
		end
		groundBox(folder, "RingFrameBase_" .. attributeId, x, baseY, -112, 9, 0.8, 1, Palette.Dark, nil)
	end
end

local function buildTrainingZone(world: Folder)
	local folder = newFolder(world, "TrainingZone")
	local zone = ATDCZoneConfig.Zones.TrainingZone
	local cx = zone.center.X
	local cz = zone.center.Z
	local sizeX = 124
	local sizeZ = 56
	local roofBottomY = 18

	createPlatform(folder, "Platform", cx, cz, sizeX, sizeZ, Palette.ConcreteLight)
	createRoof(folder, "Roof", cx, cz, sizeX + 2, sizeZ + 2, roofBottomY, Palette.Dark)

	for _, pillarX in { -60, -33, -11, 11, 33, 60 } do
		createPillar(folder, "PillarNorth_" .. pillarX, pillarX, cz - sizeZ / 2 + 1, roofBottomY, Palette.Wall)
		createPillar(folder, "PillarSouth_" .. pillarX, pillarX, cz + sizeZ / 2 - 1, roofBottomY, Palette.Wall)
	end
	groundBox(
		folder,
		"WallBack",
		cx,
		PLATFORM_TOP_Y,
		cz - sizeZ / 2 + 0.75,
		sizeX,
		roofBottomY - PLATFORM_TOP_Y,
		1.5,
		Palette.Wall,
		nil
	)

	createSign(
		folder,
		"ZoneBanner",
		Vector3.new(cx, 14.6, cz + sizeZ / 2),
		Vector3.new(0, 0, 1),
		Vector3.new(44, 4, 0.6),
		"TRAINING ZONE — 5 CORE DRILLS",
		Palette.Darker,
		zone.accentColor
	)

	local stationXs = { -44, -22, 0, 22, 44 }
	for index, attributeId in AttributeConfig.MainAttributesOrder do
		local x = stationXs[index]
		local drillId = TrainingConfig.CoreDrillByAttribute[attributeId]
		local drill = TrainingConfig.Drills[drillId]
		local color = STATION_COLORS[attributeId] or Palette.White

		buildStationProps(folder, attributeId, x, color)
		createKiosk(
			folder,
			"Kiosk_" .. attributeId,
			x,
			-100,
			Vector3.new(0, 0, 1),
			color,
			string.upper(attributeId),
			drill.displayName
		)
		createAnchor(folder, "TrainingAnchor_" .. attributeId, Vector3.new(x, ANCHOR_Y, -100), {
			zoneId = "TrainingZone",
			anchorId = "Training_" .. attributeId,
			interactionType = "Training",
			actionText = "Latihan (" .. TrainingConfig.SessionFeeCash .. " Cash)",
			objectText = drill.displayName .. " [" .. attributeId .. "]",
			extraAttributes = { AttributeId = attributeId, DrillId = drillId },
		})
	end
end

-- ---------------------------------------------------------------------------
-- FoodCourtZone
-- ---------------------------------------------------------------------------

local function formatSigned(value: number): string
	if value > 0 then
		return "+" .. value
	elseif value < 0 then
		return tostring(value)
	end
	return "0"
end

local function buildFoodCourtZone(world: Folder)
	local folder = newFolder(world, "FoodCourtZone")
	local zone = ATDCZoneConfig.Zones.FoodCourtZone
	local cx = zone.center.X
	local cz = zone.center.Z
	local sizeX = 44
	local sizeZ = 32
	local roofBottomY = 14

	createPlatform(folder, "Platform", cx, cz, sizeX, sizeZ, Palette.ConcreteLight)
	createRoof(folder, "Roof", cx, cz, sizeX + 2, sizeZ + 2, roofBottomY, Palette.Dark)
	for _, cornerX in { -sizeX / 2 + 1, sizeX / 2 - 1 } do
		for _, cornerZ in { -sizeZ / 2 + 1, sizeZ / 2 - 1 } do
			createPillar(
				folder,
				"Pillar_" .. cornerX .. "_" .. cornerZ,
				cx + cornerX,
				cz + cornerZ,
				roofBottomY,
				Palette.Wall
			)
		end
	end

	createSign(
		folder,
		"ZoneBannerSouth",
		Vector3.new(cx, 11.4, cz + sizeZ / 2),
		Vector3.new(0, 0, 1),
		Vector3.new(30, 3, 0.6),
		"FOOD COURT — NUTRISI ATLET",
		Palette.Darker,
		zone.accentColor
	)

	-- Konter layanan
	local counterZ = -6
	groundBox(folder, "CounterBody", 0, PLATFORM_TOP_Y, counterZ, 20, 3.4, 3, zone.accentColor, nil)
	groundBox(folder, "CounterTop", 0, PLATFORM_TOP_Y + 3.4, counterZ, 21, 0.4, 3.6, Palette.Dark, nil)
	createAnchor(folder, "FoodCourtAnchor", Vector3.new(0, ANCHOR_Y, counterZ), {
		zoneId = "FoodCourtZone",
		anchorId = "FoodCourtCounter",
		interactionType = "FoodCourt",
		actionText = "Buka Menu",
		objectText = "Kantin Nutrisi ATDC",
	})

	-- Papan menu (data dari FoodCatalog)
	local board = makePart(
		folder,
		"MenuBoard",
		Vector3.new(30, 8, 0.6),
		CFrame.lookAt(Vector3.new(0, 9, -14.6), Vector3.new(0, 9, 0)),
		Palette.Darker,
		nil
	)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Parent = board

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.fromScale(0.04, 0.03)
		title.Size = UDim2.fromScale(0.92, 0.17)
		title.Text = "MENU KANTIN ATDC"
		title.TextColor3 = zone.accentColor
		title.TextScaled = true
		title.Font = Enum.Font.GothamBlack
		title.Parent = gui

		for rowIndex, itemId in FoodCatalog.OrderedIds do
			local item = FoodCatalog.Items[itemId]
			local row = Instance.new("TextLabel")
			row.BackgroundTransparency = 1
			row.Position = UDim2.fromScale(0.04, 0.22 + (rowIndex - 1) * 0.19)
			row.Size = UDim2.fromScale(0.92, 0.16)
			row.Text = string.format(
				"%s — %d Cash   |   Energy %s  Hunger %s  Fatigue %s",
				item.displayName,
				item.price,
				formatSigned(item.energy),
				formatSigned(item.hunger),
				formatSigned(item.fatigue)
			)
			row.TextColor3 = Palette.White
			row.TextScaled = true
			row.TextXAlignment = Enum.TextXAlignment.Left
			row.Font = Enum.Font.GothamMedium
			row.Parent = gui
		end
	end

	-- Meja makan
	for index, spec in
		{
			{ x = -15, z = -10 },
			{ x = 15, z = -10 },
			{ x = -15, z = 10 },
			{ x = 15, z = 10 },
		}
	do
		groundBox(folder, "TableTop_" .. index, spec.x, PLATFORM_TOP_Y + 2.6, spec.z, 6, 0.4, 6, Palette.Wood, nil)
		groundBox(folder, "TableLeg_" .. index, spec.x, PLATFORM_TOP_Y, spec.z, 1.2, 2.6, 1.2, Palette.Dark, nil)
		groundBox(folder, "BenchA_" .. index, spec.x - 4.4, PLATFORM_TOP_Y, spec.z, 1.6, 1.8, 5, Palette.Dark, nil)
		groundBox(folder, "BenchB_" .. index, spec.x + 4.4, PLATFORM_TOP_Y, spec.z, 1.6, 1.8, 5, Palette.Dark, nil)
	end
end

-- ---------------------------------------------------------------------------
-- MedicalZone
-- ---------------------------------------------------------------------------

local function buildMedicalZone(world: Folder)
	local folder = newFolder(world, "MedicalZone")
	local zone = ATDCZoneConfig.Zones.MedicalZone
	local cx = zone.center.X
	local cz = zone.center.Z
	local sizeX = 56
	local sizeZ = 60
	local roofBottomY = 15
	local wallHeight = roofBottomY - PLATFORM_TOP_Y

	createPlatform(folder, "Platform", cx, cz, sizeX, sizeZ, Palette.White)
	createRoof(folder, "Roof", cx, cz, sizeX + 2, sizeZ + 2, roofBottomY, Palette.Teal)

	local backWallX = cx + sizeX / 2 - 0.75
	groundBox(folder, "WallEast", backWallX, PLATFORM_TOP_Y, cz, 1.5, wallHeight, sizeZ, Palette.Wall, nil)
	for _, side in { -1, 1 } do
		groundBox(
			folder,
			"WallSide" .. side,
			cx,
			PLATFORM_TOP_Y,
			cz + side * (sizeZ / 2 - 0.75),
			sizeX,
			wallHeight,
			1.5,
			Palette.Wall,
			nil
		)
	end
	createPillar(folder, "PillarEntranceNorth", cx - sizeX / 2 + 1, cz - sizeZ / 2 + 1, roofBottomY, Palette.Wall)
	createPillar(folder, "PillarEntranceSouth", cx - sizeX / 2 + 1, cz + sizeZ / 2 - 1, roofBottomY, Palette.Wall)

	createSign(
		folder,
		"ZoneBanner",
		Vector3.new(cx - sizeX / 2, 12.4, cz),
		Vector3.new(-1, 0, 0),
		Vector3.new(34, 3.4, 0.6),
		"MEDICAL & RECOVERY ZONE",
		Palette.Darker,
		zone.accentColor
	)

	-- Emblem palang pada dinding belakang
	local emblemX = backWallX - 0.85
	groundBox(folder, "CrossVertical", emblemX, 5.5, cz, 0.3, 8, 2.4, Palette.Teal, nil)
	groundBox(folder, "CrossHorizontal", emblemX, 8.3, cz, 0.3, 2.4, 8, Palette.Teal, nil)

	-- Stasiun 1: Gym Recovery (peregangan)
	local gymZ = -16
	groundBox(folder, "StretchMat", 106, PLATFORM_TOP_Y, gymZ, 14, 0.3, 7, Palette.Teal, nil)
	groundBox(folder, "StretchRail", 112, PLATFORM_TOP_Y, gymZ, 0.5, 3.2, 10, Palette.Dark, nil)
	createKiosk(
		folder,
		"Kiosk_GymRecovery",
		96,
		gymZ,
		Vector3.new(-1, 0, 0),
		Palette.Teal,
		"GYM RECOVERY",
		"Peregangan (Gratis, 15s)"
	)
	createAnchor(folder, "GymRecoveryAnchor", Vector3.new(96, ANCHOR_Y, gymZ), {
		zoneId = "MedicalZone",
		anchorId = "GymRecovery",
		interactionType = "Recovery",
		actionText = "Peregangan (Gratis, 15s)",
		objectText = "Gym Recovery",
		extraAttributes = { RecoveryActionType = "GymRecovery" },
	})

	-- Stasiun 2: Perawatan cepat berbayar
	local paidZ = 4
	groundBox(folder, "DoctorDesk", 108, PLATFORM_TOP_Y, paidZ - 5, 8, 3, 3, Palette.Dark, nil)
	groundBox(folder, "TreatmentBedPaid", 106, PLATFORM_TOP_Y, paidZ + 2, 9, 1.4, 5, Palette.White, nil)
	makePart(
		folder,
		"TreatmentPod",
		Vector3.new(11, 5.5, 7.5),
		CFrame.new(106, PLATFORM_TOP_Y + 2.75 + 1.4, paidZ + 2),
		Palette.Cyan,
		{ transparency = 0.7, canCollide = false }
	)
	createKiosk(
		folder,
		"Kiosk_MedicalPaid",
		96,
		paidZ,
		Vector3.new(-1, 0, 0),
		Palette.Cyan,
		"RAWAT CEPAT",
		"Klinik Medis (60 Cash)"
	)
	createAnchor(folder, "MedicalPaidAnchor", Vector3.new(96, ANCHOR_Y, paidZ), {
		zoneId = "MedicalZone",
		anchorId = "MedicalPaid",
		interactionType = "Recovery",
		actionText = "Rawat Cepat (60 Cash)",
		objectText = "Klinik Medis ATDC",
		extraAttributes = { RecoveryActionType = "MedicalPaid" },
	})

	-- Stasiun 3: Perawatan subsidi gratis (anti-softlock)
	local freeZ = 19
	groundBox(folder, "SubsidyBed", 106, PLATFORM_TOP_Y, freeZ, 9, 1.4, 5, Palette.Green, nil)
	groundBox(folder, "SubsidyPillow", 102.4, PLATFORM_TOP_Y + 1.4, freeZ, 2, 0.5, 3.4, Palette.White, nil)
	groundBox(folder, "SubsidyCrossV", 112, 6, freeZ, 0.3, 4, 1.2, Palette.Green, nil)
	groundBox(folder, "SubsidyCrossH", 112, 7.4, freeZ, 0.3, 1.2, 4, Palette.Green, nil)
	createKiosk(
		folder,
		"Kiosk_MedicalFree",
		96,
		freeZ,
		Vector3.new(-1, 0, 0),
		Palette.Green,
		"RAWAT SUBSIDI",
		"Gratis (0 Cash, 30s)"
	)
	createAnchor(folder, "MedicalFreeAnchor", Vector3.new(96, ANCHOR_Y, freeZ), {
		zoneId = "MedicalZone",
		anchorId = "MedicalFree",
		interactionType = "Recovery",
		actionText = "Rawat Subsidi (Gratis, 30s)",
		objectText = "Ranjang Subsidi ATDC (0 Cash)",
		extraAttributes = { RecoveryActionType = "MedicalFree" },
	})
end

-- ---------------------------------------------------------------------------
-- Lintasan oval 400m (8 jalur)
-- ---------------------------------------------------------------------------

local function buildTrack(parent: Folder)
	local track = ATDCZoneConfig.StadiumTrack
	local center = track.Center
	local halfStraight = track.HalfStraightStuds
	local innerRadius = track.InnerEdgeRadiusStuds
	local laneWidth = track.LaneWidthStuds
	local laneCount = track.LaneCount
	local bandWidth = laneWidth * laneCount
	local deckThickness = 1
	local deckCenterY = Elevation.TrackDeckTopY - deckThickness / 2
	local markingCenterY = Elevation.TrackMarkingTopY - 0.03
	local trackFolder = newFolder(parent, "Track400m")

	-- Infield rumput: persegi panjang + dua tutup silinder
	makePart(
		trackFolder,
		"InfieldRect",
		Vector3.new(halfStraight * 2, 2, innerRadius * 2),
		CFrame.new(center.X, Elevation.InfieldTopY - 1, center.Z),
		Palette.Grass,
		{ material = Enum.Material.Grass }
	)
	for _, side in { -1, 1 } do
		makePart(
			trackFolder,
			"InfieldCap_" .. side,
			Vector3.new(2, innerRadius * 2, innerRadius * 2),
			CFrame.new(center.X + side * halfStraight, Elevation.InfieldTopY - 1, center.Z)
				* CFrame.Angles(0, 0, math.rad(90)),
			Palette.Grass,
			{ shape = Enum.PartType.Cylinder, material = Enum.Material.Grass }
		)
	end

	-- Dua lintasan lurus (utara = home straight, selatan = back straight)
	local straightOffset = innerRadius + bandWidth / 2
	for _, side in { -1, 1 } do
		makePart(
			trackFolder,
			"Straight_" .. side,
			Vector3.new(halfStraight * 2, deckThickness, bandWidth),
			CFrame.new(center.X, deckCenterY, center.Z + side * straightOffset),
			Palette.Track,
			nil
		)
	end

	local trackMarkingOptions: PartOptions = table.freeze({
		canCollide = false,
		canTouch = false,
		canQuery = false,
	})

	-- Garis jalur pada sektor lurus (k = 0 dan k = laneCount adalah tepi dalam/luar)
	for k = 0, laneCount do
		local radius = innerRadius + k * laneWidth
		local thickness = if k == 0 or k == laneCount then 0.9 else 0.45
		for _, side in { -1, 1 } do
			makePart(
				trackFolder,
				"LaneLineStraight_" .. k .. "_" .. side,
				Vector3.new(halfStraight * 2, 0.06, thickness),
				CFrame.new(center.X, markingCenterY, center.Z + side * radius),
				Palette.White,
				trackMarkingOptions
			)
		end
	end

	-- Dua tikungan semi-lingkaran
	local segments = 24
	local deltaAngle = math.pi / segments
	local outerRadius = innerRadius + bandWidth
	local midRadius = innerRadius + bandWidth / 2
	for _, side in { -1, 1 } do
		local startAngle = if side == 1 then -math.pi / 2 else math.pi / 2
		local bendCenterX = center.X + side * halfStraight
		for segment = 1, segments do
			local angle = startAngle + (segment - 0.5) * deltaAngle
			local radial = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local microOffset = if segment % 2 == 0 then 0.002 else 0
			local deckPosition = Vector3.new(
				bendCenterX + radial.X * midRadius,
				deckCenterY + microOffset,
				center.Z + radial.Z * midRadius
			)
			makePart(
				trackFolder,
				"CurveDeck_" .. side .. "_" .. segment,
				Vector3.new(bandWidth, deckThickness, 2 * outerRadius * math.tan(deltaAngle / 2) * 1.01),
				CFrame.fromMatrix(deckPosition, radial, Vector3.yAxis),
				Palette.Track,
				nil
			)

			for k = 0, laneCount do
				local radius = innerRadius + k * laneWidth
				local thickness = if k == 0 or k == laneCount then 0.9 else 0.45
				local linePosition = Vector3.new(
					bendCenterX + radial.X * radius,
					markingCenterY + microOffset,
					center.Z + radial.Z * radius
				)
				makePart(
					trackFolder,
					"LaneLineCurve_" .. side .. "_" .. segment .. "_" .. k,
					Vector3.new(thickness, 0.06, 2 * radius * math.tan(deltaAngle / 2) * 1.02 + 0.05),
					CFrame.fromMatrix(linePosition, radial, Vector3.yAxis),
					Palette.White,
					trackMarkingOptions
				)
			end
		end
	end

	-- Garis start/finis pada home straight (utara)
	for _, side in { -1, 1 } do
		makePart(
			trackFolder,
			"StartFinishLine_" .. side,
			Vector3.new(1.2, 0.06, bandWidth),
			CFrame.new(center.X + side * halfStraight, markingCenterY + 0.002, center.Z - straightOffset),
			Palette.White,
			trackMarkingOptions
		)
	end

	-- Marka staggered start 400m per jalur (Jalur 2..8) agar selaras dengan TrackSplineUtil
	for lane = 2, laneCount do
		local staggerSurface = TrackSplineUtil.GetTrackSurfaceCFrame("400m", lane, 0)
		local markCFrame = CFrame.new(staggerSurface.Position.X, markingCenterY + 0.003, staggerSurface.Position.Z)
			* staggerSurface.Rotation
		makePart(
			trackFolder,
			"StaggerStart400m_Lane" .. lane,
			Vector3.new(laneWidth * 0.86, 0.06, 0.85),
			markCFrame,
			Color3.fromRGB(250, 204, 21),
			trackMarkingOptions
		)
	end

	-- Gerbang penunjuk garis finis bersama 100m & 400m (start 100m cukup ditandai garis putih lantai lintasan)
	local northEdgeZ = center.Z - outerRadius - 2.2
	local southEdgeZ = center.Z - innerRadius + 2.2
	local finishGantry = {
		name = "Finish100m",
		x = center.X - halfStraight,
		text = "100m & 400m FINISH  ·  400m START",
		color = Palette.Green,
	}
	groundBox(
		trackFolder,
		finishGantry.name .. "_PostOuter",
		finishGantry.x,
		Elevation.TrackDeckTopY,
		northEdgeZ,
		1.4,
		11,
		1.4,
		Palette.Dark,
		nil
	)
	groundBox(
		trackFolder,
		finishGantry.name .. "_PostInner",
		finishGantry.x,
		Elevation.TrackDeckTopY,
		southEdgeZ,
		1.4,
		11,
		1.4,
		Palette.Dark,
		nil
	)
	createSign(
		trackFolder,
		finishGantry.name .. "_Beam",
		Vector3.new(finishGantry.x, Elevation.TrackDeckTopY + 11.4, center.Z - straightOffset),
		Vector3.new(1, 0, 0),
		Vector3.new(bandWidth + 6, 2.2, 1.2),
		finishGantry.text,
		Palette.Darker,
		finishGantry.color
	)

	-- Tribun 3 tingkat di luar lintasan lurus
	local bleacherFolder = newFolder(trackFolder, "Bleachers")
	local floorTop = Elevation.CampusFloorTopY
	for tier = 0, 2 do
		local height = 2.4 * (tier + 1)
		local southZ = center.Z + outerRadius + 7 + tier * 6
		makePart(
			bleacherFolder,
			"BleacherSouth_" .. tier,
			Vector3.new(240, height, 6),
			CFrame.new(center.X, floorTop + height / 2, southZ),
			Palette.Bleacher,
			nil
		)
		local northZ = center.Z - outerRadius - 7 - tier * 6
		for _, blockX in { -112, 112 } do
			makePart(
				bleacherFolder,
				"BleacherNorth_" .. tier .. "_" .. blockX,
				Vector3.new(105, height, 6),
				CFrame.new(center.X + blockX, floorTop + height / 2, northZ),
				Palette.Bleacher,
				nil
			)
		end
	end
end

-- ---------------------------------------------------------------------------
-- StadiumZone
-- ---------------------------------------------------------------------------

local function buildStadiumZone(world: Folder)
	local folder = newFolder(world, "StadiumZone")
	local zone = ATDCZoneConfig.Zones.StadiumZone
	local cz = zone.center.Z

	-- Gerbang masuk
	groundBox(folder, "ArchPillarWest", -10, PLATFORM_TOP_Y, 74, 2, 14, 2, Palette.Dark, nil)
	groundBox(folder, "ArchPillarEast", 10, PLATFORM_TOP_Y, 74, 2, 14, 2, Palette.Dark, nil)
	createSign(
		folder,
		"ArchBeam",
		Vector3.new(0, 15.4, 74),
		Vector3.new(0, 0, 1),
		Vector3.new(28, 3.4, 3),
		"ATDC STADIUM — 100m & 400m",
		Palette.Darker,
		zone.accentColor
	)

	-- Lobi tunggu
	createPlatform(folder, "WaitingLobbyPad", 0, cz, 90, 44, Palette.ConcreteLight)
	local lobbyLabel = makePart(
		folder,
		"WaitingLobbyLabel",
		Vector3.new(30, 0.06, 6),
		CFrame.new(0, PLATFORM_TOP_Y + 0.03, 114),
		Palette.Darker,
		nil
	)
	addSurfaceLabel(lobbyLabel, Enum.NormalId.Top, "WAITING LOBBY", zone.accentColor, 40)

	-- Penanda titik kembali dari lintasan
	local returnCFrame = ATDCZoneConfig.SpawnPoints.StadiumReturnCFrame
	local returnAnchor = makePart(
		folder,
		ATDCZoneConfig.StadiumReturnAnchorName,
		Vector3.new(2, 2, 2),
		returnCFrame,
		Palette.White,
		{ transparency = 1, canCollide = false }
	)
	returnAnchor.CanQuery = false
	returnAnchor.CanTouch = false

	-- Kios pendaftaran
	local registrations: { { x: number, anchorId: string, eventType: string, header: string, action: string, object: string } } =
		{
			{
				x = -24,
				anchorId = "StadiumRegister100m",
				eventType = "100m",
				header = "100m SPRINT",
				action = "Daftar 100m Sprint (Gratis)",
				object = "Papan Registrasi Heat 100m",
			},
			{
				x = 24,
				anchorId = "StadiumRegister400m",
				eventType = "400m",
				header = "400m OVAL",
				action = "Daftar 400m Oval (Gratis)",
				object = "Papan Registrasi Heat 400m",
			},
		}
	for _, registration in registrations do
		createKiosk(
			folder,
			"Kiosk_" .. registration.anchorId,
			registration.x,
			96,
			Vector3.new(0, 0, -1),
			zone.accentColor,
			registration.header,
			"Amateur Heat — Gratis"
		)
		createAnchor(folder, registration.anchorId .. "Anchor", Vector3.new(registration.x, ANCHOR_Y, 96), {
			zoneId = "StadiumZone",
			anchorId = registration.anchorId,
			interactionType = "RaceRegistration",
			actionText = registration.action,
			objectText = registration.object,
			extraAttributes = { EventType = registration.eventType },
		})
	end

	-- Papan catatan waktu sesi
	groundBox(folder, "LeaderboardPoleWest", -11, PLATFORM_TOP_Y, 122, 1, 6.6, 1, Palette.Dark, nil)
	groundBox(folder, "LeaderboardPoleEast", 11, PLATFORM_TOP_Y, 122, 1, 6.6, 1, Palette.Dark, nil)
	local leaderboard = makePart(
		folder,
		"StadiumLeaderboard",
		Vector3.new(24, 8, 0.6),
		CFrame.lookAt(Vector3.new(0, 7.4, 122), Vector3.new(0, 7.4, 0)),
		Palette.Darker,
		nil
	)
	addSurfaceLabel(
		leaderboard,
		Enum.NormalId.Front,
		"CATATAN WAKTU SESI\n100m  --.---    400m  --.---",
		zone.accentColor,
		40
	)

	-- PortalHub placeholder (tertutup, Fase 2)
	createPlatform(folder, "PortalPlatform", 56, 104, 16, 14, Palette.Concrete)
	groundBox(folder, "PortalPillarWest", 51, PLATFORM_TOP_Y, 104, 2, 12, 2, Palette.Dark, nil)
	groundBox(folder, "PortalPillarEast", 61, PLATFORM_TOP_Y, 104, 2, 12, 2, Palette.Dark, nil)
	createSign(
		folder,
		"PortalSign",
		Vector3.new(56, 13.4, 104),
		Vector3.new(0, 0, -1),
		Vector3.new(16, 2.8, 2),
		"PORTAL HUB — FASE 2",
		Palette.Darker,
		Palette.Cyan
	)
	makePart(
		folder,
		"PortalBarrier",
		Vector3.new(8, 10.6, 0.5),
		CFrame.new(56, PLATFORM_TOP_Y + 5.3, 104),
		Palette.Cyan,
		{ transparency = 0.55, material = Enum.Material.Neon }
	)
	createAnchor(folder, "PortalHubAnchor", Vector3.new(56, ANCHOR_Y, 100), {
		zoneId = "StadiumZone",
		anchorId = "PortalHub",
		interactionType = "PortalPlaceholder",
		actionText = "Info Portal",
		objectText = "PortalHub (Multi-Sport Fase 2)",
	})

	buildTrack(folder)
end

-- ---------------------------------------------------------------------------
-- API publik
-- ---------------------------------------------------------------------------

function ATDCWorldBuilder.EnsureWorld(): Folder
	local existing = Workspace:FindFirstChild(ATDCZoneConfig.WorldFolderName)
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	if existing ~= nil then
		warn(
			string.format(
				"[ATDCWorldBuilder] Workspace.%s ada tetapi bukan Folder; world graybox dibangun ulang dengan folder baru.",
				ATDCZoneConfig.WorldFolderName
			)
		)
		existing:Destroy()
	end

	local world = Instance.new("Folder")
	world.Name = ATDCZoneConfig.WorldFolderName

	buildGrounds(world)
	buildDormZone(world)
	buildTrainingZone(world)
	buildFoodCourtZone(world)
	buildMedicalZone(world)
	buildStadiumZone(world)

	world.Parent = Workspace
	return world
end

return table.freeze(ATDCWorldBuilder)
