# Software Requirements Specification (SRS) — Pro Athlete Life

**Versi:** 1.0 (MVP Fase 1 — Spesifikasi Fungsional & Matematis Terukur)  
**Target Implementasi:** Roblox Studio + Rojo + Luau (`--!strict`)  
**Prinsip Wajib:** 100% *Server-Authoritative* untuk seluruh data progres, kondisi, ekonomi, dan fisika lomba.

---

## 1. Spesifikasi Modul Waktu Karakter (`FR-TIME`)

- **`FR-TIME-01` (Jam Individual Terpisah):** Server menyimpan `clockSecondsInDay` (`0` s.d. `86399`) dan `careerDaysElapsed` secara individual per pemain. `CharacterClock` tidak boleh mengambil atau menyinkronkan jam dunia nyata (`os.date`).
- **`FR-TIME-02` (Laju Waktu):** Ketika status pemain adalah `EverydayATDC`, server memajukan waktu karakter dengan rasio:
  - `DeltaCharacterSeconds = DeltaRealSeconds * 48` (ekivalen `24 jam karakter = 30 menit real-time`).
  - Saat `clockSecondsInDay >= 86400`, lakukan *rollover*: `clockSecondsInDay -= 86400`, `careerDaysElapsed += 1`, dan reset penghitung *diminishing returns* latihan harian pemain.
- **`FR-TIME-03` (Aturan Jeda Otomatis):** `CharacterClock` WAJIB berhenti (*pause*) ketika:
  1. Pemain *offline* (tidak ada progres waktu saat keluar server).
  2. Status pemain adalah `InTrainingMiniGame` atau `InRunningMatch` atau `InMatchLobby`.
- **`FR-TIME-04` (Loncatan Waktu Istirahat):** Interaksi `Dorm Rest / Sleep` yang selesai memajukan `clockSecondsInDay` sebesar `+21600 detik` (`6 jam karakter`), memicu *rollover* hari bila melewati `86400`.
- **`FR-TIME-05` (Hook Penuaan Fase 2):** Nilai `characterAgeYears` disimpan mulai `16.0` (belum memicu penuaan/pensiun otomatis di MVP Fase 1, namun `careerDaysElapsed` wajib tetap bertambah akurat).

---

## 2. Spesifikasi Modul Atribut & `AthleticPotential` (`FR-ATTR`)

- **`FR-ATTR-01` (Batas & Nilai Awal):**
  - 5 Atribut Utama (`Strength`, `Speed`, `Stamina`, `Agility`, `Coordination`): `min = 1.00`, `max = 100.00`, nilai awal profil baru = `10.00`.
  - 3 Atribut Khusus Lari (`SprintTechnique`, `EnduranceRunning`, `RunningEfficiency`): `min = 1.00`, `max = 100.00`, nilai awal profil baru = `5.00`.
  - Seluruh nilai disimpan sebagai *number* dan dibulatkan 2 angka desimal saat persistensi/UI.
- **`FR-ATTR-02` (Rumus `AthleticPotential`):**
  - Keselarasan atribut utama `A` (rentang `1–100`) untuk masing-masing atribut khusus lari:
    - `A_SprintTechnique = 0.50 * Speed + 0.30 * Strength + 0.20 * Coordination`
    - `A_EnduranceRunning = 0.60 * Stamina + 0.20 * Coordination + 0.20 * Strength`
    - `A_RunningEfficiency = 0.45 * Coordination + 0.35 * Agility + 0.20 * Stamina`
  - Pengali efisiensi:
    - `PotentialMultiplier(A) = 0.85 + 0.45 * (A / 100)` *(rentang `0.85x` s.d. `1.30x`, tanpa hard cap)*
