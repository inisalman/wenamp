import Foundation
import ZIPFoundation

/// Phase 0 scaffold for the Winamp `.wsz` skin engine (full port in Phase 1).
public enum WinampSkinEngineVersion {
    public static let moduleName = "WinampSkinEngine"

    public static func isValidZipHeader(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B
    }
}
