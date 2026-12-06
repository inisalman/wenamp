# Wenamp — Technical Architecture Blueprint

Dokumen ini menjabarkan arsitektur teknis **Wenamp** secara aktual: diagram sistem, pemetaan 5 target SwiftPM, pipeline Audio DSP real-time (Core Audio Process Tap + `AVAudioEngine`), sistem tema Neo-Retro & `.wsz` skinning, serta kontrak koordinasi playback terpadu.

---

## 1. High-Level System Architecture

```mermaid
flowchart TD
    subgraph UI["Presentation Layer (Native AppKit)"]
        WC["WenampWindowCoordinator (Hotkeys, Menu Bar, Layout, Modals)"]
        UW["WenampUnifiedWindow (Landscape Workstation / Compact Deck / Shade)"]
        MP["LandscapePlayerController (Main Player Deck + 19-Band Vis)"]
        EQD["LandscapeEQDrawerController (10-Band EQ + Spline + Presets/.eqf)"]
        WS["LandscapeWorkspaceController (Catalog / Queue / Synced Lyrics / Video)"]
        PIP["WenampVideoPiPWindow (Floating Resizable PiP)"]
        PREF["WenampPreferencesWindow (Theme, Scale, Layout, Audio, Accounts, Last.fm)"]
        MOD["Modals: JumpToFileWindow, SkinSwitcherWindow, WenampAboutWindow"]
    end

    subgraph THEME["Theme & Skinning Layer"]
        TM["WenampThemeManager (Dark / Light / System + Tokens)"]
        SM["SkinManager (.wsz Loader via ZIPFoundation)"]
        SP["SkinProvider (Sprites, BitmapFont, viscolor, pledit, region)"]
    end

    subgraph COORD["Unified State & Automation Layer"]
        PC["WenampPlaybackCoordinator (Unified Queue + Backend Switcher)"]
        NP["NowPlayingManager (Media Keys + Control Center)"]
        SCR["ScrobblingCoordinator + LastFMService"]
        AUTO["ScriptCommands (Wenamp.sdef) & URLHandler (wenamp://)"]
    end

    subgraph BACKENDS["Playback & API Backends"]
        YTAPI["YTMusicClient & YouTubeClient (InnerTube + AuthService + AccountService)"]
        YTP["PlayerService + SingletonPlayerWebView (WKWebView)"]
        LOC["LocalAudioPlayer (AVAudioEngine + CUE/FLAC/M3U + Device Hot-Swap)"]
        LYR["SyncedLyricsService (YTMusic + LRCLib)"]
    end

    subgraph DSP["AudioDSP Subsystem"]
        TAP["EqualizerAudioEngine (Core Audio Process Tap -> WebKit GPU)"]
        EQDSP["10-Band RBJ Biquad + Preamp + Stereo Balance + Soft Limiter"]
        RING["AudioRingBuffer (Lock-Free SPSC PCM Ring Buffer)"]
        FFT["SpectrumAnalyzerEngine (Accelerate vDSP FFT -> 19-Bar + Scope)"]
    end

    WC --> UW
    UW --> MP
    UW --> EQD
    UW --> WS
    WC --> PIP
    WC --> PREF
    WC --> MOD
    TM --> UI
    SM --> SP --> UI
    UI <--> PC
    AUTO --> PC
    PC --> NP
    PC --> LYR
    WS <--> YTAPI
    YTP --> SCR
    PC --> YTP
    PC --> LOC
    YTP --> TAP --> EQDSP
    LOC --> EQDSP
    EQDSP --> RING --> FFT --> MP
    EQD <--> EQDSP
```

---

## 2. Struktur Modul SwiftPM (`Package.swift`)

Proyek dipecah menjadi **5 target SwiftPM** agar batas tanggung jawab jelas, kompilasi inkremental cepat, dan setiap subsistem murni teruji lewat `swift test`:

```text
wenamp/
├── Package.swift                  # 5 targets + ZIPFoundation dependency
├── Info.plist                     # wenamp:// URL scheme, Wenamp.sdef, CFBundleDocumentTypes
├── Wenamp.entitlements            # Core Audio tap & network entitlements
├── version.env                    # MARKETING_VERSION & BUILD_NUMBER
├── LICENSE                        # MIT License
├── THIRD_PARTY_NOTICES.md         # MIT attributions (Kaset, Wamp, ZIPFoundation)
├── docs/
│   ├── PLAN.md                    # Master roadmap & completed feature matrix
│   ├── ARCHITECTURE.md            # Technical architecture blueprint (dokumen ini)
│   └── design/
│       ├── DESIGN_SPEC.md         # Neo-Retro visual specification
│       ├── tokens.json            # Color, typography & geometry tokens
│       └── assets/                # Brand logo & icon sources
├── scripts/
│   ├── bundle-app.sh              # SwiftPM build -> signed .build/app/Wenamp.app
│   └── create-dmg.sh              # Release build -> verified dist/Wenamp-0.1.0.dmg
├── Sources/
│   ├── AudioDSP/                  # Lock-free AudioRingBuffer, vDSP SpectrumAnalyzerEngine,
│   │                              #   Winamp v1.1 binary EQFParser
│   ├── LocalAudioEngine/          # LocalAudioPlayer (AVAudioEngine + device hot-swap),
│   │                              #   CueSheetParser, FlacCueExtractor, M3UParser, LocalTrackLoader
│   ├── WinampSkinEngine/          # SkinManager, SkinParser (.wsz via ZIPFoundation),
│   │                              #   SpriteCatalog, TextSpriteRenderer, RegionParser,
│   │                              #   ViscolorsParser, PlaylistStyleParser, WindowDockingGeometry
│   ├── YouTubeAskCore/            # InnerTube wire decoding, request profiles & sanitizers
│   └── Wenamp/                    # Main executable target:
│       ├── App/                   #   WenampApp.swift, WenampLoginWindowController.swift
│       ├── Models/                #   Song, Album, Artist, Playlist, Podcast, EQSettings, etc.
│       ├── Resources/             #   AppIcon.icns, Brand/, Wenamp.sdef, localizations
│       ├── Services/              #   API/, Audio/ (EqualizerService, Core Audio Tap), Auth/,
│       │                          #   Library/, Lyrics/, Player/ (PlayerService, NowPlayingManager,
│       │                          #   WenampPlaybackCoordinator), Scripting/, Scrobbling/, WebKit/,
│       │                          #   URLHandler, SettingsManager
│       ├── UI/
│       │   ├── Components/        #   WenampHardwareButton, WenampLCDWidgets, WenampSliders, WenampTitleBarView
│       │   ├── Coordinator/       #   WenampWindowCoordinator (hotkeys, menus, modals, state sync)
│       │   ├── Theme/             #   WenampTokens (Dark & Light palettes), WenampIcons
│       │   └── Windows/           #   WenampUnifiedWindow, WenampLandscapePlayerViews,
│       │                          #   WenampLandscapeLibraryView, WenampVideoWindow (Pane + PiP),
│       │                          #   WenampPreferencesWindow, JumpToFileWindow, SkinSwitcherWindow,
│       │                          #   WenampBorderlessWindow
│       ├── Utilities/             #   PackageResourceLookup, DiagnosticsLogger, ImageCache, etc.
│       └── ViewModels/            #   Domain ViewModels (Home, Explore, Search, Library, etc.)
└── Tests/
    ├── AudioDSPTests/             # 4 tests: .eqf round-trip/validation, 1kHz FFT bin, ring buffer
    ├── LocalAudioEngineTests/     # 6 tests: CUE/FLAC/M3U/PLS parsers, audio config-change recovery
    ├── WinampSkinEngineTests/     # 8 tests: .wsz archive, viscolor, pledit, region.txt, docking math
    └── YouTubeAskCoreTests/       # 60 tests: wire decoder, parser, sanitizer, profiles, fixtures
```

---

## 3. Arsitektur Audio DSP & Real-Time Visualizer

Untuk menghadirkan **Equalizer 10-band yang bekerja nyata** dan **Spectrum Analyzer 60fps** pada audio YouTube Music tanpa kendala DRM/CORS Web Audio di dalam `WKWebView`, Wenamp menggabungkan dua jalur input ke DSP dan visualizer yang seragam:

```mermaid
flowchart LR
    subgraph Sources["Audio Sources"]
        WK["WKWebView (YouTube Music / YouTube)"]
        AV["AVAudioEngine (Local FLAC/MP3/WAV/CUE)"]
    end

    subgraph TapLayer["Capture & DSP Layer"]
        PROC["CATapDescription (WebKit GPU Subprocess Tap)"]
        AGG["Aggregate Device + AudioDeviceIOProc"]
        AVEQ["AVAudioUnitEQ (10-Band + Preamp + Pan)"]
    end

    subgraph RT["Real-Time Audio Thread (Zero Alloc / Lock-Free)"]
        PRE["Preamp Gain (-12dB..+12dB)"]
        EQ["10x RBJ Biquad Filters (60Hz..16kHz, TDF-II)"]
        BAL["Stereo Balance / Pan (-1.0..+1.0)"]
        LIM["Soft Limiter (Anti-Clipping)"]
        RB["AudioRingBuffer (Lock-Free SPSC Float32)"]
    end

    subgraph MainUI["Main Thread Display Timer (60 FPS)"]
        WIN["Hann Window + vDSP_fft_zrip (1024-pt)"]
        LOG["19-Band Log Mapping + Gravity Peak Hold"]
        OSC["Oscilloscope Waveform Downsampler"]
        VIS["WenampSpectrumView (Dark / Light / viscolor.txt)"]
    end

    WK --> PROC --> AGG --> PRE --> EQ --> BAL --> LIM --> OUT["System Audio Output"]
    LIM --> RB
    AV --> AVEQ --> OUT
    AVEQ --> RB
    RB --> WIN --> LOG --> VIS
    RB --> OSC --> VIS
```

### Detail Teknis DSP
1. **10-Band Classic Winamp Frequencies:**
   - `60 Hz`, `170 Hz`, `310 Hz`, `600 Hz`, `1 kHz`, `3 kHz`, `6 kHz`, `12 kHz`, `14 kHz`, `16 kHz`.
   - YouTube Music melewati `EqualizerAudioEngine` (Core Audio Process Tap + 10-band RBJ Biquad TDF-II + Preamp + Stereo Balance + soft limiter); audio lokal melewati `LocalAudioPlayer` (`AVAudioUnitEQ` 10-band + Preamp + pan).
2. **Real-Time Audio Safety:**
   - `AudioDeviceIOProc` tidak melakukan alokasi heap maupun lock; PCM stereo di-mixdown dan ditulis ke `AudioRingBuffer` (lock-free atomic SPSC).
3. **FFT Visualizer (`Accelerate / vDSP`):**
   - `SpectrumAnalyzerEngine` hanya memproses frame saat jendela terlihat (`isVisualizerVisible == true`).
   - 1024-point real FFT dengan Hann window dipetakan secara logaritmik ke 19 bar (Full Player) dan 8 bar (Window Shade) lengkap dengan gravity decay & peak dots.
4. **Device Hot-Swap Recovery:**
   - `EqualizerAudioEngine` merespons perubahan default output device Core Audio; `LocalAudioPlayer` memantau `AVAudioEngineConfigurationChange`, membangun ulang graph `playerNode -> eqNode -> mainMixerNode`, memulihkan gain/balance/EQ, dan melanjutkan dari posisi terakhir.
5. **Format `.eqf` & Custom Presets:**
   - `EQFParser` mendukung import/export format biner Winamp v1.1 (`Winamp EQ library file v1.1`, 268-byte preset records) di samping custom preset lokal yang tersimpan di `EqualizerService`.

---

## 4. Sistem Tema Neo-Retro, Layout & `.wsz` Skin Engine

### Unified Landscape Workstation & Compact Deck (`WenampUnifiedWindow`)
- **Landscape Workstation (default):** `720×450` logical (`1152×720 pt` pada skala `Normal 1.6×`), terdiri dari:
  1. `LandscapeMainPlayerView` (`720×80` logical, atau `720×16` pada **Window Shade**).
  2. `LandscapeEQDrawerView` (`720×112` logical, collapsible lewat tombol `EQ` / `Alt+G`).
  3. `LandscapeLibraryFrameView` (`720×370` logical, resizable): rail navigasi kiri (`112.5pt`) + satu right-hand pane yang bertukar mulus antara **Catalog**, **Queue**, **Synced Lyrics**, dan **Video / MV**.
- **Compact Deck Mode:** Melipat seluruh lower Library Frame sehingga hanya menampilkan Main Player (+ EQ Drawer jika dibuka) dalam satu bar ringkas; menekan `ML`, `PL`, `⌘F`, `Alt+Y`, atau `Alt+V` otomatis membuka kembali ke Landscape mode.
- **Dark / Light / System Theme (`WenampThemeManager`):** Seluruh token di `WenampTokens` bersifat dinamis — *Obsidian Graphite Dark* & *Brushed Silver Light* (termasuk LCD reflective silver-glass `#EBF1F4` + emerald `#0B8A3E` di Light theme).

