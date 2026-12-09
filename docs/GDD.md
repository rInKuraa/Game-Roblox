# Game Design Document (GDD) — Pro Athlete Life

**Versi:** 1.0 (Consolidated — MVP Fase 1: Kompleks ATDC & Cabang Atletik Lari)  
**Judul Kerja:** *Pro Athlete Life* — *"Your Career. Your Life. Your Legacy."*  
**Platform:** Roblox (1 Place Terpadu untuk MVP, Arsitektur Siap Multi-Place)

---

## 1. Lima Pilar Desain

1. **Progress Through Gameplay:** Kemajuan atlet tidak dibeli dengan tombol instan; kekuatan fisik dibangun lewat *mini-game* latihan interaktif dan keterampilan berlomba diasah di lintasan.
2. **Choices Have Consequences:** Memaksakan diri bertanding dalam kondisi lelah atau menahan `Sprint` hingga otot mengunci (*Tie-Up*) memiliki dampak langsung pada performa dan risiko cedera.
3. **Build Your Own Athlete:** Sistem atribut 2 lapis dan `AthleticPotential` memungkinkan pemain membentuk karakter pelari cepat (*explosive sprinter*), pelari daya tahan (*400m endurance*), atau atlet serba bisa tanpa *hard cap*.
4. **Career Beyond Competition:** Kehidupan di luar lintasan—tidur di asrama ATDC, makan di *Food Court*, peregangan pemulihan, dan mengelola `CharacterClock`—menjadi bagian integral dari kesuksesan atlet.
5. **Fair Social Sports World:** Kompetisi bebas *Pay-to-Win*, kebal *macro*, setara di PC dan Mobile, serta selalu ramai berkat kombinasi PvP dan Bot AI cerminan yang adil.

---

## 2. Core Gameplay Loop

```mermaid
flowchart TD
    A["1. Bangun di DormZone ATDC\n(Cek CharacterClock, ConditionTier, Hunger & Cash)"]
    B["2. Persiapan & Nutrisi\n(Beli di FoodCourtZone atau Konsumsi dari Inventory)"]
    C["3. Latihan Interaktif di TrainingZone\n(Pilih 1 dari 5 Core Mini-Games: 25 Cash, -12 Energy, +10 Fatigue)"]
    D["4. Daftar Lomba di StadiumZone\n(100m Sprint atau 400m Satu Putaran — Gratis, PvP + Stat-Mirrored Bots)"]
    E["5. Eksekusi Lomba 3-Tombol Interdependen\n(Reaksi Start -> Slow / Run / Sprint -> Chest Lean Finis)"]
    F["6. Hasil & Konsekuensi Pasca-Lomba\n(Terima Cash, XP Atribut Khusus Lari, Update Fitness/Fatigue/InjuryRisk)"]
    G{"7. Keputusan Strategis Pemain"}
    H["Pemulihan Aktif\n(Dorm Rest / Makan / Gym Recovery / MedicalZone)"]

    A --> B
    B --> C
    C --> D
    B --> D
    D --> E
    E --> F
    F --> G
    G -->|"Kondisi Lelah / Cedera"| H
    G -->|"Kondisi Masih Bugar"| C
    G -->|"Ingin Tanding Lagi"| D
    H --> A
```

---

## 3. Desain Dunia MVP (1 Place Terpadu: Kompleks ATDC + Stadion)

Untuk mempercepat iterasi dan pengujian di Roblox Studio pada MVP Fase 1, seluruh pengalaman berada dalam **1 Roblox Place** berkonsep kampus atletik kompak yang mudah dijelajahi dengan berjalan kaki dalam `< 20 detik` antar bangunan:

| Zona | Lokasi & Peran Spasial | Interaksi Utama MVP |
|---|---|---|
| **`DormZone`** | Sayap Barat — Asrama penampungan bakat muda ATDC tempat *spawn* awal karakter. | Interaksi kasur untuk `Dorm Rest / Sleep` (`12 detik`, gratis, memulihkan `Energy` & `Fatigue`, memajukan `CharacterClock`). |
| **`TrainingZone`** | Sayap Utara — 1 Gedung Fasilitas Latihan Terpadu dengan 5 stasiun alat jelas. | Menjalankan 5 *Core Mini-Games* (`Strength`, `Speed`, `Stamina`, `Agility`, `Coordination`) dengan biaya fleksibel `25 Cash/sesi`. |
| **`FoodCourtZone`** | Area Tengah — Kantin & gerai nutrisi atlet. | Membeli 4 menu makanan/minuman (`Cash`) yang langsung masuk ke *Inventory* (terpisah dari aksi konsumsi). |
| **`MedicalZone`** | Sayap Timur — Klinik cedera & ruang peregangan pemulihan (*Gym Recovery*). | Perawatan cedera (`60 Cash` instan atau subsidi gratis `30 detik`) dan peregangan aktif (`15 detik`, gratis). |
| **`StadiumZone`** | Sayap Selatan — Stadion terbuka berlintasan oval standar **400m (8 jalur)** dengan sektor lurus **100m**. | Papan registrasi *heat* 100m & 400m, area *waiting lobby*, lintasan lomba, papan catatan waktu (*leaderboard* sesi), serta gerbang *placeholder* **`PortalHub`** (tertutup untuk cabang olahraga Fase 2+). |

