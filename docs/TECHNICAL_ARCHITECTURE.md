# Technical Architecture — Pro Athlete Life

**Versi:** 1.0 (MVP Fase 1 — 1 Place Terpadu, Arsitektur Siap Multi-Place)  
**Toolchain Terkunci (`rokit.toml`):** `rojo 7.7.1`, `wally 0.3.2`, `selene 0.33.0`, `stylua 2.6.0`  
**Bahasa:** Luau (`--!strict` wajib di seluruh modul)  
**Pemetaan Rojo (`default.project.json`):**
- `src/shared` → `ReplicatedStorage.Shared`
- `src/server` → `ServerScriptService.Server`
- `src/client` → `StarterPlayer.StarterPlayerScripts.Client`

---

## 1. Prinsip Arsitektur Inti

1. **Single-Script Bootstrapping:** Hanya ada satu entry-point server (`src/server/init.server.luau`) dan satu entry-point klien (`src/client/init.client.luau`). Seluruh fitur dibangun sebagai `ModuleScript` (`Service` di server, `Controller` di klien) dengan siklus hidup deterministik: **`Init()`** (mendaftarkan remote, dependensi, state internal) lalu **`Start()`** (menghubungkan event pemain, *heartbeat loop*, dan interaksi dunia).
2. **100% Server-Authoritative:** Klien hanya bertugas menampilkan UI, animasi, interpolasi gerakan, dan mengirimkan **niat aksi** (*intent*). Server memvalidasi setiap aksi, menjalankan fisika lomba (`20 Hz`), menghitung skor latihan, mengelola `Cash`, dan menulis `DataStore`.
3. **Config-Driven & Modular:** Seluruh angka keseimbangan berada di `src/shared/Config/` agar mudah dituning tanpa mengubah logika inti.
4. **Decoupled World Transition (`WorldTeleportAdapter`):** Walau MVP berjalan dalam **1 Roblox Place** (ATDC + Stadion 400m), perpindahan pemain ke arena lomba dibungkus melalui antarmuka `WorldTeleportAdapter` agar pada Fase 2 pemisahan ke Place olahraga berbeda melalui `TeleportService` cukup mengganti implementasi adapter tanpa merombak service lain.

---

## 2. Pohon Direktori Modul (`src/`)

