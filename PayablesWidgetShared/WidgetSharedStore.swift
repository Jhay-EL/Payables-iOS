//
//  WidgetSharedStore.swift
//  PayablesWidgetShared
//
//  App Group persistence for widget snapshots, appearance configuration,
//  and downsampled/pre-blurred custom background images.
//

import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

#if canImport(UIKit)
import UIKit
public typealias WidgetPlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias WidgetPlatformImage = NSImage
#endif

public enum WidgetSharedStore {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Container Resolution

    public static var isUsingSharedAppGroup: Bool {
        guard let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: PayablesWidgetConstants.appGroupID
        ) else {
            return false
        }
        let dir = groupURL.appendingPathComponent("PayablesWidget", isDirectory: true)
        return ensureWritableDirectory(dir)
    }

    public static var containerDirectoryURL: URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: PayablesWidgetConstants.appGroupID
        ) {
            let dir = groupURL.appendingPathComponent("PayablesWidget", isDirectory: true)
            if ensureWritableDirectory(dir) {
                return dir
            }
        }

        // Graceful fallback for unit tests / previews / unsigned local builds without App Group entitlements
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = fallback.appendingPathComponent("PayablesWidgetFallback", isDirectory: true)
        _ = ensureWritableDirectory(dir)
        return dir
    }

    @discardableResult
    private static func ensureWritableDirectory(_ url: URL) -> Bool {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            do {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
            } catch {
                return false
            }
        }
        return fm.isWritableFile(atPath: url.path)
    }

    public static var snapshotFileURL: URL {
        containerDirectoryURL.appendingPathComponent(PayablesWidgetConstants.snapshotFileName)
    }

    public static var configFileURL: URL {
        containerDirectoryURL.appendingPathComponent(PayablesWidgetConstants.configFileName)
    }

    public static var backgroundSourceURL: URL {
        containerDirectoryURL.appendingPathComponent(PayablesWidgetConstants.backgroundSourceFileName)
    }

    public static var backgroundRenderedURL: URL {
        containerDirectoryURL.appendingPathComponent(PayablesWidgetConstants.backgroundRenderedFileName)
    }

    // MARK: - Snapshot Read / Write

    public static func saveSnapshot(_ snapshot: WidgetSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: snapshotFileURL, options: .atomic)
    }

    public static func loadSnapshot() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: snapshotFileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    // MARK: - Config Read / Write

    public static func saveConfig(_ config: WidgetAppearanceConfig) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(config) else { return }
        try? data.write(to: configFileURL, options: .atomic)
    }

    public static func loadConfig() -> WidgetAppearanceConfig {
        guard let data = try? Data(contentsOf: configFileURL),
              let config = try? JSONDecoder().decode(WidgetAppearanceConfig.self, from: data) else {
            return .default
        }
        return config
    }

    // MARK: - Background Image Management (Memory-Safe for WidgetKit 30MB Limit)

    /// Saves a downsampled copy of the user's selected image and renders its blurred variant for fast widget display.
    @discardableResult
    public static func saveBackgroundImage(rawData: Data, blurRadius: Double) -> Bool {
        guard let downsampledData = downsampleToJPEG(rawData: rawData, maxPixelSize: 960, quality: 0.86) else {
            return false
        }
        do {
            try downsampledData.write(to: backgroundSourceURL, options: .atomic)
            renderBlurredBackground(blurRadius: blurRadius)
            return true
        } catch {
            return false
        }
    }

    /// Re-renders `widget_bg_rendered.jpg` from `widget_bg_source.jpg` with the requested Gaussian blur radius.
    /// Pre-baking blur avoids runtime GPU memory spikes inside the WidgetKit extension.
    public static func renderBlurredBackground(blurRadius: Double) {
        guard let sourceData = try? Data(contentsOf: backgroundSourceURL) else { return }
        let clampedBlur = min(max(blurRadius, 0.0), 25.0)

        if clampedBlur <= 0.1 {
            try? sourceData.write(to: backgroundRenderedURL, options: .atomic)
            return
        }

        guard let ciImage = CIImage(data: sourceData) else {
            try? sourceData.write(to: backgroundRenderedURL, options: .atomic)
            return
        }

        let extent = ciImage.extent
        let clamped = ciImage.clampedToExtent()
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = clamped
        filter.radius = Float(clampedBlur * 1.4)

        guard let outputImage = filter.outputImage?.cropped(to: extent),
              let cgImage = sharedCIContext.createCGImage(outputImage, from: extent),
              let renderedData = jpegData(from: cgImage, quality: 0.84) else {
            try? sourceData.write(to: backgroundRenderedURL, options: .atomic)
            return
        }

        try? renderedData.write(to: backgroundRenderedURL, options: .atomic)
    }

    public static func removeBackgroundImage() {
        try? FileManager.default.removeItem(at: backgroundSourceURL)
        try? FileManager.default.removeItem(at: backgroundRenderedURL)
    }

    public static func loadRenderedBackgroundImage() -> WidgetPlatformImage? {
        let targetURL = FileManager.default.fileExists(atPath: backgroundRenderedURL.path)
            ? backgroundRenderedURL
            : backgroundSourceURL
        guard let data = try? Data(contentsOf: targetURL) else { return nil }
        return WidgetPlatformImage(data: data)
    }

    public static func loadSourceBackgroundImage() -> WidgetPlatformImage? {
        guard let data = try? Data(contentsOf: backgroundSourceURL) else { return nil }
        return WidgetPlatformImage(data: data)
    }

    // MARK: - ImageIO Downsampling Helpers

    private static func downsampleToJPEG(rawData: Data, maxPixelSize: Int, quality: CGFloat) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let imageSource = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, downsampleOptions as CFDictionary) else {
            return nil
        }
        return jpegData(from: cgImage, quality: quality)
    }

    private static func jpegData(from cgImage: CGImage, quality: CGFloat) -> Data? {
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
        #elseif canImport(AppKit)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #else
        return nil
        #endif
    }
}