---

## 4. Sistem Waktu Karakter (`CharacterClock`) & Jenjang Karier

### 4.1 Aturan `CharacterClock` (`Jam Karakter`)
- **`Jam Karakter` terpisah 100% dari `Jam Bumi`** (waktu dunia nyata).
- Setiap pemain memiliki jam karakter individual yang **hanya berjalan ketika pemain online dan berada di area kehidupan harian ATDC**.
- Jam otomatis **dijeda** ketika pemain *offline*, sedang memainkan *Mini-Game* Latihan, atau sedang bertanding di lintasan agar pemain tidak pernah terburu-buru atau dirugikan saat fokus bertanding.
- **Skala Waktu:** `24 jam Karakter = 30 menit real-time` (`1 detik nyata = 48 detik karakter`). Satu sesi istirahat di `DormZone` memajukan jam sebesar `6 jam karakter` (membantu pergantian hari karakter untuk mereset *Diminishing Returns* latihan).

### 4.2 Jenjang Karier & Proyeksi Fase 2
Progres karier atlet diukur melalui **`OverallRating`** (gabungan tertimbang 5 Atribut Utama + 3 Atribut Khusus Lari):
- **`Amateur`** (`1 – 19`) → **`Academy`** (`20 – 39`) → **`SemiPro`** (`40 – 59`) → **`Pro`** (`60 – 79`) → **`Superstar`** (`80 – 94`) → **`Legend`** (`95 – 100`).
- Pemain memulai pada usia `16 tahun` di tahap `Amateur` asrama ATDC. Field `careerDaysElapsed`, `characterAgeYears`, dan `disciplineMetrics` sudah dicatat sejak MVP untuk mengaktifkan sistem **`Discipline Rating`**, penuaan atlet, dan **Masa Pensiun / Legacy** secara mulus pada Fase 2.

---

## 5. Sistem Karakter, Atribut 2 Lapis & `AthleticPotential`

### 5.1 Hierarki Atribut (Skala `1.00 – 100.00`)
- **Lapis 1 — 5 Atribut Utama Universal (Nilai Awal `10.00`):**
  1. `Strength`: Daya ledak dorongan awal pada fase `Slow (Drive)` (0–15m) dan dorongan akselerasi saat masuk `Sprint`.
  2. `Speed`: Batas kecepatan puncak (*Top Velocity Ceiling*) pada mode `Run` dan `Sprint`.
  3. `Stamina`: Kapasitas cadangan `RaceStamina` dan daya redam laju kenaikan `LacticStrain` saat `Sprint`.
  4. `Agility`: Respons waktu reaksi pistol start, kecepatan transisi antar tombol (`Slow ↔ Run ↔ Sprint`), dan daya tahan kecepatan di tikungan 400m.
  5. `Coordination`: Kecepatan pengisian `StrideMomentum` di mode `Run`, toleransi transisi `SlingshotSurge`, dan lebar jendela `Chest Lean` di garis finis.

- **Lapis 2 — 3 Atribut Khusus Cabang Atletik Lari (`Athletics_Running`, Nilai Awal `5.00`):**
  1. `SprintTechnique` *(Selaras: `50% Speed + 30% Strength + 20% Coordination`)* — Mempertajam akselerasi fase sprint & puncak kecepatan 100m.
  2. `EnduranceRunning` *(Selaras: `60% Stamina + 20% Coordination + 20% Strength`)* — Menekan kurasan stamina & lonjakan asam laktat pada 400m.
  3. `RunningEfficiency` *(Selaras: `45% Coordination + 35% Agility + 20% Stamina`)* — Mengurangi penurunan kecepatan saat stamina rendah dan meningkatkan kelancaran tikungan.