```text
src/
├── shared/                              # ReplicatedStorage.Shared
│   ├── Types/
│   │   ├── PlayerProfileTypes.luau      # Definisi tipe PlayerProfile, Condition, Inventory
│   │   ├── RunningMatchTypes.luau       # Tipe RaceState, RunnerSnapshot, BotArchetype
│   │   └── NetworkTypes.luau            # Tipe payload RemoteEvent & RemoteFunction
│   ├── Config/
│   │   ├── TimeConfig.luau              # Rasio CharacterClock (48x), durasi Dorm Rest
│   │   ├── AttributeConfig.luau         # 5 Atribut Utama, 3 Atribut Lari, bobot AthleticPotential
│   │   ├── ConditionConfig.luau         # 5 ConditionTier, decay Energy/Hunger, peluang cedera
│   │   ├── TrainingConfig.luau          # 5 Core Mini-Games, DiminishingFactor, slot Alt/Special
│   │   ├── RunningMatchConfig.luau      # Parameter 100m/400m, StudsPerMeter=3.5, 3-Tombol math
│   │   ├── EconomyConfig.luau           # StartingCash=500, hadiah 100m/400m, biaya latihan/medis
│   │   └── FoodCatalog.luau             # 4 menu FoodCourtZone (harga & efek pemulihan)
│   ├── Net/
│   │   └── Remotes.luau                 # Pembuat & getter terpusat folder ReplicatedStorage.Remotes
│   └── Util/
│       ├── MathUtil.luau                # Rounding 2 desimal, clamp, interpolasi linear
│       ├── TrackSplineUtil.luau         # Konversi (lane, distanceMeters) -> CFrame 100m/400m
│       ├── FormulaPreviewUtil.luau      # Kalkulasi read-only untuk pratinjau UI klien
│       └── CleanupUtil.luau             # Utilitas standar pembersihan koneksi event & instance sementara (M5–M7)
│
├── server/                              # ServerScriptService.Server
│   ├── init.server.luau                 # Bootstrapper tunggal: memuat, Init(), dan Start() Services
│   ├── Services/
│   │   ├── PlayerDataService.luau       # DataStoreService, session lock, auto-save 120s, BindToClose
│   │   ├── PlayerStateService.luau      # State machine aktivitas pemain (EverydayATDC/Training/Match)
│   │   ├── CharacterClockService.luau   # Jam karakter individual 48x, pause offline/latihan/lomba
│   │   ├── AttributeService.luau        # Mutasi atribut 2 lapis, AthleticPotential, OverallRating
│   │   ├── ConditionService.luau        # Decay Energy/Hunger, ConditionTier, ActiveRecovery, Injury
│   │   ├── EconomyService.luau          # Wallet Cash, Income, Expense, TransactionLog (ring buffer 50)
│   │   ├── FoodCourtService.luau        # Validasi jarak & pembelian item FoodCatalog
│   │   ├── InventoryService.luau        # Stackable unlimited food/drink & aksi konsumsi
│   │   ├── TrainingService.luau         # Token sesi latihan, validasi skor & durasi, StatGain
│   │   ├── BotRunnerService.luau        # Generasi Stat-Mirrored Bots (3 arketipe) & BotBrain 4 Hz
│   │   ├── RunningMatchService.luau     # Lobby 100m/400m, simulator 20 Hz 3-Tombol, reward & XP
│   │   └── WorldTeleportAdapter.luau    # MVP: teleport lokal CFrame ke lintasan; Fase 2: TeleportService
│   └── Systems/
│       ├── RunnerPhysicsSimulator.luau  # Modul murni tick 0.05s (Slow/Run/Sprint, Lactic, Momentum)
│       └── ZoneValidationSystem.luau    # Validasi jarak ProximityPrompt / zona ATDC & rate-limiter
│
└── client/                              # StarterPlayer.StarterPlayerScripts.Client
    ├── init.client.luau                 # Bootstrapper tunggal: memuat, Init(), dan Start() Controllers
    └── Controllers/
        ├── ProfileSyncController.luau   # Cache lokal profil pemain dari server & sinyal reaktif UI
        ├── HudController.luau           # HUD ATDC: CharacterClock, Cash, ConditionTier, bar kebutuhan
        ├── InteractionController.luau   # Penangan ProximityPrompt zona Dorm/Training/Food/Medical/Stadium
        ├── TrainingMiniGameController.luau # Orkestrator UI & sesi 5 Core Mini-Games (PC & Mobile)
        ├── TrainingDrills/              # Modul mandiri 5 Core Mini-Games (Start(container, cleanup, onComplete))
        │   ├── DrillUiUtil.luau         # Utilitas UI Scale responsif & tipe kontrak DrillModule
        │   ├── PowerSledDrive.luau      # Strength — Timing + Control
        │   ├── Flying30mGates.luau      # Speed — Reflex + Timing
        │   ├── PacedTempoShuttle.luau   # Stamina — Control + Pacing
        │   ├── LateralConeWeave.luau    # Agility — Movement + Reflex
        │   └── DualSyncRings.luau       # Coordination — Dual Timing
        ├── RunningMatchController.luau  # HUD 3-Tombol (Slow/Run/Sprint), Start/Lean, interpolasi 60 FPS
        ├── FoodCourtGuiController.luau  # UI katalog pembelian FoodCourtZone
        ├── InventoryGuiController.luau  # UI stok makanan/minuman & tombol konsumsi kapan saja
        └── PostMatchSummaryController.luau # Layar hasil lomba, catatan waktu, Cash, XP, & status kondisi
```

---

## 3. Diagram Urutan (*Sequence Diagrams*)

