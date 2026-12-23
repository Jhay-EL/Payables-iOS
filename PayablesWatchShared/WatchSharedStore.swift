//
//  WatchSharedStore.swift
//  PayablesWatchShared
//
//  App Group atomic JSON persistence shared between PayablesWatch and
//  PayablesWatchWidgetExtension, plus watchOS-safe color/contrast helpers.
//

import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

public nonisolated enum WatchSharedStore {

    // MARK: - Container Directory

    public static func containerDirectoryURL(
        appGroupID: String = WatchSyncConstants.appGroupID
    ) -> URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupID
        ) {
            let dir = groupURL.appendingPathComponent("PayablesWatch", isDirectory: true)
            ensureDirectoryExists(dir)
            return dir
        }

        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = fallback.appendingPathComponent("PayablesWatchFallback", isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    private static func ensureDirectoryExists(_ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    public static func snapshotFileURL(directory: URL? = nil) -> URL {
        let dir = directory ?? containerDirectoryURL()
        ensureDirectoryExists(dir)
        return dir.appendingPathComponent(WatchSyncConstants.snapshotFileName)
    }

    public static func pendingCommandsFileURL(directory: URL? = nil) -> URL {
        let dir = directory ?? containerDirectoryURL()
        ensureDirectoryExists(dir)
        return dir.appendingPathComponent(WatchSyncConstants.pendingCommandsFileName)
    }

    // MARK: - Encoding / Decoding Helpers

    public static func encodeSnapshot(_ snapshot: WatchSnapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(snapshot)
    }

    public static func decodeSnapshot(from data: Data) -> WatchSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WatchSnapshot.self, from: data)
    }

    public static func encodeCommand(_ command: WatchMutationCommand) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(command)
    }

    public static func decodeCommand(from data: Data) -> WatchMutationCommand? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WatchMutationCommand.self, from: data)
    }

    // MARK: - Snapshot Persistence

    public static func saveSnapshot(_ snapshot: WatchSnapshot, directory: URL? = nil) {
        guard let data = encodeSnapshot(snapshot) else { return }
        try? data.write(to: snapshotFileURL(directory: directory), options: .atomic)
    }

    public static func loadSnapshot(directory: URL? = nil) -> WatchSnapshot? {
        guard let data = try? Data(contentsOf: snapshotFileURL(directory: directory)) else { return nil }
        return decodeSnapshot(from: data)
    }

    // MARK: - Pending Command Queue Persistence

    public static func savePendingCommands(_ commands: [WatchMutationCommand], directory: URL? = nil) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(commands) else { return }
        try? data.write(to: pendingCommandsFileURL(directory: directory), options: .atomic)
    }

    public static func loadPendingCommands(directory: URL? = nil) -> [WatchMutationCommand] {
        guard let data = try? Data(contentsOf: pendingCommandsFileURL(directory: directory)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([WatchMutationCommand].self, from: data)) ?? []
    }

    /// Loads the latest reconciled snapshot (authoritative snapshot + any queued offline Watch mutations).
    public static func loadReconciledSnapshot(
        directory: URL? = nil,
        calendar: Calendar = .current
    ) -> WatchSnapshot? {
        guard let authoritative = loadSnapshot(directory: directory) else { return nil }
        let pending = loadPendingCommands(directory: directory)
        guard !pending.isEmpty else { return authoritative }
        return WatchSummaryCalculator.reconcile(
            authoritativeSnapshot: authoritative,
            pendingCommands: pending,
            calendar: calendar
        ).effectiveSnapshot
    }

    // MARK: - Custom Brand Icon Thumbnail Cache (App Group)

    public static func iconsDirectoryURL(directory: URL? = nil) -> URL {
        let dir = (directory ?? containerDirectoryURL())
            .appendingPathComponent("Icons", isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    /// Sanitizes an icon key into a safe single-segment `.png` filename.
    public static func sanitizedIconKey(_ rawKey: String) -> String {
        let lastComponent = (rawKey as NSString).lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = lastComponent.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        var name = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if name.isEmpty {
            name = "icon"
        }
        if !name.lowercased().hasSuffix(".png") {
            name += ".png"
        }
        return name
    }

    public static func iconFileURL(forKey key: String, directory: URL? = nil) -> URL {
        iconsDirectoryURL(directory: directory)
            .appendingPathComponent(sanitizedIconKey(key))
    }

    /// Downsamples raw PNG/image bytes into a compact Watch-sized PNG thumbnail (default 96×96 px)
    /// preserving alpha transparency and staying safe for WatchConnectivity & WidgetKit memory caps.
    public static func downsampleToWatchPNG(rawData: Data, maxPixelSize: Int = 96) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }

    @discardableResult
    public static func saveIconData(
        _ rawData: Data,
        forKey key: String,
        downsampleIfNeeded: Bool = true,
        directory: URL? = nil
    ) -> Bool {
        let payload = downsampleIfNeeded
            ? (downsampleToWatchPNG(rawData: rawData) ?? rawData)
            : rawData
        guard !payload.isEmpty else { return false }
        let url = iconFileURL(forKey: key, directory: directory)
        do {
            try payload.write(to: url, options: .atomic)
            #if canImport(UIKit)
            WatchIconImageCache.shared.invalidate(key: sanitizedIconKey(key))
            #endif
            return true
        } catch {
            return false
        }
    }

    public static func loadIconData(forKey key: String, directory: URL? = nil) -> Data? {
        let url = iconFileURL(forKey: key, directory: directory)
        return try? Data(contentsOf: url)
    }

    public static func hasIcon(forKey key: String, directory: URL? = nil) -> Bool {
        FileManager.default.fileExists(atPath: iconFileURL(forKey: key, directory: directory).path)
    }

    public static func pruneUnusedIcons(keepingKeys: Set<String>, directory: URL? = nil) {
        let allowedFiles = Set(keepingKeys.map { sanitizedIconKey($0) })
        let dir = iconsDirectoryURL(directory: directory)
        guard let entries = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        for fileURL in entries {
            let name = fileURL.lastPathComponent
            if !allowedFiles.contains(name) {
                try? FileManager.default.removeItem(at: fileURL)
                #if canImport(UIKit)
                WatchIconImageCache.shared.invalidate(key: name)
                #endif
            }
        }
    }
}