- **`FR-ATTR-03` (Progres Atribut Khusus Lari Pasca-Lomba MVP):**
  - Setiap lomba yang selesai menghasilkan dasar XP olahraga `BaseSportGain`:
    - 100m Sprint: `BaseSportGain = 0.30 + PlacementBonus` (`1st: +0.20`, `2nd: +0.14`, `3rd: +0.09`, `4th–8th: +0.00`).
    - 400m Satu Putaran: `BaseSportGain = 0.42 + PlacementBonus` (`1st: +0.28`, `2nd: +0.20`, `3rd: +0.12`, `4th–8th: +0.00`).
  - Distribusi ke 3 atribut lari:
    - **100m:** `SprintTechnique += BaseSportGain * 0.60 * PotentialMultiplier`, `RunningEfficiency += BaseSportGain * 0.25 * PotentialMultiplier`, `EnduranceRunning += BaseSportGain * 0.15 * PotentialMultiplier`.
    - **400m:** `EnduranceRunning += BaseSportGain * 0.50 * PotentialMultiplier`, `RunningEfficiency += BaseSportGain * 0.30 * PotentialMultiplier`, `SprintTechnique += BaseSportGain * 0.20 * PotentialMultiplier`.
- **`FR-ATTR-04` (`OverallRating` & Jenjang Karier):**
  - `MainAvg = (Strength + Speed + Stamina + Agility + Coordination) / 5`
  - `SportAvg = (SprintTechnique + EnduranceRunning + RunningEfficiency) / 3`
  - `OverallRating = math.clamp(math.floor(0.65 * MainAvg + 0.35 * SportAvg + 0.5), 1, 100)`
  - Pemetaan `CareerStage`: `1–19 = Amateur`, `20–39 = Academy`, `40–59 = SemiPro`, `60–79 = Pro`, `80–94 = Superstar`, `95–100 = Legend`.

---

## 3. Spesifikasi Modul Kondisi Fisik & Pemulihan (`FR-COND`)

- **`FR-COND-01` (Decay Pasif ATDC):** Saat pemain berada di status `EverydayATDC`, server menurunkan kebutuhan secara periodik (tiap `5 detik` tick):
  - `Energy = math.clamp(Energy - (1.5 / 60) * dt, 0, 100)`
  - `Hunger = math.clamp(Hunger - (2.0 / 60) * dt, 0, 100)`
  - Decay berhenti sementara saat pemain sedang di dalam sesi latihan atau lomba.
- **`FR-COND-02` (Evaluasi 5 `ConditionTier`):**
  Evaluasi berurutan dari prioritas tertinggi:
  1. Jika `ActiveInjury ~= nil` → **`Cedera`** (`ConditionMod = 0.00`, kunci latihan intensitas tinggi & lomba).
  2. Jika `Energy < 25` atau `Fatigue > 75` → **`SangatLelah`** (`ConditionMod = 0.78`, `StartRaceStaminaRatio = 0.70`, `LacticRateMult = 1.50`, `BaseInjuryProb = 0.18`).
  3. Jika `Energy < 50` atau `Fatigue > 50` → **`Lelah`** (`ConditionMod = 0.90`, `StartRaceStaminaRatio = 0.85`, `LacticRateMult = 1.20`, `BaseInjuryProb = 0.06`).
  4. Jika `Energy >= 75` dan `Fatigue <= 25` → **`SangatBaik`** (`ConditionMod = 1.05`, `StartRaceStaminaRatio = 1.00`, `LacticRateMult = 0.95`, `BaseInjuryProb = 0.005`).
  5. Selain itu → **`CukupBaik`** (`ConditionMod = 1.00`, `StartRaceStaminaRatio = 1.00`, `LacticRateMult = 1.00`, `BaseInjuryProb = 0.015`).
- **`FR-COND-03` (Dampak Pasca-Lomba & Anti-Exploit Disconnect):**
  - 100m Sprint: `Energy -= 14`, `Fatigue += 12`, `Fitness += 0.6`, `InjuryRisk += 4` (ditambah `+12` jika pernah mengalami `Tie-Up`).
  - 400m Satu Putaran: `Energy -= 24`, `Fatigue += 22`, `Fitness += 1.2`, `InjuryRisk += 8` (ditambah `+18` jika pernah mengalami `Tie-Up`).
  - Uji peluang cedera pasca-lomba: `FinalInjuryProb = math.clamp(BaseInjuryProb + (InjuryRisk / 100) * 0.25 + (DidTieUp and 0.12 or 0) - (Fitness / 100) * 0.08, 0, 0.75)`. Jika `math.random() < FinalInjuryProb`, server menetapkan `ActiveInjury = { injuryId = "HamstringStrain", severity = 1, remainingSec = 30 }` *(nilai `remainingSec` adalah sisa durasi perawatan aktif subsidi di klinik dan tidak berkurang secara pasif)*.
  - **Penegakan Disconnect & DNF/AFK:** Biaya kondisi & uji peluang cedera pasca-lomba tetap diterapkan sekali pakai (`conditionAppliedUserSet`) kepada peserta yang **DNF / AFK** maupun yang **terputus (*disconnect*) saat lomba sudah berada di fase `Running`** (diterapkan sebelum profil disimpan/dilepas saat keluar).
