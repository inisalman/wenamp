import Foundation
import os

enum DiagnosticsLogger {
    static let auth = Logger(subsystem: "com.inisalman.wenamp", category: "Auth")

    static let api = Logger(subsystem: "com.inisalman.wenamp", category: "API")

    static let webKit = Logger(subsystem: "com.inisalman.wenamp", category: "WebKit")

    static let player = Logger(subsystem: "com.inisalman.wenamp", category: "Player")

    static let ui = Logger(subsystem: "com.inisalman.wenamp", category: "UI")

    static let notification = Logger(subsystem: "com.inisalman.wenamp", category: "Notification")

    static let ai = Logger(subsystem: "com.inisalman.wenamp", category: "AI")

    static let haptic = Logger(subsystem: "com.inisalman.wenamp", category: "Haptic")

    static let network = Logger(subsystem: "com.inisalman.wenamp", category: "Network")

    static let updater = Logger(subsystem: "com.inisalman.wenamp", category: "Updater")

    static let app = Logger(subsystem: "com.inisalman.wenamp", category: "App")

    static let scripting = Logger(subsystem: "com.inisalman.wenamp", category: "Scripting")

    static let appIntents = Logger(subsystem: "com.inisalman.wenamp", category: "AppIntents")

    static let airplay = Logger(subsystem: "com.inisalman.wenamp", category: "AirPlay")

    static let scrobbling = Logger(subsystem: "com.inisalman.wenamp", category: "Scrobbling")

    static let extensions = Logger(subsystem: "com.inisalman.wenamp", category: "Extensions")

    static let history = Logger(subsystem: "com.inisalman.wenamp", category: "History")

    static let equalizer = Logger(subsystem: "com.inisalman.wenamp", category: "Equalizer")
}
