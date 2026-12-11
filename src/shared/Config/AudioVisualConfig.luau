--!strict

-- Konfigurasi terpusat Audio & Visual Polish (Milestone 8.3).
-- Seluruh 21 `soundId` telah diisi dengan ID audio Roblox Creator Store (`rbxassetid://...`).
-- `fallbackSoundId` lokal bawaan engine (`rbxasset://sounds/...`) tetap dipertahankan oleh
-- `FeedbackController` sebagai pengaman apabila terjadi kegagalan muat aset di PC maupun Mobile.

export type SoundCategory = "Race" | "Training" | "ATDC" | "UI"

export type SoundCueId =
	"RaceOnYourMarks"
	| "RaceSet"
	| "RaceStartGun"
	| "RacePerfectStart"
	| "RaceFalseStart"
	| "RaceSlingshotSurge"
	| "RaceOverStride"
	| "RaceTieUpWarning"
	| "RaceTieUpPulse"
	| "RaceTieUpRecovered"
	| "RaceChestLean"
	| "RaceFinishLine"
	| "RaceNewPersonalBest"
	| "TrainingPerfect"
	| "TrainingGood"
	| "TrainingMiss"
	| "TrainingComplete"
	| "CashTransaction"
	| "FoodConsume"
	| "RecoveryComplete"
	| "ModeSwitch"

export type FallbackNoteSpec = {
	delaySec: number,
	playbackSpeed: number,
	volumeScale: number?,
}

export type SoundCueConfig = {
	soundId: string,
	fallbackSoundId: string,
	volume: number,
	playbackSpeed: number,
	fallbackVolume: number?,
	fallbackPlaybackSpeed: number?,
	timePosition: number?,
	maxDurationSec: number?,
	cooldownSec: number,
	category: SoundCategory,
	fallbackNotes: { FallbackNoteSpec }?,
	description: string,
}

local SOUND_UI_TONE = "rbxasset://sounds/volume_slider.ogg"
local SOUND_IMPACT_CRACK = "rbxasset://sounds/impact_explosion_03.mp3"
local SOUND_WHOOSH = "rbxasset://sounds/action_jump.mp3"
local SOUND_SWISH = "rbxasset://sounds/action_get_up.mp3"
local SOUND_THUMP = "rbxasset://sounds/action_jump_land.mp3"
local SOUND_SPLASH = "rbxasset://sounds/impact_water.mp3"

local CategoryVolumes: { [SoundCategory]: number } = table.freeze({
	Race = 1.00,
	Training = 0.85,
	ATDC = 0.85,
	UI = 0.60,
})

