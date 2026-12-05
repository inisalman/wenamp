# Wenamp — Technical Architecture Blueprint

Dokumen ini menjabarkan arsitektur teknis **Wenamp** secara mendalam: pemetaan modul SwiftPM, integrasi backend `sozercan/kaset` dengan UI engine `wishval/wamp`, pipeline Audio DSP real-time, serta sistem windowing & skinning `.wsz`.

---

## 1. High-Level System Architecture

```mermaid
flowchart TD
    subgraph UI["Presentation Layer (AppKit + SwiftUI Hybrid)"]
        WC["WinampWindowCoordinator (Docking, Shade, 2x Scale)"]
        MW["WinampMainWindow (275x116 / 275x14)"]
        EQW["WinampEqualizerWindow (10-Band + Preamp + Spline)"]
        PLW["WinampPlaylistWindow (Tiled Resize + Jump J)"]
        MLW["WinampMediaLibraryWindow (gen.bmp + YTMusic Browse/Search)"]
        LYW["WinampLyricsWindow (gen.bmp + Synced Lyrics)"]
        VDW["WinampVideoWindow (gen.bmp + MV / PiP)"]
        MOD["Optional: Kaset Modern SwiftUI Mode"]
    end

    subgraph SKIN["Skinning Engine (Ported from wishval/wamp)"]
        SM["SkinManager (.wsz Loader via ZIPFoundation)"]
        SP["SkinProvider (Sprites, BitmapFont, viscolor, pledit, region, gen)"]
    end

    subgraph BRIDGE["State & Coordination Layer"]
        BR["WinampPlayerBridge (Observable / Combine Adapter)"]
        PC["PlaybackCoordinator (Unified Queue + Backend Switcher)"]
        NP["NowPlayingManager (Media Keys + Control Center)"]
    end

    subgraph BACKENDS["Playback & API Backends"]
        YTAPI["YTMusicClient & YouTubeClient (InnerTube + AuthService)"]
        YTP["YouTubePlaybackBackend (SingletonPlayerWebView)"]
        LOC["LocalAudioPlaybackBackend (AVAudioEngine + CUE Parser)"]
    end

    subgraph DSP["AudioDSP Subsystem (Upgraded Kaset Audio Engine)"]
        TAP["Core Audio Process Tap (WebKit GPU Subprocess)"]
        EQDSP["10-Band RBJ Biquad + Preamp + Stereo Balance + Limiter"]
        RING["Lock-Free SPSC PCM Ring Buffer"]
        FFT["SpectrumAnalyzerEngine (Accelerate vDSP FFT -> 32-bin + Oscilloscope)"]
    end

    UI --> WC
    SM --> SP
    SP --> UI
    UI <--> BR
    BR <--> PC
    PC --> NP
    MLW <--> YTAPI
    LYW <--> YTAPI
    PC --> YTP
    PC --> LOC
    YTP --> TAP
    TAP --> EQDSP
    LOC --> EQDSP
    EQDSP --> RING
    RING --> FFT
    FFT --> MW
    EQW <--> EQDSP
```

---

## 2. Struktur Modul SwiftPM (`Package.swift`)

Proyek dipecah menjadi beberapa target SwiftPM agar boundaries antar-layer jelas, build inkremental cepat, dan setiap subsistem mudah diuji lewat `swift test`:

```text
wenamp/
├── Package.swift
├── LICENSE
├── THIRD_PARTY_NOTICES.md
├── docs/
│   ├── PLAN.md
│   └── ARCHITECTURE.md
├── scripts/
│   ├── bundle-app.sh              # Build SwiftPM -> Wenamp.app bundle
│   └── create-dmg.sh              # Packaging distribusi .dmg
├── Resources/
│   └── DefaultSkin/               # Built-in classic retro skin assets
├── Sources/
│   ├── YouTubeAskCore/            # [From Kaset] Wire decoding, InnerTube request builders
│   ├── KasetCore/                 # [From Kaset] Models, YTMusicClient, YouTubeClient,
│   │                              #   AuthService, WebKit cookies, SingletonPlayerWebView,
│   │                              #   LibraryService, LyricsService, NowPlayingManager
│   ├── AudioDSP/                  # [Hybrid] Core Audio Process Tap (Kaset) +
│   │                              #   10-band RBJ Biquad + Preamp + Balance +
│   │                              #   Lock-Free RingBuffer + vDSP FFT + .eqf Parser
│   ├── LocalAudioEngine/          # [From Wamp] AVAudioEngine local playback,
│   │                              #   CUE/FLAC virtual track splitter, M3U/PLS parser
│   ├── WinampSkinEngine/          # [From Wamp] .wsz ZIP loader, case-insensitive lookup,
│   │                              #   sprite slicer, text.bmp renderer, region.txt parser,
│   │                              #   viscolor.txt, pledit.txt, gen.bmp chrome builder
│   ├── WinampUI/                  # [Hybrid AppKit] WinampWindowCoordinator,
│   │                              #   Main/EQ/Playlist/MediaLibrary/Lyrics/Video windows,
│   │                              #   Magnetic Docking, Shade, 2x Nearest-Neighbor scaling,
│   │                              #   VisualizerView (60fps), JumpToFile panel
│   └── WenampApp/                 # Entry point, AppDelegate, MenuBarController,
│                                  #   Preferences, WinampPlayerBridge, Mode Switcher
└── Tests/
    ├── AudioDSPTests/             # Biquad math, .eqf parser, ring buffer concurrency
    ├── WinampSkinEngineTests/     # .wsz loading, malformed region.txt, fallback sprites
    ├── LocalAudioEngineTests/     # CUE sheet & M3U/PLS parsing
    └── WinampUITests/             # Docking snap math, tiled resize grid, queue bridge
```

