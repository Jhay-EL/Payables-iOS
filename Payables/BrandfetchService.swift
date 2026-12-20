//
//  BrandfetchService.swift
//  Payables
//
//  Mirrors Android Payables' LogoKitService & ImportedIconsStore:
//  - Brandfetch Brand API (/v2/brands/{domain}) for searching brand logos & colors
//  - Brandfetch Viewer API (/v2/viewer) for checking API key quota
//  - Keychain storage for user-configured Brandfetch API key
//  - Persistent local storage in Application Support for cached/imported icons
//

import Foundation
import Security
import SwiftUI

#if canImport(UIKit)
import UIKit
public typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias PlatformImage = NSImage
#endif

// MARK: - Brandfetch Models

public nonisolated struct BrandLogoFormat: Hashable, Sendable, Identifiable {
    public var id: String { src }
    public let src: String
    public let format: String // png, webp, jpeg, svg

    public init(src: String, format: String) {
        self.src = src
        self.format = format
    }

    /// True for formats that Apple's native image decoders (UIImage/NSImage/AsyncImage) render directly.
    public var isNativelyRenderable: Bool {
        let lower = format.lowercased()
        if ["png", "webp", "jpeg", "jpg"].contains(lower) {
            return true
        }
        let lowerSrc = src.lowercased()
        return lowerSrc.hasSuffix(".png") || lowerSrc.hasSuffix(".webp") || lowerSrc.hasSuffix(".jpg") || lowerSrc.hasSuffix(".jpeg")
    }
}

public nonisolated struct BrandLogo: Hashable, Sendable, Identifiable {
    public var id: String { "\(type)_\(theme)_\(formats.first?.src ?? "")" }
    public let type: String   // icon, logo, symbol
    public let theme: String  // light, dark
    public let formats: [BrandLogoFormat]

    public init(type: String, theme: String, formats: [BrandLogoFormat]) {
        self.type = type
        self.theme = theme
        self.formats = formats
    }
}

public nonisolated struct BrandColor: Hashable, Sendable, Identifiable {
    public var id: String { "\(hex)_\(type)" }
    public let hex: String    // #RRGGBB
    public let type: String   // accent, dark, light, vibrant, etc.

    public init(hex: String, type: String) {
        self.hex = hex
        self.type = type
    }
}

public nonisolated struct BrandSearchResult: Hashable, Sendable, Identifiable {
    public var id: String { domain.isEmpty ? name : domain }
    public let name: String
    public let domain: String
    public let logos: [BrandLogo]
    public let colors: [BrandColor]

    public init(name: String, domain: String, logos: [BrandLogo], colors: [BrandColor] = []) {
        self.name = name
        self.domain = domain
        self.logos = logos
        self.colors = colors
    }
}

public nonisolated enum BrandSearchOutcome: Equatable, Sendable {
    case success([BrandSearchResult])
    case notFound(domain: String)
    case missingApiKey
    case invalidApiKey
    case rateLimitExceeded
    case httpError(Int)
    case networkError(String)
}

public nonisolated struct BrandfetchQuotaSnapshot: Equatable, Sendable {
    public let used: Int64?
    public let limit: Int64?
    public let remaining: Int64?
    public let planName: String?
    public let fetchedAt: Date
}

public nonisolated enum BrandfetchQuotaResult: Equatable, Sendable {
    case success(BrandfetchQuotaSnapshot)
    case missingApiKey
    case invalidApiKey
    case httpError(Int)
    case networkError(String)
}

// MARK: - Keychain API Key Storage

