# Data Model & Storage Specification — Pro Athlete Life

**Versi:** 1.0 (MVP Fase 1 — Luau `--!strict` & `DataStoreService`)  
**Scope:** Skema profil persisten pemain, tabel konfigurasi statis, struktur runtime server, serta kebijakan penyimpanan & migrasi `DataStore`.

---

## 1. Definisi Tipe Persisten Luau (`PlayerProfile`)

File target implementasi: `src/shared/Types/PlayerProfileTypes.luau`.

```luau
--!strict

export type MainAttributeId = "Strength" | "Speed" | "Stamina" | "Agility" | "Coordination"
export type RunningAttributeId = "SprintTechnique" | "EnduranceRunning" | "RunningEfficiency"
export type CareerStage = "Amateur" | "Academy" | "SemiPro" | "Pro" | "Superstar" | "Legend"
export type ConditionTier = "SangatBaik" | "CukupBaik" | "Lelah" | "SangatLelah" | "Cedera"
export type TransactionKind = "Income" | "Expense"

export type ActiveInjuryData = {
	injuryId: string,        -- contoh: "HamstringStrain"
	severity: number,        -- 1..3
	remainingSec: number,    -- sisa durasi perawatan aktif MedicalFree di klinik (default 30s; tidak berkurang pasif)
}

export type TransactionEntry = {
	timestamp: number,       -- os.time()
	kind: TransactionKind,
	amount: number,          -- integer positif
	balanceAfter: number,    -- saldo Cash setelah transaksi
	reason: string,          -- contoh: "Match_100m_1st", "Training_Speed", "Food_IsotonicDrink"
}

export type PlayerProfile = {
	schemaVersion: number,   -- MVP Fase 1 = 1

	meta: {
		createdAt: number,
		lastLoginAt: number,
		totalPlayTimeSec: number,
		sessionLockId: string?,   -- jobId / GUID aktif untuk mencegah tabrakan lintas server
		sessionLockTime: number?, -- timestamp terakhir heartbeat lock
	},

	clock: {
		clockSecondsInDay: number,  -- 0..86399 (default mulai jam 07:00 = 25200)
		careerDaysElapsed: number,  -- bertambah 1 tiap rollover 24 jam karakter
	},

	career: {
		stage: CareerStage,         -- default: "Amateur"
		overallRating: number,      -- integer 1..100
		characterAgeYears: number,  -- default: 16.0 (hook Fase 2)
		activeSports: { string },   -- MVP: { "Athletics_Running" }
	},

	attributes: {
		Strength: number,           -- 1.00..100.00 (awal: 10.00)
		Speed: number,              -- 1.00..100.00 (awal: 10.00)
		Stamina: number,            -- 1.00..100.00 (awal: 10.00)
		Agility: number,            -- 1.00..100.00 (awal: 10.00)
		Coordination: number,       -- 1.00..100.00 (awal: 10.00)
	},

	sportAttributes: {
		Athletics_Running: {
			SprintTechnique: number,    -- 1.00..100.00 (awal: 5.00)
			EnduranceRunning: number,   -- 1.00..100.00 (awal: 5.00)
			RunningEfficiency: number,  -- 1.00..100.00 (awal: 5.00)
		},
		-- Slot terbuka untuk cabang olahraga Fase 2+ (misal Football, Basketball)
	},

	condition: {
		energy: number,             -- 0..100 (awal: 100)
		fatigue: number,            -- 0..100 (awal: 0)
		fitness: number,            -- 0..100 (awal: 50)
		hunger: number,             -- 0..100 (awal: 100)
		injuryRisk: number,         -- 0..100 (awal: 0)
		activeInjury: ActiveInjuryData?,
	},

	trainingTracker: {
		lastResetDay: number,       -- diselaraskan dengan clock.careerDaysElapsed
		dailyStreakByAttr: { [MainAttributeId]: number }, -- untuk DiminishingFactor
	},

	wallet: {
		cash: number,               -- integer >= 0 (StartingCash = 500)
	},

	inventory: {
		-- Unlimited stackable dictionary (makanan & minuman saja pada MVP, tanpa kedaluwarsa)
		consumables: { [string]: number }, -- contoh: { MineralWater = 2, AthleteMealBox = 1 }
	},

	statsSummary: {
		racesCompleted100m: number,
		racesCompleted400m: number,
		wins100m: number,
		wins400m: number,
		personalBest100mSec: number?, -- nil jika belum pernah finis
		personalBest400mSec: number?, -- nil jika belum pernah finis
		totalTrainingSessions: number,
	},

	transactionLog: { TransactionEntry }, -- ring buffer maksimal 50 entri terbaru

	phase2Hooks: {
		-- Tersimpan sejak v1 agar migrasi Discipline Rating & Retirement di Fase 2 mulus
		disciplineMetrics: {
			trainingConsistencyDays: number,
			sleepSessionsCount: number,
			recoverySessionsCount: number,
		},
		isRetired: boolean,         -- selalu false pada MVP Fase 1
	},
}
```

