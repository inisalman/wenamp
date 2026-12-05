import CoreGraphics
import Foundation
import ImageIO
import ZIPFoundation

public enum SkinParserUtils {
    /// Extracts all file entries from a ZIP/.wsz archive into `[lowercased basename: Data]`.
    /// Strips directory components and case; applies per-entry and total byte caps against zip bombs.
    public static func extractZip(_ data: Data) throws -> [String: Data] {
        let archive: Archive
        do {
            archive = try Archive(data: data, accessMode: .read)
        } catch {
            throw SkinParserError.invalidArchive
        }

        let perEntryCap = 32 * 1024 * 1024
        let totalCap = 96 * 1024 * 1024
        struct EntryTooLarge: Error {}

        var entries: [String: Data] = [:]
        var totalBytes = 0
        for entry in archive where entry.type == .file {
            guard entry.uncompressedSize <= UInt64(perEntryCap) else { continue }
            var bytes = Data()
            do {
                _ = try archive.extract(entry) { chunk in
                    bytes.append(chunk)
                    if bytes.count > perEntryCap {
                        throw EntryTooLarge()
                    }
                }
            } catch {
                continue
            }
            totalBytes += bytes.count
            guard totalBytes <= totalCap else { break }

            let basename = entry.path
                .replacingOccurrences(of: "\\", with: "/")
                .split(separator: "/")
                .last
                .map { $0.lowercased() } ?? ""
            if !basename.isEmpty {
                entries[basename] = bytes
            }
        }
        return entries
    }

    /// Decodes BMP/PNG/JPEG/GIF image data via CGImageSource (tolerant of mislabeled extensions).
    public static func decodeImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func loadImage(named name: String, from entries: [String: Data]) -> CGImage? {
        let base = (name as NSString).deletingPathExtension.lowercased()
        for ext in ["bmp", "png", "jpg", "jpeg"] {
            if let data = entries["\(base).\(ext)"], let img = self.decodeImage(data) {
                return img
            }
        }
        return nil
    }

    public static func loadAllSheets(from entries: [String: Data]) -> [String: CGImage] {
        let sheetBaseNames = [
            "main", "titlebar", "cbuttons", "numbers",
            "playpaus", "monoster", "posbar", "volume", "balance",
            "shufrep", "eqmain", "eq_ex", "pledit", "text", "gen", "genex",
        ]
        var images: [String: CGImage] = [:]
        for name in sheetBaseNames {
            if let img = self.loadImage(named: name, from: entries) {
                images[name] = img
            }
        }
        if let numsEx = self.loadImage(named: "nums_ex", from: entries) {
            images["numbers"] = numsEx
        }
        return images
    }
}
