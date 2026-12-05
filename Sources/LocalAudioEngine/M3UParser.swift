import Foundation

public struct M3UEntry: Equatable, Sendable {
    public let url: URL
    public let duration: TimeInterval?
    public let title: String?

    public init(url: URL, duration: TimeInterval?, title: String?) {
        self.url = url
        self.duration = duration
        self.title = title
    }
}

public enum M3UParseError: Error, Sendable {
    case encoding
}

public enum M3UParser {
    public static func parse(url: URL) throws -> [M3UEntry] {
        let data = try Data(contentsOf: url)
        let base = url.deletingLastPathComponent()
        let ext = url.pathExtension.lowercased()
        return try self.parse(data: data, baseURL: base, fileExtension: ext)
    }

    public static func parse(
        data: Data,
        baseURL: URL,
        fileExtension: String = "m3u8"
    ) throws -> [M3UEntry] {
        let text = try self.decode(data)
        return fileExtension.lowercased() == "pls"
            ? self.parsePLS(text, baseURL: baseURL)
            : self.parseText(text, baseURL: baseURL)
    }

    private static func decode(_ data: Data) throws -> String {
        var body = data
        if body.starts(with: [0xEF, 0xBB, 0xBF]) {
            body = body.dropFirst(3)
        }
        if let s = String(data: body, encoding: .utf8) { return s }
        if let s = String(data: body, encoding: .windowsCP1252) { return s }
        if let s = String(data: body, encoding: .isoLatin1) { return s }
        throw M3UParseError.encoding
    }

    private static func parseText(_ text: String, baseURL: URL) -> [M3UEntry] {
        var entries: [M3UEntry] = []
        var pendingDuration: TimeInterval?
        var pendingTitle: String?

        for rawLine in self.splitLines(text) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("#") {
                if line.hasPrefix("#EXTINF:") {
                    (pendingDuration, pendingTitle) = self.parseExtInf(line)
                }
                continue
            }

            if let resolved = self.resolveURL(line, baseURL: baseURL) {
                entries.append(M3UEntry(
                    url: resolved,
                    duration: pendingDuration,
                    title: pendingTitle
                ))
            }
            pendingDuration = nil
            pendingTitle = nil
        }
        return entries
    }

    private static func parsePLS(_ text: String, baseURL: URL) -> [M3UEntry] {
        var files: [Int: String] = [:]
        var titles: [Int: String] = [:]
        var lengths: [Int: TimeInterval] = [:]

        for rawLine in self.splitLines(text) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { continue }

            func entryNumber(_ prefix: String) -> Int? {
                key.hasPrefix(prefix) ? Int(key.dropFirst(prefix.count)) : nil
            }
            if let n = entryNumber("file") {
                files[n] = value
            } else if let n = entryNumber("title") {
                titles[n] = value
            } else if let n = entryNumber("length"), let d = Double(value), d >= 0 {
                lengths[n] = d
            }
        }

        return files.keys.sorted().compactMap { n in
            guard let rawPath = files[n], let url = self.resolveURL(rawPath, baseURL: baseURL) else { return nil }
            return M3UEntry(url: url, duration: lengths[n], title: titles[n])
        }
    }

    private static func parseExtInf(_ line: String) -> (TimeInterval?, String?) {
        let afterPrefix = line.dropFirst("#EXTINF:".count)
        let parts = afterPrefix.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        let durationStr = parts[0].trimmingCharacters(in: .whitespaces)
        let duration: TimeInterval? = Double(durationStr).flatMap { $0 >= 0 ? $0 : nil }
        let title: String?
        if parts.count == 2 {
            let t = String(parts[1]).trimmingCharacters(in: .whitespaces)
            title = t.isEmpty ? nil : t
        } else {
            title = nil
        }
        return (duration, title)
    }

    private static func resolveURL(_ path: String, baseURL: URL) -> URL? {
        if path.hasPrefix("file://") {
            if let u = URL(string: path), u.isFileURL { return u }
            let raw = String(path.dropFirst("file://".count))
            return URL(fileURLWithPath: raw.removingPercentEncoding ?? raw)
        }
        if path.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil {
            return nil
        }
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: path, relativeTo: baseURL).standardizedFileURL
    }

    private static func splitLines(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "\r" {
                out.append(current)
                current = ""
                i += 1
                if i < scalars.count, scalars[i] == "\n" { i += 1 }
                continue
            }
            if c == "\n" {
                out.append(current)
                current = ""
                i += 1
                continue
            }
            current.unicodeScalars.append(c)
            i += 1
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
