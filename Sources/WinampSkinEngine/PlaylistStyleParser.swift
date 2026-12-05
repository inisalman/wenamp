import AppKit
import Foundation

public enum PlaylistStyleParser {
    public static func parse(_ text: String) -> PlaylistStyle {
        let ini = IniParser.parse(text)
        guard let section = ini["text"] else { return .classicDefault }
        return PlaylistStyle(
            normal: Self.parseColor(section["normal"]) ?? PlaylistStyle.classicDefault.normal,
            current: Self.parseColor(section["current"]) ?? PlaylistStyle.classicDefault.current,
            normalBG: Self.parseColor(section["normalbg"]) ?? PlaylistStyle.classicDefault.normalBG,
            selectedBG: Self.parseColor(section["selectedbg"]) ?? PlaylistStyle.classicDefault.selectedBG,
            font: section["font"].flatMap { $0.isEmpty ? nil : $0 } ?? PlaylistStyle.classicDefault.font,
            mbBG: Self.parseColor(section["mbbg"]) ?? Self.parseColor(section["normalbg"]) ?? PlaylistStyle.classicDefault.mbBG,
            mbFG: Self.parseColor(section["mbfg"]) ?? Self.parseColor(section["normal"]) ?? PlaylistStyle.classicDefault.mbFG
        )
    }

    public static func parseColor(_ value: String?) -> NSColor? {
        guard var hex = value?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty else {
            return nil
        }
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        if hex.count > 6 {
            hex = String(hex.prefix(6))
        }
        guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else {
            return nil
        }
        return NSColor.wenampHex(rgb)
    }
}