public nonisolated enum BrandfetchKeyStore {
    private static let service = "com.app.payables.brandfetch"
    private static let account = "api_key"
    private static let fallbackDefaultsKey = "brandfetch_custom_api_key_fallback"
    private static let hasKeyFlagKey = "brandfetch_has_custom_api_key"

    /// Optional built-in key from Info.plist (`BRANDFETCH_API_KEY`) if supplied at build time.
    public static var builtInApiKey: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BRANDFETCH_API_KEY") as? String
        return BrandfetchService.sanitizeApiKey(raw)
    }

    public static var hasBuiltInKey: Bool {
        !builtInApiKey.isEmpty
    }

    public static func loadCustomApiKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let key = String(data: data, encoding: .utf8) {
            let sanitized = BrandfetchService.sanitizeApiKey(key)
            if !sanitized.isEmpty {
                return sanitized
            }
        }
        #if DEBUG
        // Fallback for unsigned Simulator builds where Keychain returns errSecMissingEntitlement (-34018)
        let fallback = UserDefaults.standard.string(forKey: fallbackDefaultsKey)
        return BrandfetchService.sanitizeApiKey(fallback)
        #else
        return ""
        #endif
    }

    public static func saveCustomApiKey(_ rawKey: String) {
        let sanitized = BrandfetchService.sanitizeApiKey(rawKey)
        if sanitized.isEmpty {
            deleteCustomApiKey()
            return
        }

        guard let data = sanitized.data(using: .utf8) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        if status == errSecSuccess {
            // Keychain succeeded; remove any plaintext fallback copy
            UserDefaults.standard.removeObject(forKey: fallbackDefaultsKey)
        } else {
            #if DEBUG
            // Keychain unavailable (e.g. unsigned simulator build without keychain entitlement)
            UserDefaults.standard.set(sanitized, forKey: fallbackDefaultsKey)
            #endif
        }
        UserDefaults.standard.set(true, forKey: hasKeyFlagKey)
    }

    public static func deleteCustomApiKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: fallbackDefaultsKey)
        UserDefaults.standard.set(false, forKey: hasKeyFlagKey)
    }

    public static var effectiveApiKey: String {
        let custom = loadCustomApiKey()
        return custom.isEmpty ? builtInApiKey : custom
    }

    public static var isConfigured: Bool {
        !effectiveApiKey.isEmpty
    }
}

// MARK: - Brandfetch Service

