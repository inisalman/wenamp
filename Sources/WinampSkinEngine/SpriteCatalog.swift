import CoreGraphics
import Foundation

public enum SpriteKey: Hashable, Sendable {
    // main
    case mainBackground

    // cbuttons
    case previous(pressed: Bool)
    case play(pressed: Bool)
    case pause(pressed: Bool)
    case stop(pressed: Bool)
    case next(pressed: Bool)
    case eject(pressed: Bool)

    // numbers
    case digit(Int)

    // playpaus
    case playIndicator
    case pauseIndicator
    case stopIndicator

    // monoster
    case mono(active: Bool)
    case stereo(active: Bool)

    // titlebar
    case titleBarActive
    case titleBarInactive
    case titleBarMinimizeButton(pressed: Bool)
    case titleBarShadeButton(pressed: Bool)
    case titleBarCloseButton(pressed: Bool)
    case titleBarWindowShadeActive
    case titleBarWindowShadeInactive

    // EQ title bar (in eqmain.bmp)
    case eqTitleBar(active: Bool)

    // posbar
    case seekBackground
    case seekThumb(pressed: Bool)

    // volume
    case volumeBackground(position: Int)
    case volumeThumb(pressed: Bool)

    // balance
    case balanceBackground(position: Int)
    case balanceThumb(pressed: Bool)

    // shufrep
    case shuffleButton(active: Bool, pressed: Bool)
    case repeatButton(active: Bool, pressed: Bool)
    case eqToggleButton(active: Bool, pressed: Bool)
    case plToggleButton(active: Bool, pressed: Bool)

    // eqmain
    case eqBackground
    case eqSliderBackground(position: Int)
    case eqSliderThumb(pressed: Bool)
    case eqOnButton(active: Bool, pressed: Bool)
    case eqAutoButton(active: Bool, pressed: Bool)
    case eqPresetsButton(pressed: Bool)
    case eqGraphBackground

    // eq_ex (EQ window shade)
    case eqShadeBackground(active: Bool)

    // pledit
    case playlistTopLeftCorner(active: Bool)
    case playlistTopTitleBar(active: Bool)
    case playlistTopRightCorner(active: Bool)
    case playlistTopTile(active: Bool)
    case playlistLeftTile
    case playlistRightTile
    case playlistBottomLeftCorner
    case playlistBottomTile
    case playlistBottomRightCorner
    case playlistScrollHandle(pressed: Bool)
    case playlistAddFile(pressed: Bool)
    case playlistRemoveSelected(pressed: Bool)
    case playlistRemoveAll(pressed: Bool)
    case playlistSelectAll(pressed: Bool)
    case playlistMiscOpts(pressed: Bool)
}

public struct SpriteInfo: Sendable {
    public let sheet: String
    public let rect: CGRect

    public init(sheet: String, rect: CGRect) {
        self.sheet = sheet
        self.rect = rect
    }
}

