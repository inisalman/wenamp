# Wenamp — Master Planning Documentation

> **Status:** `v0.1.0` — Phases 0–6 Complete (`78/78` unit tests passing, Release `Wenamp.app` & `dist/Wenamp-0.1.0.dmg` verified).
>
> **Visi Produk:** Menghadirkan pengalaman pemutar musik bergaya **Winamp 2.x Neo-Retro** (native macOS Swift 6 + AppKit, full `.wsz` skin, 10-band EQ, real-time 19-band FFT visualizer, Dark & Light themes) yang ditenagai backend streaming **YouTube Music & YouTube** (diadaptasi dari `sozercan/kaset`) sekaligus pemutaran audio lokal lossless FLAC/CUE/MP3 (`wishval/wamp`).

---

## 1. Ringkasan Eksekutif & Strategi Dasar

### Sinergi Arsitektur
| Aspek | `sozercan/kaset` | `wishval/wamp` | Implementasi di **Wenamp** |
| :--- | :--- | :--- | :--- |
| **Platform & Bahasa** | Native macOS — Swift 6 & SwiftUI | Native macOS — Swift & AppKit | 100% Native Swift 6 + AppKit (SwiftPM), nol Electron/Chromium bloat |
| **Build System** | Swift Package Manager (`Package.swift`) | Xcode Project (`Wamp.xcodeproj`) | Modular `Package.swift` (5 targets) + script bundler `.app` & `.dmg` |
| **Playback Core** | InnerTube API + `SingletonPlayerWebView` (`WKWebView`) | `AVAudioEngine` (MP3/FLAC/WAV/CUE) | Unified `WenampPlaybackCoordinator` (YouTube Music/Video + Local Audio dalam satu antrian) |
| **Audio DSP** | `EqualizerAudioEngine` (Core Audio Process Tap WebKit GPU) | 10-band EQ + Preamp + `vDSP` FFT Visualizer | **10-band RBJ Biquad EQ + Preamp + Stereo Balance + Soft Limiter** + **60fps 19-band FFT & Oscilloscope** (DRM-safe, zero-allocation audio thread) |
| **Tampilan & Skin** | Modern SwiftUI (`MainWindow`, `Sidebar`, `PlayerBar`) | Classic Winamp 2.x (`.wsz` parser, sprite sheets, `region.txt`, `viscolor.txt`, `pledit.txt`) | **Unified Landscape Workstation** + **Compact Deck Mode** + **Dark/Light/System Theme** + full `.wsz` skin engine |
| **Lisensi** | MIT License | MIT License | MIT License dengan atribusi lengkap di [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) |

### Evolusi Desain UI
Sepanjang implementasi, antarmuka Wenamp berevolusi dari jendela terpisah klasik menjadi **Unified Neo-Retro Landscape Workstation** (`720×450` logical @ `1.6×` default) berdasarkan desain resmi Wonder Design ([DESIGN_SPEC.md](design/DESIGN_SPEC.md)):
- Satu jendela utama borderless tanpa celah (0pt seams): Full-width Main Player di atas, collapsible 10-band EQ Drawer di tengah, dan Library Frame (rail navigasi kiri + shared right-hand pane untuk Catalog / Queue / Synced Lyrics / Video) di bawah.
- Pengguna dapat beralih kapan saja ke **Compact Deck (Player Only)** atau **Window Shade** strip mode, mengganti tema **Dark / Light / System (`⌘⇧L`)**, mengatur skala **Compact / Normal / Large**, maupun memuat skin klasik `.wsz` pihak ketiga secara live.

---

## 2. Target Lingkungan & Toolchain

- **Target Minimum Deployment:** macOS 15.4+ (dukungan penuh Core Audio Process Tap `CATapDescription`).
- **Toolchain:** Swift 6+ via Xcode atau macOS Command Line Tools (`swift build`, `swift test`).
- **Packaging:**
  - `scripts/bundle-app.sh` — membangun `Wenamp.app` lengkap dengan `Info.plist`, `AppIcon.icns`, `Wenamp.sdef`, resource bundle, dan ad-hoc entitlements signing.
  - `scripts/create-dmg.sh` — menghasilkan installer `dist/Wenamp-0.1.0.dmg` (drag-to-Applications layout) terverifikasi `hdiutil verify`.

