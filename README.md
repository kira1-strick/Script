# Redz Style Blox Fruits Finder & Server Hopper (v2.3 Patched)

Script pencari fruit, boss, Mirage/Kitsune Island, Full Moon, dan Legendary Sword Dealer untuk **Roblox - Blox Fruits**, dioptimalkan untuk **Delta Executor Mobile (Android/iOS)** & PC.

## Perubahan Utama v2.3

- **Bug 1 — Server Hop (`src/modules/hop.lua`, `src/config.lua`):**
  - Mengubah query API dari `sortOrder=Desc` ke **`sortOrder=Asc&excludeFullGames=true`** (tersedia toggle **Low-Pop (Asc) / High-Pop (Desc)** di Tab Hopper).
  - Default `MinServerPlayers = 2` dan `MaxServerPlayers = 9` (tetap dibatasi `maxPlayers - 1`) agar menghindari server penuh maupun server hampir kosong.
  - Menaikkan batas pencarian paginasi ke **`HopMaxPages = 7`** (batas paginasi Games v1 ~700 server pada `limit=100`).
  - Mengacak kandidat dalam halaman (*Fisher-Yates*) sebelum dipilih supaya tidak berebut `JobId` pertama.
- **Bug 3 — Persistensi Config (`src/core/utils.lua`, `src/modules/ui.lua`, `main.lua`, `bundle.lua`):**
  - Seluruh pengaturan UI (`WebhookURL`, `WebhookEnabled`, filter buah, semua toggle detector, `ServerSortOrder`, `AutoHop`, dll.) kini disimpan otomatis ke **`DeltaBlox_Config.json`** dan dimuat ulang saat skrip dijalankan kembali.
  - Saat `AutoStayOnFind` menemukan target dan menghentikan `AutoHop`, `Config.AutoHop = false` ikut disimpan ke `DeltaBlox_Config.json`.
  - Menambahkan tombol **Reset Saved Config** di Tab Hopper (mengembalikan nilai default & menghapus `DeltaBlox_Config.json`).
- **Bug 4 — Mitigasi HTTP 429 (`src/modules/hop.lua`, `src/config.lua`):**
  - Menyimpan kandidat server di **`serverPool`** dalam memori selama **45 detik** (`ServerPoolTTLSeconds = 45`) sehingga hop berikutnya & retry `TeleportInitFailed` tidak terus memanggil HTTP API.
  - Menyimpan `savedCursor` sementara (TTL 120 detik) agar paginasi lanjut ke halaman berikutnya tanpa mengulang halaman 1.
  - Membaca header **`Retry-After`** saat HTTP `429` dengan backoff bertingkat (`6s → 12s → 20s`), langsung menghentikan loop fetch saat terkena limit, dan menaikkan default `HopDelay` menjadi **`8` detik**.
- **Catatan Bug 2:** `queue_on_teleport` **sengaja tidak ditambahkan** karena skrip dijalankan melalui fitur **Auto Execute** Delta Mobile.

## Fitur Inti dari v2.2 (Dipertahankan Penuh)

- Exact-first + gated substring fruit matching (tanpa *false positive* `Door`/`IceCastle`/`ControlPanel`), cek atribut `OriginalName`/`FruitName`, dan tanpa fallback posisi `Vector3(0,0,0)`.
- Deteksi Boss dengan cek `Sea`, strip `[Lv. ...]`, `rip_indra True Form`, dan min `1%` HP selama hidup.
- Deteksi Mirage/Kitsune Island dengan tombol TP Live, cek `BoolValue` Full Moon (`9709149431`), serta Legendary Sword Dealer khusus Sea 2.
- Drag multitouch-safe (`activeInput` + `UserInputService.InputEnded`), validasi URL Discord Webhook + cek status HTTP `200..299`, tombol **Clear Hop Cache**, dan **Unload Script**.
- `bundle.lua` dirakit ulang langsung dari `src/**` (100% sinkron, closure-scoped).

## Cara Pakai

- **Standalone (Delta Mobile Auto Execute):** jalankan isi `bundle.lua` (atau muat via URL raw GitHub kamu).
- **Modular:** unggah folder `src/`, `main.lua`, dan `bundle.lua` ke repositori lalu jalankan `main.lua`.
- Saat pertama kali berjalan, atur `WebhookURL`, filter, lalu nyalakan `AutoHop`—pengaturan otomatis tersimpan di `DeltaBlox_Config.json` dan bertahan lintas server sampai target ditemukan.

> **Catatan keamanan:** Menggunakan executor/skrip pihak ketiga melanggar Ketentuan Layanan Roblox dan berisiko sanksi akun.
