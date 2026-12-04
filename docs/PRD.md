# Product Requirements Document (PRD) — Pro Athlete Life

**Versi:** 1.0 (Consolidated Single Source of Truth — MVP Fase 1)  
**Status:** Terkunci untuk Eksekusi AI Agent  
**Judul Kerja:** *Pro Athlete Life*  
**Tagline:** *"Your Career. Your Life. Your Legacy."*  
**Platform:** Roblox (PC & Mobile Cross-Platform)  
**Model Produksi:** Solo Developer + AI Agent (Modular, Rojo + Luau `--!strict`)

---

## 1. Ringkasan Eksekutif & Visi Produk

### 1.1 Visi Produk
Membangun game **Multi-Sport Athlete Life & Career Simulator** di platform Roblox yang menyatukan kehidupan sehari-hari atlet, latihan fisik interaktif berbasis keterampilan, manajemen kondisi tubuh lintas pertandingan, ekonomi karier yang adil, serta kompetisi olahraga taktis melawan pemain nyata maupun Bot AI otonom—tanpa mekanik *Pay-to-Win*.

### 1.2 Tujuan Konsolidasi Dokumen Ini
Dokumen ini menyatukan seluruh hasil riset pasar dan keputusan desain produk untuk menghilangkan fragmentasi cakupan MVP. Seluruh tim eksekusi (developer maupun AI Agent) wajib menjadikan dokumen ini bersama `GDD.md`, `SRS.md`, `TECHNICAL_ARCHITECTURE.md`, `DATA_MODEL.md`, dan `BACKLOG.md` sebagai acuan tunggal.

---

## 2. Masalah Pasar & Diferensiasi Kompetitif

Berdasarkan analisis pasar game olahraga dan karier atlet di Roblox (*My Career - Be a Soccer Player!*, *Futball Life*, *Track & Field Legends*, *Track & Field: Infinite*, ekosistem *RoTrack*) serta game atletik non-Roblox (*Speed Stars*, *London 2012*, *Olympic Games Tokyo 2020*, *Uma Musume: Pretty Derby*):

1. **Simulator Karier Berbasis Menu Terlalu Pasif:** Banyak game karier di Roblox terlalu bergantung pada tombol klik dan menu teks tanpa simulasi kehidupan harian yang dapat dijelajahi secara fisik.
2. **Game Lintasan Murni Rentan Macro & Tanpa Progres Karier:** Game lari berbasis *spam* tombol cepat (`CPS`) di Roblox rawan kecurangan *auto-clicker/macro*, menciptakan ketimpangan antara PC dan Mobile, serta cepat kehilangan retensi karena tidak memiliki progres karier maupun kehidupan di luar lintasan.
3. **Server Sepi Menghambat Permainan (*Empty Server Problem*):** Game kompetisi olahraga baru sering tidak dapat dimainkan saat populasi pemain awal masih sedikit.
4. **Ketimpangan *Pay-to-Win*:** Banyak game simulator menjual pengganda stat instan yang merusak integritas kompetisi.

### Posisi Diferensiasi *Pro Athlete Life*
- **Kehidupan Atlet yang Hidup Berbasis Kompleks ATDC:** Pemain memulai karier sebagai talenta muda di **ATDC (*Athlete Talent Development Center*)** dengan rutinitas istirahat, makan, pemulihan medis, latihan, dan bertanding dalam satu ekosistem utuh.
- **Latihan Interaktif vs Pertandingan Taktis:** Latihan menggunakan *mini-game* fisik interaktif (bukan tombol beli stat), sedangkan pertandingan lari menggunakan **sistem 3 tombol saling mempengaruhi (`Slow`, `Run`, `Sprint`)** yang 100% adil lintas PC/Mobile dan kebal *macro*.
- **Konsekuensi Kondisi Fisik Nyata:** Setiap latihan dan lomba memengaruhi `Energy`, `Fatigue`, `Fitness`, dan `InjuryRisk` sehingga memaksa keputusan strategis pasca-lomba.
- **Bot Cerminan Statistik Pemain yang Otonom:** Saat slot lintasan belum penuh oleh pemain manusia, server mengisi jalur kosong dengan Bot yang statistiknya mencerminkan rentang kekuatan pemain namun tetap digerakkan secara otonom oleh AI individu—menjamin balapan selalu penuh, ketat, dan dapat dimainkan 24/7.

---