---

## 3. Spesifikasi Fitur Lengkap (Full Feature Matrix)

### A. Neo-Retro UI, Tema Dark/Light & `.wsz` Skin Engine
- [x] **Full `.wsz` Skin Archive Loader** (ekstraksi in-memory via `ZIPFoundation`, lookup case-insensitive, validasi atomik, hot-reload instan).
- [x] **Built-in Default Theme (Wenamp Neo-Retro Dark & Light):** *Obsidian Graphite Dark* & *Brushed Silver Light* (dengan mode *Follow System* + toggle `LIGHT`/`DARK` di player & `⌘⇧L`), serta fallback per-aset penuh untuk skin `.wsz` kustom.
- [x] **Sprite & Config Support:** `main.bmp`, `cbuttons.bmp`, `titlebar.bmp`, `posbar.bmp`, `volume.bmp`, `balance.bmp`, `shufrep.bmp`, `monoster.bmp`, `numbers.bmp`, `text.bmp`, `playpaus.bmp`, `eqmain.bmp`, `eq_ex.bmp`, `pledit.bmp`, `pledit.txt`, `gen.bmp`, `viscolor.txt`, `region.txt` (hardened terhadap file corrupt/malformed).
- [x] **Skin Manager & Browser:** Pilih skin built-in atau tersimpan di `~/Library/Application Support/Wenamp/Skins/`, drag-and-drop `.wsz` langsung ke jendela untuk ganti skin instan.
- [x] **Retina-Crisp UI Scaling:** Mode **Compact (`1.35×`)**, **Normal (`1.6×`)**, dan **Large (`1.85×`, `⌘⇧D`)** + nearest-neighbor rendering untuk sprite `.wsz`.
- [x] **Unified Window & Docking Geometry:** Jendela Landscape terpadu 0pt-seam dengan magnetic screen-edge snapping (`WindowDockingGeometry`), **Compact Deck Mode (Player Only)**, serta **Window Shade Mode** strip mini.
- [x] **Classic Clutterbar (`O-A-I-D-V`):**
  - `O` — Options Menu (`Preferences...`, `Skin Switcher...`, `Compact Deck`, `Theme`)
  - `A` — Always on Top (`⌘T`)
  - `I` — Track / Stream Info (`⌘I`)
  - `D` — Toggle Large UI Scale (`⌘⇧D`)
  - `V` — Cycle Visualizer Mode (`Spectrum / Oscilloscope / Off`)
- [x] **Wide LCD Display & Indicators:** Scrolling marquee `Artist - Title (mm:ss)`, 7-segment elapsed/remaining clock (klik untuk toggle), bitrate/sample-rate/Stereo badge, serta source badge (`YTM` / `YT` / `FLAC` / `MP3` / `POD`).

### B. YouTube Music & YouTube Full Integration
- [x] **Google Account & Brand Channel Auth:** Login persistent via WebKit modal (2FA/passkey) + Brand Channel switcher di Preferences.
- [x] **Dual Source Support:** YouTube Music (`.youtubeMusic`) & YouTube Video (`.youtubeVideo`).
- [x] **Integrated Media Library (`Alt+L`):**
  - **Browse:** Home, Explore, Search + **Live Search Suggestions**, filter tabs (`Songs`, `Albums`, `Artists`, `Playlists`, `Videos`, `Podcasts`) & podcast show drill-down.
  - **Your Library:** Liked Songs, Saved Playlists, Albums, Artists, History, Local Music.
  - **Context Actions:** Double-click play, hover Like / Queue, klik kanan → *Play Next*, *Add to Queue*, *Start Radio*, *Like / Dislike*, *Add to YTMusic Playlist*, *Remove from This Playlist*, *Copy Link*.
  - **Playlist CRUD:** Buat (`+ NEW PLAYLIST`), rename (`RENAME`), hapus (`DELETE`), dan tambah/hapus track pada playlist YouTube Music akun.
