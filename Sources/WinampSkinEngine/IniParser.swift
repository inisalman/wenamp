import Foundation

public enum IniParser {
    /// Parses INI text into [lowercased section: [lowercased key: value]].
    /// Handles BOM, CRLF/CR line endings, `;` comments, and quoted values.
    public static func parse(_ text: String) -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        var section: String?

        let cleaned = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")

        for rawLine in cleaned.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix(";") || trimmed.hasPrefix("#") {
                continue
            }

            if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 3 {
                let name = String(trimmed.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                if !name.isEmpty {
                    section = name
                    if result[name] == nil {
                        result[name] = [:]
                    }
                }
                continue
            }

            if let currentSection = section, let eqIndex = trimmed.firstIndex(of: "=") {
                let key = String(trimmed[..<eqIndex])
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                guard !key.isEmpty else { continue }
                var value = String(trimmed[trimmed.index(after: eqIndex)...])
                    .trimmingCharacters(in: .whitespaces)
                if value.count >= 2,
                   (value.first == "\"" && value.last == "\"") || (value.first == "'" && value.last == "'")
                {
                    value = String(value.dropFirst().dropLast())
                }
                result[currentSection]?[key] = value
            }
        }

        return result
    }
}