local Cues: { [SoundCueId]: SoundCueConfig } = table.freeze({
	-- =========================================================================
	-- Audio Inti Lomba (100m & 400m)
	-- =========================================================================
	RaceOnYourMarks = table.freeze({
		soundId = "rbxassetid://117751546358455",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.55,
		playbackSpeed = 1.00,
		fallbackVolume = 0.50,
		fallbackPlaybackSpeed = 0.82,
		maxDurationSec = 0.60,
		cooldownSec = 0.25,
		category = "Race" :: SoundCategory,
		description = "Nada aba-aba rendah 'On Your Marks'",
	}),
	RaceSet = table.freeze({
		soundId = "rbxassetid://140006631574809",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.62,
		playbackSpeed = 1.00,
		fallbackVolume = 0.58,
		fallbackPlaybackSpeed = 1.12,
		maxDurationSec = 0.60,
		cooldownSec = 0.25,
		category = "Race" :: SoundCategory,
		description = "Nada aba-aba tegang 'Set'",
	}),
	RaceStartGun = table.freeze({
		soundId = "rbxassetid://92967624763578",
		fallbackSoundId = SOUND_IMPACT_CRACK,
		volume = 0.80,
		playbackSpeed = 1.00,
		fallbackVolume = 0.72,
		fallbackPlaybackSpeed = 2.15,
		timePosition = 0.00,
		maxDurationSec = 0.48,
		cooldownSec = 0.30,
		category = "Race" :: SoundCategory,
		description = "Suara Pistol Start ('Bang!')",
	}),
	RacePerfectStart = table.freeze({
		soundId = "rbxassetid://77835690438913",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.65,
		playbackSpeed = 1.00,
		fallbackVolume = 0.55,
		fallbackPlaybackSpeed = 1.35,
		maxDurationSec = 0.65,
		cooldownSec = 0.20,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.28, volumeScale = 0.90 }),
			table.freeze({ delaySec = 0.07, playbackSpeed = 1.62, volumeScale = 1.00 }),
		}),
		description = "Efek bunyi Perfect Start",
	}),
	RaceFalseStart = table.freeze({
		soundId = "rbxassetid://80691048332613",
		fallbackSoundId = SOUND_THUMP,
		volume = 0.68,
		playbackSpeed = 1.00,
		fallbackVolume = 0.62,
		fallbackPlaybackSpeed = 0.55,
		maxDurationSec = 0.55,
		cooldownSec = 0.20,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 0.58, volumeScale = 1.00 }),
			table.freeze({ delaySec = 0.12, playbackSpeed = 0.48, volumeScale = 0.92 }),
		}),
		description = "Buzzer singkat peringatan False Start",
	}),
	RaceSlingshotSurge = table.freeze({
		soundId = "rbxassetid://76622214215460",
		fallbackSoundId = SOUND_WHOOSH,
		volume = 0.68,
		playbackSpeed = 1.00,
		fallbackVolume = 0.62,
		fallbackPlaybackSpeed = 0.92,
		maxDurationSec = 0.75,
		cooldownSec = 0.20,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 0.88, volumeScale = 1.00 }),
			table.freeze({ delaySec = 0.06, playbackSpeed = 1.35, volumeScale = 0.70 }),
		}),
		description = "Whoosh akselerasi SlingshotSurge",
	}),
	RaceOverStride = table.freeze({
		soundId = "rbxassetid://9113480915",
		fallbackSoundId = SOUND_THUMP,
		volume = 0.48,
		playbackSpeed = 1.00,
		fallbackVolume = 0.45,
		fallbackPlaybackSpeed = 0.72,
		maxDurationSec = 0.40,
		cooldownSec = 0.25,
		category = "Race" :: SoundCategory,
		description = "Peringatan ringan Over-Stride",
	}),
	RaceTieUpWarning = table.freeze({
		soundId = "rbxassetid://139481207162657",
		fallbackSoundId = SOUND_THUMP,
		volume = 0.65,
		playbackSpeed = 1.00,
		fallbackVolume = 0.62,
		fallbackPlaybackSpeed = 0.52,
		maxDurationSec = 0.65,
		cooldownSec = 0.30,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 0.52, volumeScale = 1.00 }),
			table.freeze({ delaySec = 0.16, playbackSpeed = 0.46, volumeScale = 0.85 }),
		}),
		description = "Peringatan detak/alarm rendah saat masuk Tie-Up",
	}),
	RaceTieUpPulse = table.freeze({
		soundId = "rbxassetid://135454814111440",
		fallbackSoundId = SOUND_THUMP,
		volume = 0.42,
		playbackSpeed = 1.00,
		fallbackVolume = 0.38,
		fallbackPlaybackSpeed = 0.50,
		maxDurationSec = 0.35,
		cooldownSec = 0.45,
		category = "Race" :: SoundCategory,
		description = "Denyut detak rendah berulang selama status Tie-Up aktif",
	}),
	RaceTieUpRecovered = table.freeze({
		soundId = "rbxassetid://99904459320636",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.55,
		playbackSpeed = 1.00,
		fallbackVolume = 0.48,
		fallbackPlaybackSpeed = 1.25,
		maxDurationSec = 0.55,
		cooldownSec = 0.25,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.10, volumeScale = 0.85 }),
			table.freeze({ delaySec = 0.08, playbackSpeed = 1.42, volumeScale = 1.00 }),
		}),
		description = "Nada lega saat LacticStrain pulih (< 65)",
	}),
	RaceChestLean = table.freeze({
		soundId = "rbxassetid://88695510842337",
		fallbackSoundId = SOUND_SWISH,
		volume = 0.60,
		playbackSpeed = 1.00,
		fallbackVolume = 0.58,
		fallbackPlaybackSpeed = 1.45,
		maxDurationSec = 0.45,
		cooldownSec = 0.20,
		category = "Race" :: SoundCategory,
		description = "Efek dorongan dada Chest Lean menjelang garis finis",
	}),
	RaceFinishLine = table.freeze({
		soundId = "rbxassetid://74371385518278",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.72,
		playbackSpeed = 1.00,
		fallbackVolume = 0.60,
		fallbackPlaybackSpeed = 1.40,
		maxDurationSec = 1.20,
		cooldownSec = 0.40,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.20, volumeScale = 0.90 }),
			table.freeze({ delaySec = 0.08, playbackSpeed = 1.50, volumeScale = 1.00 }),
			table.freeze({ delaySec = 0.16, playbackSpeed = 1.80, volumeScale = 1.00 }),
		}),
		description = "Bel / sorakan ringan saat pelari lokal melintasi garis finis",
	}),
	RaceNewPersonalBest = table.freeze({
		soundId = "rbxassetid://120111045036748",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.75,
		playbackSpeed = 1.00,
		fallbackVolume = 0.62,
		fallbackPlaybackSpeed = 1.50,
		maxDurationSec = 1.50,
		cooldownSec = 0.50,
		category = "Race" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.25, volumeScale = 0.85 }),
			table.freeze({ delaySec = 0.09, playbackSpeed = 1.50, volumeScale = 0.92 }),
			table.freeze({ delaySec = 0.18, playbackSpeed = 1.78, volumeScale = 0.96 }),
			table.freeze({ delaySec = 0.28, playbackSpeed = 2.00, volumeScale = 1.00 }),
		}),
		description = "Fanfare ringan rekor pribadi NEW PERSONAL BEST!",
	}),

	-- =========================================================================
	-- Audio Inti Latihan (5 Core Mini-Games)
	-- =========================================================================
	TrainingPerfect = table.freeze({
		soundId = "rbxassetid://103053529094348",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.55,
		playbackSpeed = 1.00,
		fallbackVolume = 0.48,
		fallbackPlaybackSpeed = 1.52,
		maxDurationSec = 0.35,
		cooldownSec = 0.05,
		category = "Training" :: SoundCategory,
		description = "Ketukan Perfect / Excellent pada 5 Core Mini-Games",
	}),
	TrainingGood = table.freeze({
		soundId = "rbxassetid://9113316991",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.48,
		playbackSpeed = 1.00,
		fallbackVolume = 0.42,
		fallbackPlaybackSpeed = 1.15,
		maxDurationSec = 0.35,
		cooldownSec = 0.05,
		category = "Training" :: SoundCategory,
		description = "Ketukan Good / Hit pada 5 Core Mini-Games",
	}),
	TrainingMiss = table.freeze({
		soundId = "rbxassetid://131676557250221",
		fallbackSoundId = SOUND_THUMP,
		volume = 0.50,
		playbackSpeed = 1.00,
		fallbackVolume = 0.45,
		fallbackPlaybackSpeed = 0.65,
		maxDurationSec = 0.35,
		cooldownSec = 0.06,
		category = "Training" :: SoundCategory,
		description = "Ketukan Miss / Slip / Salah Arah pada 5 Core Mini-Games",
	}),
	TrainingComplete = table.freeze({
		soundId = "rbxassetid://76947328391909",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.62,
		playbackSpeed = 1.00,
		fallbackVolume = 0.52,
		fallbackPlaybackSpeed = 1.35,
		maxDurationSec = 0.90,
		cooldownSec = 0.30,
		category = "Training" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.18, volumeScale = 0.88 }),
			table.freeze({ delaySec = 0.09, playbackSpeed = 1.48, volumeScale = 1.00 }),
		}),
		description = "Suara selesai sesi latihan interaktif",
	}),

	-- =========================================================================
	-- Audio Inti ATDC (Transaksi Cash, Konsumsi, Pemulihan)
	-- =========================================================================
	CashTransaction = table.freeze({
		soundId = "rbxassetid://124023987522914",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.60,
		playbackSpeed = 1.00,
		fallbackVolume = 0.50,
		fallbackPlaybackSpeed = 1.65,
		maxDurationSec = 0.70,
		cooldownSec = 0.15,
		category = "ATDC" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.48, volumeScale = 0.90 }),
			table.freeze({ delaySec = 0.075, playbackSpeed = 1.92, volumeScale = 1.00 }),
		}),
		description = "Suara transaksi Cash (FoodCourt pembelian & hadiah lomba)",
	}),
	FoodConsume = table.freeze({
		soundId = "rbxassetid://81648350006605",
		fallbackSoundId = SOUND_SPLASH,
		volume = 0.46,
		playbackSpeed = 1.00,
		fallbackVolume = 0.38,
		fallbackPlaybackSpeed = 1.40,
		maxDurationSec = 0.35,
		cooldownSec = 0.18,
		category = "ATDC" :: SoundCategory,
		description = "Suara konsumsi makanan/minuman dari Inventory",
	}),
	RecoveryComplete = table.freeze({
		soundId = "rbxassetid://116368587548012",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.60,
		playbackSpeed = 1.00,
		fallbackVolume = 0.52,
		fallbackPlaybackSpeed = 1.20,
		maxDurationSec = 0.90,
		cooldownSec = 0.25,
		category = "ATDC" :: SoundCategory,
		fallbackNotes = table.freeze({
			table.freeze({ delaySec = 0.00, playbackSpeed = 1.04, volumeScale = 0.85 }),
			table.freeze({ delaySec = 0.09, playbackSpeed = 1.30, volumeScale = 0.94 }),
			table.freeze({ delaySec = 0.18, playbackSpeed = 1.56, volumeScale = 1.00 }),
		}),
		description = "Suara selesai pemulihan (DormRest / GymRecovery / MedicalZone)",
	}),
	ModeSwitch = table.freeze({
		soundId = "rbxassetid://17582213219",
		fallbackSoundId = SOUND_UI_TONE,
		volume = 0.30,
		playbackSpeed = 1.00,
		fallbackVolume = 0.24,
		fallbackPlaybackSpeed = 1.02,
		maxDurationSec = 0.20,
		cooldownSec = 0.08,
		category = "UI" :: SoundCategory,
		description = "Klik halus saat mengganti mode Slow / Run / Sprint",
	}),
})