- **`FR-COND-04` (Efek `Hunger` Rendah):** Jika `Hunger < 25`, efisiensi perolehan latihan dikalikan `0.92` (`-8%`). `Hunger = 0` tidak membunuh karakter dan tidak memblokir pendaftaran lomba.
- **`FR-COND-05` (Aksi Pemulihan Aktif, Relevansi, Cooldown & Anti-Softlock):**
  - `DormRest`: Validasi jarak pemain ke kasur `DormZone` (`<= 14 studs`), durasi *channel* `12 detik`, biaya `0 Cash`, syarat relevansi `Energy < 95` atau `Fatigue > 5` (ditolak `AlreadyRested` jika sudah bugar), dan *cooldown* `60 detik` → `Energy += 35`, `Fatigue -= 30`, `CharacterClock += 21600s`.
  - `GymRecovery`: Validasi jarak ke area *stretching* `MedicalZone` (`<= 14 studs`), durasi `15 detik`, biaya `0 Cash`, syarat relevansi `Fatigue > 5` atau `InjuryRisk > 0` (ditolak `NoRecoveryNeeded` jika tidak diperlukan), dan *cooldown* `45 detik` → `Fatigue -= 20`, `InjuryRisk -= 15`, `Fitness += 0.5`.
  - `MedicalTreatment_Paid`: Biaya `60 Cash`, durasi `2 detik`, *cooldown* `0 detik`, relevan jika `ActiveInjury ~= nil` atau `InjuryRisk > 0` atau `Fatigue > 0` → langsung menghapus `ActiveInjury = nil`, `InjuryRisk = 0`, `Fatigue -= 15`.
  - `MedicalTreatment_FreeSubsidy`: Biaya `0 Cash`, durasi perawatan aktif `30 detik` di ranjang klinik `MedicalZone`, *cooldown* `0 detik`, relevan jika `ActiveInjury ~= nil` atau `InjuryRisk > 0` → menghapus `ActiveInjury = nil`, `InjuryRisk = 0`. Wajib selalu tersedia agar pemain tanpa `Cash` tidak pernah terblokir.

---

## 4. Spesifikasi Modul Latihan Interaktif (`FR-TRN`)

- **`FR-TRN-01` (Otorisasi & Token Sesi):**
  - Saat pemain meminta latihan atribut `X` di stasiun `TrainingZone`, server memeriksa: (a) jarak pemain `<= 14 studs` dari stasiun, (b) `ActiveInjury == nil`, (c) `Energy >= 12`, (d) `Cash >= 25`, dan (e) tidak sedang di sesi/lomba lain.
  - Server langsung memotong `25 Cash` secara atomik (dicatat di `TransactionLog`) dan membuat `TrainingSessionToken` dengan `sessionId`, `attribute`, `startTime = os.clock()`, serta `minDurationSec` (`15s`) dan `maxDurationSec` (`45s`).
