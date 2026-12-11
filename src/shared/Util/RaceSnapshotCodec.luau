--!strict

-- Codec biner ringkas untuk RaceSnapshot (19 byte per pelari -> ~152 byte untuk 8 pelari),
-- menjaga payload UnreliableRemoteEvent jauh di bawah batas 900 byte Roblox.

local RunningMatchTypes = require(script.Parent.Parent.Types.RunningMatchTypes)

type RunMode = RunningMatchTypes.RunMode
type RunnerSnapshot = RunningMatchTypes.RunnerSnapshot

local RECORD_BYTES = 19
local MAX_RECORDS = 8
local MAX_U16 = 65535
local MAX_U32 = 4294967295

local MODE_TO_CODE: { [RunMode]: number } = table.freeze({
	Idle = 0,
	Slow = 1,
	Run = 2,
	Sprint = 3,
})

local CODE_TO_MODE: { [number]: RunMode } = table.freeze({
	[0] = "Idle",
	[1] = "Slow",
	[2] = "Run",
	[3] = "Sprint",
})

local function roundClamped(value: number, maxVal: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(math.floor(value + 0.5), 0, maxVal)
end

local function encode(runners: { RunnerSnapshot }): buffer
	local count = math.min(#runners, MAX_RECORDS)
	local buf = buffer.create(count * RECORD_BYTES)

	for index = 1, count do
		local snap = runners[index]
		local offset = (index - 1) * RECORD_BYTES

		local laneByte = roundClamped(snap.lane, 255)
		local modeCode = MODE_TO_CODE[snap.mode] or 0
		local flags = (if snap.tiedUp then 1 else 0) + (if snap.finished then 2 else 0)

		local staminaU16 = roundClamped(snap.stamina * 100, MAX_U16)
		local momentumU16 = roundClamped(snap.momentum * 100, MAX_U16)
		local lacticU16 = roundClamped(snap.lactic * 100, MAX_U16)
		local distU32 = roundClamped(math.max(0, snap.dist) * 100, MAX_U32)
		local speedU16 = roundClamped(math.max(0, snap.speed) * 100, MAX_U16)
		local finishMsU32 = if snap.finishTimeSec ~= nil
			then roundClamped(math.max(0, snap.finishTimeSec) * 1000, MAX_U32)
			else 0

		buffer.writeu8(buf, offset + 0, laneByte)
		buffer.writeu8(buf, offset + 1, modeCode)
		buffer.writeu8(buf, offset + 2, flags)
		buffer.writeu16(buf, offset + 3, staminaU16)
		buffer.writeu16(buf, offset + 5, momentumU16)
		buffer.writeu16(buf, offset + 7, lacticU16)
		buffer.writeu32(buf, offset + 9, distU32)
		buffer.writeu16(buf, offset + 13, speedU16)
		buffer.writeu32(buf, offset + 15, finishMsU32)
	end

	return buf
end

local function decode(buf: buffer): { RunnerSnapshot }
	local byteLen = buffer.len(buf)
	if byteLen == 0 or (byteLen % RECORD_BYTES) ~= 0 then
		return {}
	end

	local count = byteLen // RECORD_BYTES
	if count > MAX_RECORDS then
		return {}
	end

	local runners: { RunnerSnapshot } = table.create(count)
	for index = 1, count do
		local offset = (index - 1) * RECORD_BYTES

		local lane = buffer.readu8(buf, offset + 0)
		local modeCode = buffer.readu8(buf, offset + 1)
		local flags = buffer.readu8(buf, offset + 2)
		local stamina = buffer.readu16(buf, offset + 3) / 100
		local momentum = buffer.readu16(buf, offset + 5) / 100
		local lactic = buffer.readu16(buf, offset + 7) / 100
		local dist = buffer.readu32(buf, offset + 9) / 100
		local speed = buffer.readu16(buf, offset + 13) / 100
		local finishMs = buffer.readu32(buf, offset + 15)

		local tiedUp = bit32.band(flags, 1) ~= 0
		local finished = bit32.band(flags, 2) ~= 0
		local finishTimeSec: number? = if finishMs > 0 then (finishMs / 1000) else nil

		runners[index] = {
			lane = lane,
			dist = dist,
			speed = speed,
			mode = CODE_TO_MODE[modeCode] or "Idle",
			stamina = stamina,
			momentum = momentum,
			lactic = lactic,
			tiedUp = tiedUp,
			finished = finished,
			finishTimeSec = finishTimeSec,
		}
	end

	return runners
end

local RaceSnapshotCodec = table.freeze({
	Encode = encode,
	Decode = decode,
	RecordBytes = RECORD_BYTES,
})

return RaceSnapshotCodec
