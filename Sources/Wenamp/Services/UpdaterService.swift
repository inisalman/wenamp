import Foundation
import Observation

@MainActor
@Observable
final class UpdaterService {
    var automaticChecksEnabled: Bool = false

    var canCheckForUpdates: Bool {
        false
    }

    var lastUpdateCheckDate: Date?

    init() {
        DiagnosticsLogger.updater.info("UpdaterService initialized (manual release builds)")
    }

    func checkForUpdates() {
        DiagnosticsLogger.updater.info("Update check requested (not configured yet)")
    }
}