local Visuals = table.freeze({
	Slingshot = table.freeze({
		FovBoostDeg = 7.0,
		FovTweenInSec = 0.22,
		FovTweenOutSec = 0.42,
		ShimmerSpeed = 2.4,
		SpeedLinesMinTransparency = 0.62,
		TrailLifetimeSec = 0.24,
		TrailWidthStuds = 1.8,
	}),
	TieUp = table.freeze({
		VignetteMinTransparency = 0.54,
		VignetteMaxTransparency = 0.84,
		PulseSpeedRad = 11.0,
		AudioPulseIntervalSec = 0.90,
		BannerText = "TIED UP! Turun ke SLOW",
	}),
	FinishLine = table.freeze({
		FlashPeakTransparency = 0.72,
		FlashDurationSec = 0.42,
		ParticleBurstCount = 18,
		TapeSnapDurationSec = 0.45,
		TapeHeightStuds = 3.2,
		TapeThicknessStuds = 0.38,
	}),
})

local AudioVisualConfig = table.freeze({
	MasterVolume = 0.85,
	MaxConcurrentSounds = 10,
	DefaultMaxDurationSec = 3.5,
	SoundGroupName = "ProAthleteSFX",
	CategoryVolumes = CategoryVolumes,
	Cues = Cues,
	Visuals = Visuals,
})

return AudioVisualConfig