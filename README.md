# Wenamp

A native macOS YouTube Music, YouTube Video, and local audio player combining a Neo-Retro Winamp-inspired interface with full `.wsz` skin support, a real-time 10-band equalizer, and a 60fps FFT spectrum visualizer.

Built 100% natively in Swift 6 (AppKit + SwiftPM) with zero Electron or Chromium bloat.

---

## Highlights & Features

### Neo-Retro Unified Interface, Themes & `.wsz` Skins
- **Unified Landscape Workstation & Compact Deck Mode:** Full-width Main Player (`720×80` logical), collapsible 10-band Graphic EQ Drawer, and shared lower workspace (Catalog, Queue, Synced Lyrics, Video / MV) inside one cohesive window — or switch to **Compact Deck (Player Only)** or **Window Shade** strip mode anytime.
- **Dark, Light & System Themes (`⌘⇧L`):** Built-in *Obsidian Graphite Dark* and *Brushed Silver Light* themes with matching reflective silver-glass / smoked-glass LCD displays, plus instant toolbar toggle (`LIGHT` / `DARK`).
- **Classic Winamp `.wsz` Skin Engine:** Load third-party Winamp 2.x `.wsz` skins live via **Skin Switcher** or drag-and-drop (`main.bmp`, `eqmain.bmp`, `pledit.bmp`, `gen.bmp`, `viscolor.txt`, `pledit.txt`, `region.txt` with resilient per-asset fallback).
- **Retina-Crisp UI Scaling:** Choose **Compact (`1.35×`)**, **Normal (`1.6×`)**, or **Large (`1.85×`, `⌘⇧D`)**, plus **Always on Top (`⌘T`)** and classic **Clutterbar (`O-A-I-D-V`)**.

### YouTube Music & YouTube Streaming
- **Google Account & Brand Channel Support:** Persistent login via WebKit modal (2FA / passkey friendly) with multi-channel Brand Account switching in Preferences.
- **Full Media Library (`Alt+L`):** Home, Explore, Real-Time Search with **Live Search Suggestions**, filter tabs (`Songs`, `Albums`, `Artists`, `Playlists`, `Videos`, `Podcasts`), Liked Songs, Saved Playlists, Albums, Artists, History, and Local Music.
- **Playlist CRUD & Context Menus:** Create, rename, and delete YouTube Music playlists; right-click any track for *Play Next*, *Add to Queue*, *Start Radio*, *Like / Dislike*, *Add to YTMusic Playlist*, *Remove from Playlist*, or *Copy Link*.
- **Synced Lyrics (`Alt+Y`):** Time-synced lyrics with phosphor highlight, auto-scroll (`SYNC ON`), click-to-seek, and plain-text fallback (`YTMusic` + `LRCLib`).
- **Video / MV & Picture-in-Picture (`Alt+V`):** Watch YouTube Music videos directly in the Video pane, pop out into a floating always-on-top resizable **PiP window**, or trigger native macOS WebKit PiP without interrupting audio.
- **Tri-State Shuffle, Repeat & Last.fm Scrobbling:** Off / Shuffle / **Smart Shuffle**, Repeat Off / All / One, and built-in **Last.fm** scrobbling integration.

### Real-Time 10-Band EQ & 19-Band FFT Visualizer
- **DRM-Safe Core Audio Process Tap:** Taps Wenamp's own WebKit GPU audio subprocess (and local `AVAudioEngine` output) for real-time DSP on both streaming and local files.
- **Classic Winamp 10-Band Equalizer (`Alt+G`):** Preamp (`-12 dB` to `+12 dB`), 10 classic frequencies (`60 Hz`, `170 Hz`, `310 Hz`, `600 Hz`, `1 kHz`, `3 kHz`, `6 kHz`, `12 kHz`, `14 kHz`, `16 kHz`), Stereo Balance (L/R pan), soft-clipping limiter, live spline curve, built-in & custom presets, and Winamp binary `.eqf` import/export.
- **60 FPS Visualizer:** Zero-allocation lock-free SPSC ring buffer feeding Apple Accelerate (`vDSP`) FFT for **19-band Spectrum Analyzer** (with falling peak dots), **Oscilloscope**, and **Off** modes.

### Local Audio & Mixed Queue
- **Lossless & Compressed Formats (`AVAudioEngine`):** Play local FLAC, ALAC, MP3, AAC, M4A, WAV, and AIFF files directly alongside YouTube Music tracks in one unified queue.
- **CUE Sheets & Playlists:** External `.cue` files, FLAC-embedded `CUESHEET` virtual tracks, `.m3u` / `.m3u8` / `.pls` loading, and `.m3u8` queue export.
- **Audio Device Hot-Swap Recovery:** Automatically reconfigures playback when switching output devices (e.g., AirPods ↔ Built-in Speakers) without losing playback position or EQ settings.