- **`FR-TRN-02` (Validasi Skor & Cross-Check Telemetri Anti-Cheat):**
  - Saat klien mengirim `SubmitTrainingResult({ sessionId, rawScore, telemetry })`, server menolak jika `sessionId` tidak valid/kedaluwarsa, durasi nyata `< minDurationSec` (`15s`) atau `> maxDurationSec + 2s` (`47s`), atau `RawScore` di luar `[0, 1000]`.
  - **Validasi Silang Telemetri Input (`TrainingTelemetrySummary`):** Server memeriksa konsistensi `{ inputCount, hitCount, missCount, activeDurationSec, maxCombo }` terhadap `telemetryBounds` masing-masing drill di `TrainingConfig`:
    1. Seluruh nilai non-negatif valid (`inputCount`, `hitCount`, `missCount`, `maxCombo` integer; `maxCombo <= hitCount`).
    2. **Toleransi Jeda Dialog Batal:** `activeDurationSec >= minActiveDurationSec` (`15s`), `activeDurationSec <= elapsed + 2.0s` (`TelemetryDurationGraceSec`), dan `activeDurationSec <= maxDurationSec + 2s` — memungkinkan jeda lokal saat dialog konfirmasi batal dibuka tanpa merusak validasi selama total durasi sesi tetap dalam batas.
    3. **Kewajaran Laju Input & Skor per Hit:** `inputCount <= maxInputsPerSec * max(activeDurationSec, 1) + 6`, `hitCount + missCount <= inputCount + 2`, serta jika `RawScore > 0` wajib memenuhi `inputCount >= minInputsForAnyScore`, `hitCount > 0`, dan `RawScore <= hitCount * maxScorePerHitCap`.
  - Pemetaan `PerformanceTier`:
    - `0 – 299`: `Poor` (`TierMult = 0.50`)
    - `300 – 549`: `Average` (`TierMult = 0.85`)
    - `550 – 749`: `Good` (`TierMult = 1.00`)
    - `750 – 899`: `Excellent` (`TierMult = 1.20`)
    - `900 – 1000`: `Perfect` (`TierMult = 1.40`)
- **`FR-TRN-03` (Rumus Kenaikan Atribut & *Diminishing Returns*):**
  - `StreakCount` = jumlah sesi beruntun pada atribut yang sama dalam hari karakter saat ini (`0, 1, 2, >=3`).
  - `DiminishingTable = { [0] = 1.00, [1] = 0.80, [2] = 0.60, [3] = 0.40 }`.
  - `HungerMod = (Hunger < 25) and 0.92 or 1.00`.
  - `ScoreNorm = 0.50 + 0.50 * (RawScore / 1000)`.
  - `StatGain = 0.35 * ScoreNorm * TierMult * ConditionMod * DiminishingFactor * HungerMod * FacilityMod(1.0)`.
  - Setelah selesai: `Attribute = math.clamp(Attribute + StatGain, 1, 100)`, `Energy -= 12`, `Fatigue += 10`, `Fitness += 0.5`.

---

## 5. Spesifikasi Mesin Simulasi Lari 3 Tombol (`FR-RACE`)

### 5.1 Konstanta Lintasan & Frekuensi Simulasi
- **`FR-RACE-01`:** Simulasi lomba berjalan penuh di server pada **`20 Hz` (`dt = 0.05 detik`)**. Skala spasial `1 meter = 3.5 studs` (`RunningMatchConfig.StudsPerMeter = 3.5`).
- **`FR-RACE-02` (Geometri 100m & 400m):**
  - **100m Sprint:** 8 jalur lurus paralel sepanjang `100m` (`350 studs`) pada *Home Straight* (`X = +halfStraight → -halfStraight`), `IsGeometricallyOnCurve = false` di seluruh lintasan.
  - **400m Satu Putaran:** 8 jalur oval arah berlawanan jarum jam (2 sektor lurus `100m` + 2 sektor tikungan busur `pi * R_lane`), dengan *staggered start* maju per jalur (`2 * pi * (lane - 1) * LaneWidthMeters` dari ujung barat *Home Straight*) agar jarak tempuh garis tengah setiap jalur tepat `400m`, seluruh 8 jalur berlari lurus bersama pada **`100m` terakhir (`300m <= d <= 400m`)** di *Home Straight*, dan finis bersama di garis finis yang sama dengan 100m (`StartFinishLine_-1`, ujung barat *Home Straight*). Evaluasi tikungan di server/AI/klien wajib memakai kurva geometris aktual per jalur via **`TrackSplineUtil.IsGeometricallyOnCurve(eventType, lane, distanceMeters)`**.

