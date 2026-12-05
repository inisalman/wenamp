import SwiftUI

enum AmbientBackdropStyle: String, CaseIterable, Identifiable {
    case off
    case soft
    case glow
    case live

    var id: String {
        self.rawValue
    }

    static var userSelectableCases: [AmbientBackdropStyle] {
        [.soft, .glow, .live]
    }

    var displayName: String {
        switch self {
        case .off: String(localized: "Off")
        case .soft: String(localized: "Soft")
        case .glow: String(localized: "Glow")
        case .live: String(localized: "Live (follows video)")
        }
    }

    static func effectiveStyle(
        requestedStyle: AmbientBackdropStyle,
        reduceMotion: Bool,
        lowPowerModeEnabled: Bool
    ) -> AmbientBackdropStyle {
        guard requestedStyle != .off else { return .off }
        if reduceMotion || lowPowerModeEnabled {
            return requestedStyle == .live ? .soft : requestedStyle
        }
        return requestedStyle
    }
}

enum YouTubeVideoWindowFullscreenPhase: Equatable {
    case windowed
    case entering
    case fullscreen
    case exiting

    var blocksWindowedControls: Bool {
        self != .windowed
    }

    var isTransitioning: Bool {
        self == .entering || self == .exiting
    }

    static func settled(isFullScreen: Bool) -> Self {
        isFullScreen ? .fullscreen : .windowed
    }
}
