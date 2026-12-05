import AppKit
import Foundation
import Observation

public extension Notification.Name {
    static let wenampSkinDidChange = Notification.Name("com.inisalman.wenamp.skinDidChange")
}

public struct InstalledSkinItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let url: URL?

    public var isBuiltIn: Bool { self.url == nil }

    public init(id: String, name: String, subtitle: String, url: URL?) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.url = url
    }
}

@MainActor
@Observable
public final class SkinManager {
    public static let shared = SkinManager()

    private static let selectedSkinKey = "wenamp.selectedSkinPath"

    public private(set) var currentSkin: any SkinProvider = NeoRetroSkin()
    public private(set) var activeSkinURL: URL?
    public private(set) var installedSkins: [InstalledSkinItem] = []
    public private(set) var lastError: String?

    private let parser = SkinParser()
    private var thumbnailCache: [URL: NSImage] = [:]

    public static let builtInSkinItem = InstalledSkinItem(
        id: "builtin-wenamp-neo-retro",
        name: "Wenamp",
        subtitle: "Neo-Retro",
        url: nil
    )

    public var skinsDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("Wenamp", isDirectory: true)
            .appendingPathComponent("Skins", isDirectory: true)
    }

    public init() {
        self.refreshInstalledSkins()
    }

    public func restorePersistedSkin() {
        guard let savedPath = UserDefaults.standard.string(forKey: Self.selectedSkinKey),
              !savedPath.isEmpty
        else { return }
        let url = URL(fileURLWithPath: savedPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            UserDefaults.standard.removeObject(forKey: Self.selectedSkinKey)
            return
        }
        try? self.loadSkinSync(from: url)
    }

    public func refreshInstalledSkins() {
        var items: [InstalledSkinItem] = [Self.builtInSkinItem]
        let dir = self.skinsDirectoryURL
        if let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            let wszFiles = files
                .filter { ["wsz", "zip"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            for file in wszFiles {
                items.append(InstalledSkinItem(
                    id: file.path,
                    name: file.deletingPathExtension().lastPathComponent,
                    subtitle: ".wsz",
                    url: file
                ))
            }
        }
        self.installedSkins = items
    }

    /// Copies a `.wsz` file into `~/Library/Application Support/Wenamp/Skins/` and loads it atomically.
    public func installAndLoadSkin(from sourceURL: URL) async throws {
        let dir = self.skinsDirectoryURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let targetURL = dir.appendingPathComponent(sourceURL.lastPathComponent)
        if sourceURL.standardizedFileURL != targetURL.standardizedFileURL {
            if FileManager.default.fileExists(atPath: targetURL.path) {
                try FileManager.default.removeItem(at: targetURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: targetURL)
        }
        try await self.loadSkin(from: targetURL)
        self.refreshInstalledSkins()
    }

    public func loadSkin(from url: URL) async throws {
        do {
            let model = try await self.parser.parse(contentsOf: url)
            let skin = WinampClassicSkin(model: model)
            if let preview = skin.previewImage {
                self.thumbnailCache[url] = preview
            }
            self.apply(skin: skin, url: url)
        } catch {
            self.lastError = error.localizedDescription
            throw error
        }
    }

    public func loadSkinSync(from url: URL) throws {
        do {
            let model = try self.parser.parseSync(contentsOf: url)
            let skin = WinampClassicSkin(model: model)
            if let preview = skin.previewImage {
                self.thumbnailCache[url] = preview
            }
            self.apply(skin: skin, url: url)
        } catch {
            self.lastError = error.localizedDescription
            throw error
        }
    }

    public func selectBuiltInSkin() {
        self.apply(skin: NeoRetroSkin(), url: nil)
    }

    public func thumbnail(for item: InstalledSkinItem) -> NSImage? {
        guard let url = item.url else { return nil }
        if let cached = self.thumbnailCache[url] {
            return cached
        }
        if let model = try? self.parser.parseSync(contentsOf: url),
           let mainCG = model.images["main"]
        {
            let image = NSImage(cgImage: mainCG, size: NSSize(width: mainCG.width, height: mainCG.height))
            self.thumbnailCache[url] = image
            return image
        }
        return nil
    }

    private func apply(skin: any SkinProvider, url: URL?) {
        self.lastError = nil
        self.currentSkin = skin
        self.activeSkinURL = url
        if let url {
            UserDefaults.standard.set(url.path, forKey: Self.selectedSkinKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.selectedSkinKey)
        }
        NotificationCenter.default.post(name: .wenampSkinDidChange, object: self)
    }
}
