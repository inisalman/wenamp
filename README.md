# Wenamp

A native macOS YouTube Music & local audio player with a classic 2000s Winamp 2.x interface, full `.wsz` skin support, a real-time 10-band equalizer, and an FFT spectrum visualizer.

> **Status:** Planning & Active Development — see [docs/PLAN.md](docs/PLAN.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Planned Features

- **Classic 2000s UI & `.wsz` Skins:** Full `.wsz` skin loading (`main.bmp`, `eqmain.bmp`, `pledit.bmp`, `gen.bmp`, `viscolor.txt`, `region.txt`), magnetic window docking, Window Shade mode, and pixel-perfect 2× Double Size scaling.
- **YouTube Music & YouTube Streaming:** Native InnerTube client with Google sign-in, skinned Media Library (Home, Explore, Search, Library, Playlists), Synced Lyrics, Smart Shuffle, and optional Music Video / PiP window.
- **Real-Time 10-Band EQ & Visualizer:** Core Audio Process Tap DSP with classic Winamp 10-band frequencies (`60 Hz`–`16 kHz`), preamp, stereo balance, `.eqf` preset import/export, and 60fps `vDSP` FFT Spectrum Analyzer & Oscilloscope.
- **Local Audio Playback:** Play local MP3, AAC, FLAC, WAV, AIFF, and `.cue`/`.m3u`/`.pls` playlists alongside YouTube Music tracks in one unified queue.
- **macOS Native:** Built in Swift (AppKit + SwiftUI) with media keys, Control Center Now Playing, Menu Bar controls, and classic Winamp hotkeys (`Z/X/C/V/B`, `J`, `⌘⇧D`).

## Credits & Acknowledgements

Wenamp is an independent open-source project built on ideas and MIT-licensed components adapted from:

- **[sozercan/kaset](https://github.com/sozercan/kaset)** — YouTube / YouTube Music macOS client architecture, InnerTube API, playback bridge, and Core Audio Process Tap engine.
- **[wishval/wamp](https://github.com/wishval/wamp)** — Native macOS Winamp 2.x interface, `.wsz` skin engine, and local audio/CUE playback inspiration.

## Disclaimer

Wenamp is an independent open-source project and is not affiliated with, endorsed by, or connected to Winamp / Llama Group, YouTube / Google, or the upstream authors of Kaset and Wamp. Classic `.wsz` skins are user-supplied and not bundled in this repository.

## License

MIT License — see [LICENSE](LICENSE).
