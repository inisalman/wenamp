# Wenamp — Master Planning Documentation

> **Visi Produk:** Menghadirkan pengalaman pemutar musik legendaris **Winamp 2.x era 2000-an** (native macOS, pixel-perfect, full `.wsz` skin, 10-band EQ, real-time visualizer) yang ditenagai oleh backend streaming **YouTube Music & YouTube** yang diadaptasi dari `sozercan/kaset`, plus dukungan penuh koleksi audio lokal dari `wishval/wamp`.

---

## 1. Ringkasan Eksekutif & Strategi Dasar

### Mengapa Kombinasi Ini Ideal?
Kedua proyek referensi memiliki kecocokan arsitektur dan lisensi yang sangat tinggi:

| Aspek | `sozercan/kaset` | `wishval/wamp` | Sinergi di **Wenamp** |
| :--- | :--- | :--- | :--- |
| **Platform & Bahasa** | Native macOS — Swift 6.2+ & SwiftUI | Native macOS — Swift & AppKit | 100% Native Swift (AppKit + SwiftUI hybrid), nol Electron/Chromium bloat |
| **Build System** | Swift Package Manager (`Package.swift`) | Xcode Project (`Wamp.xcodeproj`) | Menggunakan `Package.swift` (SwiftPM) agar modular & mudah dibuild/ditest |
| **Playback Core** | InnerTube API + `SingletonPlayerWebView` (`WKWebView`) | `AVAudioEngine` (MP3/FLAC/WAV/CUE) | Unified `PlaybackBackend` (utama: YouTube Music/YouTube; sekunder: file lokal) |
| **Audio DSP** | `EqualizerAudioEngine` (Core Audio Process Tap pada WebKit GPU subprocess + 6-band RBJ `BiquadFilter`) | 10-band EQ + Preamp + 32-bin `vDSP` FFT Visualizer | **Terobosan kunci:** Reuse Core Audio Process Tap Kaset → upgrade ke **10-band EQ + Preamp** + **Real-Time FFT Visualizer** (DRM-safe, tanpa hack Web Audio CORS!) |
| **Tampilan & Skin** | Modern SwiftUI (`MainWindow`, `Sidebar`, `PlayerBar`) | Classic Winamp 2.x (`.wsz` skin parser, sprite sheets, `region.txt`, `viscolor.txt`, `pledit.txt`, Double Size 2×) | Porting engine `.wsz` & window AppKit Wamp sebagai UI utama, plus **Skinned Media Library & Lyrics** berbasis `gen.bmp` |
| **Lisensi** | MIT License | MIT License | Kompatibel penuh (wajib cantumkan atribusi & file `LICENSE` kedua repo) |

### Keputusan Arsitektur Utama
**Pendekatan terpilih: Basis `sozercan/kaset` (Backend & Core Services) + Porting UI/Skin Engine `wishval/wamp`.**

Alasan:
1. Bagian tersulit dan paling rawan pecah di proyek ini adalah **integrasi YouTube Music** (autentikasi Google `SAPISIDHASH`, parsing InnerTube API, manajemen sesi cookie `WKWebView`, ad-handling, queue sync, dan Core Audio Process Tap pada WebKit GPU subprocess). Kaset sudah memecahkan seluruh masalah ini secara matang.
2. Arsitektur Clean Architecture Kaset (`Models/`, `Services/`, `ViewModels/`, `Views/`) memisahkan business logic dari UI secara rapi, sehingga kita dapat menempelkan layer UI AppKit Winamp (`WinampUI` module) langsung ke `PlayerService`, `EqualizerService`, `YTMusicClient`, dan `AuthService`.
3. Kita bahkan tetap bisa menyediakan opsi **Mode Switcher** (Winamp Mode sebagai default, dengan opsi berpindah ke Modern Kaset View tanpa memutus playback).

---

## 2. Target Lingkungan & Prasyarat Development