## 3. Target Audiens & Persona Pemain

| Segmen Persona | Profil Singkat | Motivasi Utama | Perangkat Dominan |
|---|---|---|---|
| **Pelajar & Penggemar Olahraga Roblox (12–18 tahun)** | Menyukai game kompetitif singkat dan progres karakter RPG. | Memenangkan balapan 100m/400m, memecahkan rekor pribadi (*Personal Best*), dan menaikkan rating atlet. | Mobile & PC |
| **Pemain Simulator & Roleplay Kehidupan** | Menyukai pengelolaan rutinitas karakter, asrama/kota, dan progres jangka panjang. | Merasakan perjalanan nyata dari atlet amatir asrama menuju pro tanpa terasa seperti pekerjaan membosankan. | Mobile & PC |
| **Pemain Strategi & Optimasi Build** | Menyukai angka atribut, *pacing*, dan manajemen risiko stamina/cedera. | Meracik kombinasi 5 atribut utama, menguasai transisi `Slow / Run / Sprint`, dan mengalahkan lawan secara taktis. | PC & Tablet |

---

## 4. Tujuan Produk & Target Metrik Keberhasilan (KPI)

| Kategori Metrik | Indikator | Target MVP Fase 1 |
|---|---|---|
| **Aktivasi** | Waktu pemain baru mencapai latihan atau lomba pertama | `< 3 menit` sejak *spawn* di `DormZone` |
| **Penyelesaian Sesi** | Rasio lomba 100m/400m yang diselesaikan hingga finis | `>= 90%` |
| **Durasi Sesi** | Rata-rata durasi bermain per sesi | `12 – 20 menit` |
| **Retensi** | Day 1 / Day 7 / Day 30 Retention | `D1 >= 20%`, `D7 >= 8%`, `D30 >= 3%` |
| **Keseimbangan Ekonomi** | Kejadian pemain mengalami *softlock* (kehabisan `Cash` & tidak bisa beraktivitas) | `0%` (dijamin secara struktural) |
| **Stabilitas Teknis** | *Crash rate* server/klien & kegagalan simpan `DataStore` | `< 0.5%` sesi |

---

## 5. Cakupan Produk: MVP Fase 1 (Terkunci) vs Fase 2+ (Ditunda Terencana)

Tabel berikut menyelesaikan seluruh perbedaan cakupan dari draf awal dan menjadi batas pengerjaan resmi MVP Fase 1:

| Domain | Cakupan MVP Fase 1 (Wajib Dibangun) | Cakupan Fase 2+ (Ditunda Terencana) |
|---|---|---|
| **Arsitektur Place & Dunia** | **1 Roblox Place terpadu** memuat **Kompleks ATDC** (5 zona: `DormZone`, `TrainingZone`, `FoodCourtZone`, `MedicalZone`, `StadiumZone`) + *placeholder* `PortalHub` & antarmuka `WorldTeleportAdapter`. | Pemisahan *Everyday Life World* (kota penuh) & *Sports Worlds* ke Place terpisah via `TeleportService`, plus *Interaction World* sosial bebas waktu. |
| **Cabang Olahraga** | **Atletik — Lari** dengan 2 nomor di 1 stadion standar 400m (8 jalur): **100m Sprint** & **400m Satu Putaran**. | Nomor atletik tambahan (200m, 800m, gawang, estafet) serta cabang olahraga ke-2 dst. (Sepak Bola, Basket, Renang, Combat). |
| **Gameplay Pertandingan** | **Hybrid 3 Tombol Interdependen (`Slow`, `Run`, `Sprint`)** terhubung lewat `StrideMomentum` & `LacticStrain`, ditambah **Reaksi Pistol Start** & **`Chest Lean` Finis**. | Sistem cuaca lintasan, strategi tim/estafet, turnamen terjadwal musiman. |
| **Mode Lawan** | **PvP (1–8 pemain) + Pengisian Otomatis Bot Otonom Cerminan Statistik Pemain** (*Stat-Mirrored Autonomous Bots*, 3 arketipe). | Matchmaking peringkat global lintas server (`MessagingService`), sistem liga & rivalitas NPC persisten. |
| **Sistem Waktu & Karier** | **`CharacterClock` individual** (`24 jam = 30 menit nyata`, berjalan hanya saat online di ATDC, jeda offline & saat latihan/lomba); perhitungan `OverallRating` & jenjang `Amateur -> Legend`; field *hook* `careerDaysElapsed`, `characterAgeYears`, `disciplineMetrics` tersimpan di `DataModel`. | Mekanik penuh **`Discipline Rating`**, *Daily Schedule Planner*, penuaan aktif, dan **Masa Pensiun / Legacy (GM/Coach Mode)**. |
| **Atribut & Potensi** | **5 Atribut Utama** (`Strength`, `Speed`, `Stamina`, `Agility`, `Coordination`) + **3 Atribut Khusus Lari** (`SprintTechnique`, `EnduranceRunning`, `RunningEfficiency`) + pengali efisiensi `AthleticPotential` (tanpa *hard cap*). | Atribut khusus cabang olahraga lainnya dan pelatih spesialis lanjutan. |
| **Latihan Interaktif** | **1 Fasilitas Latihan Terpadu** (`TrainingZone`) dengan **5 Core Mini-Games** (1 *drill* inti per Atribut Utama), Evaluasi Hybrid (`RawScore` + `PerformanceTier`), dan *Diminishing Returns*. | Variasi *Alternative Training*, *Special Training*, *drill* khusus cabang olahraga, dan keanggotaan (*membership*) gym. |
| **Kondisi & Pemulihan** | 4 Parameter Kondisi Universal (`Energy`, `Fatigue`, `Fitness`, `InjuryRisk/ActiveInjury`) + `Hunger`; 5 `ConditionTier`; 4 metode pemulihan aktif (`Dorm Rest`, konsumsi makanan/minuman, `Gym Recovery`, `Medical Center` + subsidi gratis anti-softlock). | Metode `Recovery Trainer` premium, kelelahan spesifik kelompok otot (jika dibutuhkan pasca uji coba). |
| **Ekonomi, Food Court & Inventory** | **Hybrid Economy dengan Mata Uang Tunggal `Cash`**, `StartingCash = 500`, **Tanpa Pekerjaan Sampingan**, hadiah lomba (`Participation Reward` + `Winner Bonus`), **Food Court** (4 menu dasar), dan **Inventory Makanan/Minuman Unlimited tanpa kedaluwarsa**. | Premium Currency (kosmetik murni), gaji klub, sponsor, properti apartemen/rumah, pakaian/perlengkapan, *Battle Pass*. |

---

## 6. Ringkasan Kebutuhan Fungsional Tingkat Tinggi

1. **Siklus Kehidupan ATDC:** Pemain baru *spawn* di `DormZone` ATDC dengan `StartingCash = 500`, 5 atribut utama awal `10.00`, 3 atribut lari awal `5.00`, `Energy = 100`, `Hunger = 100`, `Fatigue = 0`, `Fitness = 50`.
2. **Progres Melalui Aktivitas Bermain:** Atribut utama hanya meningkat lewat 5 *Core Mini-Games* di `TrainingZone` (`25 Cash` per sesi), sedangkan atribut khusus lari meningkat dari performa lomba 100m/400m yang dipercepat secara alami oleh `AthleticPotential`.
3. **Kompetisi Lari Taktis:** Pendaftaran *Amateur Heat* gratis (`0 Cash`), mendukung bermain solo langsung melawan 7 Bot cerminan maupun bersama hingga 8 pemain nyata, dengan simulasi fisika 3 tombol dihitung penuh di server (`20 Hz`).
4. **Konsekuensi & Pemulihan Aktif:** Setiap sesi latihan dan lomba mengurangi `Energy` dan menaikkan `Fatigue` (serta potensi cedera saat memaksakan diri dalam kondisi lelah). Pemain memulihkan diri melalui istirahat asrama, peregangan *gym*, makan dari *Inventory*, atau perawatan di `MedicalZone`.
5. **Anti-Softlock Struktural:** Lomba *Amateur Heat* gratis dan selalu memberikan *Participation Reward* (`60 Cash` untuk 100m, `85 Cash` untuk 400m), serta `MedicalZone` menyediakan perawatan dasar subsidi gratis jika `Cash` tidak cukup untuk perawatan cepat (`60 Cash`).

---

## 7. Prinsip Monetisasi (Pasca-MVP — Anti Pay-to-Win)