- [x] **Playback & Queue Management:**
  - Background audio tetap aktif saat jendela ditutup (berjalan dari Menu Bar).
  - **Tri-State Shuffle:** Off → Shuffle → **Smart Shuffle**.
  - **Repeat Mode:** Off → Repeat All → Repeat One.
  - **Volume & Stereo Balance (L/R Pan):** Terhubung langsung ke DSP engine untuk YouTube Music maupun audio lokal.
  - **Like / Dislike cepat** langsung dari Main Player & context menu.
- [x] **Synced Lyrics Pane (`Alt+Y`):** Time-synced lyrics dengan auto-scroll (`SYNC ON`), phosphor active highlight, click-to-seek, dan plain lyrics fallback (`YTMusic` + `LRCLib`).
- [x] **Video / MV Pane (`Alt+V`) + PiP:** Live video playback dari `SingletonPlayerWebView` di shared pane + floating always-on-top resizable PiP window (`POP OUT PiP` / `DOCK`) + native WebKit PiP trigger tanpa memutus audio.
- [x] **Last.fm Scrobbling:** Integrasi `ScrobblingCoordinator` & `LastFMService` yang bisa dihubungkan/diatur langsung dari Preferences (`⌘,`).

### C. Real-Time Audio DSP: 10-Band Equalizer & Visualizer
- [x] **Native Core Audio Process Tap (DRM-Safe):** Menyadap stream PCM WebKit GPU subprocess + output `AVAudioEngine` lokal.
- [x] **Classic Winamp 10-Band Equalizer + Preamp (`Alt+G`):**
  - Preamp `-12 dB` s/d `+12 dB` + soft limiter anti-clipping.
  - 10 band frekuensi klasik: `60 Hz`, `170 Hz`, `310 Hz`, `600 Hz`, `1 kHz`, `3 kHz`, `6 kHz`, `12 kHz`, `14 kHz`, `16 kHz`.
  - Toggle `ON` / `AUTO`, tombol `ZERO`, live frequency response spline curve.
  - **Preset Manager:** Built-in Winamp presets, simpan/hapus **Custom Presets**, dan **Import/Export `.eqf`** biner Winamp v1.1.
- [x] **Real-Time Audio Visualizer (60 FPS, Zero-Allocation Audio Thread):**
  - Lock-free SPSC ring buffer (`AudioRingBuffer`) ke Apple Accelerate `vDSP` FFT (`SpectrumAnalyzerEngine`).
  - 3 Mode (klik layar visualizer atau Clutterbar `V`): **19-band Spectrum Analyzer** (peak-hold dots), **Oscilloscope**, dan **Off**.

### D. Queue & Playlist Editor (`Alt+E`)
- [x] **Unified Queue Pane:** Menampilkan antrian aktif campuran YouTube Music & audio lokal dengan durasi, badge sumber, dan highlight track aktif tanpa kedip (*zero-flicker table hover*).
- [x] **Jump to File (`J`):** Filter instan queue aktif sekaligus quick-search langsung ke YouTube Music.
- [x] **Drag & Drop:** Reorder track di antrian, drop URL YouTube/YTMusic, drop file/folder audio lokal, `.cue`, `.m3u`/`.m3u8`, `.pls`, dan `.wsz`.
- [x] **Classic Bottom Bar (`ADD`, `REM`, `SEL`, `MISC`, `LIST OPTS`):** Add Files/URL/Catalog, Remove/Crop/Deduplicate/Clear, Select All/None/Invert, Sort/Reverse/Randomize, Load Playlist, Export `.m3u8`.

### E. Dual-Source Local Audio (`AVAudioEngine` + CUE/FLAC)
- [x] **Local Audio Engine (`AVAudioEngine`):** Mendukung FLAC, ALAC, MP3, AAC, M4A, WAV, AIFF dengan 10-band EQ, Preamp, Stereo Balance, dan FFT tap terpadu.
- [x] **CUE Sheet & Playlist Parser:** External `.cue`, FLAC-embedded `CUESHEET` virtual tracks, `.m3u` / `.m3u8`, dan `.pls`.
- [x] **Mixed Queue & Audio Device Switching:** Auto-advance mulus antara YouTube Music dan track lokal, serta pemulihan otomatis saat perpindahan perangkat output audio (`AVAudioEngineConfigurationChange` & Core Audio output change).