Hasil pengecekan mesin development saat ini:
- **OS:** macOS 27.3 (Apple Silicon `arm64`)
- **Toolchain terpasang:** Apple Swift 6.4 (`CommandLineTools`)
- **Catatan Penting (`xcodebuild`):** Saat ini **Xcode.app belum terpasang** (baru ada Command Line Tools).
  - Kompilasi & unit test modul SwiftPM (`swift build`, `swift test`) dapat dijalankan langsung memakai Command Line Tools.
  - Untuk packaging `.app` bundle, Asset Catalog (`.xcassets`), codesigning/notarization, dan profiling Instruments (Audio DSP & memory), disarankan menyiapkan **Xcode** atau menggunakan script bundler SwiftPM → `.app` (`scripts/bundle-app.sh`) untuk iterasi cepat di tahap awal.
- **Target Minimum Deployment:** macOS 15.4+ (mengikuti Kaset & dukungan penuh Core Audio Process Tap `CATapDescription` yang stabil sejak macOS 14.2+).

---

## 3. Spesifikasi Fitur Lengkap (Full Feature Matrix)

### A. Winamp 2.x Classic UI & `.wsz` Skin Engine
- [ ] **Full `.wsz` Skin Archive Loader** (unpack via `ZIPFoundation`, validasi atomik, hot-reload tanpa restart app).
- [ ] **Built-in Default Skin:** Skin klasik bergaya Winamp 2.x (termasuk fallback jika skin kustom tidak menyertakan file tertentu).
- [ ] **Sprite & Config Support Penuh:**
  - Main Window: `main.bmp`, `cbuttons.bmp`, `titlebar.bmp`, `posbar.bmp`, `volume.bmp`, `balance.bmp`, `shufrep.bmp`, `monoster.bmp`, `numbers.bmp`, `text.bmp`, `playpaus.bmp`.
  - Equalizer Window: `eqmain.bmp`, `eq_ex.bmp`.
  - Playlist Window: `pledit.bmp`, `pledit.txt`.
  - Generic/Extension Windows: `gen.bmp`, `genex.bmp` (untuk Media Library, Lyrics, Video, Skin Browser).
  - Visualizer & Shapes: `viscolor.txt`, `region.txt` (non-rectangular window masking, hardened terhadap file corrupt/malformed).
- [ ] **Skin Manager & Browser:** Pilih skin tersimpan, drag-and-drop `.wsz` langsung ke window untuk ganti skin instan, dukungan folder `~/Library/Application Support/Wenamp/Skins/`.
- [ ] **Pixel-Perfect Scaling:** Mode **1×** (275px klasik) dan **Double Size 2× (`⌘⇧D`)** dengan *nearest-neighbor interpolation* agar tetap tajam di layar Retina.
- [ ] **Magnetic Window Docking & Snapping:** Main, EQ, Playlist, Media Library, dan Lyrics otomatis menempel ke tepi satu sama lain & tepi layar; menggeser Main Window ikut menggeser semua window yang ter-dock.
- [ ] **Window Shade Mode:** Lipat Main Window (`275×14`), EQ Window (`275×14`), dan Playlist Window menjadi strip tipis dengan kontrol playback mini.
- [ ] **Classic Clutterbar (`O-A-I-D-V`):**
  - `O` — Preferences / Options
  - `A` — Always on Top (`⌘T`)
  - `I` — Track / Stream Info (`⌘I`)
  - `D` — Double Size 2× (`⌘⇧D`)
  - `V` — Visualizer Mode & Settings
- [ ] **Marquee Display & Indicators:** Scrolling bitmap font (`text.bmp`) untuk `Artist - Title (mm:ss)`, waktu berjalan/sisa (klik untuk toggle elapsed/remaining), badge kualitas stream (kbps/kHz/Stereo) & indikator sumber (`YTM` / `YT` / `FILE`).

### B. YouTube Music & YouTube Full Integration (Core Kaset)
- [ ] **Google Account Auth:** Login persistent via `WKWebView` modal (mendukung 2FA, passkey, switching akun, status Free & Premium).
- [ ] **Dual Source Support:** YouTube Music (`.music` default) & YouTube (`.video`).
- [ ] **Winamp Media Library Window (`Alt+L`, Skinned `gen.bmp` + `pledit.txt`):**
  - **Home & Explore:** Quick Picks, Listen Again, Charts, Moods & Genres, New Releases.
  - **Search + Live Suggestions:** Filter Songs, Albums, Artists, Playlists, Videos, Podcasts.
  - **Your Library:** Liked Songs, Saved Playlists, Saved Albums, Subscribed Artists, History.
  - **Aksi Langsung:** Double-click untuk play, klik kanan → *Play Next*, *Add to Playlist Queue*, *Start Radio*, *Like/Dislike*, *Add to YTMusic Playlist*, *Copy Link*.
  - **Playlist CRUD:** Buat, rename, hapus playlist YouTube Music; tambah/hapus lagu dari playlist akun.
