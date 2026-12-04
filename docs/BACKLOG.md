# Development Backlog & Roadmap — Pro Athlete Life

**Versi:** 1.0 (Panduan Eksekusi Modular Solo Dev + AI Agent)  
**Target MVP Fase 1:** *Vertical Slice* Kompleks ATDC (1 Place) + 5 *Core Mini-Games* + Lomba Lari 100m & 400m (3-Tombol Interdependen) + Bot Otonom Cerminan + Ekonomi `Cash` & Food Court/Inventory.

---

## 1. Urutan 8 Milestone Pembangunan MVP Fase 1

Pembangunan dilakukan secara bertahap agar setiap milestone dapat langsung diuji secara nyata di Roblox Studio melalui sinkronisasi Rojo:

| Milestone | Nama & Tujuan Utama | Dependensi |
|---|---|---|
| **M1** | **Foundation, Configs & `PlayerDataService`** — Bootstrapper server/klien, seluruh tipe & tabel konfigurasi, `Remotes`, serta penyimpanan `DataStore` dengan *session lock*. | — |
| **M2** | **Graybox Kompleks ATDC, `CharacterClock` & HUD Dasar** — Peta 5 zona fungsional ATDC, *spawn* di `DormZone`, jam karakter `48x` individual, dan sinkronisasi HUD. | M1 |
| **M3** | **Ekonomi `Cash`, `FoodCourtZone` & Unlimited `Inventory`** — Transaksi atomik server, `StartingCash = 500`, pembelian 4 menu makanan/minuman, dan konsumsi kapan saja. | M1, M2 |
| **M4** | **Kondisi Fisik Universal & Pemulihan Aktif** — Decay `Energy`/`Hunger`, evaluasi 5 `ConditionTier`, `DormRest`, `GymRecovery`, serta `MedicalZone` (berbayar + subsidi gratis anti-softlock). | M2, M3 |
| **M5** | **Fasilitas Latihan & 5 Core Mini-Games** — Validasi token sesi latihan, *Diminishing Returns*, serta 5 *Core Mini-Games* (PC & Mobile) untuk 5 Atribut Utama. | M3, M4 |
| **M6** | **Stadion 400m & Mesin Lari 3-Tombol (`Slow / Run / Sprint`)** — Geometri lintasan 100m/400m (`TrackSplineUtil`), simulator server `20 Hz`, `StrideMomentum`, `LacticStrain`, `Tie-Up`, Start Reaction, `Chest Lean`, & HUD 3-Tombol. | M4 |
| **M7** | **Bot Cerminan Otonom (`BotRunnerService`) & Loop Pasca-Lomba** — Lobby 1–8 pemain, generasi Bot `±6%` (3 arketipe) + `BotBrain 4 Hz`, hadiah `Cash`, XP 3 atribut lari (`AthleticPotential`), & layar hasil pasca-lomba. | M5, M6 |
| **M8** | **Balancing, Polish Visual/Audio & QA End-to-End** — Kalibrasi angka ekonomi/kecepatan, verifikasi kontrol Mobile, uji anti-exploit, dan uji anti-softlock menyeluruh. | M1–M7 |

---

## 2. Daftar Task Granular per Milestone

### Milestone 1: Foundation, Configs & `PlayerDataService`
- [x] **M1.1** Buat modul tipe `--!strict`: `src/shared/Types/PlayerProfileTypes.luau`, `RunningMatchTypes.luau`, `NetworkTypes.luau`.
- [x] **M1.2** Buat seluruh file konfigurasi statis di `src/shared/Config/` (`TimeConfig`, `AttributeConfig`, `ConditionConfig`, `TrainingConfig`, `RunningMatchConfig`, `EconomyConfig`, `FoodCatalog`).
- [x] **M1.3** Buat utilitas dasar `src/shared/Util/MathUtil.luau`, `FormulaPreviewUtil.luau`, serta `src/shared/Net/Remotes.luau`.
- [x] **M1.4** Implementasikan bootstrapper deterministik `src/server/init.server.luau` (`Init` → `Start`) dan `src/client/init.client.luau`.
- [x] **M1.5** Implementasikan `src/server/Services/PlayerDataService.luau` (profil default `StartingCash = 500`, *session lock*, *auto-save* 120s, `BindToClose`, migrasi `schemaVersion = 1`) dan `src/client/Controllers/ProfileSyncController.luau`.