Pada MVP Fase 1, fokus penuh adalah validasi *core gameplay loop* tanpa transaksi Robux wajib. Untuk fase komersial berikutnya, batas keras produk adalah:
- **Diizinkan:** Kosmetik (jersey, sepatu/spikes visual, dekorasi kamar/apartemen, animasi selebrasi, efek visual) serta *Game Pass* kenyamanan non-kompetitif (slot tampilan profil, akses cepat navigasi kosmetik).
- **Dilarang Keras:** Menjual poin atribut instan, kekebalan kelelahan/cedera di lomba peringkat, atau pengganda kecepatan lintasan yang memberi keunggulan kompetitif langsung.

---

## 8. Kebutuhan Non-Fungsional (`NFR-01` s.d. `NFR-08`)

| ID | Kategori | Spesifikasi Wajib |
|---|---|---|
| **`NFR-01`** | **Konsistensi Data** | Profil pemain disimpan ke `DataStoreService` dengan *session locking*, *auto-save* periodik tiap `120 detik`, dan penyelamatan darurat saat `BindToClose`. |
| **`NFR-02`** | **Validasi Server-Authoritative** | Seluruh perubahan `Cash`, kenaikan atribut, kondisi fisik, pembelian makanan, validasi skor latihan, serta posisi/kecepatan lomba dihitung dan divalidasi di server. |
| **`NFR-03`** | **Anti-Exploit & Anti-Macro** | Klien hanya mengirim niat aksi (`Slow/Run/Sprint`, waktu reaksi, input *mini-game*), tidak pernah mengirim angka posisi, kecepatan, atau hadiah. Mekanik 3 tombol secara alami kebal *auto-clicker*. |
| **`NFR-04`** | **Konsistensi Multiplayer & Bot** | Manusia dan Bot menggunakan simulator fisika lari yang identik di server (`20 Hz`), dengan interpolasi visual halus (`60 FPS`) di sisi klien agar *photo-finish* konsisten bagi semua pemain. |
| **`NFR-05`** | **Paritas Kontrol PC & Mobile** | Seluruh HUD ATDC, 5 *Core Mini-Games*, dan kontrol lomba 3 tombol wajib nyaman dimainkan dengan keyboard+mouse maupun layar sentuh Mobile. |
| **`NFR-06`** | **Anti-Softlock Total** | Tidak boleh ada kondisi di mana pemain tidak mampu makan, menyembuhkan cedera, atau mengikuti lomba untuk mendapatkan `Cash`. |
| **`NFR-07`** | **Performa Klien** | Lingkungan ATDC + Stadion 400m beserta 8 pelari aktif berjalan stabil pada `>= 60 FPS` di PC kelas menengah dan `>= 30–60 FPS` pada perangkat Mobile standar Roblox. |
| **`NFR-08`** | **Modularitas Multi-Sport & Multi-Place** | Kode ditulis dalam Luau `--!strict` modular berbasis konfigurasi sehingga cabang olahraga baru dan pemisahan Place via `WorldTeleportAdapter` dapat ditambahkan tanpa menulis ulang sistem inti. |

---

## 9. Risiko Produk & Rencana Mitigasi

| Risiko | Dampak | Mitigasi Terkunci |
|---|---|---|
| **Server Kosong saat Peluncuran** | Pemain tidak bisa bertanding dan tidak memperoleh `Cash`. | Sistem **Stat-Mirrored Autonomous Bots** mengisi jalur kosong otomatis dalam `10 detik` (atau instan lewat tombol *Start Now*). |
| **Inflasi atau Kemacetan Ekonomi** | Pemain terlalu cepat kaya atau malah kehabisan uang untuk berlatih. | Seluruh biaya & hadiah ditempatkan pada `EconomyConfig` terpusat agar mudah dituning; pendaftaran *Amateur Heat* gratis + *Participation Reward* menutup biaya makan dan latihan. |
| **Kelelahan Jari / Kebosanan Lomba** | Retensi turun setelah 5–10 pertandingan. | Menggunakan sistem taktis **3 Tombol Interdependen (`Slow / Run / Sprint`)** alih-alih *spam* tombol, ditambah 2 variasi jarak (100m vs 400m) dengan taktik berbeda. |
| **Kelebihan Lingkup Solo Dev** | MVP tidak kunjung selesai. | Mengunci MVP pada 1 Place, 5 Core Drills, 1 mata uang `Cash`, dan 1 cabang olahraga (Lari 100m & 400m) sementara fitur Fase 2 disiapkan hanya sebagai *hook* skema data. |