- [ ] **Playback & Queue Management:**
  - Background audio tetap aktif walau seluruh window ditutup (berjalan di Menu Bar).
  - **Tri-State Shuffle:** Off → Standard Shuffle → **Smart Shuffle** (rekomendasi otomatis dari Kaset).
  - **Repeat Mode:** Off → Repeat All → Repeat One.
  - **Balance (Pan L/R) & Volume Control:** Terhubung langsung ke DSP audio engine agar slider Balance khas Winamp benar-benar berfungsi!
  - **Like / Dislike cepat** langsung dari Main Window / Shortcut / Menu Bar.
- [ ] **Lyrics Window (`Alt+Y`, Skinned `gen.bmp`):** Menampilkan lirik tersinkronisasi (*synced lyrics*) dengan auto-scroll & plain lyrics dari Kaset.
- [ ] **Video / Music Video Window (`Alt+V`, Skinned `gen.bmp`):** Opsional untuk menampilkan video YouTube / MV saat dibutuhkan, termasuk dukungan Picture-in-Picture (PiP).

### C. Real-Time Audio DSP: 10-Band Equalizer & Visualizer
- [ ] **Native Core Audio Process Tap (DRM-Safe):** Memperluas `EqualizerAudioEngine` milik Kaset untuk menangkap stream PCM langsung dari WebKit GPU subprocess (plus routing dari `AVAudioEngine` untuk file lokal).
- [ ] **Classic Winamp 10-Band Equalizer + Preamp:**
  - Preamp: `-12 dB` hingga `+12 dB` + soft-clipping protection.
  - 10 Band Frekuensi Klasik Winamp: `60 Hz`, `170 Hz`, `310 Hz`, `600 Hz`, `1 kHz`, `3 kHz`, `6 kHz`, `12 kHz`, `14 kHz`, `16 kHz`.
  - Toggle `ON` / `AUTO`, tombol reset/zero, dan **Live Frequency Response Curve** di area grafik EQ.
  - **Preset Manager:** Built-in Winamp classic presets (Rock, Pop, Classical, Techno, Full Bass & Treble, Club, Live, Soft, Laptop/Headphones, dll.), simpan custom preset, serta **Import/Export format `.eqf`** klasik Winamp!
- [ ] **Real-Time Audio Visualizer (60 FPS, Zero-Allocation Audio Thread):**
  - Lock-free SPSC ring buffer dari `AudioDeviceIOProc` ke renderer.
  - FFT via Apple **Accelerate (`vDSP`)** dengan log-frequency binning & smoothing decay ala Winamp.
  - 3 Mode (klik area visualizer untuk berganti):
    1. **Spectrum Analyzer** (bar + peak-hold jatuh perlahan, 100% mengikuti palet `viscolor.txt`).
    2. **Oscilloscope** (waveform real-time dari PCM buffer, mengikuti palet `viscolor.txt`).
    3. **Off** (mode hemat daya).

### D. Winamp Playlist Editor (`Alt+E`)
- [ ] **Classic Tiled Resizing:** Resize dalam grid `25px × 29px` (minimal `275×116`) menggunakan sprite `pledit.bmp`.
- [ ] **Unified Queue View:** Menampilkan antrian aktif dengan durasi, indikator sumber (`[YTM]`, `[YT]`, `[FLAC]`), dan highlight lagu yang sedang diputar.
- [ ] **Jump to File (`J`):** Pop-up super cepat untuk filter lagu di queue saat ini **sekaligus** tab/shortcut untuk langsung search lagu baru di YouTube Music!
- [ ] **Drag & Drop:** Reorder lagu, drag lagu dari Media Library, drop URL YouTube/YTMusic, drop file audio lokal / folder / `.m3u` / `.pls` / `.cue`.
- [ ] **Classic Bottom Bar (`ADD`, `REM`, `SEL`, `MISC`, `LIST OPTS`):**
  - `ADD`: Add URL YouTube/YTMusic, Add dari Library, Add File/Folder Lokal.
  - `REM`: Remove selected, Crop selected, Remove All, Remove Duplicates.
  - `SEL`: Select All, Select None, Invert Selection.
  - `MISC`: Sort by Title/Artist/Duration/Reverse/Randomize, Track Info.
  - `LIST OPTS`: Load/Save ke YouTube Music Playlist atau export `.m3u`/`.pls`.