public enum SpriteCoordinates {
    public static func resolve(_ key: SpriteKey) -> SpriteInfo {
        switch key {
        case .mainBackground:
            return SpriteInfo(sheet: "main", rect: CGRect(x: 0, y: 0, width: 275, height: 116))

        case let .previous(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 0, y: pressed ? 18 : 0, width: 23, height: 18))
        case let .play(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 23, y: pressed ? 18 : 0, width: 23, height: 18))
        case let .pause(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 46, y: pressed ? 18 : 0, width: 23, height: 18))
        case let .stop(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 69, y: pressed ? 18 : 0, width: 23, height: 18))
        case let .next(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 92, y: pressed ? 18 : 0, width: 22, height: 18))
        case let .eject(pressed):
            return SpriteInfo(sheet: "cbuttons", rect: CGRect(x: 114, y: pressed ? 16 : 0, width: 22, height: 16))

        case let .digit(n):
            let d = max(0, min(9, n))
            return SpriteInfo(sheet: "numbers", rect: CGRect(x: d * 9, y: 0, width: 9, height: 13))

        case .playIndicator:
            return SpriteInfo(sheet: "playpaus", rect: CGRect(x: 0, y: 0, width: 9, height: 9))
        case .pauseIndicator:
            return SpriteInfo(sheet: "playpaus", rect: CGRect(x: 9, y: 0, width: 9, height: 9))
        case .stopIndicator:
            return SpriteInfo(sheet: "playpaus", rect: CGRect(x: 18, y: 0, width: 9, height: 9))

        case let .mono(active):
            return SpriteInfo(sheet: "monoster", rect: CGRect(x: 29, y: active ? 0 : 12, width: 27, height: 12))
        case let .stereo(active):
            return SpriteInfo(sheet: "monoster", rect: CGRect(x: 0, y: active ? 0 : 12, width: 29, height: 12))

        case .titleBarActive:
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 27, y: 0, width: 275, height: 14))
        case .titleBarInactive:
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 27, y: 15, width: 275, height: 14))
        case let .titleBarMinimizeButton(pressed):
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 9, y: pressed ? 9 : 0, width: 9, height: 9))
        case let .titleBarShadeButton(pressed):
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 0, y: pressed ? 27 : 18, width: 9, height: 9))
        case let .titleBarCloseButton(pressed):
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 18, y: pressed ? 9 : 0, width: 9, height: 9))
        case .titleBarWindowShadeActive:
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 27, y: 29, width: 275, height: 14))
        case .titleBarWindowShadeInactive:
            return SpriteInfo(sheet: "titlebar", rect: CGRect(x: 27, y: 42, width: 275, height: 14))

        case let .eqTitleBar(active):
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 0, y: active ? 134 : 149, width: 275, height: 14))

        case .seekBackground:
            return SpriteInfo(sheet: "posbar", rect: CGRect(x: 0, y: 0, width: 248, height: 10))
        case let .seekThumb(pressed):
            return SpriteInfo(sheet: "posbar", rect: CGRect(x: pressed ? 278 : 248, y: 0, width: 29, height: 10))

        case let .volumeBackground(p):
            let pos = max(0, min(27, p))
            return SpriteInfo(sheet: "volume", rect: CGRect(x: 0, y: pos * 15, width: 68, height: 13))
        case let .volumeThumb(pressed):
            return SpriteInfo(sheet: "volume", rect: CGRect(x: pressed ? 0 : 15, y: 422, width: 14, height: 11))

        case let .balanceBackground(p):
            let pos = max(0, min(27, p))
            return SpriteInfo(sheet: "balance", rect: CGRect(x: 9, y: pos * 15, width: 38, height: 13))
        case let .balanceThumb(pressed):
            return SpriteInfo(sheet: "balance", rect: CGRect(x: pressed ? 0 : 15, y: 422, width: 14, height: 11))

        case let .repeatButton(active, pressed):
            let y = (active ? 30 : 0) + (pressed ? 15 : 0)
            return SpriteInfo(sheet: "shufrep", rect: CGRect(x: 0, y: y, width: 28, height: 15))
        case let .shuffleButton(active, pressed):
            let y = (active ? 30 : 0) + (pressed ? 15 : 0)
            return SpriteInfo(sheet: "shufrep", rect: CGRect(x: 28, y: y, width: 47, height: 15))
        case let .eqToggleButton(active, pressed):
            let x = pressed ? 46 : 0
            let y = active ? 73 : 61
            return SpriteInfo(sheet: "shufrep", rect: CGRect(x: x, y: y, width: 23, height: 12))
        case let .plToggleButton(active, pressed):
            let x = (pressed ? 46 : 0) + 23
            let y = active ? 73 : 61
            return SpriteInfo(sheet: "shufrep", rect: CGRect(x: x, y: y, width: 23, height: 12))

        case .eqBackground:
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 0, y: 0, width: 275, height: 116))
        case let .eqSliderBackground(position):
            let p = max(0, min(27, position))
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 13 + (p % 14) * 15, y: 164 + (p / 14) * 65, width: 14, height: 63))
        case let .eqSliderThumb(pressed):
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 0, y: pressed ? 176 : 164, width: 11, height: 11))
        case let .eqOnButton(active, pressed):
            let x = switch (active, pressed) {
            case (true, true): 187
            case (true, false): 69
            case (false, true): 128
            case (false, false): 10
            }
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: x, y: 119, width: 26, height: 12))
        case let .eqAutoButton(active, pressed):
            let x = switch (active, pressed) {
            case (true, true): 213
            case (true, false): 95
            case (false, true): 154
            case (false, false): 36
            }
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: x, y: 119, width: 32, height: 12))
        case let .eqPresetsButton(pressed):
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 224, y: pressed ? 176 : 164, width: 44, height: 12))
        case .eqGraphBackground:
            return SpriteInfo(sheet: "eqmain", rect: CGRect(x: 0, y: 294, width: 113, height: 19))
        case let .eqShadeBackground(active):
            return SpriteInfo(sheet: "eq_ex", rect: CGRect(x: 0, y: active ? 0 : 15, width: 275, height: 14))

        case let .playlistTopLeftCorner(active):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 0, y: active ? 0 : 21, width: 25, height: 20))
        case let .playlistTopTitleBar(active):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 26, y: active ? 0 : 21, width: 100, height: 20))
        case let .playlistTopRightCorner(active):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 153, y: active ? 0 : 21, width: 25, height: 20))
        case let .playlistTopTile(active):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 127, y: active ? 0 : 21, width: 25, height: 20))
        case .playlistLeftTile:
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 0, y: 42, width: 12, height: 29))
        case .playlistRightTile:
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 31, y: 42, width: 20, height: 29))
        case .playlistBottomLeftCorner:
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 0, y: 72, width: 125, height: 38))
        case .playlistBottomTile:
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 179, y: 0, width: 25, height: 38))
        case .playlistBottomRightCorner:
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: 126, y: 72, width: 150, height: 38))
        case let .playlistScrollHandle(pressed):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: pressed ? 61 : 52, y: 53, width: 8, height: 18))
        case let .playlistAddFile(p):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: p ? 23 : 0, y: 149, width: 22, height: 18))
        case let .playlistRemoveSelected(p):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: p ? 77 : 54, y: 149, width: 22, height: 18))
        case let .playlistRemoveAll(p):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: p ? 77 : 54, y: 111, width: 22, height: 18))
        case let .playlistSelectAll(p):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: p ? 23 : 0, y: 111, width: 22, height: 18))
        case let .playlistMiscOpts(p):
            return SpriteInfo(sheet: "pledit", rect: CGRect(x: p ? 23 : 0, y: 130, width: 22, height: 18))
        }
    }
}
