--!strict

local TimeConfig = table.freeze({
	CharacterSecondsPerRealSecond = 48, -- 24 jam karakter = 30 menit real-time
	SecondsPerDay = 86400,
	SecondsPerHour = 3600,
	SecondsPerMinute = 60,
	DefaultStartClockSec = 25200, -- 07:00
	DormRestAdvanceSec = 21600, -- +6 jam karakter
	DefaultCharacterAgeYears = 16.0,
})

return TimeConfig