### E. Dual-Source Local Audio (Full Synergy dari `wishval/wamp`)
- [ ] **Local Audio Engine (`AVAudioEngine`):** Mendukung MP3, AAC, M4A, FLAC, WAV, AIFF, ALAC.
- [ ] **Gapless Playback & CUE Sheet Parser:** Support `.cue` eksternal maupun FLAC-embedded CUE sheets (membelah album FLAC besar menjadi virtual tracks di Playlist Editor).
- [ ] **Mixed Queue:** Satu Playlist Editor bisa memutar campuran lagu YouTube Music dan file audio lokal secara berurutan tanpa jeda konfigurasi, keduanya melewati 10-band EQ + Visualizer yang sama.

### F. macOS Native Integration & Power-User Features
- [ ] **Classic Winamp Hotkeys:** `Z` (Prev), `X` (Play), `C` (Pause), `V` (Stop), `B` (Next), `J` (Jump to File), `←/→` (Seek ±5s), `↑/↓` (Volume), `Alt+E` (Playlist), `Alt+G` (EQ), `Alt+L` (Media Library), `Alt+Y` (Lyrics), `Alt+V` (Video), `⌘⇧D` (Double Size 2×), `⌘T` (Always on Top).
- [ ] **System Media Integration:** Hardware media keys, AirPods/Bluetooth controls, Control Center `MPNowPlayingInfoCenter` (artwork, title, artist, scrub bar).
- [ ] **Menu Bar Mode:** Ikon status bar dengan mini kontrol, quick skin switcher, dan toggle show/hide seluruh jendela Winamp.
- [ ] **Automation & Extensions:** Custom URL scheme (`wenamp://`), AppleScript dictionary, macOS Shortcuts, Spotlight search (diadaptasi dari Kaset).
- [ ] **UI Mode Toggle:** Pilihan berpindah antara **Wenamp Classic Mode** (default) dan **Modern Mode** kapan saja.

---

## 4. Roadmap Implementasi Bertahap (Phased Plan)

Setiap fase menghasilkan build yang bisa dijalankan dan diverifikasi secara independen.

### Phase 0 — Setup Repositori, Referensi & Fondasi Build
**Tujuan:** Menyiapkan struktur proyek SwiftPM yang bersih, atribusi MIT, dan memastikan base Kaset dapat dikompilasi dan berjalan di macOS lokal.
- [x] Inisialisasi struktur proyek `wenamp` berbasis `Package.swift` (modular targets: `YouTubeAskCore`, `WinampSkinEngine`, `LocalAudioEngine`, `Wenamp`).
- [x] Import / adaptasi core services dari `sozercan/kaset` (`Models`, `Services/API`, `Services/Auth`, `Services/Player`, `Services/Audio`, `Services/WebKit`, `Services/Library`, `Services/Lyrics`, `Services/Scrobbling`).
- [x] Tambahkan `ZIPFoundation` sebagai dependency untuk ekstraksi `.wsz`.
- [x] Siapkan `LICENSE`, `THIRD_PARTY_NOTICES.md` (atribusi MIT untuk `sozercan/kaset`, `wishval/wamp`, dan `ZIPFoundation`), serta script bundler `scripts/bundle-app.sh` (SwiftPM → `Wenamp.app` bundle + Info.plist + entitlements untuk audio capture).
- **Kriteria Selesai (Exit Gate):** `swift build` & `swift test` (62/62 tests) sukses tanpa error; `Wenamp.app` ter-package dengan pure AppKit bootstrap window (Google Sign-In, YouTube Music search, playback, dan Core Audio EQ tap).