### 5.2 Persamaan Kecepatan Dasar & Kapasitas Pelari
- **`FR-RACE-03` (MaxSpeed & Akselerasi Berbasis Atribut):**
  - `BaseTopSpeed (m/s) = 8.30 + (Speed / 100) * 1.80 + (SprintTechnique / 100) * 0.60` *(rentang realistis `~8.51 m/s` amatir hingga `10.70 m/s` legenda)*
  - `EffectiveMaxSpeed = BaseTopSpeed * ConditionMod`
  - `BaseAccel (m/s^2) = 2.80 + (Strength / 100) * 2.40 + (SprintTechnique / 100) * 0.80`
  - `TransitionResponsiveness = 0.70 + (Agility / 100) * 0.60`
  - `MomentumChargeBonus = 0.80 + (Coordination / 100) * 0.50`
  - `LacticResistance = 1.00 - (Stamina / 100) * 0.30 - (EnduranceRunning / 100) * 0.20` *(rentang `0.50` s.d. `1.00`)*

### 5.3 Fase Start & Reaksi Pistol
- **`FR-RACE-04`:** Setelah aba-aba `On Your Marks` (`2.0s`) → `Set` (`1.2s–2.4s` acak di server) → `Bang!`:
  - `ReactionTime = ClientReactionServerRecv - GunFiredTimestamp` (dikompensasi batas kewajaran ping `<= 0.12s`).
  - Jika menekan sebelum pistol atau `ReactionTime < 0.08s`: **`FalseStart`** → pelari terkunci pada kecepatan `0` selama `0.35s` lalu otomatis masuk mode `Slow`.
  - Jika `0.10s <= ReactionTime <= 0.16s` (jendela diperlebar `±0.02s` oleh `Agility`): **`PerfectStart`** → impuls kecepatan instan `+2.2 m/s` dan `+15 StrideMomentum`.
  - Jika `ReactionTime > 0.16s` (atau tidak menekan dalam `0.60s`): start normal berdasarkan keterlambatan aktual; otomatis masuk mode `Slow` pada `0.60s` agar pelari tidak diam di blok.

### 5.4 Persamaan Diskrit Per Tick (`dt = 0.05s`) untuk Mode `Slow`, `Run`, `Sprint`
- **`FR-RACE-05` (Aturan Transisi & *Coupling*):**
  1. **Transisi `Run → Sprint`:**
     - Jika `StrideMomentum >= 85`, `not IsTiedUp`, dan `slingshotCooldownTimer <= 0`: aktifkan `SlingshotTimer = 2.0s` (`AccelMult = 1.25`, `StaminaDrainMult = 0.65`), kurangi momentum sebesar `-15` (`slingshotMomentumCost = 15`), dan mulai *cooldown* `slingshotCooldownTimer = 4.0s` (`slingshotCooldownSec = 4.0`).
     - Jika `StrideMomentum < 50` dan `not IsTiedUp`: aktifkan `OverStrideTimer = 2.4s` (`AccelMult = 0.45`, `StaminaDrainMult = 1.75`, `LacticGainMult = 2.20`).
  2. **Transisi `→ Slow` (`HighSprintDrop` berbasis kecepatan aktual):**
     - Jika pelari masuk mode `Slow` saat kecepatan aktual `CurrentSpeed > 0.95 * EffectiveMaxSpeed` (berlaku dari mode apa pun selama kecepatan aktual masih tinggi), aktifkan penanda `wasFromHighSprint = true` yang memangkas momentum `-25 / detik` selama berada di `Slow` (dibersihkan saat berpindah ke `Run` atau `Sprint`).
  3. **Kondisi `Tie-Up` (`IsTiedUp`):**
     - Ketika `LacticStrain >= 100`: `IsTiedUp = true`, `DidTieUp = true`, mode `Sprint` langsung ditolak dan dipaksa turun ke `Run` dengan penalti kecepatan `-30%`.
     - Status `IsTiedUp` hanya berubah menjadi `false` ketika `LacticStrain < 65` (yang hanya dapat dicapai cepat melalui mode `Slow`).

