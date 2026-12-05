# Wenamp desktop UI implementation spec

Wenamp Neo-Retro is the original desktop skin for the Swift 6 AppKit and SwiftUI player. The implementation source of truth is the [Desktop UI canvas](https://app.wonder.so/salman/files/01a2456c-9874-7662-9b4d-cb004c5ac482/branches/main/pages/01a2456c-9878-770b-95f4-aea4ac30db85). [tokens.json](tokens.json) republishes the palette, sizing, fader and LCD geometry, and classic skin mappings in machine-readable form.

## AppKit integration and coordinates

Use AppKit to own borderless windows, dragging and snapping, shade transitions, focus, and ordering. Host browse and reading content in `NSHostingView` or use native AppKit views. Keep the now-playing state, queue selection, EQ mode, and transport actions in the app model so all panels use the same values. Draw the classic chrome and meters with backing-aligned geometry. Deliver UI state on the main actor and meter samples independently of the real-time audio callback. [Apple’s AppKit integration documentation](https://developer.apple.com/documentation/swiftui/appkit-integration)

Every rectangle is `(x, y, width, height)`, local to the top-left corner of its named frame. The 1× column is the window’s size and placement in macOS points at classic size. The 2× column is the corresponding Retina backing-pixel grid. In an unflipped view use `yAppKit = logicalFrameHeight − y − height`. Align seams and hairlines to the current backing store. The Double Size setting scales the classic window in points independently of Retina. Text rectangles describe layout slots and adaptive text uses the available slot width. [Apple’s backing coordinate conversion documentation](https://developer.apple.com/documentation/appkit/nswindow/converttobacking(_:))

Keep the docked windows on a shared x origin with a gap of 0 pt / 0 px. Moving a docked group moves its attached windows together. Shade preserves width and reduces the affected panel to 14 pt / 28 px, then reflows its docked neighbors. Restoring a panel leaves playback state and position intact.

## Colors and elevation

| Token | sRGB hex | Role |
| --- | --- | --- |
| `edge/divider` | `#272E38` | Quiet rules and chart guides |
| `edge/focus` | `#DDE3EC` | Keyboard focus ring |
| `edge/highlight` | `#3D4657` | Raised top and left edge |
| `edge/shadow` | `#0C0E13` | Raised bottom and right edge |
| `edge/thumb` | `#596575` | Fader caps and strong ticks |
| `signal/amber` | `#F5A623` | Upper meter segments |
| `signal/phosphor` | `#34E878` | Playback, active rows and lyrics, and LEDs |
| `signal/red` | `#FF4D4D` | Peak and clipping segments |
| `signal/standby` | `#344137` | Unlit pip and clock segments |
| `surface/chassis` | `#1E222A` | Matte anodized frame and disabled cap |
| `surface/control-well` | `#15181E` | Chrome and inset control trays |
| `surface/hover` | `#303846` | Hover face |
| `surface/lcd` | `#0A0D10` | Display, field, reading, and queue wells |
| `surface/raised` | `#2A303B` | Raised hardware face |
| `surface/selected` | `#263B59` | Selection fill |
| `surface/workbench` | `#11151A` | Auxiliary dark panel |
| `text/primary` | `#DDE3EC` | Labels, titles, and selected text |
| `text/secondary` | `#8B96A8` | Muted metadata and disabled labels |

Render the bevel at one backing pixel. The reference stroke is 0.5 pt / 1 px at Retina. On a 1× display use a one-physical-pixel line after alignment. Radius is 1 pt / 2 px on chassis corners, wells, buttons, badges, and covers. Raise a cap using a top and left highlight, bottom and right shadow, and the raised face. Lower an inset well or pressed cap by reversing the four edges and switching to the inset fill. The LCD uses the recessed edges and the LCD fill. Keep the finishes matte and the inner controls flat against their wells.

Shadows are absent in the canvas previews and at the joined seams. A detached runtime cluster can use one standard AppKit window shadow around the exterior. Chassis colors remain neutral. Green marks live playback and state, and amber/red are confined to meter and clipping ranges. Primary on blue selection is 8.79:1, secondary on chassis is 5.33:1, and secondary on LCD is 6.52:1. Use primary for selected-row metadata to preserve the 4.5:1 text target.

## Typography

Use SF Pro through the system UI font. Request the system monospaced design for SF Mono-style readouts, with Menlo available as a fallback. Use tabular numerals for time, durations, frequency, bitrate, and other data that updates in-place. The large elapsed clock uses the original four-digit segment geometry in [tokens.json](tokens.json) inside a 41.5 × 13.5 pt / 83 × 27 px viewport. Expose the elapsed duration as a readable accessibility value.

| Style | Font | 1× / 2× size | Weight | 1× / 2× tracking | 1× / 2× line height |
| --- | --- | --- | ---: | --- | --- |
| Window title | SF Mono | 6 pt / 12 px | 700 | 1.44 pt / 2.88 px | 6 pt / 12 px |
| Hardware legend | SF Mono | 5.5 pt / 11 px | 600 | 0.385 pt / 0.77 px | 5.5 pt / 11 px |
| Clutter key | SF Mono | 4.5 pt / 9 px | 700 | 0 pt / 0 px | 4.5 pt / 9 px |
| Mode value | SF Mono | 4.5 pt / 9 px | 400 | 0 pt / 0 px | 4.5 pt / 9 px |
| LCD marquee | SF Mono | 7.5 pt / 15 px | 600 | -0.15 pt / -0.3 px | 7.5 pt / 15 px |
| Telemetry value | SF Mono | 8 pt / 16 px | 700 | 0 pt / 0 px | 8 pt / 16 px |
| Telemetry unit | SF Mono | 5 pt / 10 px | 400 | 0 pt / 0 px | 5 pt / 10 px |
| Source badge | SF Mono | 5 pt / 10 px | 600 | 0.2 pt / 0.4 px | 6.5 pt / 13 px |
| Duration | SF Mono | 6 pt / 12 px | 400 | 0 pt / 0 px | 9 pt / 18 px |
| Queue timing | SF Mono | 6.5 pt / 13 px | 600 | 0 pt / 0 px | 9.75 pt / 19.5 px |
| Playlist and navigation | SF Pro | 7 pt / 14 px | 400 | 0 pt / 0 px | 10.5 pt / 21 px |
| Active playlist and navigation | SF Pro | 7 pt / 14 px | 600 | 0 pt / 0 px | 10.5 pt / 21 px |
| Catalog regular | SF Pro | 6.5 pt / 13 px | 400 | 0 pt / 0 px | 9.75 pt / 19.5 px |
| Catalog title | SF Pro | 6.5 pt / 13 px | 600 | 0 pt / 0 px | 9.75 pt / 19.5 px |
| Quick Picks heading | SF Pro | 7.5 pt / 15 px | 600 | 0 pt / 0 px | 9 pt / 18 px |
| Quick Picks album | SF Pro | 6.5 pt / 13 px | 600 | 0 pt / 0 px | 7.5 pt / 15 px |
| Quick Picks artist | SF Pro | 5.5 pt / 11 px | 400 | 0 pt / 0 px | 6 pt / 12 px |
| Lyrics song title | SF Pro | 10 pt / 20 px | 600 | 0 pt / 0 px | 12.5 pt / 25 px |
| Lyrics standard | SF Pro | 7.5 pt / 15 px | 400 | 0 pt / 0 px | 11.25 pt / 22.5 px |
| Lyrics active | SF Pro | 8.5 pt / 17 px | 600 | 0 pt / 0 px | 12.75 pt / 25.5 px |
| Lyrics timestamp | SF Mono | 5.5 pt / 11 px | 400 | 0 pt / 0 px | 8.25 pt / 16.5 px |
| State title | SF Pro | 7 pt / 14 px | 600 | 0 pt / 0 px | 10.5 pt / 21 px |
| State body | SF Pro | 6 pt / 12 px | 400 | 0 pt / 0 px | 8 pt / 16 px |
| Reference title | SF Pro | 12 pt / 24 px | 600 | -0.3 pt / -0.6 px | 14.5 pt / 29 px |
| Reference section | SF Pro | 8 pt / 16 px | 600 | 0 pt / 0 px | 9.5 pt / 19 px |

## Geometry

### Docked Classic Stack

275 × 464 pt logical / 550 × 928 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Main Player | 0, 0, 275, 116 | 0, 0, 550, 232 |
| Graphic EQ | 0, 116, 275, 116 | 0, 232, 550, 232 |
| Playlist Editor | 0, 232, 275, 232 | 0, 464, 550, 464 |

### Main Player

275 × 116 pt logical / 550 × 232 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 274, 15 | 1, 1, 548, 30 |
| Minimize | 238.5, 3.5, 9.5, 8.5 | 477, 7, 19, 17 |
| Shade | 249.5, 3.5, 9.5, 8.5 | 499, 7, 19, 17 |
| Close | 260.5, 3.5, 9.5, 8.5 | 521, 7, 19, 17 |
| Etched mark | 5, 5, 5, 5 | 10, 10, 10, 10 |
| Wordmark and grip field | 42.5, 0.5, 190, 14.5 | 85, 1, 380, 29 |
| Clutterbar | 6.5, 19.5, 11, 36.5 | 13, 39, 22, 73 |
| O · Options | 8, 21, 8, 6.5 | 16, 42, 16, 13 |
| A · Always on Top | 8, 28, 8, 6.5 | 16, 56, 16, 13 |
| I · Track Info | 8, 34.5, 8, 6.5 | 16, 69, 16, 13 |
| D · Double Size | 8, 41.5, 8, 6.5 | 16, 83, 16, 13 |
| V · Visualizer | 8, 48, 8, 6.5 | 16, 96, 16, 13 |
| LCD well | 21, 19.5, 247.5, 36.5 | 42, 39, 495, 73 |
| Telemetry column | 21.5, 20, 79, 35.5 | 43, 40, 158, 71 |
| Play-state glyph | 26, 28, 5, 5 | 52, 56, 10, 10 |
| Elapsed clock | 35.5, 24, 41.5, 13.5 | 71, 48, 83, 27 |
| 19-bar analyzer and peaks | 26, 41, 69, 10.5 | 52, 82, 138, 21 |
| Track and format column | 100.5, 20, 167.5, 35.5 | 201, 40, 335, 71 |
| Marquee strip | 105, 25, 158.5, 12 | 210, 50, 317, 24 |
| Format tray | 105, 37, 158.5, 13 | 210, 74, 317, 26 |
| Bitrate and kbps slot | 105, 40.5, 35, 8.5 | 210, 81, 70, 17 |
| Sample rate and kHz slot | 148, 40.5, 28, 8.5 | 296, 81, 56, 17 |
| Stereo slot | 183.5, 42, 24, 7 | 367, 84, 48, 14 |
| Source badge | 220.5, 42.5, 16.5, 9.5 | 441, 85, 33, 19 |
| Like key | 251.5, 42, 12, 10 | 503, 84, 24, 20 |
| Volume assembly | 6.5, 59.5, 90.5, 17.5 | 13, 119, 181, 35 |
| Volume rail | 6.5, 69.5, 90.5, 5 | 13, 139, 181, 10 |
| Volume thumb at 76% | 73.5, 68, 10, 8 | 147, 136, 20, 16 |
| Balance assembly | 101.5, 59.5, 96.5, 17.5 | 203, 119, 193, 35 |
| Balance rail | 101.5, 69.5, 96.5, 5 | 203, 139, 193, 10 |
| Centered balance thumb | 145, 68, 10, 8 | 290, 136, 20, 16 |
| EQ window toggle | 204, 61.5, 20.5, 13.5 | 408, 123, 41, 27 |
| PL window toggle | 226, 61.5, 20.5, 13.5 | 452, 123, 41, 27 |
| ML window toggle | 248, 61.5, 20.5, 13.5 | 496, 123, 41, 27 |
| Seek hit region | 6.5, 80.5, 262, 10 | 13, 161, 524, 20 |
| Seek rail | 6.5, 82.5, 262, 6 | 13, 165, 524, 12 |
| Seek thumb at 54% | 145.5, 81.5, 10, 8 | 291, 163, 20, 16 |
| Transport bank | 6.5, 95, 136.5, 16.5 | 13, 190, 273, 33 |
| Previous | 6.5, 95, 21.5, 16.5 | 13, 190, 43, 33 |
| Play | 29.5, 95, 21.5, 16.5 | 59, 190, 43, 33 |
| Pause | 52.5, 95, 21.5, 16.5 | 105, 190, 43, 33 |
| Stop | 75.5, 95, 21.5, 16.5 | 151, 190, 43, 33 |
| Next | 98.5, 95, 21.5, 16.5 | 197, 190, 43, 33 |
| Eject / Open | 121.5, 95, 21.5, 16.5 | 243, 190, 43, 33 |
| SHUF | 173, 95, 47, 16.5 | 346, 190, 94, 33 |
| REP | 221.5, 95, 47, 16.5 | 443, 190, 94, 33 |

### 10-Band Equalizer

275 × 116 pt logical / 550 × 232 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 274, 15 | 1, 1, 548, 30 |
| Minimize | 238.5, 3.5, 9.5, 8.5 | 477, 7, 19, 17 |
| Shade | 249.5, 3.5, 9.5, 8.5 | 499, 7, 19, 17 |
| Close | 260.5, 3.5, 9.5, 8.5 | 521, 7, 19, 17 |
| ON | 6.5, 28, 24, 13 | 13, 56, 48, 26 |
| AUTO | 32.5, 28, 29.5, 13 | 65, 56, 59, 26 |
| Live response well | 66.5, 21.5, 152.5, 26 | 133, 43, 305, 52 |
| Decibel labels | 77, 24.5, 14.5, 20.5 | 154, 49, 29, 41 |
| Spline viewport | 94.5, 24.5, 113, 20 | 189, 49, 226, 40 |
| PRESETS | 223.5, 28, 45, 13 | 447, 56, 90, 26 |
| Fader enclosure | 6.5, 53, 262, 56 | 13, 106, 524, 112 |
| Preamp channel | 9.5, 57, 31, 48 | 19, 114, 62, 96 |
| 10-band bank | 44, 57, 221.5, 48 | 88, 114, 443, 96 |

Each fader rack is 13 × 33.5 pt / 26 × 67 px. In rack-local coordinates the slot is (5, 0, 3, 33.5) pt / (10, 0, 6, 67) px. The cap is 13 × 6 pt / 26 × 12 px. This table gives the preview positions for the illustrated gains.

| Band | Hz | Preview dB | Rack x, y at 1× | Rack x, y at 2× | Cap x, y at 1× | Cap x, y at 2× |
| --- | ---: | ---: | --- | --- | --- | --- |
| PREAMP | — | 2 | 17, 64 | 34, 128 | 17, 75.5 | 34, 151 |
| 60 | 60 | 4 | 48.5, 64 | 97, 128 | 48.5, 73 | 97, 146 |
| 170 | 170 | 3 | 70.5, 64 | 141, 128 | 70.5, 74 | 141, 148 |
| 310 | 310 | 1 | 93, 64 | 186, 128 | 93, 77 | 186, 154 |
| 600 | 600 | -1 | 115, 64 | 230, 128 | 115, 80 | 230, 160 |
| 1K | 1000 | -2 | 137, 64 | 274, 128 | 137, 81.5 | 274, 163 |
| 3K | 3000 | 0 | 159.5, 64 | 319, 128 | 159.5, 79 | 319, 158 |
| 6K | 6000 | 2 | 181.5, 64 | 363, 128 | 181.5, 75.5 | 363, 151 |
| 12K | 12000 | 4 | 204, 64 | 408, 128 | 204, 73 | 408, 146 |
| 14K | 14000 | 3 | 226, 64 | 452, 128 | 226, 74 | 452, 148 |
| 16K | 16000 | 2 | 248, 64 | 496, 128 | 248, 75.5 | 496, 151 |

### Playlist Editor

275 × 232 pt logical / 550 × 464 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 274, 15 | 1, 1, 548, 30 |
| Minimize | 238.5, 3.5, 9.5, 8.5 | 477, 7, 19, 17 |
| Shade | 249.5, 3.5, 9.5, 8.5 | 499, 7, 19, 17 |
| Close | 260.5, 3.5, 9.5, 8.5 | 521, 7, 19, 17 |
| Queue well | 6.5, 20, 262, 171.5 | 13, 40, 524, 343 |
| Column header | 7, 20.5, 261, 14 | 14, 41, 522, 28 |
| Row 1 · playing | 7, 34.5, 261, 14.5 | 14, 69, 522, 29 |
| Row 2 · selected | 7, 49, 261, 14.5 | 14, 98, 522, 29 |
| Row 1 index slot | 11.5, 34.5, 14, 14.5 | 23, 69, 28, 29 |
| Row 1 track slot | 25.5, 34.5, 184, 14.5 | 51, 69, 368, 29 |
| Row 1 tag slot | 209.5, 34.5, 28, 14.5 | 419, 69, 56, 29 |
| Row 1 example tag | 209.5, 37.5, 16.5, 8.5 | 419, 75, 33, 17 |
| Row 1 duration slot | 237.5, 34.5, 26, 14.5 | 475, 69, 52, 29 |
| Queue status | 7, 179.5, 261, 11.5 | 14, 359, 522, 23 |
| ADD | 6.5, 196, 46, 12.5 | 13, 392, 92, 25 |
| REM | 54.5, 196, 45.5, 12.5 | 109, 392, 91, 25 |
| SEL | 102, 196, 43.5, 12.5 | 204, 392, 87, 25 |
| MISC | 147.5, 196, 48.5, 12.5 | 295, 392, 97, 25 |
| LIST OPTS | 198, 196, 70.5, 12.5 | 396, 392, 141, 25 |
| Totals and transport well | 6.5, 211.5, 262, 14 | 13, 423, 524, 28 |
| Mini previous | 10.5, 214, 11.5, 9.5 | 21, 428, 23, 19 |
| Mini play | 24, 214, 11.5, 9.5 | 48, 428, 23, 19 |
| Mini pause | 37.5, 214, 11.5, 9.5 | 75, 428, 23, 19 |
| Mini stop | 51, 214, 11.5, 9.5 | 102, 428, 23, 19 |
| Mini next | 64.5, 214, 11.5, 9.5 | 129, 428, 23, 19 |
| Track / Queue timing slot | 162.5, 212, 102, 13 | 325, 424, 204, 26 |

### Media Library

480 × 290 pt logical / 960 × 580 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 479, 16 | 1, 1, 958, 32 |
| Minimize | 443.5, 4, 9.5, 8.5 | 887, 8, 19, 17 |
| Shade | 454.5, 4, 9.5, 8.5 | 909, 8, 19, 17 |
| Close | 465.5, 4, 9.5, 8.5 | 931, 8, 19, 17 |
| Navigation rail | 0.5, 16.5, 95, 273 | 1, 33, 190, 546 |
| Home | 5, 40.5, 85.5, 15.5 | 10, 81, 171, 31 |
| Explore | 5, 56, 85.5, 15.5 | 10, 112, 171, 31 |
| Search nav item | 5, 71.5, 85.5, 15.5 | 10, 143, 171, 31 |
| Liked Songs | 5, 111.5, 85.5, 15.5 | 10, 223, 171, 31 |
| Playlists nav item | 5, 127, 85.5, 15.5 | 10, 254, 171, 31 |
| Albums nav item | 5, 142.5, 85.5, 15.5 | 10, 285, 171, 31 |
| Artists nav item | 5, 158, 85.5, 15.5 | 10, 316, 171, 31 |
| History | 5, 173.5, 85.5, 15.5 | 10, 347, 171, 31 |
| Local Music | 5, 189, 85.5, 15.5 | 10, 378, 171, 31 |
| Google Account footer | 5, 257, 85.5, 27.5 | 10, 514, 171, 55 |
| Search field | 101.5, 22.5, 372, 17 | 203, 45, 744, 34 |
| Search shortcut badge | 450, 26, 18, 10.5 | 900, 52, 36, 21 |
| Songs filter | 101.5, 43, 36, 13 | 203, 86, 72, 26 |
| Albums filter | 137.5, 43, 39, 13 | 275, 86, 78, 26 |
| Artists filter | 176.5, 43, 37, 13 | 353, 86, 74, 26 |
| Playlists filter | 213.5, 43, 42.5, 13 | 427, 86, 85, 26 |
| Videos filter | 256, 43, 37.5, 13 | 512, 86, 75, 26 |
| Quick Picks | 101.5, 61, 372, 74 | 203, 122, 744, 148 |
| Cover 1 | 101.5, 73, 46, 46 | 203, 146, 92, 92 |
| Cover 2 | 164, 73, 46, 46 | 328, 146, 92, 92 |
| Cover 3 | 227, 73, 46, 46 | 454, 146, 92, 92 |
| Cover 4 | 289.5, 73, 46, 46 | 579, 146, 92, 92 |
| Cover 5 | 352, 73, 46, 46 | 704, 146, 92, 92 |
| Cover 6 | 415, 73, 46, 46 | 830, 146, 92, 92 |
| Catalog table | 101.5, 140, 372, 143.5 | 203, 280, 744, 287 |
| Column headers | 102, 140.5, 371, 12.5 | 204, 281, 742, 25 |
| First track row | 102, 153, 371, 15.5 | 204, 306, 742, 31 |
| Hovered third row | 102, 184, 371, 15.5 | 204, 368, 742, 31 |
| Index column | 106, 153, 13, 15.5 | 212, 306, 26, 31 |
| Title column | 122.5, 153, 78, 15.5 | 245, 306, 156, 31 |
| Artist column | 204, 153, 68, 15.5 | 408, 306, 136, 31 |
| Album column | 276, 153, 97, 15.5 | 552, 306, 194, 31 |
| Source column | 376.5, 153, 30, 15.5 | 753, 306, 60, 31 |
| Time column | 410, 153, 22.5, 15.5 | 820, 306, 45, 31 |
| Actions column | 436, 153, 33, 15.5 | 872, 306, 66, 31 |
| Like action | 442, 186.5, 12.5, 10.5 | 884, 373, 25, 21 |
| Queue action | 456.5, 186.5, 12.5, 10.5 | 913, 373, 25, 21 |
| Results footer | 102, 272, 371, 11 | 204, 544, 742, 22 |

### Companion Windows and States

507 × 383 pt logical / 1014 × 766 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Shade stack including caption | 0, 0, 275, 56 | 0, 0, 550, 112 |
| Player shade | 0, 14, 275, 14 | 0, 28, 550, 28 |
| EQ shade | 0, 28, 275, 14 | 0, 56, 550, 28 |
| Playlist shade | 0, 42, 275, 14 | 0, 84, 550, 28 |
| Jump to File | 0, 68, 240, 180 | 0, 136, 480, 360 |
| Synced Lyrics | 287, 0, 220, 260 | 574, 0, 440, 520 |
| Empty Queue | 0, 272, 163, 111 | 0, 544, 326, 222 |
| Audio Tap Permission | 172, 272, 163, 111 | 344, 544, 326, 222 |
| Skin Switcher | 344, 272, 163, 111 | 688, 544, 326, 222 |

### Main Player Shade

275 × 14 pt logical / 550 × 28 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Window name | 3, 0.5, 27.5, 13 | 6, 1, 55, 26 |
| Expand shade | 251, 2.75, 10, 8.5 | 502, 5.5, 20, 17 |
| Close | 262, 2.75, 10, 8.5 | 524, 5.5, 20, 17 |
| Mini marquee and clock | 33.5, 2.25, 123.5, 9.5 | 67, 4.5, 247, 19 |
| 8-bar analyzer | 160, 3.5, 25.5, 7 | 320, 7, 51, 14 |
| Previous | 188.5, 2.75, 10, 8.5 | 377, 5.5, 20, 17 |
| Play | 199.5, 2.75, 10, 8.5 | 399, 5.5, 20, 17 |
| Pause | 210.5, 2.75, 10, 8.5 | 421, 5.5, 20, 17 |
| Stop | 221.5, 2.75, 10, 8.5 | 443, 5.5, 20, 17 |
| Next | 232.5, 2.75, 10, 8.5 | 465, 5.5, 20, 17 |

### Equalizer Shade

275 × 14 pt logical / 550 × 28 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Window name | 3, 0.5, 27.5, 13 | 6, 1, 55, 26 |
| Expand shade | 251, 2.75, 10, 8.5 | 502, 5.5, 20, 17 |
| Close | 262, 2.75, 10, 8.5 | 524, 5.5, 20, 17 |
| EQ on indicator | 33.5, 0.5, 12, 13 | 67, 1, 24, 26 |
| Preamp label | 48.5, 0.5, 21.5, 13 | 97, 1, 43, 26 |
| Preamp rail | 73, 4.5, 51.5, 5 | 146, 9, 103, 10 |
| Balance label | 127.5, 0.5, 25.5, 13 | 255, 1, 51, 26 |
| Balance rail | 156, 4.5, 55, 5 | 312, 9, 110, 10 |

### Playlist Shade

275 × 14 pt logical / 550 × 28 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Window name | 3, 0.5, 27.5, 13 | 6, 1, 55, 26 |
| Expand shade | 251, 2.75, 10, 8.5 | 502, 5.5, 20, 17 |
| Close | 262, 2.75, 10, 8.5 | 524, 5.5, 20, 17 |
| Track title and queue duration | 33.5, 2.5, 166.5, 9 | 67, 5, 333, 18 |
| Track count and expand | 203, 2.75, 21.5, 8.5 | 406, 5.5, 43, 17 |

### Jump to File

240 × 180 pt logical / 480 × 360 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 239, 15 | 1, 1, 478, 30 |
| Minimize | 203.5, 3.5, 9.5, 8.5 | 407, 7, 19, 17 |
| Shade | 214.5, 3.5, 9.5, 8.5 | 429, 7, 19, 17 |
| Close | 225.5, 3.5, 9.5, 8.5 | 451, 7, 19, 17 |
| Focused filter | 6.5, 21.5, 227, 17.5 | 13, 43, 454, 35 |
| Clear query | 217, 25, 12, 10.5 | 434, 50, 24, 21 |
| Result well | 6.5, 43, 227, 98 | 13, 86, 454, 196 |
| Results heading | 7, 43.5, 226, 12 | 14, 87, 452, 24 |
| First result row | 7, 55.5, 221, 14 | 14, 111, 442, 28 |
| Scroll rail | 229.5, 57.5, 2, 81 | 459, 115, 4, 162 |
| Search YouTube Music action | 6.5, 145, 227, 17 | 13, 290, 454, 34 |
| Keyboard hints | 6.5, 166, 227, 7.5 | 13, 332, 454, 15 |

### Synced Lyrics

220 × 260 pt logical / 440 × 520 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 219, 15 | 1, 1, 438, 30 |
| Minimize | 183.5, 3.5, 9.5, 8.5 | 367, 7, 19, 17 |
| Shade | 194.5, 3.5, 9.5, 8.5 | 389, 7, 19, 17 |
| Close | 205.5, 3.5, 9.5, 8.5 | 411, 7, 19, 17 |
| Track metadata | 6, 21, 208, 26.5 | 12, 42, 416, 53 |
| SYNC ON | 183, 28.5, 29.5, 11.5 | 366, 57, 59, 23 |
| Reading well | 6, 52.5, 208, 186.5 | 12, 105, 416, 373 |
| First lyric row | 10.5, 64.5, 199, 21 | 21, 129, 398, 42 |
| Active lyric row | 10.5, 127.5, 199, 21 | 21, 255, 398, 42 |
| Timestamp slot | 14.5, 127.5, 23.5, 21 | 29, 255, 47, 42 |
| Lyric text slot | 40.5, 127.5, 165, 21 | 81, 255, 330, 42 |
| Sync timing footer | 10.5, 224, 199, 14.5 | 21, 448, 398, 29 |
| Playback rail | 7, 246.5, 206, 5 | 14, 493, 412, 10 |
| Playback thumb at 67% | 142.5, 245, 10, 8 | 285, 490, 20, 16 |

### Empty Queue

163 × 111 pt logical / 326 × 222 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 162, 15 | 1, 1, 324, 30 |
| Minimize | 126.5, 3.5, 9.5, 8.5 | 253, 7, 19, 17 |
| Shade | 137.5, 3.5, 9.5, 8.5 | 275, 7, 19, 17 |
| Close | 148.5, 3.5, 9.5, 8.5 | 297, 7, 19, 17 |
| Empty message well | 5.5, 20.5, 152, 51 | 11, 41, 304, 102 |
| Search YouTube Music | 5.5, 76, 152, 14 | 11, 152, 304, 28 |
| Drop Audio / .cue / .wsz Files | 5.5, 92.5, 152, 13 | 11, 185, 304, 26 |

### Audio Tap Permission

163 × 111 pt logical / 326 × 222 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 162, 15 | 1, 1, 324, 30 |
| Minimize | 126.5, 3.5, 9.5, 8.5 | 253, 7, 19, 17 |
| Shade | 137.5, 3.5, 9.5, 8.5 | 275, 7, 19, 17 |
| Close | 148.5, 3.5, 9.5, 8.5 | 297, 7, 19, 17 |
| Permission banner | 5.5, 20.5, 152, 56 | 11, 41, 304, 112 |
| Permission title | 10, 25, 143, 10.5 | 20, 50, 286, 21 |
| Permission explanation | 10, 39, 143, 16 | 20, 78, 286, 32 |
| Grant Audio Access | 10, 58.5, 55.5, 13.5 | 20, 117, 111, 27 |
| Playback continues | 101, 58.5, 52, 13.5 | 202, 117, 104, 27 |
| Idle FFT strip | 5.5, 81, 152, 24.5 | 11, 162, 304, 49 |

### Skin Switcher

163 × 111 pt logical / 326 × 222 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Title bar | 0.5, 0.5, 162, 15 | 1, 1, 324, 30 |
| Minimize | 126.5, 3.5, 9.5, 8.5 | 253, 7, 19, 17 |
| Shade | 137.5, 3.5, 9.5, 8.5 | 275, 7, 19, 17 |
| Close | 148.5, 3.5, 9.5, 8.5 | 297, 7, 19, 17 |
| Preview shelf | 5.5, 21.5, 152, 40 | 11, 43, 304, 80 |
| Wenamp thumbnail | 5.5, 21.5, 45.5, 23.5 | 11, 43, 91, 47 |
| Tape Deck thumbnail | 57.5, 21.5, 45.5, 23.5 | 115, 43, 91, 47 |
| Ice Rack thumbnail | 109, 21.5, 45.5, 23.5 | 218, 43, 91, 47 |
| Apply behavior label | 5.5, 80, 152, 9 | 11, 160, 304, 18 |
| Load .wsz Skin | 5.5, 91.5, 152, 14 | 11, 183, 304, 28 |

### Component and Token Spec

275 × 504 pt logical / 550 × 1008 px Retina.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Introduction | 0, 0, 275, 40 | 0, 0, 550, 80 |
| Surface and typography tokens | 0, 40, 275, 115 | 0, 80, 550, 230 |
| Hardware and mode states | 0, 155, 275, 156 | 0, 310, 550, 312 |
| Preset menu | 0, 311, 275, 68 | 0, 622, 550, 136 |
| Micro-icon grid | 0, 379, 275, 125 | 0, 758, 550, 250 |

## Shared interactive states

Use these rules for full-size and shade keys, title bar controls, menus, filter tabs, Like, navigation items, seek and mixer controls, and EQ faders. Provide a named accessibility action for every glyph-only control and report toggle state or adjustable value separately from its label. Maintain keyboard traversal in visual order.

| State | Keys and row actions | Faders, fields, and lists |
| --- | --- | --- |
| Default | Raised face, primary glyph, top-left highlight and bottom-right shadow | Inset track or field and machined cap. Use secondary text on dark wells. |
| Hover | Hover face and raised bevel. Show the library’s Like and Add to Queue keys. | Highlight the cap under the pointer. Reveal actions without moving the catalog columns. |
| Pressed | Invert the bevel and use the control-well fill during the press. Activate on release inside the hit region. | Reverse the cap bevel while dragging. Clamp values and update the live value. |
| Active / lit | Inset face with a 2.5 pt / 5 px green pip where a mode indicator exists. Use a solid heart for liked state. | Green for current playback and enabled fader signal. Use blue plus primary text for selection. |
| Keyboard focus | Silver ring 1 pt / 2 px wide at 0.5 pt / 1 px offset. Space or Return activates the focused key. | Use the same ring for the input or cap. Arrows move list selection or nudge adjustment. |
| Disabled | Chassis-colored face and muted foreground. Suppress activation and hover. | Dim the cap and expose the disabled state. Preserve the last meaningful value when useful. |

## Window and control behavior

### Main Player and shades

- The chrome keys minimize, toggle Shade, and close the addressed window. The etched title and grooves provide the drag surface. The clutterbar provides Options, Always on Top, Track Info, Double Size, and Visualizer. Always on Top and Double Size expose checked state. EQ, PL, and ML expose the corresponding window visibility and light the on indicator.
- Center the stereo detent between L and R. Use 12 stepped cells in the volume well and show the current percentage. The mixer and seek caps are 10 × 8 pt / 20 × 16 px. Use a wider hit region than the cap, and support click, drag, and keyboard adjustment. Seek progress derives from the real elapsed time and duration. The 54% thumb in the canvas is a sample.
- Drive the 19-band segmented FFT and its separate peak holds from the current stream. Use the 8-band geometry when shaded. The full analyzer counts from the bottom, with green for indices 0–4, amber for 5–6, and red from 7. Give visibility to loss of signal or capture access with an idle display. Use a clipped marquee, with static overflow treatment and an accessible full track title when Reduce Motion is enabled.
- Previous, Play, Pause, Stop, Next, and Eject/Open share the transport across all panels. Open presents supported local audio and playlist inputs. Disable unavailable source actions. SHUF cycles Off → Shuffle → Smart Shuffle. REP cycles Off → All → One. The standby pip communicates Off. Use the distinct mode glyph and accessible state label for Smart Shuffle and Repeat One. Use the same selected state in full and shade modes.
- The LCD format tray displays bitrate, sample rate, channel layout, and source. Render source tags such as YTM, YT, FLAC, WAV, and MP3 from the data. Show a neutral placeholder if a format value is unavailable, and expose Like for sources that support it.

### Graphic EQ and audio permission

- ON controls bypass and AUTO controls automatic presets, each with its physical LED and accessible toggle value. PRESETS anchors a menu with Flat, Rock, Electronic, Import .eqf, and Export .eqf. Retain the current preset when the picker is canceled and apply imported settings after validation.
- Map preamp and band values over −12 to +12 dB and center the flat detent at 0 dB. Generate the response from the effective gains. Draw the +12, 0, and −12 dB guide lines. Reserve warm colors for peaks. Provide keyboard gain changes and a reachable hit area around each fader, with the numeric gain as an accessibility value.
- Place the permission banner inside EQ when system audio capture is unavailable. Grant Audio Access opens the relevant macOS permission flow and refreshes availability on return. Keep playback running, idle the FFT when capture is unavailable, and expose which live functions require access.

### Playlist, library, and lyrics

- Playlist rows pitch 14.5 pt / 29 px. Use fine dividers, right-aligned tabular durations and 10 px Retina mono tags with an edge highlight stroke. Draw the playing title in phosphor and draw the selected row on blue with primary text. Playback and selection remain separate. The timing strip example reads track length and queue total as `04:58 / 42:17`.
- ADD picks sources or files. REM removes or opens removal commands for selected entries. SEL manages selection. MISC groups secondary queue actions and LIST OPTS groups playlist save, load, and other list-level actions. Anchor each menu to its key and keep keyboard navigation there until dismissal.
- Media Library exposes Home, Explore, Search, Liked Songs, Playlists, Albums, Artists, History, and Local Music. The footer shows account connection or sign-in. Filters scope results to songs, albums, artists, playlists, or videos. Quick Picks uses six square reference tiles with original sample art in the export. Show source artwork when provided.
- Catalog rows pitch 15.5 pt / 31 px. Preserve the source, time, and action columns when other columns flex. Truncate long title or album values in their slots and expose their full values to accessibility. Hover and row focus both reveal Like and Add to Queue without shifting columns.
- Sync lyrics using the playback clock. Center the current line in the reading area, mark its timestamp and lyric in phosphor, and keep surrounding lines readable. Offer scroll and sync actions and keep seeking available from the bottom rail. The captured lines are original demo lyrics.

### Jump to File, empty queue, and skins

- J opens Jump to File outside text entry and focuses the query. Filter the queue as the user types. Up and Down move the result selection, Return plays, Escape dismisses, and Tab reaches the Search YouTube Music action. Clear the query without leaving the input and restore the previous focus on dismissal. Match rows pitch 14 pt / 28 px and scroll inside the results well.
- Empty Queue offers Search YouTube Music and a clearly bounded drop target for audio, .cue, and .wsz. Offer keyboard access to file selection. Route a skin to the skin loader and playable audio to the queue. The drop target uses the silver focus color when accepting a drag.
- Skin Switcher shows the default Wenamp theme and two example .wsz thumbnails. Mark selection with a silver frame and lit pip. Load .wsz Skin opens a file picker, applies the new assets together, and preserves the current track and dock positions. Use the original default assets for entries absent from the imported skin.

## Skin files and export details

The `pledit` section in [tokens.json](tokens.json) maps `Normal`, `Current`, `NormalBG`, `SelectedBG`, `Font`, `MbBG`, and `MbFG`. For a classic `viscolor.txt` resource, emit the 24 hex values as decimal `r,g,b` lines in array order. Index 0 is background, 1 is dots, 2–17 are spectrum levels from top to bottom, 18–22 are oscilloscope, and 23 is the green peak dot. The native meter can use a level-tinted peak in its own renderer.

All icon assets are standalone SVGs with a 16 × 16 viewBox and local filled paths in `currentColor`. The canvas uses the solid heart. The handoff adds an outlined heart, a Repeat One glyph, the etched deck mark, and the downward menu chevron.

Wonder provided JPEG captures. Each PNG preserves the native capture size. The companion artboard joins two full-size sections with the original 24 px gap. Wonder’s renderer may substitute the system sans and Menlo in the captures.

| Preview | Retina pixels |
| --- | --- |
| [01-docked-classic-stack.png](previews/01-docked-classic-stack.png) | 550 × 928 |
| [02-media-library.png](previews/02-media-library.png) | 960 × 580 |
| [03-companion-and-states.png](previews/03-companion-and-states.png) | 1014 × 766 |
| [04-components-and-tokens.png](previews/04-components-and-tokens.png) | 550 × 1008 |

## Landscape layout

[Wenamp Landscape Layout](https://app.wonder.so/salman/files/01a2456c-9874-7662-9b4d-cb004c5ac482/branches/main/pages/01a2456c-9878-770b-95f4-aea4ac30db85?nodeId=1900b873-af95-5a0b-918e-5fda2419c492) is the wide variant. The reference artboard is 1440 × 900 px at 2×, corresponding to 720 × 450 pt at classic size. The Main Player spans the full width. Its upper row keeps the LCD and transport on the same line, and its seek bar spans all three control columns. The bottom frame meets the player at a zero-gap seam.

The Media Library rail sits against the lower frame’s left edge and reaches its bottom edge. Its account status stays anchored to the bottom. Allocate the remaining width to one catalog pane containing search, filters, and a shared list. Songs, Albums, Artists, Playlists, Videos, and Queue swap the contents in that pane. The Queue button shows its count, and the player’s PL shortcut targets that same list. The reference opens on Songs with EQ collapsed behind the EQ key.

Keep the playback state shared across views. Preserve the queue and search state when moving between them. In the catalog, use the phosphor title for the playing track and the blue fill plus primary text for the selected row. The list header and footer remain visible while results scroll. Keep source, time, and actions fixed-width while title, artist, and album share the remaining width.

Rectangles use the artboard’s top-left origin. Resize the central catalog and the player’s display column to absorb changes in width. The 2× coordinates describe the design grid independently of the PNG preview size.

| Element | 1× rect in pt | 2× rect in px |
| --- | --- | --- |
| Main Player | 0, 0, 720, 80 | 0, 0, 1440, 160 |
| Player title bar | 0.5, 0.5, 719, 15 | 1, 1, 1438, 30 |
| Display and clutterbar | 7.5, 20.5, 354, 38 | 15, 41, 708, 76 |
| Transport and playback modes | 369.5, 19.5, 155, 40 | 739, 39, 310, 80 |
| Mixer and visibility controls | 532.5, 19.5, 180, 40 | 1065, 39, 360, 80 |
| Volume control column | 532.5, 23.5, 86.5, 15 | 1065, 47, 173, 30 |
| Balance control column | 626, 23.5, 86.5, 15 | 1252, 47, 173, 30 |
| Window visibility key row | 532.5, 42, 180, 13.5 | 1065, 84, 360, 27 |
| Full-width seek control | 7.5, 63, 705, 9.5 | 15, 126, 1410, 19 |
| Library Frame | 0, 80, 720, 370 | 0, 160, 1440, 740 |
| Left navigation rail | 0.5, 80, 112, 369.5 | 1, 160, 224, 739 |
| Library rail heading | 5.5, 80, 101.5, 24 | 11, 160, 203, 48 |
| Shared catalog pane | 112.5, 80, 607, 369.5 | 225, 160, 1214, 739 |
| Search field | 120.5, 86.5, 591, 19.5 | 241, 173, 1182, 39 |
| Filters and Queue switch | 120.5, 109.5, 591, 14.5 | 241, 219, 1182, 29 |
| Unified list well | 120.5, 129, 591, 314.5 | 241, 258, 1182, 629 |
| List column header | 121, 129.5, 590, 15 | 242, 259, 1180, 30 |
| First song row | 121, 144.5, 590, 27 | 242, 289, 1180, 54 |
| List footer | 121, 430, 590, 13 | 242, 860, 1180, 26 |

[05-wenamp-landscape-layout.png](previews/05-wenamp-landscape-layout.png) is the Wonder review capture at **1024 × 640 px**, converted from JPEG with its captured dimensions.
