//
//  CustomIconsStore.swift
//  Payables
//

import Foundation
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Persistent Custom Icons Store

public nonisolated struct SavedCustomIcon: Codable, Hashable, Identifiable, Sendable {
    public var id: String { fileName }
    public let fileName: String
    public let brandName: String
    public let brandColorHexes: [String]
    public let createdAt: Date

    public init(
        fileName: String,
        brandName: String,
        brandColorHexes: [String] = [],
        createdAt: Date = Date()
    ) {
        self.fileName = fileName
        self.brandName = brandName
        self.brandColorHexes = brandColorHexes
        self.createdAt = createdAt
    }
}

public nonisolated struct CustomIconVisualMetrics: Hashable, Sendable {
    public let hasTransparentEdges: Bool
    public let averageForegroundLuminance: Double
    public let averageForegroundSaturation: Double
    public let aspectRatio: CGFloat

    /// True when a transparent logo is nearly pure dark ink and would disappear on dark surfaces.
    public var needsLightBackingInDarkMode: Bool {
        hasTransparentEdges && averageForegroundLuminance < 0.14 && averageForegroundSaturation < 0.25
    }

    /// True when a transparent logo is nearly pure white ink and would disappear on light surfaces.
    public var needsDarkBackingInLightMode: Bool {
        hasTransparentEdges && averageForegroundLuminance > 0.86 && averageForegroundSaturation < 0.25
    }

    /// True for wide horizontal wordmarks (e.g. aspect ratio > 1.45) that benefit from horizontal breathing room in hero views.
    public var isWideWordmark: Bool {
        hasTransparentEdges && aspectRatio > 1.45
    }

    public static let opaqueSquare = CustomIconVisualMetrics(
        hasTransparentEdges: false,
        averageForegroundLuminance: 0.5,
        averageForegroundSaturation: 0.5,
        aspectRatio: 1.0
    )
}