### 5.2 `AthleticPotential` & Progres Lari di MVP
- `AthleticPotential` menghitung keselarasan atribut utama atlet terhadap setiap atribut khusus cabang olahraga (`A` bernilai `1–100`), menghasilkan pengali efisiensi progres `0.85x` hingga `1.30x`.
- **Tanpa Hard Cap & Multi-Sport Bebas:** Pemain dengan atribut utama apa pun tetap dapat bertanding di semua nomor lari dan mencapai angka `100.00`.
- Pada MVP Fase 1, atribut khusus lari naik secara otomatis setiap kali menyelesaikan lomba **100m** (bobot `60% SprintTechnique, 25% RunningEfficiency, 15% EnduranceRunning`) atau **400m** (bobot `50% EnduranceRunning, 30% RunningEfficiency, 20% SprintTechnique`).

---

## 6. Desain 5 Core Mini-Games Latihan Interaktif (`TrainingZone`)

Seluruh stasiun latihan berada di 1 gedung `TrainingZone` dengan biaya `25 Cash`, `-12 Energy`, dan `+10 Fatigue` per sesi (`20–30 detik` durasi bermain):

| Atribut | Nama Core Mini-Game | Tipe Mekanik | Cara Bermain (PC & Mobile) |
|---|---|---|---|
| **`Strength`** | **Power Sled Drive** | Timing + Control | Tekan tombol daya saat jarum masuk zona hijau untuk meluncurkan kereta beban, lalu tahan ritme dorongan stabil hingga garis 20m. |
| **`Speed`** | **Flying 30m Optical Gates** | Reflex + Timing | Bereaksi cepat pada sinyal lampu hijau, lalu tekan tepat waktu saat karakter melewati 5 gerbang optik yang makin cepat. |
| **`Stamina`** | **Paced Tempo Shuttle** | Control + Pacing | Tahan dan lepas kontrol kecepatan untuk menjaga indikator detak jantung tepat di dalam pita zona target bergerak selama 30 detik. |
| **`Agility`** | **Lateral Cone Weave** | Movement + Reflex | Ikuti panah arah cepat (`A/W/S/D` di PC atau tombol arah layar di Mobile) untuk bermanuver melewati rangkaian kerucut kelincahan. |
| **`Coordination`** | **Dual-Sync Rhythm Rings** | Dual Timing | Ketuk sinkron saat dua cincin target (kiri dan kanan) bertemu di titik pusat secara bersamaan atau bergantian sesuai pola. |

### Evaluasi Hybrid & *Diminishing Returns*
- Setiap sesi menghasilkan **`RawScore` (`0–1000`)** yang dipetakan ke **`PerformanceTier`**: `Poor` (`0–299`, `0.50x`), `Average` (`300–549`, `0.85x`), `Good` (`550–749`, `1.00x`), `Excellent` (`750–899`, `1.20x`), dan `Perfect` (`900–1000`, `1.40x`).
- **Diminishing Returns:** Mengulang latihan atribut yang sama berturut-turut dalam hari karakter yang sama menurunkan efisiensi (`1.00 -> 0.80 -> 0.60 -> 0.40`), mendorong pemain merotasi latihan, beristirahat di asrama, atau langsung bertanding.
- Struktur data latihan telah menyiapkan slot kategori `Alternative` dan `Special` untuk ekspansi Fase 2.

---

## 7. Sistem Kondisi Fisik Universal & Pemulihan Aktif

### 7.1 Parameter & 5 Tingkat Kondisi (`ConditionTier`)
- **Parameter:** `Energy (0–100)`, `Fatigue (0–100)`, `Fitness (0–100)`, `InjuryRisk (0–100)` + `ActiveInjury`, serta kebutuhan harian `Hunger (0–100)` (`Hunger < 25` menurunkan fokus latihan `-8%`, namun tidak mengunci pendaftaran lomba).
- **5 Tingkat Kondisi:**
  1. **`SangatBaik`** (`Energy >= 75` & `Fatigue <= 25`): Bonus performa `+5%` (`1.05x`), risiko cedera sangat rendah (`0.5%`).
  2. **`CukupBaik`** (`Energy >= 50` & `Fatigue <= 50`): Performa normal (`1.00x`), risiko cedera `1.5%`.
  3. **`Lelah`** (`Energy >= 25` & `Fatigue <= 75`): Performa `0.90x`, `RaceStamina` awal hanya `85%`, laju `LacticStrain` `1.20x`, risiko cedera `6.0%`.
  4. **`SangatLelah`** (`Energy < 25` atau `Fatigue > 75`): Performa `0.78x`, `RaceStamina` awal `70%`, laju `LacticStrain` `1.50x`, risiko cedera `18.0%`.
  5. **`Cedera`** (`ActiveInjury ~= nil`): Latihan intensitas tinggi dan pendaftaran lomba dikunci sementara hingga sembuh; pemain tetap dapat berjalan di ATDC, membeli makanan, dan menuju `MedicalZone`.