---

## 3. Arsitektur Audio DSP & Real-Time Visualizer (Kunci Utama)

Tantangan klasik menggabungkan YouTube Music dengan tampilan Winamp adalah bagaimana mendapatkan **Equalizer 10-band yang benar-benar bekerja** dan **Spectrum Analyzer real-time** tanpa terbentur DRM atau CORS di dalam `WKWebView`.

### Solusi: Memanfaatkan & Meningkatkan `EqualizerAudioEngine` Kaset
Kaset sudah memiliki implementasi **Core Audio Process Tap** yang menyadap audio output dari proses WebKit GPU (`com.apple.WebKit.GPU`) menggunakan Aggregate Audio Device dan `AudioDeviceIOProc`.

```mermaid
flowchart LR
    subgraph Sources["Audio Sources"]
        WK["WKWebView (YouTube Music / YouTube)"]
        AV["AVAudioEngine (Local MP3/FLAC/WAV)"]
    end

    subgraph TapLayer["Capture Layer"]
        PROC["CATapDescription (WebKit GPU Subprocess Tap)"]
        AGG["Aggregate Device + AudioDeviceIOProc"]
    end

    subgraph RT["Real-Time Audio Thread (Zero Alloc / No Locks)"]
        PRE["Preamp Gain (-12dB..+12dB)"]
        EQ["10x RBJ Biquad Filters (60Hz..16kHz, TDF-II)"]
        BAL["Stereo Balance / Pan (-1.0..+1.0)"]
        LIM["Soft Limiter (Anti-Clipping)"]
        RB["Atomic SPSC Ring Buffer (Stereo Float32)"]
    end

    subgraph MainUI["DisplayLink Thread (60 FPS)"]
        WIN["Hann Window + vDSP_fft_zrip"]
        LOG["Log-Scale 19/32-Bin Mapping + Peak Decay"]
        OSC["Oscilloscope Downsampler"]
        VIS["VisualizerView (viscolor.txt Palette)"]
    end

    WK --> PROC --> AGG --> PRE
    AV --> PRE
    PRE --> EQ --> BAL --> LIM
    LIM --> OUT["System Audio Output"]
    LIM --> RB
    RB --> WIN --> LOG --> VIS
    RB --> OSC --> VIS
```

### Detail Spesifikasi DSP
1. **10-Band Classic Winamp Frequencies:**
   - Band 0: `60 Hz` (Low-shelf atau peaking Q=1.41)
   - Band 1–8: `170 Hz`, `310 Hz`, `600 Hz`, `1000 Hz`, `3000 Hz`, `6000 Hz`, `12000 Hz`, `14000 Hz` (Peaking EQ, Q=1.41)
   - Band 9: `16000 Hz` (High-shelf atau peaking Q=1.41)
   - Implementasi filter menggunakan **Transposed Direct Form II** per channel (L/R) dengan *parameter smoothing* saat slider digeser agar tidak terdengar bunyi *zipper/pop*.
2. **Preamp & Soft Limiter:**
   - Gain linier $10^{\text{dB}/20}$ dengan soft-clipping `tanh` saat puncak melewati `-0.5 dBFS` sehingga boost bass penuh tidak pecah.
3. **Zero-Allocation Real-Time Audio Safety:**
   - `AudioDeviceIOProc` **tidak boleh** melakukan alokasi heap, lock mutex, atau pemanggilan Objective-C/Swift runtime yang blocking.
   - Update parameter EQ dari UI menggunakan *atomic double-buffered coefficient struct* (atomic swap pointer/generation counter).
   - Data PCM untuk visualizer ditulis ke **Lock-Free Single-Producer Single-Consumer (SPSC) Ring Buffer** (`UnsafeMutableBufferPointer<Float>`, kapasitas 4096 frames).