### Milestone 2: Graybox Kompleks ATDC, `CharacterClock` & HUD Dasar
- [x] **M2.1** Susun *graybox* 1-Place di Roblox Studio (atau script builder) untuk 5 zona kompak ATDC (`DormZone`, `TrainingZone`, `FoodCourtZone`, `MedicalZone`, `StadiumZone` + *placeholder* `PortalHub`) lengkap dengan `ProximityPrompt` dan *anchor* jarak.
- [x] **M2.2** Implementasikan `src/server/Services/PlayerStateService.luau`, `CharacterClockService.luau` (`48x`, jeda saat offline/latihan/lomba), dan `src/server/Systems/ZoneValidationSystem.luau`.
- [x] **M2.3** Implementasikan `src/client/Controllers/HudController.luau` (tampilan `CharacterClock`, `Cash`, `OverallRating`, `CareerStage`, bar `Energy`/`Fatigue`/`Hunger`, badge `ConditionTier`) dan `InteractionController.luau`.

### Milestone 3: Ekonomi `Cash`, `FoodCourtZone` & Unlimited `Inventory`
- [x] **M3.1** Implementasikan `src/server/Services/EconomyService.luau` (`AddCash`, `SpendCash`, validasi saldo, *ring buffer* `transactionLog` 50 entri).
- [x] **M3.2** Implementasikan `src/server/Services/FoodCourtService.luau` & `InventoryService.luau` (*stackable unlimited* tanpa kedaluwarsa, konsumsi kapan saja saat status `EverydayATDC` — di luar sesi latihan, lobby, dan lomba aktif).
- [x] **M3.3** Implementasikan UI `src/client/Controllers/FoodCourtGuiController.luau` dan `InventoryGuiController.luau` (ramah PC & Mobile).

### Milestone 4: Kondisi Fisik Universal & Pemulihan Aktif
- [x] **M4.1** Implementasikan `src/server/Services/AttributeService.luau` (5 Atribut Utama, 3 Atribut Lari, `AthleticPotential`, `OverallRating`, `CareerStage`).
- [x] **M4.2** Implementasikan `src/server/Services/ConditionService.luau` (decay pasif ATDC, evaluasi 5 `ConditionTier`, peluang cedera, 4 aksi pemulihan: `DormRest`, `GymRecovery`, `MedicalPaid`, `MedicalFree` subsidi gratis).
- [x] **M4.3** Hubungkan interaksi kasur `DormZone`, area *stretching* & ranjang klinik `MedicalZone` pada klien dengan umpan balik *progress bar* pemulihan.

### Milestone 5: Fasilitas Latihan & 5 Core Mini-Games
- [x] **M5.1** Implementasikan `src/server/Services/TrainingService.luau` (token sesi satu kali pakai, potong `25 Cash`, validasi durasi & rentang skor, rumus `StatGain` + *DiminishingFactor* harian).
- [x] **M5.2** Implementasikan `src/client/Controllers/TrainingMiniGameController.luau` beserta 5 *Core Mini-Games*:
  1. `PowerSledDrive` (`Strength`)
  2. `Flying30mGates` (`Speed`)
  3. `PacedTempoShuttle` (`Stamina`)
  4. `LateralConeWeave` (`Agility`)
  5. `DualSyncRings` (`Coordination`)
- [ ] **M5.3** Verifikasi kelima *mini-game* dapat diselesaikan lancar dengan keyboard+mouse maupun layar sentuh Mobile.

### Milestone 6: Stadion 400m & Mesin Lari 3-Tombol (`Slow / Run / Sprint`)
- [x] **M6.1** Implementasikan `src/shared/Util/TrackSplineUtil.luau` (pemetaan `(lane, distanceMeters) -> CFrame` untuk lintasan lurus 100m dan oval 400m *staggered start*, `1m = 3.5 studs`) serta `src/server/Services/WorldTeleportAdapter.luau` (implementasi lokal 1-Place).
- [x] **M6.2** Implementasikan `src/server/Systems/RunnerPhysicsSimulator.luau` (persamaan diskrit `dt = 0.05s`: `Slow` *Drive/Flush*, `Run` *Momentum*, `Sprint` *Lactic*, `SlingshotSurge`, `OverStride`, `Tie-Up`, penalti tikungan 400m, reaksi start, dan `Chest Lean`).
- [x] **M6.3** Implementasikan `src/server/Services/RunningMatchService.luau` (antrean lobby 100m/400m, aba-aba pistol, broadcast `RaceSnapshot` `20 Hz`, deteksi finis sub-tick).
- [x] **M6.4** Implementasikan `src/client/Controllers/RunningMatchController.luau` (interpolasi visual pelari `60 FPS`, kontrol `1/2/3` atau `Q/W/E` + `Space` di PC & tombol jempol Mobile, indikator `RaceStamina`, `StrideMomentum`, `LacticStrain`).