### 3.1 Join Pemain & Pemuatan Data (`PlayerDataService`)
```mermaid
sequenceDiagram
    participant Client
    participant DataSvc as PlayerDataService
    participant DS as DataStoreService
    participant ClockSvc as CharacterClockService

    Client->>DataSvc: PlayerAdded
    DataSvc->>DS: UpdateAsync("Player_" .. UserId) [Acquire SessionLock]
    alt Profil Baru
        DataSvc->>DataSvc: Buat default PlayerProfile (StartingCash=500, Stats=10/5)
    else Profil Lama
        DataSvc->>DataSvc: Validasi & migrasi schemaVersion jika perlu
    end
    DataSvc->>ClockSvc: Resume CharacterClock (Status = EverydayATDC)
    DataSvc->>Client: FireClient("ProfileUpdated", snapshotProfile)
```

### 3.2 Sesi Latihan Interaktif (`TrainingService`)
```mermaid
sequenceDiagram
    participant Client as TrainingMiniGameController
    participant TrainSvc as TrainingService
    participant EconSvc as EconomyService
    participant AttrSvc as AttributeService
    participant CondSvc as ConditionService

    Client->>TrainSvc: InvokeServer("RequestStartTraining", attributeId)
    TrainSvc->>CondSvc: Cek ActiveInjury == nil & Energy >= 12
    TrainSvc->>EconSvc: SpendCash(player, 25, "Training_" .. attributeId)
    TrainSvc->>TrainSvc: Buat TrainingSessionToken (sessionId, startTime) & pause Clock
    TrainSvc-->>Client: Return { ok = true, sessionId, drillConfig }
    Note over Client: Pemain memainkan Core Mini-Game (20-30s)
    Client->>TrainSvc: InvokeServer("SubmitTrainingResult", { sessionId, rawScore, telemetry })
    TrainSvc->>TrainSvc: Validasi sessionId, durasi [15s..47s], rawScore [0..1000] & cross-check TrainingTelemetrySummary
    TrainSvc->>AttrSvc: ApplyTrainingGain (StatGain + DiminishingFactor)
    TrainSvc->>CondSvc: ApplyCost (-12 Energy, +10 Fatigue, +0.5 Fitness)
    TrainSvc->>Client: FireClient("ProfileUpdated", snapshotProfile)
    TrainSvc-->>Client: Return { ok = true, tier, statGain, newValue }
```

### 3.3 Lomba Lari 100m / 400m — 3 Tombol & Bot Cerminan (`RunningMatchService`)
```mermaid
sequenceDiagram
    participant Client as RunningMatchController
    participant MatchSvc as RunningMatchService
    participant BotSvc as BotRunnerService
    participant Sim as RunnerPhysicsSimulator
    participant EconSvc as EconomyService

    Client->>MatchSvc: InvokeServer("JoinRaceQueue", "100m" | "400m")
    MatchSvc->>MatchSvc: Tunggu 10s (atau StartNow) & kunci peserta manusia (1-8)
    MatchSvc->>BotSvc: GenerateMirroredBots(humanProfiles, emptyLanes)
    MatchSvc->>Client: FireAllInMatch("MatchPrepared", laneAssignments, trackType)
    Note over MatchSvc: Aba-aba On Your Marks -> Set -> Bang!
    MatchSvc->>Client: FireAllInMatch("RaceGunFired", serverTimestamp)
    Client->>MatchSvc: FireServer("RaceStartReaction", { lobbyId })

    loop Setiap 0.05 detik (20 Hz) hingga semua pelari finis / timeout
        Client->>MatchSvc: FireServer("SetRunMode", "Slow" | "Run" | "Sprint")
        BotSvc->>Sim: BotBrain 4 Hz mengirim perintah mode tiap Bot
        MatchSvc->>Sim: StepAllRunners(dt = 0.05)
        MatchSvc->>Client: FireAllInMatch("RaceSnapshot", compactLaneStates)
        Note over Client: Interpolasi CFrame 60 FPS via TrackSplineUtil
    end

    Client->>MatchSvc: FireServer("TriggerChestLean")
    MatchSvc->>EconSvc: AwardMatchCash (jika didFinish & manualInputCount >= 1)
    MatchSvc->>MatchSvc: Hitung XP Atribut Lari + Dampak Kondisi/Cedera
    MatchSvc->>Client: FireAllInMatch("MatchStateChanged", { phase = "Finished", standings, reward, personal, returnAfterSec = 3.0 })
    Note over MatchSvc,Client: Server kembalikan karakter ke ATDC ~3s (atau via RequestReturnFromMatch); PostMatchSummaryGui tetap terbuka lokal hingga ditutup pemain
```