4. **FFT Visualizer Engine (`Accelerate / vDSP`):**
   - Dijalankan hanya saat `VisualizerView` visible di layar (otomatis pause saat app hidden, window di-shade tanpa mini-vis, atau layar sleep).
   - Ukuran FFT: `1024` sampel dengan Hann window → menghasilkan 512 bins frekuensi → dipetakan secara logaritmik ke 19 bar (klasik Winamp pixel grid `76×16`) atau 32 bar resolusi halus, lengkap dengan *bar falloff gravity* dan *peak dot falloff* terpisah.
5. **Format `.eqf` Import/Export:**
   - Mendukung spesifikasi biner Winamp `.eqf` (`Winamp EQ library file v1.1` header 31 byte + record 268 byte berisi nama preset 257 byte + 10 band byte `0..63` terbalik + 1 preamp byte).

---

## 4. Arsitektur `.wsz` Skin Engine & Skinned Extension Windows

### Alur Loading Skin (Atomic & Fault-Tolerant)
1. `SkinManager` menerima URL `.wsz` (atau folder default skin).
2. Ekstrak seluruh isi arsip secara in-memory via `ZIPFoundation` ke dictionary **case-insensitive** (karena banyak skin tahun 1999–2005 menggunakan campuran `MAIN.BMP`, `Main.bmp`, atau berada dalam 1 sub-folder di dalam zip).
3. Decode gambar dengan `CGImageSource` (toleran terhadap ekstensi `.bmp` yang sebenarnya berisi `.png` atau `.jpg`).
4. Parse teks konfigurasi:
   - `pledit.txt`: `Normal`, `Current`, `NormalBG`, `SelectedBG`, `Font`, `MbBG`, `MbFG`.
   - `viscolor.txt`: 24 warna RGB (index 0: background, 1: dots, 2–17: spectrum top-to-bottom, 18–22: oscilloscope, 23: peak dots).
   - `region.txt`: polygon clipping masks untuk `[Normal]`, `[WindowShade]`, `[Equalizer]`, `[EqualizerWS]` dengan sanitasi ketat terhadap titik/polygon korup.
5. Jika aset tertentu absen dalam sebuah `.wsz` (misalnya banyak skin lama tidak punya `gen.bmp` atau `eq_ex.bmp`), `SkinProvider` otomatis melakukan **per-file fallback** ke Default Skin.
6. Publish `SkinModel` baru secara atomik di `@MainActor`; semua window aktif langsung re-render.

### Pixel-Perfect Scaling (1× dan Double Size 2×)
- Seluruh dimensi logika window menggunakan koordinat asli Winamp 2.x:
  - Main Window: `275 × 116` (Shade: `275 × 14`)
  - Equalizer Window: `275 × 116` (Shade: `275 × 14`)
  - Playlist Editor: `275 + 25k` × `116 + 29m` (minimal `275 × 116`, Shade tinggi `14`)
  - Generic Windows (Media Library / Lyrics / Video): tiled frame via `gen.bmp` dengan ukuran bebas minimum `275 × 116`.
- Saat Double Size (`2×`) aktif:
  - Ukuran frame `NSWindow` dikali 2 (`550 × 232`, dst.).
  - `CALayer` dan `NSGraphicsContext` menggunakan `magnificationFilter = .nearest` / `imageInterpolation = .none` agar setiap piksel 1999 tetap tajam sempurna di Retina display.

### Skinned Media Library & Lyrics (`gen.bmp` + `pledit.txt`)
Agar fitur YouTube Music (Search, Library, Playlists, Lyrics, Video) tidak merusak estetika Winamp:
- **Window Chrome:** Dirender menggunakan sprite `gen.bmp` (top-left, top-center title, top-right, left/right borders, bottom borders, close button, active/inactive state) — persis cara Winamp 2.9/5 menampilkan *Media Library* & *Video Window*.
- **Interior Content:** Menggunakan `NSHostingView` (SwiftUI) atau `NSTableView` (AppKit) yang **di-theme secara dinamis** memakai warna dari `pledit.txt` (`NormalBG`, `Normal`, `Current`, `SelectedBG`) dan font monospace/pixel crisp, sehingga ganti `.wsz` skin otomatis mengubah warna seluruh Media Library & Lyrics!

---

## 5. Windowing, Magnetic Docking & Focus Model

```mermaid
stateDiagram-v2
    [*] --> Independent
    Independent --> Snapped: Drag edge within 10px of peer window or screen edge
    Snapped --> DockedGroup: Mouse Up (record relative offset to MainWindow)
    DockedGroup --> DockedGroup: Drag MainWindow (moves entire docked cluster)
    DockedGroup --> Independent: Drag child window beyond snap threshold (break away)
    DockedGroup --> ShadeTransition: Toggle Shade on any docked window (auto-reflow Y positions)
    ShadeTransition --> DockedGroup: Reflow complete
```