### Phase 1 — `.wsz` Skin Engine & Winamp Main Window
**Tujuan:** Menghadirkan tampilan ikonik Winamp 2.x Main Window yang terhubung penuh ke `PlayerService` Kaset.
- [x] Porting & adaptasi `SkinManager`, `SkinModel`, `SkinProvider`, parser sprite bitmap (`main.bmp`, `cbuttons.bmp`, `titlebar.bmp`, `posbar.bmp`, `volume.bmp`, `balance.bmp`, `shufrep.bmp`, `monoster.bmp`, `numbers.bmp`, `text.bmp`, `playpaus.bmp`), serta `region.txt` masking.
- [x] Built-in original default skin **Wenamp Neo-Retro** (berdasarkan spesifikasi Wonder Design di `docs/design/DESIGN_SPEC.md` & `tokens.json`) dengan fallback per-aset penuh untuk skin `.wsz` kustom.
- [x] Implementasi `MainPlayerWindow` (borderless `NSWindow`, `275×116`, custom drag area, pixel-perfect 1× & Double Size 2×).
- [x] Implementasi kontrol interaktif: Prev/Play/Pause/Stop/Next/Eject, Seek bar, Volume slider 12-cell, Balance slider, Shuffle (tri-state) & Repeat buttons, Clutterbar (`O-A-I-D-V`), Shade Mode (`275×14`), dan scrolling marquee (`SF Mono` / `text.bmp`).
- [x] Binding dua arah ke `WenampPlaybackCoordinator` (`PlayerService` Kaset + `LocalAudioPlayer`) + keyboard shortcuts (`Z/X/C/V/B`, `⌘⇧D`, `⌘T`).
- **Kriteria Selesai (Exit Gate):** User dapat memutar/kontrol lagu YouTube Music dari Winamp Main Window, mengganti skin `.wsz` secara live (termasuk skin dengan bentuk non-kotak `region.txt`), toggle Shade Mode, dan toggle Double Size 2×.

### Phase 2 — Real-Time Audio DSP: 10-Band EQ + Preamp + Visualizer
**Tujuan:** Audio benar-benar hidup—visualizer gerak akurat mengikuti musik YouTube Music & 10-band EQ mengubah suara secara real-time.
- [x] Upgrade `EqualizerAudioEngine` (Core Audio Process Tap Kaset) dari 6-band menjadi **10-band Winamp frequencies + Preamp + Stereo Balance (Pan)** menggunakan RBJ `BiquadFilter` + soft limiter.
- [x] Tambahkan lock-free SPSC ring buffer (`AudioRingBuffer`) di `AudioDeviceIOProc` untuk mengalirkan stereo PCM frames ke `SpectrumAnalyzerEngine` (`Accelerate` / `vDSP` FFT) tanpa alokasi memori di real-time audio thread.
- [x] Implementasi `WenampSpectrumView` (Spectrum Analyzer 19-band & 8-band shade dengan falling peak dots + Oscilloscope + Off, diwarnai dinamis dari token Neo-Retro / `viscolor.txt`).
- [x] Implementasi `EqualizerWindow` (`275×116` + Shade `275×14`, sprite `eqmain.bmp`/`eq_ex.bmp`, 10 slider + preamp, live spline graph, built-in presets, import/export `.eqf`, dan banner Audio Tap Permission).
- [x] Implementasi `WindowDockingGeometry` & `WenampWindowCoordinator` (magnetic snapping 0pt antar window, linked cluster dragging, Shade vertical reflow).
- **Kriteria Selesai (Exit Gate):** Memutar lagu YouTube Music menghasilkan gerakan Spectrum/Oscilloscope yang responsif dengan CPU usage rendah (<5% overhead) dan pergeseran slider 10-band EQ / Balance terdengar nyata tanpa glitch/crackling.

### Phase 3 — Winamp Playlist Editor & Queue Integration
**Tujuan:** Manajemen antrian YouTube Music yang otentik ala Winamp Playlist Editor.
- [x] Implementasi `PlaylistEditorWindow` (tiled resize `25×29`, Empty Queue drop state, warna & font Neo-Retro / `pledit.txt`, Shade Mode, magnetic docking).
- [x] Sinkronisasi penuh dengan `WenampPlaybackCoordinator` (play track, drag-and-drop reorder, remove, crop, sort, Smart Shuffle indicator, Radio).
- [x] Implementasi **Jump to File (`J`)**: filter instan queue aktif + quick action langsung cari lagu di YouTube Music.
- [x] Implementasi classic bottom menu buttons (`ADD`, `REM`, `SEL`, `MISC`, `LIST OPTS`), termasuk drop URL YouTube/YTMusic & export `.m3u8` langsung dari Playlist Editor.
- **Kriteria Selesai (Exit Gate):** User bisa drag-drop urutan lagu, klik ganda lagu di playlist, cari cepat via `J`, dan mengimpor/menyimpan playlist langsung dari jendela Playlist Editor.