### F. macOS Native Integration & Power-User Features
- [x] **Classic Winamp Hotkeys:** `Z/X/C/V/B`, `Space`, `←/→`, `↑/↓`, `J`, `⌘F`, `⌘O`, `⌘U`, `⌘I`, `⌘,`, `⌘T`, `⌘⇧L`, `⌘⇧D`, `Alt+E`, `Alt+G`, `Alt+L`, `Alt+Y`, `Alt+V`.
- [x] **System Media Integration:** Hardware media keys, AirPods/Bluetooth controls, Control Center `MPNowPlayingInfoCenter`.
- [x] **Menu Bar Controller (`NSStatusItem`):** Brand mark Wenamp dengan playback controls, pane toggles, Theme, UI Scale, Window Mode, Preferences, dan Skin Switcher.
- [x] **Preferences Window (`⌘,`) & Window Mode Switcher:** Pengaturan lengkap Appearance/Layout (`Landscape Workstation` ↔ `Compact Deck`), Playback/Audio, Google Brand Account, dan Last.fm Scrobbling.
- [x] **Automation & File Associations:** Custom URL scheme (`wenamp://play`, `playlist`, `album`, `artist`, `open`), unified AppleScript dictionary (`Wenamp.sdef`), dan Finder `CFBundleDocumentTypes` (`.wsz`, audio, `.cue`, `.m3u`, `.pls`).

---

## 4. Roadmap Implementasi Bertahap (Phased Plan)

### Phase 0 — Setup Repositori, Referensi & Fondasi Build ✅
- [x] Struktur proyek modular SwiftPM (`YouTubeAskCore`, `AudioDSP`, `WinampSkinEngine`, `LocalAudioEngine`, `Wenamp`).
- [x] Adaptasi core services `sozercan/kaset` (`Models`, `API`, `Auth`, `Player`, `Audio`, `WebKit`, `Library`, `Lyrics`, `Scrobbling`).
- [x] Integrasi `ZIPFoundation`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, `Info.plist`, `Wenamp.entitlements`, dan `scripts/bundle-app.sh`.

### Phase 1 — `.wsz` Skin Engine & Winamp Main Window ✅
- [x] Porting `SkinManager`, `SkinModel`, `SkinProvider`, parser sprite bitmap, `pledit.txt`, `viscolor.txt`, `region.txt`.
- [x] Built-in Neo-Retro theme + official Wonder Design brand logo & `AppIcon.icns`.
- [x] Borderless Main Player bar dengan kontrol playback lengkap, Seek/Volume/Balance, Shuffle/Repeat, Clutterbar, Shade Mode, dan keyboard shortcuts.

### Phase 2 — Real-Time Audio DSP: 10-Band EQ + Preamp + Visualizer ✅
- [x] Upgrade `EqualizerAudioEngine` ke **10-band Winamp frequencies + Preamp + Stereo Balance + Soft Limiter**.
- [x] Lock-free SPSC `AudioRingBuffer` + `SpectrumAnalyzerEngine` (`Accelerate / vDSP` FFT).
- [x] `WenampSpectrumView` (19-band & 8-band shade + peak dots + Oscilloscope + Off) & 10-band EQ Drawer dengan live spline, presets, dan `.eqf` import/export.

### Phase 3 — Playlist Editor & Unified Queue ✅
- [x] Unified Queue view dengan zero-flicker hover, drag-and-drop reorder, dan empty-queue drop state.
- [x] **Jump to File (`J`)** dengan filter instan queue + quick search YouTube Music.
- [x] Classic bottom bar (`ADD`, `REM`, `SEL`, `MISC`, `LIST OPTS`) + export `.m3u8`.