public nonisolated enum BrandfetchService {
    public static let brandAPIBase = "https://api.brandfetch.io/v2/brands/"
    public static let viewerAPIURL = "https://api.brandfetch.io/v2/viewer"
    private static let validationTestDomain = "brandfetch.com"

    // MARK: - Decodable DTOs

    private struct BrandfetchFormatDTO: Decodable {
        let src: String?
        let format: String?
    }

    private struct BrandfetchLogoDTO: Decodable {
        let type: String?
        let theme: String?
        let formats: [BrandfetchFormatDTO]?
    }

    private struct BrandfetchColorDTO: Decodable {
        let hex: String?
        let type: String?
    }

    private struct BrandfetchResponseDTO: Decodable {
        let name: String?
        let domain: String?
        let logos: [BrandfetchLogoDTO]?
        let colors: [BrandfetchColorDTO]?
    }

    private struct BrandfetchViewerUsageDTO: Decodable {
        let used: Int64?
        let quota: Int64?
    }

    private struct BrandfetchViewerResponseDTO: Decodable {
        let name: String?
        let type: String?
        let usage: BrandfetchViewerUsageDTO?
        let used: Int64?
        let quota: Int64?
    }

    // MARK: - Helpers

    public static func sanitizeApiKey(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// Normalizes a brand name or URL into a clean domain:
    /// "Apple" -> "apple.com", "https://www.netflix.com/browse?track=1" -> "netflix.com"
    public static func normalizeDomain(_ brandInput: String) -> String {
        var domain = brandInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if domain.hasPrefix("https://") {
            domain.removeFirst("https://".count)
        } else if domain.hasPrefix("http://") {
            domain.removeFirst("http://".count)
        }
        if domain.hasPrefix("www.") {
            domain.removeFirst("www.".count)
        }
        if let slashIndex = domain.firstIndex(of: "/") {
            domain = String(domain[..<slashIndex])
        }
        if let queryIndex = domain.firstIndex(of: "?") {
            domain = String(domain[..<queryIndex])
        }
        if let hashIndex = domain.firstIndex(of: "#") {
            domain = String(domain[..<hashIndex])
        }
        domain = domain.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !domain.isEmpty else { return "" }
        if !domain.contains(".") {
            domain += ".com"
        }
        return domain
    }

    /// Parses raw JSON returned by Brandfetch `/v2/brands/{domain}`.
    public static func parseBrandData(_ data: Data) -> BrandSearchResult? {
        guard let dto = try? JSONDecoder().decode(BrandfetchResponseDTO.self, from: data) else {
            return nil
        }

        let name = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let domain = dto.domain?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return nil }

        let brandLogos: [BrandLogo] = (dto.logos ?? []).compactMap { logoDTO in
            let allFormats: [BrandLogoFormat] = (logoDTO.formats ?? []).compactMap { fmtDTO in
                let src = fmtDTO.src?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !src.isEmpty else { return nil }
                let fmt = fmtDTO.format?.trimmingCharacters(in: .whitespacesAndNewlines)
                return BrandLogoFormat(src: src, format: (fmt?.isEmpty == false ? fmt! : "png"))
            }

            // Prefer natively renderable raster formats (PNG/WebP/JPEG) so AsyncImage & UIImage render cleanly.
            let renderableFormats = allFormats.filter(\.isNativelyRenderable)
            let chosenFormats = renderableFormats.isEmpty ? allFormats : renderableFormats
            guard !chosenFormats.isEmpty else { return nil }

            let type = (logoDTO.type?.isEmpty == false ? logoDTO.type! : "logo")
            let theme = (logoDTO.theme?.isEmpty == false ? logoDTO.theme! : "light")
            return BrandLogo(type: type, theme: theme, formats: chosenFormats)
        }

        guard !brandLogos.isEmpty else { return nil }

        let rawBrandColors: [BrandColor] = (dto.colors ?? []).compactMap { colorDTO in
            let hex = colorDTO.hex?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !hex.isEmpty else { return nil }
            let type = (colorDTO.type?.isEmpty == false ? colorDTO.type! : "unknown")
            return BrandColor(hex: hex, type: type)
        }

        // Prioritize signature brand hues (accent/vibrant/brand/primary) ahead of pure dark/light neutrals
        let brandColors = rawBrandColors.sorted { lhs, rhs in
            colorTypePriority(lhs.type) < colorTypePriority(rhs.type)
        }

        return BrandSearchResult(name: name, domain: domain, logos: brandLogos, colors: brandColors)
    }

    private static func colorTypePriority(_ type: String) -> Int {
        switch type.lowercased() {
        case "accent": return 0
        case "vibrant", "brand", "primary": return 1
        case "dark": return 3
        case "light": return 4
        default: return 2
        }
    }

    // MARK: - Network Requests

    /// Searches Brandfetch for a brand name or domain using the stored/built-in API key.
    public static func searchBrands(query: String, session: URLSession = .shared) async -> BrandSearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .success([]) }

        let apiKey = BrandfetchKeyStore.effectiveApiKey
        guard !apiKey.isEmpty else { return .missingApiKey }

        return await searchBrands(query: trimmed, apiKey: apiKey, session: session)
    }

    public static func searchBrands(
        query: String,
        apiKey: String,
        apiBase: String = brandAPIBase,
        session: URLSession = .shared
    ) async -> BrandSearchOutcome {
        let sanitizedKey = sanitizeApiKey(apiKey)
        guard !sanitizedKey.isEmpty else { return .missingApiKey }

        let domain = normalizeDomain(query)
        guard !domain.isEmpty else { return .success([]) }

        let encoded = domain.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? domain
        return await executeBrandRequest(
            urlString: "\(apiBase)\(encoded)",
            domainLabel: domain,
            bearerKey: sanitizedKey,
            session: session
        )
    }

    /// Validates a user-entered API key against `brandfetch.com` without falling back to any built-in key.
    public static func validateApiKey(
        _ apiKey: String,
        apiBase: String = brandAPIBase,
        session: URLSession = .shared
    ) async -> BrandSearchOutcome {
        let sanitizedKey = sanitizeApiKey(apiKey)
        guard !sanitizedKey.isEmpty else { return .missingApiKey }

        return await executeBrandRequest(
            urlString: "\(apiBase)\(validationTestDomain)",
            domainLabel: validationTestDomain,
            bearerKey: sanitizedKey,
            session: session
        )
    }

    /// Queries Brandfetch's free `/v2/viewer` endpoint for account/key usage and quota.
    public static func fetchQuotaStatus(
        apiKey: String? = nil,
        viewerURL: String = viewerAPIURL,
        session: URLSession = .shared
    ) async -> BrandfetchQuotaResult {
        let key = sanitizeApiKey(apiKey ?? BrandfetchKeyStore.effectiveApiKey)
        guard !key.isEmpty else { return .missingApiKey }

        guard let url = URL(string: viewerURL) else {
            return .networkError("Invalid viewer URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Unexpected response")
            }

            switch http.statusCode {
            case 200:
                let dto = try JSONDecoder().decode(BrandfetchViewerResponseDTO.self, from: data)
                let used = dto.usage?.used ?? dto.used
                let quota = dto.usage?.quota ?? dto.quota
                let remaining: Int64? = if let quota, let used {
                    max(0, quota - used)
                } else {
                    nil
                }
                let snapshot = BrandfetchQuotaSnapshot(
                    used: used,
                    limit: quota,
                    remaining: remaining,
                    planName: dto.name,
                    fetchedAt: Date()
                )
                return .success(snapshot)
            case 401, 403:
                return .invalidApiKey
            default:
                return .httpError(http.statusCode)
            }
        } catch is CancellationError {
            return .networkError("Cancelled")
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private static func executeBrandRequest(
        urlString: String,
        domainLabel: String,
        bearerKey: String,
        session: URLSession
    ) async -> BrandSearchOutcome {
        guard let url = URL(string: urlString) else {
            return .networkError("Invalid Brandfetch URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("Bearer \(bearerKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Unexpected response")
            }

            switch http.statusCode {
            case 200:
                if let parsed = parseBrandData(data) {
                    return .success([parsed])
                } else {
                    return .notFound(domain: domainLabel)
                }
            case 404:
                return .notFound(domain: domainLabel)
            case 401, 403:
                return .invalidApiKey
            case 429:
                return .rateLimitExceeded
            default:
                return .httpError(http.statusCode)
            }
        } catch is CancellationError {
            return .networkError("Cancelled")
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    /// Downloads a logo from URL, normalizes it to PNG (max 512px preserving aspect ratio),
    /// and saves it to persistent local storage via `CustomIconsStore`.
    public static func downloadAndCacheLogo(
        from logoURLString: String,
        brandName: String,
        brandColorHexes: [String] = [],
        session: URLSession = .shared
    ) async -> String? {
        guard let url = URL(string: logoURLString) else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return CustomIconsStore.shared.saveImageData(
                data,
                name: brandName,
                brandColorHexes: brandColorHexes
            )
        } catch {
            return nil
        }
    }
}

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
    private var metricsCache: [String: CustomIconVisualMetrics] = [:]
    private let lock = NSLock()

    private init() {
        imageCache.countLimit = 120
    }

    /// Persistent Application Support directory for downloaded & imported custom icons.
    public var logosDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Payables/BrandLogos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public func fileURL(for fileName: String) -> URL {
        logosDirectoryURL.appendingPathComponent(fileName)
    }

    public func listIcons() -> [SavedCustomIcon] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([SavedCustomIcon].self, from: data) else {
            return []
        }
        // Filter out entries whose backing file no longer exists on disk
        return decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0.fileName).path) }
    }

    public func brandColors(for fileName: String) -> [String] {
        listIcons().first(where: { $0.fileName == fileName })?.brandColorHexes ?? []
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
            imageCache.setObject(image, forKey: fileName as NSString)
        }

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
        let imageSize = decodedImage.size
        let withinMaxDimension = imageSize.width > 0 && imageSize.height > 0 && imageSize.width <= 512 && imageSize.height <= 512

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
            imageCache.setObject(cachedImage, forKey: sanitizedFileName as NSString)
        }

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
        var current = (try? JSONDecoder().decode([SavedCustomIcon].self, from: UserDefaults.standard.data(forKey: defaultsKey) ?? Data())) ?? []
        current.removeAll { $0.fileName == fileName }
        current.insert(entry, at: 0)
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
        let url = fileURL(for: fileName)
        guard let data = try? Data(contentsOf: url),
              let image = PlatformImage(data: data) else {
            return nil
        }
        imageCache.setObject(image, forKey: fileName as NSString)
        return image
    }

    /// Returns cached visual metrics (alpha edge transparency, luminance, saturation, aspect ratio)
    /// for a stored icon filename so UI badges can style transparent logos vs opaque app icons properly.
    public func visualMetrics(for fileName: String?, fallbackImage: PlatformImage? = nil) -> CustomIconVisualMetrics {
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
            if imageCache.object(forKey: fileName as NSString) == nil,
               let image = PlatformImage(data: data) {
                imageCache.setObject(image, forKey: fileName as NSString)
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
        var current = (try? JSONDecoder().decode([SavedCustomIcon].self, from: UserDefaults.standard.data(forKey: defaultsKey) ?? Data())) ?? []
        current.removeAll { fileNames.contains($0.fileName) }
        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: defaultsKey)
        }
        for fileName in fileNames {
            metricsCache.removeValue(forKey: fileName)
        }
        lock.unlock()

        for fileName in fileNames {
            imageCache.removeObject(forKey: fileName as NSString)
            try? FileManager.default.removeItem(at: fileURL(for: fileName))
        }
    }

    // MARK: - Image Resizing & PNG Encoding

    private static func normalizeToPNG(data: Data, maxDimension: CGFloat) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return nil }

        let scale = min(1.0, min(maxDimension / originalSize.width, maxDimension / originalSize.height))
        let targetSize = CGSize(
            width: max(1, (originalSize.width * scale).rounded()),
            height: max(1, (originalSize.height * scale).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.pngData()
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return nil }

        let scale = min(1.0, min(maxDimension / originalSize.width, maxDimension / originalSize.height))
        let targetSize = NSSize(
            width: max(1, (originalSize.width * scale).rounded()),
            height: max(1, (originalSize.height * scale).rounded())
        )

        let newImage = NSImage(size: targetSize)
        newImage.lockFocus()
        image.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: originalSize),
            operation: .copy,
            fraction: 1.0
        )
        newImage.unlockFocus()

        guard let tiffData = newImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
        #endif
    }
}