public nonisolated final class CustomIconsStore: @unchecked Sendable {
    public static let shared = CustomIconsStore()

    private let defaultsKey = "payables_custom_icons_v1"
    private let imageCache = NSCache<NSString, PlatformImage>()
    private let dataImageCache = NSCache<NSString, PlatformImage>()
    private var metricsCache: [String: CustomIconVisualMetrics] = [:]
    private var cachedIcons: [SavedCustomIcon]?
    private var brandColorsByFileName: [String: [String]] = [:]
    private var missingFileNames: Set<String> = []
    private let resolvedLogosDirectoryURL: URL
    private let lock = NSLock()

    private init() {
        imageCache.countLimit = 120
        imageCache.totalCostLimit = 20 * 1024 * 1024
        dataImageCache.countLimit = 80
        dataImageCache.totalCostLimit = 12 * 1024 * 1024

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Payables/BrandLogos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        self.resolvedLogosDirectoryURL = dir
    }

    /// Persistent Application Support directory for downloaded & imported custom icons.
    public var logosDirectoryURL: URL {
        resolvedLogosDirectoryURL
    }

    public func fileURL(for fileName: String) -> URL {
        resolvedLogosDirectoryURL.appendingPathComponent(fileName)
    }

    private func loadMetadataLocked() -> [SavedCustomIcon] {
        if let cachedIcons {
            return cachedIcons
        }
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([SavedCustomIcon].self, from: data) else {
            cachedIcons = []
            brandColorsByFileName = [:]
            return []
        }
        let existing = decoded.filter {
            FileManager.default.fileExists(atPath: fileURL(for: $0.fileName).path)
        }
        cachedIcons = existing
        var colorsMap: [String: [String]] = [:]
        colorsMap.reserveCapacity(existing.count)
        for icon in existing {
            colorsMap[icon.fileName] = icon.brandColorHexes
        }
        brandColorsByFileName = colorsMap
        return existing
    }

    public func listIcons() -> [SavedCustomIcon] {
        lock.lock()
        defer { lock.unlock() }
        return loadMetadataLocked()
    }

    public func brandColors(for fileName: String) -> [String] {
        guard !fileName.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if cachedIcons == nil {
            _ = loadMetadataLocked()
        }
        return brandColorsByFileName[fileName] ?? []
    }

    private static func imageCost(_ image: PlatformImage) -> Int {
        #if canImport(UIKit)
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        return max(1, Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        #elseif canImport(AppKit)
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return max(1, rep.pixelsWide * rep.pixelsHigh * 4)
        }
        return max(1, Int(image.size.width * image.size.height * 4 * 4))
        #endif
    }

    private static func dataFingerprint(_ data: Data) -> String {
        var hash: UInt64 = 14695981039346656037
        let count = data.count
        hash ^= UInt64(count)
        hash &*= 1099511628211
        if count > 0 {
            let sampleStep = max(1, count / 64)
            data.withUnsafeBytes { raw in
                guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                var idx = 0
                while idx < count {
                    hash ^= UInt64(ptr[idx])
                    hash &*= 1099511628211
                    idx += sampleStep
                }
                hash ^= UInt64(ptr[count - 1])
                hash &*= 1099511628211
            }
        }
        return "d_\(count)_\(hash)"
    }

    /// Validates, scales (max 512px preserving aspect ratio), converts to PNG, and saves image data.
    @discardableResult
    public func saveImageData(
        _ rawData: Data,
        name: String,
        brandColorHexes: [String] = []
    ) -> String? {
        guard let resizedPNG = Self.normalizeToPNG(data: rawData, maxDimension: 512) else {
            return nil
        }

        let slug = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let safePrefix = slug.isEmpty ? "icon" : String(slug.prefix(32))
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let fileName = "\(safePrefix)_\(timestamp).png"
        let destination = fileURL(for: fileName)

        do {
            try resizedPNG.write(to: destination, options: .atomic)
        } catch {
            return nil
        }

        if let image = PlatformImage(data: resizedPNG) {
            imageCache.setObject(image, forKey: fileName as NSString, cost: Self.imageCost(image))
        }
        lock.lock()
        missingFileNames.remove(fileName)
        lock.unlock()

        persistSavedIconMetadata(
            fileName: fileName,
            brandName: name,
            brandColorHexes: brandColorHexes
        )

        return fileName
    }

    /// Restores an icon image from backup data using a sanitized deterministic filename.
    /// Repeated restores with the same filename update the existing icon without duplicating entries.
    @discardableResult
    public func saveRestoredImageData(
        _ rawData: Data,
        preferredFileName: String,
        brandName: String,
        brandColorHexes: [String] = []
    ) -> String? {
        guard let decodedImage = PlatformImage(data: rawData) else {
            return nil
        }

        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let isPNG = rawData.count >= pngSignature.count && rawData.prefix(pngSignature.count).elementsEqual(pngSignature)
        let pixelSize = Self.imagePixelSize(from: rawData) ?? decodedImage.size
        let withinMaxDimension = pixelSize.width > 0 && pixelSize.height > 0 && pixelSize.width <= 512 && pixelSize.height <= 512

        let finalData: Data
        if isPNG && withinMaxDimension {
            finalData = rawData
        } else if let normalized = Self.normalizeToPNG(data: rawData, maxDimension: 512) {
            finalData = normalized
        } else {
            return nil
        }

        let sanitizedFileName = Self.sanitizedRestoredFileName(
            preferredFileName: preferredFileName,
            fallbackBrandName: brandName
        )
        let destination = fileURL(for: sanitizedFileName)

        do {
            try finalData.write(to: destination, options: .atomic)
        } catch {
            return nil
        }

        if let cachedImage = PlatformImage(data: finalData) {
            imageCache.setObject(cachedImage, forKey: sanitizedFileName as NSString, cost: Self.imageCost(cachedImage))
        }
        lock.lock()
        missingFileNames.remove(sanitizedFileName)
        lock.unlock()

        persistSavedIconMetadata(
            fileName: sanitizedFileName,
            brandName: brandName,
            brandColorHexes: brandColorHexes
        )

        return sanitizedFileName
    }

    private func persistSavedIconMetadata(
        fileName: String,
        brandName: String,
        brandColorHexes: [String]
    ) {
        let cleanedColors = Array(NSOrderedSet(array: brandColorHexes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })) as? [String] ?? []

        let resolvedName = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = SavedCustomIcon(
            fileName: fileName,
            brandName: resolvedName.isEmpty ? "Custom Icon" : resolvedName,
            brandColorHexes: cleanedColors,
            createdAt: Date()
        )

        lock.lock()
        var current = cachedIcons ?? ((try? JSONDecoder().decode([SavedCustomIcon].self, from: UserDefaults.standard.data(forKey: defaultsKey) ?? Data())) ?? [])
        current.removeAll { $0.fileName == fileName }
        current.insert(entry, at: 0)
        cachedIcons = current
        brandColorsByFileName[fileName] = cleanedColors
        missingFileNames.remove(fileName)
        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: defaultsKey)
        }
        lock.unlock()
    }

    private static func sanitizedRestoredFileName(preferredFileName: String, fallbackBrandName: String) -> String {
        let lastComponent = (preferredFileName as NSString).lastPathComponent
        let baseNameWithoutExtension = (lastComponent as NSString).deletingPathExtension
        let filteredBase = baseNameWithoutExtension.filter {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == ".")
        }
        let cleanedBase = filteredBase.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if !cleanedBase.isEmpty {
            return "\(cleanedBase).png"
        }

        let slug = fallbackBrandName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        let safePrefix = slug.isEmpty ? "restored_icon" : String(slug.prefix(32))
        return "\(safePrefix).png"
    }

    public func loadImage(fileName: String?) -> PlatformImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        if let cached = imageCache.object(forKey: fileName as NSString) {
            return cached
        }
        lock.lock()
        let isKnownMissing = missingFileNames.contains(fileName)
        lock.unlock()
        if isKnownMissing {
            return nil
        }

        let url = fileURL(for: fileName)
        guard let data = try? Data(contentsOf: url),
              let image = PlatformImage(data: data) else {
            lock.lock()
            missingFileNames.insert(fileName)
            lock.unlock()
            return nil
        }
        imageCache.setObject(image, forKey: fileName as NSString, cost: Self.imageCost(image))
        return image
    }

    /// Decodes and caches an image from raw PNG/image `Data` (e.g. CloudKit-synced `customIconData`)
    /// so SwiftUI list rows don't re-decode PNG bytes on every render frame.
    public func loadImage(fromData data: Data?) -> PlatformImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = Self.dataFingerprint(data) as NSString
        if let cached = dataImageCache.object(forKey: key) {
            return cached
        }
        guard let image = PlatformImage(data: data) else { return nil }
        dataImageCache.setObject(image, forKey: key, cost: Self.imageCost(image))
        return image
    }

    /// Returns cached visual metrics (alpha edge transparency, luminance, saturation, aspect ratio)
    /// for a stored icon filename or raw image blob so UI badges avoid repeating `CGContext` pixel scans.
    public func visualMetrics(
        for fileName: String?,
        fallbackData: Data? = nil,
        fallbackImage: PlatformImage? = nil
    ) -> CustomIconVisualMetrics {
        if let fileName, !fileName.isEmpty {
            lock.lock()
            let cached = metricsCache[fileName]
            lock.unlock()
            if let cached {
                return cached
            }
            if let image = loadImage(fileName: fileName) ?? fallbackImage {
                let computed = Self.analyzeImage(image)
                lock.lock()
                metricsCache[fileName] = computed
                lock.unlock()
                return computed
            }
        }
        if let fallbackData, !fallbackData.isEmpty {
            let dataKey = Self.dataFingerprint(fallbackData)
            lock.lock()
            let cached = metricsCache[dataKey]
            lock.unlock()
            if let cached {
                return cached
            }
            if let image = fallbackImage ?? loadImage(fromData: fallbackData) {
                let computed = Self.analyzeImage(image)
                lock.lock()
                metricsCache[dataKey] = computed
                lock.unlock()
                return computed
            }
        }
        if let fallbackImage {
            return Self.analyzeImage(fallbackImage)
        }
        return .opaqueSquare
    }

    /// Analyzes a `PlatformImage` on a compact 32×32 RGBA canvas to detect transparent edges,
    /// foreground brightness/saturation, and natural aspect ratio.
    public static func analyzeImage(_ image: PlatformImage) -> CustomIconVisualMetrics {
        #if canImport(UIKit)
        guard let cgImage = image.cgImage else { return .opaqueSquare }
        let naturalWidth = CGFloat(cgImage.width)
        let naturalHeight = CGFloat(cgImage.height)
        #elseif canImport(AppKit)
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return .opaqueSquare
        }
        let naturalWidth = CGFloat(cgImage.width)
        let naturalHeight = CGFloat(cgImage.height)
        #endif

        guard naturalWidth > 0, naturalHeight > 0 else { return .opaqueSquare }
        let aspectRatio = naturalWidth / naturalHeight

        let sampleSize = 32
        let bytesPerPixel = 4
        let bytesPerRow = sampleSize * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * bytesPerPixel)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return CustomIconVisualMetrics(
                hasTransparentEdges: false,
                averageForegroundLuminance: 0.5,
                averageForegroundSaturation: 0.5,
                aspectRatio: aspectRatio
            )
        }

        context.clear(CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var perimeterCount = 0
        var transparentPerimeterCount = 0
        var opaquePixelCount = 0
        var totalLuminance = 0.0
        var totalSaturation = 0.0

        func alphaAt(x: Int, y: Int) -> UInt8 {
            pixels[(y * sampleSize + x) * 4 + 3]
        }

        // Check 4 corner pixels (slightly inset by 1px to ignore anti-aliasing fringe)
        let cornerCoords = [(1, 1), (sampleSize - 2, 1), (1, sampleSize - 2), (sampleSize - 2, sampleSize - 2)]
        var transparentCorners = 0
        for (cx, cy) in cornerCoords {
            if alphaAt(x: cx, y: cy) < 210 {
                transparentCorners += 1
            }
        }

        for y in 0..<sampleSize {
            for x in 0..<sampleSize {
                let offset = (y * sampleSize + x) * 4
                let a = pixels[offset + 3]

                let isPerimeter = (x <= 1 || x >= sampleSize - 2 || y <= 1 || y >= sampleSize - 2)
                if isPerimeter {
                    perimeterCount += 1
                    if a < 210 {
                        transparentPerimeterCount += 1
                    }
                }

                if a >= 64 {
                    // Un-premultiply RGB
                    let af = Double(a) / 255.0
                    let r = min(1.0, (Double(pixels[offset]) / 255.0) / af)
                    let g = min(1.0, (Double(pixels[offset + 1]) / 255.0) / af)
                    let b = min(1.0, (Double(pixels[offset + 2]) / 255.0) / af)

                    let maxC = max(r, max(g, b))
                    let minC = min(r, min(g, b))
                    let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0.0
                    let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

                    totalLuminance += lum
                    totalSaturation += sat
                    opaquePixelCount += 1
                }
            }
        }

        let perimeterTransparentRatio = perimeterCount > 0
            ? Double(transparentPerimeterCount) / Double(perimeterCount)
            : 0.0

        // Non-square logos (aspect ratio deviating from 1:1) or images with transparent borders/corners
        // are transparent brand marks rather than full-bleed square app icons.
        let isNonSquare = abs(aspectRatio - 1.0) > 0.14
        let hasTransparentEdges = transparentCorners >= 3 || perimeterTransparentRatio >= 0.14 || isNonSquare

        let avgLum = opaquePixelCount > 0 ? totalLuminance / Double(opaquePixelCount) : 0.5
        let avgSat = opaquePixelCount > 0 ? totalSaturation / Double(opaquePixelCount) : 0.5

        return CustomIconVisualMetrics(
            hasTransparentEdges: hasTransparentEdges,
            averageForegroundLuminance: avgLum,
            averageForegroundSaturation: avgSat,
            aspectRatio: aspectRatio
        )
    }

    /// Reads the raw PNG bytes for a cached icon filename (used to persist icons into CloudKit CKAsset storage).
    public func loadPNGData(fileName: String?) -> Data? {
        guard let fileName, !fileName.isEmpty else { return nil }
        let url = fileURL(for: fileName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        return data
    }

    /// Hydrates a CloudKit-synced icon PNG onto local disk if it is not already cached.
    @discardableResult
    public func ensureIconCachedOnDisk(
        data: Data,
        fileName: String,
        brandName: String,
        brandColorHexes: [String] = []
    ) -> String? {
        guard !data.isEmpty else { return nil }
        let existingURL = fileURL(for: fileName)
        if FileManager.default.fileExists(atPath: existingURL.path) {
            lock.lock()
            missingFileNames.remove(fileName)
            lock.unlock()
            if imageCache.object(forKey: fileName as NSString) == nil,
               let image = PlatformImage(data: data) {
                imageCache.setObject(image, forKey: fileName as NSString, cost: Self.imageCost(image))
            }
            return fileName
        }

        return saveRestoredImageData(
            data,
            preferredFileName: fileName,
            brandName: brandName,
            brandColorHexes: brandColorHexes
        )
    }

    public func deleteIcons(fileNames: Set<String>) {
        guard !fileNames.isEmpty else { return }
        lock.lock()
        var current = cachedIcons ?? ((try? JSONDecoder().decode([SavedCustomIcon].self, from: UserDefaults.standard.data(forKey: defaultsKey) ?? Data())) ?? [])
        current.removeAll { fileNames.contains($0.fileName) }
        cachedIcons = current
        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: defaultsKey)
        }
        for fileName in fileNames {
            metricsCache.removeValue(forKey: fileName)
            brandColorsByFileName.removeValue(forKey: fileName)
            missingFileNames.insert(fileName)
        }
        lock.unlock()

        for fileName in fileNames {
            imageCache.removeObject(forKey: fileName as NSString)
            try? FileManager.default.removeItem(at: fileURL(for: fileName))
        }
    }

    // MARK: - Image Resizing & PNG Encoding (Thread-Safe ImageIO / CoreGraphics)

    private static func imagePixelSize(from data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    static func normalizeToPNG(data: Data, maxDimension: CGFloat) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let cgImage: CGImage?
        if let pixelSize = imagePixelSize(from: data),
           pixelSize.width <= maxDimension,
           pixelSize.height <= maxDimension {
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, sourceOptions as CFDictionary)
        } else {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxDimension.rounded())),
                kCGImageSourceShouldCacheImmediately: true
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        }

        guard let resolvedCGImage = cgImage else { return nil }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, resolvedCGImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }
}
