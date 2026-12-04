--!strict

local AttributeConfig = require(script.Parent.Parent.Config.AttributeConfig)
local ConditionConfig = require(script.Parent.Parent.Config.ConditionConfig)
local TimeConfig = require(script.Parent.Parent.Config.TimeConfig)

local function normalizeZero(value: number): number
	if value == 0 then
		return 0
	end
	return value
end

local function round2(value: number): number
	return normalizeZero(math.floor(value * 100 + 0.5) / 100)
end

local function round3(value: number): number
	return normalizeZero(math.floor(value * 1000 + 0.5) / 1000)
end

local function roundInt(value: number): number
	return normalizeZero(math.floor(value + 0.5))
end

local function clamp(value: number, minVal: number, maxVal: number): number
	return math.clamp(value, minVal, maxVal)
end

local function clampAttribute(value: number): number
	return round2(math.clamp(value, AttributeConfig.MinValue, AttributeConfig.MaxValue))
end

local function clampCondition(value: number): number
	return round2(math.clamp(value, ConditionConfig.MinStat, ConditionConfig.MaxStat))
end

local function lerp(a: number, b: number, alpha: number): number
	return a + (b - a) * math.clamp(alpha, 0, 1)
end

local function inverseLerp(a: number, b: number, value: number): number
	if a == b then
		return 0
	end
	return math.clamp((value - a) / (b - a), 0, 1)
end

local function approach(current: number, target: number, maxDelta: number): number
	if maxDelta <= 0 then
		return current
	end
	if current < target then
		return math.min(current + maxDelta, target)
	elseif current > target then
		return math.max(current - maxDelta, target)
	end
	return target
end

local function formatClock24h(clockSecondsInDay: number): string
	local wrapped = math.floor(clockSecondsInDay) % TimeConfig.SecondsPerDay
	if wrapped < 0 then
		wrapped += TimeConfig.SecondsPerDay
	end
	local hours = math.floor(wrapped / TimeConfig.SecondsPerHour)
	local minutes = math.floor((wrapped % TimeConfig.SecondsPerHour) / TimeConfig.SecondsPerMinute)
	return string.format("%02d:%02d", hours, minutes)
end

local MathUtil = table.freeze({
	round2 = round2,
	round3 = round3,
	roundInt = roundInt,
	clamp = clamp,
	clampAttribute = clampAttribute,
	clampCondition = clampCondition,
	lerp = lerp,
	inverseLerp = inverseLerp,
	approach = approach,
	formatClock24h = formatClock24h,
})

return MathUtil