- **`FR-RACE-06` (Update Variabel Per Mode pada Setiap Tick `dt`):**
  - **Mode `Slow`:**
    - Jika `DistanceMeters <= 15` (*Drive Phase*): `TargetSpeed = 0.82 * EffectiveMaxSpeed`, `Accel = BaseAccel * 1.25`, `StrideMomentum = math.min(50, StrideMomentum + 32.0 * dt)` *(jika `< 50`)*.
    - Jika `DistanceMeters > 15`: `TargetSpeed = 0.72 * EffectiveMaxSpeed`, `Accel = BaseAccel * 0.90`, `StrideMomentum = math.max(0, StrideMomentum - (WasFromHighSprint and 25.0 or 10.0) * dt)`.
    - `RaceStamina = math.max(0, RaceStamina - 0.8 * dt)`
    - `LacticStrain = math.max(0, LacticStrain - 18.0 * dt)`
    - `CurvePenalty = 1.00` (100% stabil di tikungan).
  - **Mode `Run`:**
    - `TieUpMod = IsTiedUp and 0.70 or 1.00`
    - `TargetSpeed = 0.85 * EffectiveMaxSpeed * TieUpMod`
    - `Accel = BaseAccel * 1.00 * TransitionResponsiveness`
    - `StrideMomentum = math.min(100, StrideMomentum + 26.0 * MomentumChargeBonus * dt)`
    - `RaceStamina = math.max(0, RaceStamina - (1.25 * LacticResistance) * dt)`
    - `LacticDelta = (LacticStrain < 60 and not IsTiedUp) and -3.0 or 0.5`
    - `LacticStrain = math.clamp(LacticStrain + LacticDelta * dt, 0, 100)`
    - `CurvePenalty = OnCurve and math.min(1.00, 0.985 + (Agility / 100) * 0.015 + (RunningEfficiency / 100) * 0.010) or 1.00` *(peran `RunningEfficiency` meredam penalti tikungan)*
  - **Mode `Sprint` (Hanya aktif jika `not IsTiedUp`):**
    - `TargetSpeed = (1.00 + 0.05 * (SprintTechnique / 100)) * EffectiveMaxSpeed`
    - Jika `RaceStamina <= 0`: `TargetSpeed *= math.min(1.00, 0.82 + (RunningEfficiency / 100) * 0.08)` *(kehabisan energi murni, diredam `RunningEfficiency`)*.
    - `Accel = BaseAccel * 1.15 * SlingshotOrOverStrideAccelMod * TransitionResponsiveness`
    - `RaceStamina = math.max(0, RaceStamina - (6.8 * LacticResistance * StaminaDrainMod) * dt)`
    - `BaseLacticRate = 11.5 + 5.5 * (1 - Stamina / 100)` *(rentang `11.5–17.0 / detik`)*
    - `LacticStrain = math.clamp(LacticStrain + (BaseLacticRate * LacticResistance * ConditionLacticMult * LacticGainMod) * dt, 0, 100)`
    - `CurvePenalty = OnCurve and math.min(1.00, 0.94 + (Agility / 100) * 0.05 + (RunningEfficiency / 100) * 0.03) or 1.00`
    - `StrideMomentum = math.max(0, StrideMomentum - 6.0 * dt)`

- **`FR-RACE-07` (Integrasi Posisi & `Chest Lean` Finis):**
  - `EffectiveTarget = TargetSpeed * CurvePenalty * (LeanStumbleTimer > 0 and 0.85 or 1.00)`
  - `CurrentSpeed` mendekati `EffectiveTarget` dengan laju perubahan `Accel * dt` (atau deselerasi alami `4.5 * dt`).
  - `DistanceMeters += CurrentSpeed * dt`.
  - **Aksi `Chest Lean` (`HasLeaned == false`, hanya 1x per lomba):**
    - Sisa jarak `Remaining = RaceDistance - DistanceMeters`.
    - Jendela ideal `IdealMax = 2.5 + (Coordination / 100) * 0.5` meter.
    - Jika `Remaining > 0 and Remaining <= IdealMax`: tambahkan jangkauan dada efektif `+0.35m` hingga `+0.60m` (setara `0.03s–0.06s` di garis finis).
    - Jika `Remaining > 3.5` meter: `LeanStumbleTimer = 0.60s` (`-15%` kecepatan).
  - Waktu finis dihitung dengan interpolasi linear sub-tick pada saat `DistanceMeters` melewati `RaceDistance` untuk akurasi `0.001 detik` (*photo-finish*).