// MARK: - Watch Preferences Persistence

public nonisolated enum WatchPreferencesStore {
    public static func load(defaults: UserDefaults = .standard) -> WatchPreferences {
        guard let data = defaults.data(forKey: WatchSyncConstants.preferencesDefaultsKey) else {
            return .default
        }
        return (try? JSONDecoder().decode(WatchPreferences.self, from: data)) ?? .default
    }

    public static func save(_ preferences: WatchPreferences, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: WatchSyncConstants.preferencesDefaultsKey)
    }

    @discardableResult
    public static func reset(defaults: UserDefaults = .standard) -> WatchPreferences {
        defaults.removeObject(forKey: WatchSyncConstants.preferencesDefaultsKey)
        return .default
    }
}

#if canImport(UIKit)
public nonisolated final class WatchIconImageCache: @unchecked Sendable {
    public static let shared = WatchIconImageCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
        cache.totalCostLimit = 4 * 1024 * 1024
    }

    public func image(forKey key: String, directory: URL? = nil) -> UIImage? {
        let safeKey = WatchSharedStore.sanitizedIconKey(key)
        if directory == nil, let cached = cache.object(forKey: safeKey as NSString) {
            return cached
        }
        guard let data = WatchSharedStore.loadIconData(forKey: safeKey, directory: directory),
              let image = UIImage(data: data) else {
            return nil
        }
        if directory == nil {
            cache.setObject(image, forKey: safeKey as NSString, cost: data.count)
        }
        return image
    }

    public func invalidate(key: String) {
        cache.removeObject(forKey: key as NSString)
    }
}
#endif

// MARK: - Cross-Platform Hex Color & Contrast Helper (watchOS / iOS / macOS)

public nonisolated enum WatchColorHelper {
    public static func color(fromHex hex: String) -> Color {
        let (r, g, b, a) = rgbaComponents(fromHex: hex)
        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    public static func rgbaComponents(fromHex hex: String) -> (r: Double, g: Double, b: Double, a: Double) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 122, 255)
        }
        return (
            Double(r) / 255.0,
            Double(g) / 255.0,
            Double(b) / 255.0,
            Double(a) / 255.0
        )
    }

    /// Computes WCAG relative luminance (0 = black, 1 = white) for high-contrast single-tone solid capsules.
    public static func relativeLuminance(ofHex hex: String) -> Double {
        let (r, g, b, _) = rgbaComponents(fromHex: hex)
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public static func contrastingForegroundColor(forHex hex: String) -> Color {
        relativeLuminance(ofHex: hex) > 0.45
            ? Color(red: 0.08, green: 0.09, blue: 0.11)
            : .white
    }
}

#if os(watchOS)
public extension Color {
    init(hex: String) {
        self = WatchColorHelper.color(fromHex: hex)
    }
}
#endif