---

## 4. Kontrak Jaringan (`ReplicatedStorage.Remotes`)

Seluruh komunikasi dikelompokkan dalam folder `ReplicatedStorage.Remotes` yang dibuat otomatis oleh server saat `Init()`.

### 4.1 `RemoteFunction` (Request–Response dengan Validasi)
| Nama Remote | Payload Klien | Respon Server | Rate Limit |
|---|---|---|---|
| `RequestProfileSnapshot` | `{}` | `{ ok: boolean, profile: PlayerProfile? }` | 1 req / 2.0s |
| `RequestStartTraining` | `{ attributeId: MainAttributeId }` | `{ ok: boolean, reason: string?, sessionId: string?, drillId: string? }` | 1 req / 1.5s |
| `SubmitTrainingResult` | `{ sessionId: string, rawScore: number, telemetry: TrainingTelemetrySummary }` | `{ ok: boolean, reason: string?, tier: string?, statGain: number?, newValue: number? }` | 1 req / 1.0s |
| `CancelTraining` | `{ sessionId: string }` | `{ ok: boolean }` | 1 req / 1.0s |
| `PurchaseFoodItem` | `{ itemId: string, quantity: number }` | `{ ok: boolean, reason: string?, newCash: number?, newQty: number? }` | 1 req / 0.5s |
| `ConsumeFoodItem` | `{ itemId: string }` | `{ ok: boolean, reason: string?, condition: ConditionSnapshot? }` | 1 req / 0.5s |
| `RequestRecoveryAction` | `{ actionType: "DormRest" \| "GymRecovery" \| "MedicalPaid" \| "MedicalFree" }` | `{ ok: boolean, reason: string?, durationSec: number? }` | 1 req / 1.0s |
| `JoinRaceQueue` | `{ eventType: "100m" \| "400m", instantSolo: boolean? }` | `{ ok: boolean, reason: string?, lobbyId: string? }` | 1 req / 1.0s |
| `LeaveRaceQueue` | `{}` | `{ ok: boolean }` | 1 req / 1.0s |

### 4.2 `RemoteEvent` (Aliran Real-Time & Push Update)
| Nama Remote | Arah | Payload Ringkas | Catatan Keamanan |
|---|---|---|---|
| `ProfileUpdated` | Server → Client | Patch / snapshot profil (`Cash`, atribut, kondisi, jam, inventory) | Hanya dikirim ke pemilik profil |
| `RaceLobbyUpdated` | Server → Client | `{ lobbyId, eventType, countdownSec, humanCount, maxLanes }` | Broadcast ke peserta lobby |
| `MatchStateChanged` | Server → Client | `{ phase: "Prepared" \| "Marks" \| "Set" \| "Running" \| "Finished", ..., returnAfterSec?: 3.0 }` | Penentu kamera & UI klien; pada `Finished` server mengembalikan karakter dalam `~3s` sementara `PostMatchSummaryGui` tetap terbuka lokal |
| `RaceStartReaction` | Client → Server | `{ lobbyId: string }` | Server menghitung selisih terhadap `GunFiredTimestamp` |
| `SetRunMode` | Client → Server | `{ mode: "Slow" \| "Run" \| "Sprint" }` | Dibatasi maks `10 req/detik`; ditolak jika `IsTiedUp` & `Sprint` |
| `TriggerChestLean` | Client → Server | `{}` | Maksimal 1x per lomba per pemain |
| `RequestReturnFromMatch` | Client → Server | `{}` | Rate limit `1 req / 1.0s`; mempercepat pengembalian karakter ke ATDC sebelum timer `~3s` selesai |