- **`FR-RACE-08` (Penyelesaian Lomba, Anti-AFK, Fast-Return 3s & Leaderboard):**
  - **Syarat Hadiah Penuh & Rekor:** Hadiah `Cash`, XP Atribut Khusus Lari, penambahan statistik karier (`racesCompleted`/`wins`), dan pembaruan `PersonalBest` hanya diberikan bila pelari manusia **finis (`didFinish == true`)** DAN memiliki **partisipasi aktif (`manualInputCount >= 1`)** selama lomba (reaksi start, ganti mode, atau `Chest Lean`). Peserta DNF/AFK mendapat `0 Cash` & `0 XP` namun tetap dikenai dampak kondisi `FR-COND-03`.
  - **Pengembalian Cepat ~3s & Summary Lokal:** Setelah fase `Finished` dikirim bersama `returnAfterSec = 3.0`, server mengembalikan karakter ke ATDC otomatis dalam `~3.0 detik` (atau instan melalui `RequestReturnFromMatch`) dan mereset `ActivityState` ke `EverydayATDC`, sementara panel `PostMatchSummaryGui` tetap terbuka secara lokal di klien hingga pemain menutupnya manual.
  - **Pengecualian Bot dari `StadiumLeaderboard`:** Rekor sesi terbaik pada papan `StadiumLeaderboard` hanya mencatat pelari manusia (`not isBot`) yang finis sebelum `timeoutSec`; catatan waktu Bot dikecualikan.

---

## 6. Spesifikasi Mesin AI Bot Cerminan Pemain (`FR-BOT`)

- **`FR-BOT-01` (Generasi Profil Stat-Mirrored & Redistribusi Anggaran Level Tinggi):**
  - Hitung rata-rata total 5 Atribut Utama (`AvgMainTotal`) dan 3 Atribut Lari (`AvgSportTotal`) dari semua pemain manusia di lobby.
  - Untuk setiap Bot yang mengisi jalur kosong (hingga total 8 pelari), pilih faktor acak `Scale = 1 + Random(-0.06, +0.06)`.
  - Distribusikan `AvgMainTotal * Scale` (serta `AvgSportTotal * Scale`) menggunakan bobot arketipe dengan **redistribusi anggaran proporsional iteratif** pada rentang `[1, 100]` (`allocateWeightedBudget`): apabila pembobotan membuat salah satu stat melampaui cap `100` (atau turun di bawah `1`) pada pemain ber-OVR tinggi/rendah, sisa anggaran yang terpotong secara deterministik didistribusikan ulang ke stat lain yang belum mentok agar total anggaran Bot tetap adil:
    - `ExplosiveStarter`: `Strength 24%, Agility 23%, Speed 21%, Coordination 17%, Stamina 15%`.
    - `RhythmCruiser`: `Coordination 23%, Speed 20%, Stamina 20%, Agility 19%, Strength 18%`.
    - `KickFinisher`: `Speed 24%, Stamina 24%, Coordination 19%, Agility 17%, Strength 16%`.
- **`FR-BOT-02` (Otonomi Pengambilan Keputusan `4 Hz`):**
  - `BotRunnerAgent` mengevaluasi kondisi lokal Bot tiap `0.25 detik` menggunakan data yang sama dengan HUD pemain (`DistanceMeters`, `Remaining`, `RaceStamina`, `StrideMomentum`, `LacticStrain`, `IsTiedUp`, `IsGeometricallyOnCurve`, dan jarak terhadap pelari terdepan):
    - Reaksi start acak terdistribusi normal di `[0.13s, 0.28s]`.
    - Mulai dengan `Slow` pada `0–15m`, beralih ke `Run` sampai `StrideMomentum >= ThresholdArketipe` (`ExplosiveStarter: 78`, `RhythmCruiser: 88`, `KickFinisher: 85`).
    - Pada 400m, `KickFinisher` & `RhythmCruiser` menghindari `Sprint` saat `IsGeometricallyOnCurve == true` kecuali `Remaining < 85m`, sedangkan `ExplosiveStarter` dapat mengambil risiko dorongan lebih awal.
    - **Anti-OverStride di Final Kick:** Pada fase *final kick* (`Remaining <= 85m` & `LacticStrain < 92`), Bot hanya berpindah ke `Sprint` jika sudah berada pada mode `Sprint` atau memiliki `StrideMomentum >= 50` (`overStrideMomentumBelow`) agar tidak memicu penalti `OverStride`.
    - Jika `LacticStrain > 86` dan `Remaining > 35m`, Bot menurunkan mode ke `Run` (atau `Slow` jika `IsTiedUp == true`).
    - Saat `Remaining <= 2.4m`, Bot memicu `Chest Lean` dengan jeda akurasi acak kecil berdasarkan `Coordination`.
  - **Larangan Mutlak:** Bot dilarang memodifikasi `CurrentSpeed` secara langsung atau memakai *rubber-banding*.