### Milestone 7: Bot Cerminan Otonom & Loop Pasca-Lomba
- [x] **M7.1** Implementasikan `src/server/Services/BotRunnerService.luau` (model rig NPC pelari, pencerminan statistik `±6%` dalam 3 arketipe `ExplosiveStarter` / `RhythmCruiser` / `KickFinisher`, dan `BotBrain` mandiri `4 Hz`).
- [x] **M7.2** Integrasikan penyelesaian lomba di `RunningMatchService`: distribusi hadiah `Cash` (100m/400m *Participation + Winner Bonus*), distribusi XP 3 atribut lari dikalikan `PotentialMultiplier`, pengurangan kondisi & uji cedera, serta pembaruan `Personal Best`.
- [x] **M7.3** Implementasikan `src/client/Controllers/PostMatchSummaryController.luau` (tabel catatan waktu `0.001s`, peringkat, `Cash`, kenaikan atribut lari, dan peringatan kondisi/cedera).

### Milestone 8: Balancing, Polish & QA End-to-End
- [ ] **M8.1** Uji *playtest* simulasi karier 30 menit (Solo + Multi-Client 2–4 pemain di Roblox Studio Local Server) untuk memastikan kurva ekonomi, kelelahan, dan catatan waktu 100m/400m terasa alami.
- [ ] **M8.2** Jalankan skenario uji wajib `SRS.md §8` (termasuk uji anti-softlock dengan `Cash = 0`, `Energy = 0`, `Cedera`, serta uji anti-exploit *remote spam*).
- [ ] **M8.3** Tambahkan umpan balik audio/visual inti (suara pistol start, kilau *SlingshotSurge*, peringatan visual `Tie-Up`, efek garis finis).

---

## 3. Definition of Done (DoD) Wajib Setiap Task

Sebuah *task* baru dinyatakan **Selesai** jika seluruh syarat berikut terpenuhi:
1. Seluruh file `.luau` menggunakan `--!strict` tanpa *type error*.
2. Lolos pemformatan `stylua` dan analisis statis `selene` tanpa error kritis.
3. Seluruh mutasi data penting (`Cash`, atribut, kondisi, skor, fisika lomba) berjalan di server dan tervalidasi.
4. Diuji di Roblox Studio (minimal *Play Solo*, dan *Local Server 2 Players* untuk fitur lomba/jaringan).
5. Tidak memunculkan celah *softlock* maupun peringatan error di Output Console.

---

## 4. Backlog Terencana Fase 2+ (Pasca-MVP)

Fitur berikut telah disiapkan *hook* arsitektur/datanya pada MVP Fase 1 dan dijadwalkan untuk fase pengembangan lanjutan:
1. **Ekspansi Multi-Place (`TeleportService`):** Memisahkan *Everyday Life World* (kota penuh dengan apartemen lanjutan) dan *Sports Worlds* melalui `PortalHub` & `WorldTeleportAdapter`, serta menambahkan *Interaction World* sosial bebas waktu.
2. **Sistem Disiplin & Masa Pensiun (*Legacy*):** Mengaktifkan `Discipline Rating` (0–100), *Daily Schedule Planner*, penuaan aktif berbasis `careerDaysElapsed`, dan siklus **Masa Pensiun** (pembukaan *Legacy / GM / Coach Mode*).
3. **Variasi Latihan Lanjutan:** Membuka kategori *Alternative Training*, *Special Training*, *drill* khusus cabang olahraga, serta sistem *Gym Membership* dan `Recovery Trainer`.
4. **Ekonomi & Karier Lanjutan:** Gaji klub berkala, kontrak sponsor, properti hunian bertingkat, kosmetik non-P2W (jersey, sepatu/spikes visual), serta liga/turnamen musiman lintas server (`MessagingService`).
5. **Cabang Olahraga ke-2 dst.:** Penambahan nomor atletik (200m, 800m, gawang, estafet) dan cabang olahraga baru (Sepak Bola, Basket, Renang) dengan tetap memakai sistem Kondisi Universal dan Atribut 2 Lapis yang sama.
