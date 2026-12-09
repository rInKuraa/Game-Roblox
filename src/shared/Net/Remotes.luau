--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type RemoteFunctionName =
	"RequestProfileSnapshot"
	| "RequestStartTraining"
	| "SubmitTrainingResult"
	| "CancelTraining"
	| "PurchaseFoodItem"
	| "ConsumeFoodItem"
	| "RequestRecoveryAction"
	| "JoinRaceQueue"
	| "LeaveRaceQueue"

export type RemoteEventName =
	"ProfileUpdated"
	| "RaceLobbyUpdated"
	| "MatchStateChanged"
	| "RaceStartReaction"
	| "SetRunMode"
	| "TriggerChestLean"
	| "RequestReturnFromMatch"

export type UnreliableRemoteEventName = "RaceSnapshot"

export type RateLimitedRemoteName =
	RemoteFunctionName
	| "RaceStartReaction"
	| "SetRunMode"
	| "TriggerChestLean"
	| "RequestReturnFromMatch"

local FOLDER_NAME = "Remotes"
local CLIENT_WAIT_TIMEOUT_SEC = 15

local REMOTE_FUNCTION_NAMES: { RemoteFunctionName } = table.freeze({
	"RequestProfileSnapshot",
	"RequestStartTraining",
	"SubmitTrainingResult",
	"CancelTraining",
	"PurchaseFoodItem",
	"ConsumeFoodItem",
	"RequestRecoveryAction",
	"JoinRaceQueue",
	"LeaveRaceQueue",
})

local REMOTE_EVENT_NAMES: { RemoteEventName } = table.freeze({
	"ProfileUpdated",
	"RaceLobbyUpdated",
	"MatchStateChanged",
	"RaceStartReaction",
	"SetRunMode",
	"TriggerChestLean",
	"RequestReturnFromMatch",
})

local UNRELIABLE_REMOTE_EVENT_NAMES: { UnreliableRemoteEventName } = table.freeze({
	"RaceSnapshot",
})

local RATE_LIMIT_INTERVALS: { [string]: number } = table.freeze({
	RequestProfileSnapshot = 2.0,
	RequestStartTraining = 1.5,
	SubmitTrainingResult = 1.0,
	CancelTraining = 1.0,
	PurchaseFoodItem = 0.5,
	ConsumeFoodItem = 0.5,
	RequestRecoveryAction = 1.0,
	JoinRaceQueue = 1.0,
	LeaveRaceQueue = 1.0,
	RaceStartReaction = 0.5,
	SetRunMode = 0.1, -- maks 10 req/detik
	TriggerChestLean = 0.5,
	RequestReturnFromMatch = 1.0,
})

local rateLimitTimestampsByUser: { [number]: { [string]: number } } = {}
local cachedFolder: Folder? = nil

local function getOrWaitFolder(): Folder
	if cachedFolder ~= nil and cachedFolder.Parent == ReplicatedStorage then
		return cachedFolder
	end

	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing ~= nil and existing:IsA("Folder") then
		cachedFolder = existing
		return existing
	end

	if RunService:IsServer() then
		error(
			"[Remotes] Folder ReplicatedStorage.Remotes belum diinisialisasi. Panggil Remotes.InitServer() terlebih dahulu."
		)
	end

	local waited = ReplicatedStorage:WaitForChild(FOLDER_NAME, CLIENT_WAIT_TIMEOUT_SEC)
	if waited == nil or not waited:IsA("Folder") then
		error("[Remotes] Timeout menunggu folder ReplicatedStorage.Remotes di klien.")
	end
	cachedFolder = waited
	return waited
end

local function ensureChild(
	folder: Folder,
	name: string,
	className: "RemoteFunction" | "RemoteEvent" | "UnreliableRemoteEvent"
): Instance
	local existing = folder:FindFirstChild(name)
	if existing ~= nil then
		if existing.ClassName ~= className then
			existing:Destroy()
		else
			return existing
		end
	end

	local created = Instance.new(className)
	created.Name = name
	created.Parent = folder
	return created
end

local Remotes = {}

function Remotes.InitServer(): Folder
	assert(RunService:IsServer(), "[Remotes] InitServer() hanya boleh dipanggil dari server.")

	local folderInstance = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Folder
	if folderInstance ~= nil and folderInstance:IsA("Folder") then
		folder = folderInstance
	else
		local newFolder = Instance.new("Folder")
		newFolder.Name = FOLDER_NAME
		newFolder.Parent = ReplicatedStorage
		folder = newFolder
	end

	for _, fnName in REMOTE_FUNCTION_NAMES do
		ensureChild(folder, fnName, "RemoteFunction")
	end

	for _, evName in REMOTE_EVENT_NAMES do
		ensureChild(folder, evName, "RemoteEvent")
	end

	for _, unreliableEvName in UNRELIABLE_REMOTE_EVENT_NAMES do
		ensureChild(folder, unreliableEvName, "UnreliableRemoteEvent")
	end

	cachedFolder = folder
	return folder
end

function Remotes.GetFunction(name: RemoteFunctionName): RemoteFunction
	local folder = getOrWaitFolder()
	local inst: Instance? = if RunService:IsServer()
		then folder:FindFirstChild(name)
		else folder:WaitForChild(name, CLIENT_WAIT_TIMEOUT_SEC)
	if inst == nil or not inst:IsA("RemoteFunction") then
		error(string.format("[Remotes] RemoteFunction '%s' tidak ditemukan.", name))
	end
	return inst
end

function Remotes.GetEvent(name: RemoteEventName): RemoteEvent
	local folder = getOrWaitFolder()
	local inst: Instance? = if RunService:IsServer()
		then folder:FindFirstChild(name)
		else folder:WaitForChild(name, CLIENT_WAIT_TIMEOUT_SEC)
	if inst == nil or not inst:IsA("RemoteEvent") then
		error(string.format("[Remotes] RemoteEvent '%s' tidak ditemukan.", name))
	end
	return inst
end

function Remotes.GetUnreliableEvent(name: UnreliableRemoteEventName): UnreliableRemoteEvent
	local folder = getOrWaitFolder()
	local inst: Instance? = if RunService:IsServer()
		then folder:FindFirstChild(name)
		else folder:WaitForChild(name, CLIENT_WAIT_TIMEOUT_SEC)
	if inst == nil or not inst:IsA("UnreliableRemoteEvent") then
		error(string.format("[Remotes] UnreliableRemoteEvent '%s' tidak ditemukan.", name))
	end
	return inst
end

function Remotes.CheckRateLimit(player: Player, remoteName: RateLimitedRemoteName): boolean
	assert(RunService:IsServer(), "[Remotes] CheckRateLimit() hanya boleh dipanggil dari server.")
	local minInterval = RATE_LIMIT_INTERVALS[remoteName]
	if minInterval == nil or minInterval <= 0 then
		warn(
			string.format(
				"[Remotes] Rate limit tidak terdaftar untuk remote '%s' (fail-closed).",
				tostring(remoteName)
			)
		)
		return false
	end

	local userId = player.UserId
	local userBuckets = rateLimitTimestampsByUser[userId]
	if userBuckets == nil then
		userBuckets = {}
		rateLimitTimestampsByUser[userId] = userBuckets
	end

	local now = os.clock()
	local lastTime = userBuckets[remoteName]
	if lastTime ~= nil and (now - lastTime) < minInterval then
		return false
	end

	userBuckets[remoteName] = now
	return true
end

function Remotes.ClearPlayerRateLimits(userId: number)
	rateLimitTimestampsByUser[userId] = nil
end

return table.freeze(Remotes)