---

## 2. Skema Tabel Konfigurasi Statis (`src/shared/Config/`)

Seluruh parameter keseimbangan disimpan terpisah sebagai `ModuleScript` *read-only* agar dapat dituning tanpa mengubah kode sistem:

### 2.1 `TimeConfig.luau`
- `CharacterSecondsPerRealSecond = 48` (`24 jam karakter = 30 menit nyata`)
- `SecondsPerDay = 86400`
- `DefaultStartClockSec = 25200` (`07:00`)
- `DormRestAdvanceSec = 21600` (`+6 jam karakter`)

### 2.2 `AttributeConfig.luau`
- `MinValue = 1.00`, `MaxValue = 100.00`
- `DefaultMainValue = 10.00`, `DefaultSportValue = 5.00`
- `PotentialBase = 0.85`, `PotentialScale = 0.45` (`0.85x` s.d. `1.30x`)
- `AlignmentWeights`:
  - `SprintTechnique = { Speed = 0.50, Strength = 0.30, Coordination = 0.20 }`
  - `EnduranceRunning = { Stamina = 0.60, Coordination = 0.20, Strength = 0.20 }`
  - `RunningEfficiency = { Coordination = 0.45, Agility = 0.35, Stamina = 0.20 }`
- `CareerStageThresholds`: `Amateur (1)`, `Academy (20)`, `SemiPro (40)`, `Pro (60)`, `Superstar (80)`, `Legend (95)`.

### 2.3 `ConditionConfig.luau`
- `EnergyDecayPerRealMin = 1.5`, `HungerDecayPerRealMin = 2.0`
- `LowHungerThreshold = 25`, `LowHungerTrainingMod = 0.92`
- `Tiers`: `SangatBaik`, `CukupBaik`, `Lelah`, `SangatLelah`, `Cedera` (ambang & pengali persis sesuai `SRS.md §3`).
- `RecoveryActions`:
  - `DormRest`: `{ durationSec = 12, costCash = 0, energyDelta = 35, fatigueDelta = -30, clockAdvanceSec = 21600, cooldownSec = 60, energyBelowThreshold = 95, fatigueAboveThreshold = 5 }`
  - `GymRecovery`: `{ durationSec = 15, costCash = 0, fatigueDelta = -20, injuryRiskDelta = -15, fitnessDelta = 0.5, cooldownSec = 45, fatigueAboveThreshold = 5, requiresInjuryRiskAboveZero = true }`
  - `MedicalPaid`: `{ durationSec = 2, costCash = 60, clearInjury = true, resetInjuryRisk = true, fatigueDelta = -15, cooldownSec = 0 }`
  - `MedicalFree`: `{ durationSec = 30, costCash = 0, clearInjury = true, resetInjuryRisk = true, cooldownSec = 0 }`