### macOS Native Integration
- **Preferences Window (`⌘,`):** Configure Theme, UI Scale, Window Mode, Always on Top, YouTube Audio Quality, Media Key Controls, Notifications, Core Audio Tap permission, Google Brand Account, and Last.fm Scrobbling.
- **Menu Bar Controller & Background Playback:** Closing the window keeps music playing in the Menu Bar with quick playback, theme, layout, and skin controls.
- **Hardware Media Keys & Control Center:** Full `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` support (AirPods, Touch Bar, keyboard media keys).
- **Automation & Deep Links:** `wenamp://` custom URL scheme, Finder document associations (`.wsz`, `.flac`, `.mp3`, `.cue`, `.m3u`), and AppleScript scripting dictionary (`Wenamp.sdef`).

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Z` / `X` / `C` / `V` / `B` | Previous / Play / Pause / Stop / Next |
| `Space` | Play / Pause |
| `←` / `→` | Seek `-5s` / `+5s` |
| `↑` / `↓` | Volume `+5%` / `-5%` |
| `J` | Jump to File (queue filter + quick YouTube Music search) |
| `⌘F` | Focus Search in Media Library |
| `⌘O` / `⌘U` | Open Local Files or `.wsz` Skin / Open YouTube URL |
| `⌘I` | Show Current Track Info |
| `⌘,` | Open Preferences |
| `⌘T` | Toggle Always on Top |
| `⌘⇧L` | Switch Dark / Light Theme |
| `⌘⇧D` | Toggle Large UI Scale |
| `Alt+G` | Toggle 10-Band Equalizer Drawer |
| `Alt+E` | Toggle Queue View |
| `Alt+L` | Switch to Media Library Catalog |
| `Alt+Y` | Toggle Synced Lyrics Pane |
| `Alt+V` | Toggle Video / MV Pane |

---

## Requirements

- **macOS 15.4+** (Apple Silicon or Intel)
- **Swift 6+** (Xcode or macOS Command Line Tools)

---

## Building, Testing & Packaging

### Run Unit Tests
```bash
swift test
```
Runs all **78** unit tests across `AudioDSPTests`, `LocalAudioEngineTests`, `WinampSkinEngineTests`, and `YouTubeAskCoreTests`.

### Build & Launch `Wenamp.app`
```bash
# Debug build
./scripts/bundle-app.sh debug
open .build/app/Wenamp.app

# Release build
./scripts/bundle-app.sh release
open .build/app/Wenamp.app
```

### Build Distributable macOS `.dmg` Installer
```bash
./scripts/create-dmg.sh
# Output: dist/Wenamp-0.1.0.dmg (drag Wenamp.app -> Applications)
```
Pass `--skip-build` if `.build/app/Wenamp.app` is already built in Release configuration.

---

## URL Scheme & AppleScript

### `wenamp://` Deep Links
```bash
open "wenamp://play?v=dQw4w9WgXcQ"
open "wenamp://playlist?list=PL..."
open "wenamp://album?id=MPRE..."
open "wenamp://artist?id=UC..."
open "wenamp://open?url=https://music.youtube.com/watch?v=dQw4w9WgXcQ"
```

### AppleScript
```bash
osascript -e 'tell application "Wenamp" to playpause'
osascript -e 'tell application "Wenamp" to next track'
osascript -e 'tell application "Wenamp" to set volume 80'
osascript -e 'tell application "Wenamp" to get player info'
```

---

## Documentation

- [docs/PLAN.md](docs/PLAN.md) — Product roadmap & completed feature matrix (Phases 0–6)
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Technical architecture, SwiftPM module map, Core Audio DSP pipeline, and skin engine design
- [docs/design/DESIGN_SPEC.md](docs/design/DESIGN_SPEC.md) — Neo-Retro visual design specification and token system
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — Full MIT notices for upstream components

---

## Credits & Acknowledgements

Wenamp is an independent open-source project built on ideas and MIT-licensed components adapted from:

- **[sozercan/kaset](https://github.com/sozercan/kaset)** — YouTube / YouTube Music macOS client architecture, InnerTube API, playback bridge, scrobbling, and Core Audio Process Tap engine.
- **[wishval/wamp](https://github.com/wishval/wamp)** — Native macOS Winamp 2.x `.wsz` skin engine, retro AppKit patterns, and local audio/CUE playback components.
- **[weichsel/ZIPFoundation](https://github.com/weichsel/ZIPFoundation)** — In-memory `.wsz` archive extraction.

## Disclaimer

Wenamp is an independent open-source project and is not affiliated with, endorsed by, or connected to Winamp / Llama Group, YouTube / Google, or the upstream authors of Kaset and Wamp. Third-party `.wsz` skins are user-supplied and are not bundled in this repository.

## License

MIT License — see [LICENSE](LICENSE).