### Phase 4 — Skinned Media Library, Lyrics & Video Window (`gen.bmp`)
**Tujuan:** Seluruh ekosistem browse, search, library, lirik, dan MV YouTube Music bisa diakses tanpa meninggalkan estetika Winamp 2000-an.
- [x] Implementasi borderless Neo-Retro companion chrome (ikut magnetic docking, Shade Mode, & Double Size 2×, mengikuti palet `pledit.txt` saat skin `.wsz` aktif).
- [x] **Media Library Window (`Alt+L`):**
  - Sidebar navigasi klasik (Home, Explore, Search, Liked Songs, Playlists, Albums, Artists, History, Local Music).
  - Real-time search + live search suggestions + filter tabs (`Songs / Albums / Artists / Playlists / Videos / Podcasts`) + hover Like / Add to Queue + aksi klik kanan lengkap (Play Next, Dislike, Add to YTMusic Playlist, Copy Link, Playlist CRUD create/rename/delete/remove track).
  - Status login akun Google & tombol Sign In / Sign Out.
- [x] **Synced Lyrics Window (`Alt+Y`):** Synced lyrics dengan auto-scroll (`SYNC ON`), highlight baris aktif phosphor, click-to-seek, dan playback seek rail.
- [x] **Skin Switcher Window (`O`):** Preview shelf built-in + `.wsz` terpasang dan live loader `.wsz`.
- [x] **Video / MV Pane (`Alt+V`) + PiP:** Embed live video dari `SingletonPlayerWebView` di shared pane Landscape + floating always-on-top resizable PiP window (`POP OUT PiP` / `DOCK`) + native WebKit PiP trigger tanpa memutus audio.
- **Kriteria Selesai (Exit Gate):** User bisa 100% mencari lagu baru, mengelola antrian YouTube Music, membaca lirik tersinkron, dan mengganti `.wsz` skin dalam tampilan Neo-Retro / Winamp.

### Phase 5 — Dual-Source Local Audio (`AVAudioEngine` + CUE/FLAC) & Unified Queue
**Tujuan:** Melengkapi fitur lokal milik `wishval/wamp` agar **Wenamp** menjadi pemutar musik all-in-one (streaming + koleksi lokal).
- [x] Abstraksi `WenampPlaybackCoordinator` yang mengorkestrasi dua backend: YouTube Music (`PlayerService` / `SingletonPlayerWebView`) dan `LocalAudioPlayer` (`AVAudioEngine`).
- [x] Porting CUE sheet parser (external & FLAC-embedded `CUESHEET`), metadata reader, dan playback segmen virtual track untuk file lokal.
- [x] Routing output `LocalAudioPlayer` ke 10-band EQ, Balance, Preamp, dan `AudioRingBuffer` FFT Visualizer yang sama.
- [x] Dukungan drag-and-drop folder/file audio lokal & `.m3u`/`.pls`/`.cue` ke Playlist Editor, tercampur mulus dengan track YouTube Music.
- **Kriteria Selesai (Exit Gate):** Playlist berisi kombinasi lagu YouTube Music + album FLAC+CUE lokal dapat berputar berurutan (auto-advance) dengan EQ & Visualizer konsisten.

### Phase 6 — Polish, macOS System Integration, Mode Switcher & Packaging
**Tujuan:** Stabilitas harian, integrasi penuh macOS, dan distribusi `.dmg` yang rapi.
- [x] Menu Bar controller (`NSStatusItem`) + Skin Switcher + Audio Tap Permission flow + Classic Global/Window Hotkeys.
- [ ] Preferences window lengkap & Mode Switcher (Classic ↔ Modern) + verifikasi end-to-end URL scheme (`wenamp://`), AppleScript, dan Shortcuts.
- [ ] Audit performa live & penanganan edge-case audio device switching di perangkat nyata.
- [x] Automated test suite (unit test `.wsz`/`region.txt`/`.eqf`/`.cue`/`.m3u`/`.pls` parsers, FFT spectrum analyzer, ring buffer, dan docking geometry math).
- [x] Script packaging `.dmg` (`scripts/create-dmg.sh`).
- **Kriteria Selesai (Exit Gate):** App siap pakai harian, nol crash pada skin rusak atau pergantian audio output device (AirPods ↔ Speaker), dan `.dmg` build berjalan mulus.