### 2.4 `TrainingConfig.luau`
- `SessionFeeCash = 25`, `EnergyCost = 12`, `FatigueCost = 10`, `FitnessGain = 0.5`
- `BaseGain = 0.35`
- `DiminishingMultipliers = { [0] = 1.00, [1] = 0.80, [2] = 0.60, [3] = 0.40 }`
- `PerformanceTiers`: `Poor (0..299, 0.50)`, `Average (300..549, 0.85)`, `Good (550..749, 1.00)`, `Excellent (750..899, 1.20)`, `Perfect (900..1000, 1.40)`
- **Validasi Telemetri Anti-Cheat:** `TelemetryInputMargin = 6`, `TelemetryHitMissMargin = 2`, `TelemetryDurationGraceSec = 2.0` (toleransi jeda dialog batal; `activeDurationSec >= minActiveDurationSec` dan `<= elapsed + 2.0s`).
- `Drills` (mendukung properti `category: "Core" | "Alternative" | "Special"` serta `telemetryBounds: { minInputsForAnyScore = 1, maxInputsPerSec, maxScorePerHitCap, minActiveDurationSec = 15 }` — MVP mengaktifkan 5 *Core Drills*: `PowerSledDrive` `[5/s, 300]`, `Flying30mGates` `[4/s, 290]`, `PacedTempoShuttle` `[16/s, 250]`, `LateralConeWeave` `[8/s, 65]`, `DualSyncRings` `[10/s, 50]`).

### 2.5 `RunningMatchConfig.luau`
- `TickRateHz = 20` (`dt = 0.05`), `StudsPerMeter = 3.5`, `MaxLanes = 8`, `LobbyWaitSec = 10`
- `Events`:
  - `"100m"`: `{ distanceMeters = 100, hasCurves = false, energyCost = 14, fatigueCost = 12, fitnessGain = 0.6, baseInjuryRisk = 4, tieUpInjuryRisk = 12, xpWeights = { SprintTechnique = 0.60, RunningEfficiency = 0.25, EnduranceRunning = 0.15 } }`
  - `"400m"`: `{ distanceMeters = 400, hasCurves = true, energyCost = 24, fatigueCost = 22, fitnessGain = 1.2, baseInjuryRisk = 8, tieUpInjuryRisk = 18, xpWeights = { EnduranceRunning = 0.50, RunningEfficiency = 0.30, SprintTechnique = 0.20 } }` *(pengecekan tikungan aktual memakai `TrackSplineUtil.IsGeometricallyOnCurve` per jalur dengan 100m terakhir lurus di Home Straight)*
- `ModeParams`: seluruh konstanta `Slow`, `Run`, `Sprint` (termasuk `curveEfficiencyBonusScale` & `zeroStaminaEfficiencyBonusScale` untuk `RunningEfficiency`), `Coupling` (`SlingshotSurge`: `>= 85`, `slingshotDurationSec = 2.0`, `slingshotAccelMult = 1.25`, `slingshotStaminaDrainMult = 0.65`, `slingshotCooldownSec = 4.0`, `slingshotMomentumCost = 15`; `OverStride`: `< 50`, `2.4s`, `0.45x` accel, `1.75x` stamina, `2.20x` laktat; `TieUp`: `>= 100`, pulih `< 65`), `StartReaction`, dan `ChestLean` sesuai `SRS.md §5`.
- `BotConfig`: `DecisionRateHz = 4`, `StatJitterRange = { -0.06, 0.06 }`, bobot 3 arketipe (`ExplosiveStarter`, `RhythmCruiser`, `KickFinisher`).

### 2.6 `EconomyConfig.luau` & `FoodCatalog.luau`
- `EconomyConfig`:
  - `StartingCash = 500`
  - `AmateurHeatEntryFee = 0`
  - `MaxTransactionLogEntries = 50`
  - `MatchRewards["100m"] = { [1] = 160, [2] = 120, [3] = 90, Participation = 60 }`
  - `MatchRewards["400m"] = { [1] = 225, [2] = 170, [3] = 130, Participation = 85 }`