### Phase 4 — Integrated Media Library, Lyrics, Video/PiP & Themes ✅
- [x] Unified **Wenamp Landscape Workstation** (left rail + shared Catalog / Queue / Lyrics / Video pane) + **Light / Dark / System** theme switcher (`⌘⇧L`).
- [x] Live Search Suggestions, `Podcasts` filter & show drill-down, full right-click context menus, YouTube Music Playlist CRUD (`+ NEW PLAYLIST`, `RENAME`, `DELETE`), dan Custom EQ Presets.
- [x] Synced Lyrics pane (`Alt+Y`) dengan auto-scroll & click-to-seek.
- [x] Video / MV pane (`Alt+V`) + floating resizable PiP (`WenampVideoPiPWindow`) + native WebKit PiP trigger.

### Phase 5 — Dual-Source Local Audio (`AVAudioEngine` + CUE/FLAC) ✅
- [x] `WenampPlaybackCoordinator` menyatukan backend YouTube Music (`PlayerService`) dan `LocalAudioPlayer` (`AVAudioEngine`).
- [x] CUE sheet parser (external & FLAC-embedded `CUESHEET`), M3U/PLS parser, dan metadata loader.
- [x] Routing audio lokal ke 10-band EQ, Balance, Preamp, dan `AudioRingBuffer` FFT Visualizer yang sama.

### Phase 6 — Polish, Preferences, System Integration & Packaging ✅
- [x] Menu Bar controller (`NSStatusItem`) + Skin Switcher + Audio Tap Permission flow + Classic Hotkeys.
- [x] Native Neo-Retro **Preferences Window (`⌘,`)** (Theme, UI Scale, Landscape ↔ Compact Deck switcher, Audio Quality, Media Keys, Notifications, Core Audio Permission, Google Brand Account switcher, Last.fm Scrobbling) + Clutterbar `O` Options menu.
- [x] Unified **AppleScript** (`ScriptCommands.swift` + `Wenamp.sdef` mengendalikan YouTube Music & Local Audio), **`wenamp://` URL scheme** lengkap (`song`/`youtubeVideo`/`playlist`/`album`/`artist`), dan Finder `CFBundleDocumentTypes`.
- [x] Audio device hot-swap recovery (`AVAudioEngineConfigurationChange` pada `LocalAudioPlayer` + Core Audio device listener) & pembersihan seluruh Swift 6 compiler warning (0 warnings).
- [x] Automated unit test suite (**78/78 tests passing** di `AudioDSPTests`, `LocalAudioEngineTests`, `WinampSkinEngineTests`, `YouTubeAskCoreTests`).
- [x] Release `.dmg` packager (`scripts/create-dmg.sh` → `dist/Wenamp-0.1.0.dmg`, verified via `hdiutil verify`).

---

## 5. Analisis Risiko & Mitigasi

| Risiko | Mitigasi Terpasang |
| :--- | :--- |
| **Core Audio Process Tap Permission** | Graceful fallback: playback tetap berjalan normal via `WKWebView` meski izin belum diberikan; status & tombol `Grant Audio Access` tersedia di EQ Drawer dan Preferences (`⌘,`). |
| **Audio Device Switching (AirPods ↔ Speaker)** | `EqualizerAudioEngine` memantau default output device; `LocalAudioPlayer` menangani `AVAudioEngineConfigurationChange` secara otomatis (rebuild graph, restore EQ/volume/balance, seek kembali ke posisi terakhir). |
| **Perubahan InnerTube API YouTube** | Isolasi modul `YouTubeAskCore` & `Services/API` tetap sejajar dengan struktur `sozercan/kaset` agar mudah mengikuti patch upstream. |
| **Skin `.wsz` Tidak Lengkap / Corrupt** | Fallback per-aset ke default theme, parser `region.txt` defensif, dan case-insensitive archive lookup. |
| **Resource Crash pada Packaged `.app`** | Seluruh pemuatan aset menggunakan `PackageResourceLookup.bundle` & `Bundle.main` (tanpa unsafe `Bundle.module`). |

---

> **Dokumen Terkait:** [ARCHITECTURE.md](ARCHITECTURE.md) | [DESIGN_SPEC.md](design/DESIGN_SPEC.md) | [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)