---

## 5. Analisis Risiko & Strategi Mitigasi

| Risiko | Dampak | Mitigasi |
| :--- | :--- | :--- |
| **Core Audio Process Tap Permission (macOS System Audio Recording prompt)** | Visualizer & 10-band EQ tidak aktif jika user menolak izin audio capture | Sediakan onboarding/prompt yang jelas mengapa izin dibutuhkan; sediakan **graceful fallback** (playback tetap lancar via `WKWebView` meski tap belum diizinkan, visualizer menampilkan status non-aktif/idle tanpa crash). |
| **Audio Device Switching (AirPods / Bluetooth / HDMI disconnect)** | Audio tap macet atau suara hilang saat output device berubah | Dengarkan notifikasi `kAudioHardwarePropertyDefaultOutputDevice` di `EqualizerAudioEngine`, rebuild aggregate device secara aman dengan debounce & retry. |
| **Perubahan Internal InnerTube API YouTube** | Search / Library / Playback error sewaktu-waktu | Pertahankan isolasi modul `YouTubeAskCore` & `Services/API` tetap dekat dengan struktur upstream `sozercan/kaset` agar mudah sinkronisasi patch upstream. |
| **Skin `.wsz` Kustom Tidak Lengkap / Corrupt (`region.txt`, BMP non-standar)** | UI glitch atau crash saat load skin klasik dari internet (Winamp Skin Museum) | Gunakan fallback per-aset ke default skin, parser `region.txt` defensif dengan batas koordinat valid, dan decode BMP/PNG toleran (banyak `.wsz` lama sebenarnya berisi file `.bmp` yang isinya JPEG/PNG atau case-insensitive filename). |
| **Retina Blurry Scaling pada Bitmap Winamp** | Tampilan retro jadi buram di layar macOS HiDPI | Paksa `CALayer.magnificationFilter = .nearest` dan `NSGraphicsContext.imageInterpolation = .none` di seluruh renderer sprite untuk mode 1× dan 2×. |
| **Perbedaan Lifecycle AppKit (Winamp) vs SwiftUI (Kaset)** | Memory leak, window focus aneh, atau state tidak sinkron | Gunakan `@Observable` / Combine adapter layer tipis (`WinampPlayerBridge`) sebagai single source of truth; semua window AppKit dikelola satu `WinampWindowCoordinator`. |

---

## 6. Lisensi, Atribusi & Trademark

Karena **Wenamp** mengadaptasi kode dan konsep dari dua proyek open-source berlisensi **MIT**:
1. Sertakan file `LICENSE` (MIT) untuk **Wenamp**.
2. Sertakan file `THIRD_PARTY_NOTICES.md` yang mencantumkan copyright notice dan teks lisensi MIT lengkap dari:
   - `sozercan/kaset` (`Copyright (c) 2025 sozercan`)
   - `wishval/wamp`
   - `ZIPFoundation` (dan Sparkle jika diaktifkan)
3. Cantumkan disclaimer di `README.md` bahwa **Wenamp** adalah proyek open-source independen dan tidak berafiliasi dengan Winamp (Llama Group), Google/YouTube, maupun author resmi Kaset/Wamp.
4. Untuk default skin bawaan & app icon, gunakan aset retro original bebas lisensi (bukan menyalin bitmap default Winamp milik Nullsoft/Llama Group atau logo resmi YouTube Music), sementara pengguna bebas memuat file `.wsz` pihak ketiga milik mereka sendiri.

---

> **Dokumen Terkait:** Lihat [ARCHITECTURE.md](./ARCHITECTURE.md) untuk blueprint teknis mendalam (diagram arsitektur, pipeline Core Audio DSP, spesifikasi modul `.wsz`, dan kontrak bridge antar layer).