- `FoodCatalog`:
  - `MineralWater`: `{ displayName = "Mineral Water", price = 15, energy = 10, hunger = 5, fatigue = 0 }`
  - `IsotonicDrink`: `{ displayName = "Isotonic Drink", price = 35, energy = 25, hunger = 10, fatigue = -5 }`
  - `AthleteMealBox`: `{ displayName = "Athlete Meal Box", price = 45, energy = 15, hunger = 45, fatigue = 0 }`
  - `HighProteinPlate`: `{ displayName = "High Protein Plate", price = 75, energy = 30, hunger = 65, fatigue = -5 }`

---

## 3. Tipe Runtime Memori Server (Non-Persisten)

File target: `src/shared/Types/RunningMatchTypes.luau`.

```luau
--!strict

export type RunMode = "Idle" | "Slow" | "Run" | "Sprint"
export type BotArchetype = "ExplosiveStarter" | "RhythmCruiser" | "KickFinisher"
export type EventType = "100m" | "400m"

export type RunnerRuntimeState = {
	lane: number,
	isBot: boolean,
	userId: number?,         -- nil untuk Bot
	displayName: string,
	archetype: BotArchetype?, -- nil untuk pemain manusia
	distanceMeters: number,
	currentSpeed: number,
	currentMode: RunMode,
	raceStamina: number,
	strideMomentum: number,
	lacticStrain: number,
	isTiedUp: boolean,
	didTieUp: boolean,
	slingshotTimer: number,
	overStrideTimer: number,
	leanStumbleTimer: number,
	falseStartLockTimer: number,
	hasReactedStart: boolean,
	hasLeaned: boolean,
	finishTimeSec: number?,
}

export type MatchLobbyState = {
	lobbyId: string,
	eventType: EventType,
	phase: "Waiting" | "Prepared" | "Marks" | "Set" | "Running" | "Finished",
	humanUserIds: { number },
	runners: { [number]: RunnerRuntimeState }, -- key = lane (1..8)
	gunFiredTimestamp: number?,
	elapsedRaceSec: number,
}

export type TrainingSessionToken = {
	sessionId: string,
	userId: number,
	attributeId: string,
	drillId: string,
	startedAt: number,
	minDurationSec: number,
	maxDurationSec: number,
}
```

---

## 4. Kebijakan Penyimpanan `DataStoreService` & Anggaran Ukuran

1. **Nama Store & Kunci:** `DataStoreService:GetDataStore("ProAthleteLife_PlayerProfiles_v1")`, kunci per pemain `"Player_" .. tostring(player.UserId)`.
2. **Session Locking:**
   - Saat *load* lewat `UpdateAsync`, server mengecek `meta.sessionLockId`. Jika terkunci oleh server lain dan `os.time() - sessionLockTime < 300`, lakukan *retry* dengan *exponential backoff* (maks 3x) sebelum menolak join secara aman agar mencegah duplikasi *item/Cash*.
   - Saat *player leaving*, server menyimpan profil final dan menghapus `meta.sessionLockId = nil`.
3. **Auto-Save & `BindToClose`:**
   - *Auto-save* periodik setiap `120 detik` (dibuat menyebar/*staggered* per pemain agar tidak menyentuh limit *throttling* Roblox DataStore).
   - `game:BindToClose()` menyimpan seluruh profil aktif secara paralel menggunakan `task.spawn` dengan batas tunggu aman `< 25 detik`.
4. **Strategi Migrasi `schemaVersion`:**
   - Setiap pemuatan profil melewati fungsi `MigrateProfile(rawData)` yang memeriksa `schemaVersion`. Perubahan struktur di Fase 2 (misal menambah `sportAttributes.Football` atau mengaktifkan `disciplineMetrics`) menambahkan field baru tanpa menghapus progres lama.
5. **Anggaran Ukuran JSON:**
   - Karena `inventory.consumables` berbentuk *stackable map* dan `transactionLog` dibatasi `50` entri (*ring buffer*), ukuran profil JSON rata-rata hanya **`~3 – 8 KB`** (jauh di bawah batas maksimum `4 MB` per kunci DataStore Roblox), memastikan proses *load/save* cepat dan hemat kuota.