### 7.2 Metode Pemulihan Aktif (Tanpa Menunggu Pasif Membosankan)
1. **`Dorm Rest / Sleep` (`DormZone`):** Interaksi kasur `12 detik`, gratis → `+35 Energy`, `-30 Fatigue`, jam karakter maju `6 jam`.
2. **Konsumsi Makanan & Minuman (`Inventory`):** Dapat dipakai kapan saja saat status `EverydayATDC` (di luar sesi latihan, lobby, dan lomba aktif) untuk memulihkan `Hunger`, `Energy`, dan sedikit `Fatigue`.
3. **`Gym Recovery / Stretching` (`MedicalZone`):** Sesi peregangan aktif `15 detik`, gratis → `-20 Fatigue`, `-15 InjuryRisk`, `+0.5 Fitness`.
4. **`Medical Center Treatment` (`MedicalZone`):** Perawatan cepat `60 Cash` (langsung menyembuhkan `ActiveInjury` & reset `InjuryRisk = 0`) atau **Perawatan Dasar Subsidi ATDC Gratis** (`30 detik`) bila `Cash < 60` sehingga pemain tidak pernah terjebak *softlock*. *(Slot NPC `Recovery Trainer` disiapkan untuk perluasan pemulihan premium).*

---

## 8. Desain Mendalam Gameplay Lari Hybrid: Sistem 3 Tombol Interdependen (`Slow`, `Run`, `Sprint`)

### 8.1 Rasional Desain
Dibandingkan mekanik *spam* ketuk kiri-kanan (*Track & Field: Infinite* / *Speed Stars*), sistem **3 Tombol Interdependen (`Slow`, `Run`, `Sprint`)** dipilih karena:
- Menghilangkan kelelahan jari pada karier panjang dan jarak 400m+.
- Memberi pembeda tajam antara *Training* (uji ketangkasan *mini-game*) dan *Match* (uji taktik & pembacaan lawan).
- 100% adil antara pemain PC dan Mobile serta **kebal terhadap cheat *macro / auto-clicker***.
- Memungkinkan AI Bot membuat keputusan taktis yang identik secara fisiologis dengan pemain manusia.

### 8.2 Cara Ketiga Tombol Saling Mempengaruhi
Setiap pelari memiliki tiga metrik internal lomba secara *real-time*: **`RaceStamina` (`0–100`)**, **`StrideMomentum` (`0–100`)**, dan **`LacticStrain` (`0–100`)**.

```mermaid
stateDiagram-v2
    [*] --> BlockStart : Sinyal Pistol (Set -> Bang!)
    BlockStart --> Slow : Drive Phase 0-15m (Traksi Strength 1.25x)
    Slow --> Run : Bangun Momentum (+26/dtk)
    Run --> Sprint : Momentum >= 85 & CD 4s => SlingshotSurge (-15 Mom)!
    Sprint --> Run : Redakan Laju Sebelum Asam Laktat Penuh
    Sprint --> TiedUp : LacticStrain == 100 (Otot Mengunci!)
    TiedUp --> Slow : Wajib Flush LacticStrain (-18/dtk) s.d. < 65
    Slow --> Run : Pemulihan Selesai / Keluar Tikungan
    Run --> Slow : Masuk Tikungan Tajam / Flush Laktat
    Sprint --> FinishLean : 5m Terakhir -> Chest Lean Finis
    Run --> FinishLean : 5m Terakhir -> Chest Lean Finis
```

1. **Reaksi Pistol Start (`Set → Bang!`):**
   - Menekan tombol start dalam `0.10s – 0.16s` pasca pistol meletus memicu **`Perfect Start`** (impuls awal kuat).
   - Menekan terlalu cepat (`< 0.08s` atau sebelum pistol) memicu **`False Start`** (jeda tersendat `0.35 detik`, tanpa diskualifikasi langsung pada level Amateur/Academy).
