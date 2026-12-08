---
trigger: always_on
---
# Override Proyek Roblox Luau (Pro Athlete Life)

1. **Prioritas & Batas Batch:** Urutan prioritas saat terjadi konflik adalah: **instruksi eksplisit pada prompt aktif > aturan proyek & `docs/*.md` > `agy-fast` (`rules/AGENTS.md`)**. Batasi `apply_edits` hanya untuk satu tahap atau satu tugas terfokus; dilarang menggabungkan refactor di luar ruang lingkup ke dalam batch edit.
2. **Aturan Baca Bahasa Luau (`.luau`):** `quick_outline` belum mendukung parser Luau; utamakan `batch_search` + `read_file` native Antigravity (gunakan `read_slices` hanya untuk mengintip potongan sangat kecil lintas banyak file).
   - **Eksplorasi atau edit terisolasi** pada file di atas 800 baris: gunakan `batch_search` (regex `function` / header seksi) diikuti `read_file` paralel per rentang baris (sertakan blok deklarasi tipe/state di awal file).
   - **Perbaikan lintas-state, *race condition*, atau edit banyak titik:** diperbolehkan membaca utuh via `read_file` hanya untuk **file target yang aktif diedit pada tahap berjalan (maks. 1–2 file, ukuran di bawah ~1.000 baris / 46 KB)**. Jika lebih besar, pecah dengan `read_file` per rentang baris.
   - **Edit ulang file yang sama:** cukup baca ulang rentang baris sekitar area terdampak, jangan baca utuh berulang kali.
3. **Hierarki SSOT:** Dokumen `docs/*.md` (`PRD.md`, `GDD.md`, `SRS.md`, `DATA_MODEL.md`, `TECHNICAL_ARCHITECTURE.md`, `BACKLOG.md`) adalah acuan mutlak logika domain dan Definition of Done (`--!strict`, `task.*`, `CleanupUtil`, `selene src` 0 error/warning, 100% server-authoritative). Baca dokumen terkait secara *on-demand* sesuai modul yang dikerjakan.
4. **Batas `run_checks` & `verify`:** Gunakan `run_checks` atau `apply_edits(verify)` hanya untuk perintah CLI non-interaktif (`selene src`, `stylua --check src`). JANGAN pernah menjalankan `rojo serve` atau proses watch/server di dalam `run_checks`.
5. **Verifikasi Roblox Studio MCP:** Setelah `apply_edits` menulis perubahan ke `src/`, tetap gunakan **Roblox Studio MCP** bila diminta untuk memeriksa sinkronisasi Rojo ke DataModel dan membaca panel Output Studio.