Aturan `WinampWindowCoordinator`:
- **Snap Threshold:** `10 pt` (1×) / `20 pt` (2×) terhadap tepi window lain maupun `screen.visibleFrame`.
- **Cluster Dragging:** Menggeser `WinampMainWindow` otomatis memindahkan semua window yang terhubung dalam graf kedekatan (*docking graph*) secara serentak tanpa jitter.
- **Shade Reflow:** Saat Main atau EQ di-roll-up ke Shade Mode (`116 → 14`), window yang ter-dock tepat di bawahnya otomatis naik ke atas agar tidak meninggalkan celah kosong.
- **Persistence:** Posisi tiap window, status open/closed, status Shade, skala 1×/2×, Always-on-Top, dan skin aktif disimpan dengan debounced JSON/UserDefaults.

---

## 6. Kontrak Bridge: Unified Playback & Queue

Untuk menyatukan backend YouTube Music (`sozercan/kaset`) dan Local Audio (`wishval/wamp`) di bawah satu UI Winamp:

```swift
public enum TrackSource: Sendable, Codable, Equatable {
    case youtubeMusic(videoId: String)
    case youtubeVideo(videoId: String)
    case localFile(url: URL, cueStart: TimeInterval?, cueEnd: TimeInterval?)
}

public struct UnifiedTrack: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let source: TrackSource
    public let title: String
    public let artist: String
    public let album: String?
    public let duration: TimeInterval
    public let artworkURL: URL?
    public let bitrateKbps: Int?
    public let sampleRateKHz: Int?
    public let isLiked: Bool?
}

@MainActor
public protocol PlaybackBackend: AnyObject {
    func loadAndPlay(_ track: UnifiedTrack) async throws
    func play() async
    func pause() async
    func stop() async
    func seek(to time: TimeInterval) async
    func setVolume(_ volume: Float) async
}
```

### Tanggung Jawab `PlaybackCoordinator` & `WinampPlayerBridge`
1. **Single Queue Truth:** Menyimpan `[UnifiedTrack]`, indeks aktif, mode Shuffle (`off / standard / smart`), dan Repeat (`off / all / one`).
2. **Seamless Backend Handoff:** Ketika track berikutnya berpindah jenis sumber (misalnya dari `youtubeMusic` ke `localFile` atau sebaliknya), `PlaybackCoordinator` menghentikan backend lama dan langsung memulai backend baru tanpa memutus UI state atau DSP EQ.
3. **Kaset Service Passthrough:** Aksi spesifik YouTube Music (Like/Dislike, Start Radio, Add to YTMusic Playlist, Smart Shuffle fetch, Synced Lyrics fetch, Google Sign-In) didelegasikan langsung ke `YTMusicClient`, `LibraryService`, `LyricsService`, dan `AuthService` milik Kaset.
4. **System Media Integration:** `NowPlayingManager` selalu mengupdate `MPNowPlayingInfoCenter` dan merespons `MPRemoteCommandCenter` (hardware media keys & AirPods) terlepas dari backend mana yang sedang aktif.

---

## 7. Strategi Pengujian & Verifikasi

| Layer | Jenis Pengujian | Cakupan Utama |
| :--- | :--- | :--- |
| **`WinampSkinEngine`** | Unit Tests (`swift test`) | Ekstraksi `.wsz`, case-insensitive filename, fallback aset hilang, sanitasi `region.txt` rusak, parsing `viscolor.txt` & `pledit.txt`. |
| **`AudioDSP`** | Unit Tests + Signal Tests | Stabilitas biquad filter (no NaN/Inf pada sweep 20Hz–20kHz), SPSC ring buffer thread-safety, akurasi FFT pada sine wave sintetis (`440Hz`, `1kHz`), round-trip parser `.eqf`. |
| **`LocalAudioEngine`** | Unit Tests | Parsing `.cue` (UTF-8 & Shift-JIS/Latin-1, `INDEX 01`), `.m3u`, `.pls`, durasi virtual track. |
| **`WinampUI`** | Unit Tests + Manual Visual Check | Matematika snapping/docking & shade reflow, grid resize `25×29`, visual inspection pada minimal 5 skin `.wsz` berbeda (termasuk non-rectangular & Double Size 2×). |
| **End-to-End (macOS)** | Integration Verification | Login Google, play YouTube Music, verifikasi visualizer & 10-band EQ real-time, cabut/colok Bluetooth AirPods saat lagu berjalan, mix queue YouTube Music + FLAC lokal, sleep/wake macOS. |
