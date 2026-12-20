//
//  WidgetPreviewWallpaperStore.swift
//  Payables
//

import SwiftUI
import ImageIO
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Preview Wallpaper Presets & Local Storage

enum PreviewWallpaperPreset: String, CaseIterable, Identifiable {
    case system = "system"
    case midnight = "midnight"
    case aurora = "aurora"
    case sunset = "sunset"
    case daylight = "daylight"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .system: return "Apple Default"
        case .midnight: return "Midnight"
        case .aurora: return "Aurora"
        case .sunset: return "Sunset"
        case .daylight: return "Daylight"
        }
    }
}

enum PreviewWallpaperStore {
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("PayablesPreview", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("device_preview_wallpaper.jpg")
    }

    static func load() -> WidgetPlatformImage? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return WidgetPlatformImage(data: data)
    }

    static func save(rawData: Data) -> WidgetPlatformImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }

        #if canImport(UIKit)
        let image = UIImage(cgImage: cgImage)
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        #elseif canImport(AppKit)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]),
              let image = NSImage(data: jpeg) else { return nil }
        #endif

        try? jpeg.write(to: fileURL, options: .atomic)
        return image
    }

    static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