2. **Tombol 1 — `Slow` (*Controlled Drive / Lactic Flush*):**
   - **Fase Awal (`0–15m`):** Berperan sebagai gigi dorong berat (*Drive Phase*) bertraksi `1.25x` dari `Strength` tanpa risiko selip dan mengisi `StrideMomentum` awal hingga `50` (`+32/detik`).
   - **Tengah Lomba & Tikungan:** Kecepatan target `~72% MaxSpeed`, kurasan stamina sangat rendah, **menguras `LacticStrain` sebesar `-18/detik`**, membuka kunci `IsTiedUp` saat `LacticStrain < 65`, dan memberi stabilitas tikungan `100%` di 400m. Namun masuk ke `Slow` saat kecepatan aktual masih tinggi (`> 95% EffectiveMaxSpeed`, **`HighSprintDrop`**) memangkas `StrideMomentum` (`-25/detik`).
3. **Tombol 2 — `Run` (*Rhythm Cruise / Pengumpul Momentum*):**
   - Kecepatan jelajah `~85% MaxSpeed`, kurasan stamina rendah, menjaga `LacticStrain` stabil (`-3/detik` bila `< 60`), dan **mengisi `StrideMomentum` (`+26/detik`, dipercepat `Coordination`) hingga `100`**, dengan redaman tikungan dari `Agility` dan `RunningEfficiency`.
   - **Keterkaitan ke `Sprint`:** Transisi `Run → Sprint` saat `StrideMomentum >= 85` (dan *cooldown* `4.0 detik` siap) memicu **`SlingshotSurge`** (`2.0 detik`: `+25%` akselerasi instan, `-35%` biaya stamina, sekaligus mengonsumsi `15 StrideMomentum`). Sebaliknya, memaksa `Sprint` saat `StrideMomentum < 50` memicu **`OverStride`** (`2.4 detik`: akselerasi turun ke `0.45x`, boros stamina `1.75x` & laktat `2.20x`).
4. **Tombol 3 — `Sprint` (*Max Effort / Final Kick*):**
   - Membuka kecepatan puncak `100%–105% MaxSpeed` (`Speed` + `SprintTechnique`, dengan `RunningEfficiency` meredam penurunan kecepatan saat stamina habis), menguras stamina cepat, **menaikkan `LacticStrain` `+11.5 s.d. +17.0/detik`**, serta terkena penalti tikungan `-6%` (diredam `Agility` & `RunningEfficiency`) pada sektor tikungan geometris 400m per jalur.
   - **Keterkaitan ke `Run` & `Slow`:** Jika `LacticStrain` mencapai `100`, atlet mengalami **`Tie-Up` (`IsTiedUp = true`)**: `Sprint` terputus otomatis DAN batas kecepatan `Run` ikut jatuh `-30%` sampai pemain turun ke `Slow` untuk membilas asam laktat hingga `< 65`!
5. **Aksi `Chest Lean` (5 Meter Terakhir):**
   - Menekan `Lean` pada jarak `0m–2.5m` dari garis finis memberi keunggulan jangkauan dada `0.03s–0.06s` (krusial untuk *photo-finish*). Menekan terlalu jauh (`>3.5m`) membuat pelari oleng (`-15%` kecepatan selama `0.6s`).

### 8.3 Perbedaan Rasa Permainan: 100m vs 400m
- **100m Sprint (`~10–13 detik`):** Terasa seperti *drag race* presisi—`Perfect Start` → `Slow` singkat (0–15m *drive*) → `Run` mengisi `StrideMomentum` hingga `85+` (15–50m) → ledakan `SlingshotSurge` di `Sprint` (50–100m) + `Chest Lean` tepat sebelum `LacticStrain` menyentuh 100!
- **400m Satu Putaran (`~44–60 detik`):** Terasa seperti catur kecepatan di lintasan oval dengan *staggered start* dan garis finis bersama 100m di ujung *Home Straight*—menstabilkan dua sektor tikungan geometris per jalur dengan `Run`/`Slow`, membaca kapan lawan membakar `Sprint` terlalu dini, lalu melepaskan *Final Kick* di **100m terakhir yang sepenuhnya lurus** di *Home Straight* tanpa terkena *Tie-Up*.

---

## 9. Desain AI Bot Otonom Cerminan Pemain (`Stat-Mirrored Autonomous Bots`)