#### `UnreliableRemoteEvent` (Streaming Frekuensi Tinggi 20 Hz)
| Nama Remote | Arah | Payload Ringkas | Catatan Keamanan |
|---|---|---|---|
| `RaceSnapshot` | Server → Client | Array 8 jalur: `{ lane, dist, speed, mode, stamina, momentum, lactic, tiedUp }` | Dikirim pada `20 Hz` (format padat hemat bandwidth; paket lama boleh di-drop) |

---

## 5. Strategi Keamanan & Anti-Exploit

1. **Otoritas Pergerakan Lintasan Penuh di Server:** Selama lomba berlangsung, `Humanoid.WalkSpeed` klien dikunci (`0`) atau karakter di-anchor/digerakkan dari koordinat `TrackSplineUtil(lane, DistanceMeters)` yang dikirim server. Eksploitasi *speedhack* atau *teleport* di klien tidak memengaruhi `DistanceMeters` resmi maupun urutan finis.
2. **Validasi Jarak Zona (`ZoneValidationSystem`):** Setiap interaksi `DormZone`, `TrainingZone`, `FoodCourtZone`, `MedicalZone`, dan papan pendaftaran `StadiumZone` diverifikasi jarak `PrimaryPart.Position` pemain terhadap *anchor* zona di server (`<= 14 studs`).
3. **Anti-Cheat Skor Latihan & Cross-Check Telemetri:** Server memeriksa kepemilikan `sessionId` satu kali pakai, durasi wajar (`15s .. 47s`), rentang `rawScore` (`0–1000`), tidak mengizinkan dua sesi paralel, serta memverifikasi silang `telemetry: TrainingTelemetrySummary` (`{ inputCount, hitCount, missCount, activeDurationSec, maxCombo }`) terhadap batas per drill (`TrainingConfig.Drills[id].telemetryBounds`) dengan toleransi jeda dialog batal (`TelemetryDurationGraceSec = 2.0s`).
4. **Rate-Limiting Global (*Fail-Closed*):** Setiap `RemoteEvent` / `RemoteFunction` dilindungi `Remotes.CheckRateLimit(player, remoteName)` per `Player.UserId`. Implementasinya bersifat ***fail-closed***: jika nama remote tidak terdaftar di `RATE_LIMIT_INTERVALS` (atau interval `<= 0`), server mencatat peringatan dan **menolak request (`return false`)** alih-alih meloloskannya.
5. **Integritas Lomba & Pemulihan ATDC:** Pemutusan koneksi (*disconnect*) saat fase `Running` tetap memicu biaya kondisi pasca-lomba sebelum profil dilepas; hadiah penuh lomba mensyaratkan finis + partisipasi aktif (`manualInputCount >= 1`); `DormRest` & `GymRecovery` menegakkan syarat relevansi kondisi & *cooldown* server; pengembalian karakter otomatis `~3s` pasca-finis dipisahkan dari siklus tutup lokal `PostMatchSummaryGui` agar pemain tidak tertahan di lintasan namun tetap sempat membaca ringkasan.

---

## 6. Strategi Ekspansi Multi-Place (`WorldTeleportAdapter`)

- **Implementasi MVP Fase 1 (1 Place):** `WorldTeleportAdapter.MovePlayerToEvent(player, eventType)` memindahkan karakter secara lokal ke `CFrame` blok start lintasan di `StadiumZone`, dan `ReturnPlayerToATDC(player)` mengembalikan karakter ke gerbang `StadiumZone` / `DormZone`.
- **Migrasi Fase 2+ (Multi-Place):** Saat cabang olahraga baru (misal Sepak Bola atau Basket) dipindahkan ke Roblox Place terpisah, cukup perbarui `WorldTeleportAdapter` untuk menyimpan `PlayerDataService:SaveNow(player)` → melepas *session lock* → memanggil `TeleportService:TeleportAsync(targetPlaceId, { player }, teleportOptions)` dengan `TeleportData` berisi `eventType`. Skema `DataStore` dan seluruh *Service* inti tidak perlu diubah.