---

## 7. Spesifikasi Ekonomi, Food Court & Inventory (`FR-ECON` & `FR-INV`)

- **`FR-ECON-01` (Wallet & Transaksi Atomik):** `Cash` disimpan sebagai integer `>= 0`. Setiap mutasi melalui `EconomyService` wajib memvalidasi saldo sebelum pengurangan dan mencatat entri `{ timestamp, kind, amount, balanceAfter, reason }` ke *ring buffer* `transactionLog` (maksimal `50` entri terakhir).
- **`FR-ECON-02` (Starting Cash & Hadiah Lomba):**
  - Profil baru: `Cash = 500`.
  - Biaya daftar *Amateur Heat* 100m/400m: `0 Cash`.
  - Hadiah 100m: `1st = 160`, `2nd = 120`, `3rd = 90`, `4th–8th = 60 Cash`.
  - Hadiah 400m: `1st = 225`, `2nd = 170`, `3rd = 130`, `4th–8th = 85 Cash`.
- **`FR-INV-01` (Pembelian Food Court):** Pemain berinteraksi di `FoodCourtZone` (`<= 14 studs`), mengirim `(itemId, quantity)` (`quantity` integer `1–20`). Server memvalidasi `itemId` pada `FoodCatalog`, memotong `price * quantity`, lalu menambahkan `Inventory.Consumables[itemId] += quantity`.
- **`FR-INV-02` (Konsumsi Inventory Unlimited Tanpa Kedaluwarsa):**
  - Tidak ada batas kapasitas slot atau berat pada MVP Fase 1, dan tidak ada timer kedaluwarsa.
  - Pemain dapat memanggil aksi `ConsumeItem(itemId)` kapan saja saat status `EverydayATDC`. Server mengurangi stok `-1` (menghapus key jika `0`) dan menerapkan efek `Energy`, `Hunger`, dan `Fatigue` (di-*clamp* `[0, 100]`).

---

## 8. Kriteria Penerimaan (*Acceptance Criteria*) MVP Fase 1

| Modul | Kriteria Uji Wajib Lulus |
|---|---|
| **Data & Clock** | Pemain keluar lalu masuk kembali: `Cash`, 8 atribut, `Inventory`, dan `CharacterClock` tersimpan persis; jam tidak maju saat offline dan berhenti saat lomba. |
| **Anti-Softlock** | Pemain dengan `Cash = 0`, `Energy = 0`, `Hunger = 0`, dan status `Cedera` tetap bisa sembuh lewat `MedicalTreatment_FreeSubsidy`, tidur gratis di `DormZone`, ikut lomba gratis, dan memperoleh `>= 60 Cash`. |
| **Latihan Interaktif** | Kelima *Core Mini-Games* dapat dimainkan penuh di PC & Mobile; pengulangan atribut sama berturut-turut menurunkan gain sesuai tabel `1.00 -> 0.80 -> 0.60 -> 0.40`; skor palsu/durasi instan ditolak server. |
| **Lomba 3-Tombol** | Pada 100m & 400m: memaksa `Sprint` pada `StrideMomentum < 50` memicu `OverStride`; pindah `Run -> Sprint` pada `>= 85` memicu `SlingshotSurge`; `LacticStrain == 100` mengunci `Run` (`-30%`) hingga dibilas lewat `Slow`. |
| **Bot Cerminan** | Lomba solo langsung terisi 7 Bot dengan stat `±6%` dari pemain; 3 arketipe menunjukkan pola pacing berbeda; hasil *photo-finish* identik di layar semua klien. |