- **Pengisian Lobby Otomatis:** Lobby menampung 1–8 pemain manusia (`10 detik` hitung mundur atau tombol *Start Now* untuk solo). Jalur yang tersisa dari 8 lintasan otomatis diisi oleh Bot.
- **Pencerminan Statistik Adil:** Total anggaran atribut setiap Bot diambil dari rata-rata atribut peserta manusia di *heat* tersebut dengan variasi acak `[-6%, +6%]`, sehingga balapan selalu kompetitif namun tidak pernah mustahil dimenangkan.
- **3 Arketipe Taktis Bot:**
  1. **`ExplosiveStarter`:** Bobot lebih besar pada `Strength` & `Agility`; cepat melesat di start dan 100m awal, tetapi lebih rentan kehabisan stamina di 60m terakhir 400m.
  2. **`RhythmCruiser`:** Bobot seimbang + `Coordination` tinggi; disiplin menjaga `Run` hingga `StrideMomentum >= 85` lalu memicu `SlingshotSurge` yang konsisten.
  3. **`KickFinisher`:** Bobot tinggi pada `Speed` & `Stamina`; menghemat napas di awal/tikungan dan meledakkan `Sprint` mematikan di lurus terakhir.
- **Otonomi Tanpa Cheat:** Setiap Bot berjalan dengan *AI Controller* mandiri (`4 Hz` di server) yang memakai persamaan fisika, `LacticStrain`, dan `RaceStamina` **sama persis** dengan pemain manusia—tidak ada *rubber-banding* curang.

---

## 10. Ekonomi Hybrid MVP (`Cash`), Food Court & Inventory

- **Mata Uang Tunggal:** `Cash` (`StartingCash = 500`, tanpa pekerjaan sampingan).
- **Pendapatan Lomba (Biaya Daftar Amateur Heat = `0 Cash`):**
  - **100m Sprint:** Peringkat 4–8 = `60 Cash` (*Participation Reward*), Juara 3 = `90 Cash`, Juara 2 = `120 Cash`, Juara 1 = `160 Cash` (`60 + 100 Winner Bonus`).
  - **400m Satu Putaran:** Peringkat 4–8 = `85 Cash`, Juara 3 = `130 Cash`, Juara 2 = `170 Cash`, Juara 1 = `225 Cash` (`85 + 140 Winner Bonus`).
- **Katalog `FoodCourtZone` (MVP):**
  - `MineralWater` (`15 Cash`): `+10 Energy`, `+5 Hunger`
  - `IsotonicDrink` (`35 Cash`): `+25 Energy`, `+10 Hunger`, `-5 Fatigue`
  - `AthleteMealBox` (`45 Cash`): `+15 Energy`, `+45 Hunger`
  - `HighProteinPlate` (`75 Cash`): `+30 Energy`, `+65 Hunger`, `-5 Fatigue`
- **`Inventory` Makanan/Minuman:** Terpisah dari UI pembelian `FoodCourt`; khusus MVP hanya menyimpan makanan/minuman, **kapasitas unlimited** (*stackable*), **tidak pernah kedaluwarsa**, dan dapat dikonsumsi kapan saja saat status `EverydayATDC` (di luar sesi latihan, lobby, dan lomba aktif).

---

## 11. Desain UI/UX & Tata Letak Kontrol PC vs Mobile

1. **HUD Eksplorasi ATDC:**
   - Kiri Atas: `CharacterClock` (Hari & Jam), `OverallRating` + `CareerStage`, dan saldo `Cash`.
   - Bawah Tengah / Kiri Bawah: Bar ringkas `Energy`, `Fatigue`, `Hunger`, dan badge warna `ConditionTier`.
   - Kanan Bawah: Tombol cepat buka `Inventory` & panel `Profile / Attributes`.
2. **HUD Pertandingan Lari (3-Tombol):**
   - Atas Tengah: Posisi peringkat sementara (`1st / 8`), jarak tersisa (`m`), waktu tempuh (`00.00s`), dan indikator tikungan (400m).
   - Bawah Tengah: 3 bar fisiologi yang langsung terbaca—**`RaceStamina`** (biru/hijau), **`StrideMomentum`** (emas, berkilau saat `>= 85` siap *Slingshot*), dan **`LacticStrain`** (kuning → merah berdenyut menjelang `Tie-Up`).
   - Kanan Bawah (Mobile) / Petunjuk Tombol (PC):
     - **`Slow`** (`1` / `Q`), **`Run`** (`2` / `W`), **`Sprint`** (`3` / `E`) dengan sorotan status aktif.
     - Tombol kontekstual **`START!`** (saat aba-aba pistol) dan **`LEAN!`** (muncul di 8m terakhir, `Space` di PC).