### `.wsz` Skin Engine (`WinampSkinEngine`)
1. `SkinManager` mengekstrak `.wsz` in-memory via `ZIPFoundation` dengan dictionary **case-insensitive** (mendukung folder bersarang dalam arsip).
2. `SkinParser` membaca bitmap via `CGImageSource` dan mem-parse `pledit.txt`, `viscolor.txt`, `eqgraph`, dan `region.txt` (dengan validasi batas polygon defensif).
3. `SkinProvider` menyediakan fallback per-aset ke tema default Neo-Retro bila `.wsz` tidak lengkap, lalu mempublikasikan notifikasi `.wenampSkinDidChange` agar seluruh view ter-render ulang atomik.

---

## 5. Kontrak Koordinasi Playback Terpadu

`WenampPlaybackCoordinator` (`Sources/Wenamp/Services/Player/WenampPlaybackCoordinator.swift`) bertindak sebagai **single source of truth** bagi UI, AppleScript, URL Scheme, dan Visualizer:

```swift
enum WenampTrackSource: Equatable, Sendable {
    case youtubeMusic(Song)
    case youtubeVideo(Song)
    case localFile(LocalTrack)
}

struct WenampTrack: Identifiable, Equatable, Sendable {
    let id: UUID
    let source: WenampTrackSource
    // Computed unified metadata: title, artist, album, duration,
    // sourceBadge ("YTM"/"YT"/"FLAC"/"MP3"...), bitrateKbps, sampleRateKHz, isStereo
}
```

### Tanggung Jawab Utama `WenampPlaybackCoordinator`
1. **Single Mixed Queue:** Menyimpan `[WenampTrack]`, `currentTrackIndex`, `activeBackend` (`.none` / `.youtube` / `.local`), mode Shuffle (`off / on / smart`), dan Repeat (`off / all / one`).
2. **Seamless Backend Handoff:** Saat berpindah track antara YouTube Music dan file lokal (`.flac`, `.mp3`, `.cue`), backend sebelumnya dihentikan bersih dan backend baru langsung dijalankan dengan sinkronisasi volume, balance, EQ, dan visualizer tap.
3. **Video WebView Attachment (`SingletonPlayerWebView`):** `WenampWindowCoordinator.syncSingletonWebViewHost()` memindahkan `WKWebView` secara live tanpa reload antara `hiddenWebViewHost` (audio-only), `LandscapeVideoPaneView` (`Alt+V`), dan `WenampVideoPiPWindow` (floating PiP).
4. **Unified Automation & System Integration:** `WenampPlaybackCoordinator.shared` dipakai langsung oleh `ScriptCommands.swift` (`Wenamp.sdef`), `WenampAppDelegate.application(_:open:)` (`wenamp://` + Finder file opens), dan `NowPlayingManager`.

---

## 6. Strategi Pengujian & Verifikasi (`swift test`)

| Target Test | Jumlah Test | Cakupan Utama |
| :--- | :---: | :--- |
| **`YouTubeAskCoreTests`** | 60 | Wire decoder, JSON depth/width/duplicate-key budgets, strict parser, sanitizer, request builder & profiles, fixture safety. |
| **`WinampSkinEngineTests`** | 8 | ZIP/nested `.wsz` case-insensitive loader, `viscolor.txt`, `pledit.txt`, `IniParser`, `TextSpriteRenderer`, `region.txt` overflow defense, `WindowDockingGeometry` snap & Shade reflow. |
| **`LocalAudioEngineTests`** | 6 | Multi-track `.cue` parser, malformed CUE rejection, FLAC embedded `CUESHEET` Vorbis extractor, `#EXTM3U`/`.pls` parser, supported extensions, `LocalAudioPlayer` audio device configuration change recovery. |
| **`AudioDSPTests`** | 4 | Winamp v1.1 `.eqf` binary round-trip & header validation, lock-free `AudioRingBuffer` stereo mixdown, `SpectrumAnalyzerEngine` 1kHz sine-wave FFT bin accuracy. |
| **Total** | **78** | **Zero failures, zero Swift 6 compiler warnings.** |
