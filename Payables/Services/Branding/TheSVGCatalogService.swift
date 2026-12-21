//
//  TheSVGCatalogService.swift
//  Payables
//
//  Fully offline curated brand logo catalog powered by GLINCKER/thesvg:
//  - Bundles all 8,153+ brand logos inside the app binary (thesvg_registry.json.zlib + thesvg_icons.pack)
//  - O(1) random-access SVG loading via binary pack index + native Apple zlib decompression
//  - Incremental online update engine in Settings to pull newly added brand logos from thesvg.org
//    into Application Support so updates remain 100% offline afterward.
//

import Foundation
import SwiftUI

// MARK: - Models

public nonisolated struct TheSVGBrand: Codable, Hashable, Identifiable, Sendable {
    public var id: String { slug }
    public let slug: String
    public let title: String
    public let aliases: [String]
    public let categories: [String]
    public let hex: String
    public let url: String?
    public let variants: [String]

    public init(
        slug: String,
        title: String,
        aliases: [String] = [],
        categories: [String] = [],
        hex: String = "",
        url: String? = nil,
        variants: [String] = ["default"]
    ) {
        self.slug = slug
        self.title = title
        self.aliases = aliases
        self.categories = categories
        self.hex = hex
        self.url = url
        self.variants = variants
    }

    /// Valid `#RRGGBB` hex string for this brand, if provided by thesvg.
    public var normalizedHexColor: String? {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()
        if cleaned.count == 6, cleaned.allSatisfy(\.isHexDigit) {
            return "#\(cleaned)"
        }
        if cleaned.count == 3, cleaned.allSatisfy(\.isHexDigit) {
            let expanded = cleaned.map { "\($0)\($0)" }.joined()
            return "#\(expanded)"
        }
        return nil
    }

    public var brandColorHexes: [String] {
        guard let primary = normalizedHexColor else { return [] }
        return [primary]
    }

    /// Preferred variant for single-icon previews and Email Scanner auto-enrichment.
    public var primaryVariant: String {
        for preferred in ["default", "color", "light", "dark", "mono", "wordmark"] {
            if variants.contains(preferred) {
                return preferred
            }
        }
        return variants.first ?? "default"
    }

    public var domainHost: String? {
        guard let url, !url.isEmpty else { return nil }
        let candidate = url.contains("://") ? url : "https://\(url)"
        guard var host = URL(string: candidate)?.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        return host.isEmpty ? nil : host
    }
}

public nonisolated struct TheSVGBundledRegistry: Codable, Sendable {
    public let version: Int
    public let bundledAt: String?
    public let total: Int
    public let icons: [TheSVGBrand]
}

public nonisolated struct TheSVGPendingBrandUpdate: Equatable, Sendable {
    public let brand: TheSVGBrand
    public let missingVariants: [String]

    public init(brand: TheSVGBrand, missingVariants: [String]) {
        self.brand = brand
        self.missingVariants = missingVariants
    }
}

public nonisolated struct TheSVGUpdateCheckResult: Equatable, Sendable {
    public let remoteTotal: Int
    public let currentTotal: Int
    public let newBrandCount: Int
    public let newVariantCount: Int
    public let pendingUpdates: [TheSVGPendingBrandUpdate]

    public var hasUpdates: Bool {
        !pendingUpdates.isEmpty
    }
}

public nonisolated enum TheSVGUpdateError: LocalizedError, Sendable {
    case invalidResponse
    case httpError(Int)
    case decodingFailed
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Received an unexpected response from thesvg.org."
        case .httpError(let code):
            return "Could not reach thesvg.org (HTTP \(code))."
        case .decodingFailed:
            return "Could not parse the remote thesvg brand catalog."
        case .networkError(let msg):
            return "Network error: \(msg)"
        }
    }
}

public nonisolated struct TheSVGCatalogStats: Equatable, Sendable {
    public let bundledBrandCount: Int
    public let updatedOverlayBrandCount: Int
    public let totalBrandCount: Int
    public let totalVariantCount: Int
    public let bundledDateText: String?
    public let lastCheckedAt: Date?
    public let lastUpdatedAt: Date?
}

// MARK: - Indexed Binary Pack Reader

private nonisolated struct PackIndexEntry: Sendable {
    let offset: UInt64
    let compressedSize: UInt32
    let uncompressedSize: UInt32
}

private nonisolated final class TheSVGPackReader: @unchecked Sendable {
    private let mappedData: Data
    private let index: [String: PackIndexEntry]

    init?(packURL: URL) {
        // Memory-map the read-only bundled binary pack instead of issuing 16,000+ sequential
        // FileHandle.read() syscalls at startup or holding a persistent file descriptor.
        guard let data = try? Data(contentsOf: packURL, options: .mappedIfSafe),
              data.count >= 12 else {
            return nil
        }

        let parsed: [String: PackIndexEntry]? = data.withUnsafeBytes { rawBuffer -> [String: PackIndexEntry]? in
            guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return nil
            }
            let totalBytes = rawBuffer.count
            // Verify "TSVG" magic
            guard base[0] == 0x54, base[1] == 0x53, base[2] == 0x56, base[3] == 0x47 else {
                return nil
            }

            func readU16(_ pos: Int) -> UInt16 {
                UInt16(base[pos]) | (UInt16(base[pos + 1]) << 8)
            }
            func readU32(_ pos: Int) -> UInt32 {
                UInt32(base[pos])
                    | (UInt32(base[pos + 1]) << 8)
                    | (UInt32(base[pos + 2]) << 16)
                    | (UInt32(base[pos + 3]) << 24)
            }
            func readU64(_ pos: Int) -> UInt64 {
                UInt64(readU32(pos)) | (UInt64(readU32(pos + 4)) << 32)
            }

            let version = readU32(4)
            guard version == 1 else { return nil }

            let count = Int(readU32(8))
            guard count > 0, count < 500_000 else { return nil }

            var parsedIndex: [String: PackIndexEntry] = [:]
            parsedIndex.reserveCapacity(count)

            var cursor = 12
            for _ in 0..<count {
                guard cursor + 2 <= totalBytes else { return nil }
                let keyLen = Int(readU16(cursor))
                cursor += 2
                guard keyLen > 0, keyLen < 512, cursor + keyLen + 16 <= totalBytes else {
                    return nil
                }

                let keyBuffer = UnsafeBufferPointer(start: base.advanced(by: cursor), count: keyLen)
                let key = String(decoding: keyBuffer, as: UTF8.self)
                let metaStart = cursor + keyLen
                let offset = readU64(metaStart)
                let compSize = readU32(metaStart + 8)
                let uncompSize = readU32(metaStart + 12)
                cursor = metaStart + 16

                parsedIndex[key] = PackIndexEntry(
                    offset: offset,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize
                )
            }

            return parsedIndex
        }

        guard let parsed else { return nil }
        self.mappedData = data
        self.index = parsed
    }

    var variantCount: Int { index.count }

    func contains(slug: String, variant: String) -> Bool {
        index["\(slug)/\(variant)"] != nil
    }

    func readSVGData(slug: String, variant: String) -> Data? {
        guard let entry = index["\(slug)/\(variant)"] else { return nil }
        let start = Int(entry.offset)
        let length = Int(entry.compressedSize)
        guard start >= 0, length > 0, start + length <= mappedData.count else {
            return nil
        }
        let compressed = mappedData.subdata(in: start..<(start + length))
        return try? (compressed as NSData).decompressed(using: .zlib) as Data
    }
}

private nonisolated extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }

    func readUInt64LE(at offset: Int) -> UInt64 {
        let low = UInt64(readUInt32LE(at: offset))
        let high = UInt64(readUInt32LE(at: offset + 4))
        return low | (high << 32)
    }
}

// MARK: - Remote Registry DTO

private nonisolated struct RemoteTheSVGRegistryDTO: Decodable {
    let total: Int?
    let icons: [RemoteTheSVGIconDTO]
}

private nonisolated struct RemoteTheSVGIconDTO: Decodable {
    let slug: String?
    let title: String?
    let aliases: [String]?
    let categories: [String]?
    let hex: String?
    let url: String?
    let variants: [String]?

    private enum CodingKeys: String, CodingKey {
        case slug, title, aliases, categories, hex, url, variants
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slug = try container.decodeIfPresent(String.self, forKey: .slug)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        aliases = try container.decodeIfPresent([String].self, forKey: .aliases)
        categories = try container.decodeIfPresent([String].self, forKey: .categories)
        hex = try container.decodeIfPresent(String.self, forKey: .hex)
        url = try container.decodeIfPresent(String.self, forKey: .url)

        if let arr = try? container.decodeIfPresent([String].self, forKey: .variants) {
            variants = arr
        } else if let dict = try? container.decodeIfPresent([String: String].self, forKey: .variants) {
            variants = Array(dict.keys)
        } else {
            variants = nil
        }
    }

    func toBrand() -> TheSVGBrand? {
        guard let slug = slug?.trimmingCharacters(in: .whitespacesAndNewlines), !slug.isEmpty else {
            return nil
        }
        let resolvedTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? slug
        let preferredOrder = ["default", "color", "light", "dark", "mono", "wordmark", "wordmarkLight", "wordmarkDark"]
        let rawVariants = (variants ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let ordered = preferredOrder.filter { rawVariants.contains($0) } + rawVariants.filter { !preferredOrder.contains($0) }
        return TheSVGBrand(
            slug: slug,
            title: resolvedTitle,
            aliases: (aliases ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
            categories: (categories ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
            hex: (hex ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: ""),
            url: url?.trimmingCharacters(in: .whitespacesAndNewlines),
            variants: ordered.isEmpty ? ["default"] : ordered
        )
    }
}

// MARK: - TheSVGCatalogService

public nonisolated final class TheSVGCatalogService: @unchecked Sendable {
    public static let shared = TheSVGCatalogService()

    public static let remoteRegistryURL = URL(string: "https://thesvg.org/api/registry.json")!
    public static let remoteIconBaseURL = "https://thesvg.org/icons"

    private static let lastCheckedKey = "thesvg_catalog_last_checked_v1"
    private static let lastUpdatedKey = "thesvg_catalog_last_updated_v1"

    private nonisolated struct SearchEntry: Sendable {
        let brand: TheSVGBrand
        let slugLower: String
        let slugCompact: String
        let titleLower: String
        let domainHost: String?
        let aliasesLower: [String]
        let categoriesLower: [String]
    }

    private let lock = NSLock()
    private var isLoaded = false
    private var bundledBrands: [TheSVGBrand] = []
    private var overlayBrands: [String: TheSVGBrand] = [:]
    private var mergedBrands: [TheSVGBrand] = []
    private var searchEntries: [SearchEntry] = []
    private var brandBySlug: [String: TheSVGBrand] = [:]
    private var brandByDomainHost: [String: TheSVGBrand] = [:]
    private var brandByLowerTitle: [String: TheSVGBrand] = [:]
    private var brandByLowerAlias: [String: TheSVGBrand] = [:]
    private var bundledAtString: String?
    private var packReader: TheSVGPackReader?

    private static let featuredSlugs: [String] = [
        "netflix", "spotify", "apple", "youtube", "disney-plus", "amazon",
        "microsoft", "google", "openai", "claude", "adobe", "notion",
        "github", "figma", "dropbox", "slack", "zoom", "proton",
        "icloud", "playstation", "xbox", "nintendo", "hulu", "twitch",
        "audible", "uber", "airbnb", "canva"
    ]

    private init() {}

    // MARK: - Storage Locations

    private var updatesRootURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Payables/TheSVGUpdates", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var overlayRegistryURL: URL {
        updatesRootURL.appendingPathComponent("overlay_registry.json")
    }

    private var overlaySVGsDirURL: URL {
        let dir = updatesRootURL.appendingPathComponent("svgs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func overlaySVGFileURL(slug: String, variant: String) -> URL {
        let safeSlug = slug.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let safeVariant = variant.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return overlaySVGsDirURL
            .appendingPathComponent(safeSlug, isDirectory: true)
            .appendingPathComponent("\(safeVariant).svg")
    }

    // MARK: - Bundle Loading

    private func ensureLoaded() {
        lock.lock()
        if isLoaded {
            lock.unlock()
            return
        }
        lock.unlock()

        // Locate bundled resources (supports both flattened bundle resources and subfolder structure)
        let bundle = Bundle.main
        let regURL = bundle.url(forResource: "thesvg_registry", withExtension: "json.zlib", subdirectory: "TheSVG")
            ?? bundle.url(forResource: "thesvg_registry", withExtension: "json.zlib")
            ?? bundle.url(forResource: "thesvg_registry.json", withExtension: "zlib", subdirectory: "TheSVG")
            ?? bundle.url(forResource: "thesvg_registry.json", withExtension: "zlib")

        let packURL = bundle.url(forResource: "thesvg_icons", withExtension: "pack", subdirectory: "TheSVG")
            ?? bundle.url(forResource: "thesvg_icons", withExtension: "pack")

        var loadedBundled: [TheSVGBrand] = []
        var loadedBundledAt: String? = nil

        if let regURL,
           let compData = try? Data(contentsOf: regURL),
           let inflated = try? (compData as NSData).decompressed(using: .zlib) as Data,
           let parsed = try? JSONDecoder().decode(TheSVGBundledRegistry.self, from: inflated) {
            loadedBundled = parsed.icons
            loadedBundledAt = parsed.bundledAt
        }

        let reader = packURL.flatMap { TheSVGPackReader(packURL: $0) }

        var loadedOverlay: [String: TheSVGBrand] = [:]
        if let overlayData = try? Data(contentsOf: overlayRegistryURL),
           let decoded = try? JSONDecoder().decode([TheSVGBrand].self, from: overlayData) {
            for brand in decoded {
                loadedOverlay[brand.slug] = brand
            }
        }

        lock.lock()
        if !isLoaded {
            self.bundledBrands = loadedBundled
            self.bundledAtString = loadedBundledAt
            self.packReader = reader
            self.overlayBrands = loadedOverlay
            self.rebuildMergedIndexLocked()
            self.isLoaded = true
        }
        lock.unlock()
    }

    private func rebuildMergedIndexLocked() {
        var bySlug: [String: TheSVGBrand] = [:]
        bySlug.reserveCapacity(bundledBrands.count + overlayBrands.count)

        for brand in bundledBrands {
            bySlug[brand.slug] = brand
        }
        for (slug, overlay) in overlayBrands {
            if let existing = bySlug[slug] {
                var mergedVariants = existing.variants
                for v in overlay.variants where !mergedVariants.contains(v) {
                    mergedVariants.append(v)
                }
                bySlug[slug] = TheSVGBrand(
                    slug: slug,
                    title: overlay.title,
                    aliases: overlay.aliases.isEmpty ? existing.aliases : overlay.aliases,
                    categories: overlay.categories.isEmpty ? existing.categories : overlay.categories,
                    hex: overlay.hex.isEmpty ? existing.hex : overlay.hex,
                    url: overlay.url ?? existing.url,
                    variants: mergedVariants
                )
            } else {
                bySlug[slug] = overlay
            }
        }

        self.brandBySlug = bySlug
        let sorted = bySlug.values.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        self.mergedBrands = sorted

        // Precompute lowercase/compact tokens and O(1) lookup tables once on catalog load
        // so search typing and email auto-enrichment do zero per-item string/URL allocations.
        var entries: [SearchEntry] = []
        entries.reserveCapacity(sorted.count)
        var byHost: [String: TheSVGBrand] = [:]
        byHost.reserveCapacity(sorted.count)
        var byTitle: [String: TheSVGBrand] = [:]
        byTitle.reserveCapacity(sorted.count)
        var byAlias: [String: TheSVGBrand] = [:]

        for brand in sorted {
            let slugLower = brand.slug.lowercased()
            let slugCompact = slugLower.filter { $0.isLetter || $0.isNumber }
            let titleLower = brand.title.lowercased()
            let host = brand.domainHost
            let aliasesLower = brand.aliases.map { $0.lowercased() }
            let categoriesLower = brand.categories.map { $0.lowercased() }

            entries.append(SearchEntry(
                brand: brand,
                slugLower: slugLower,
                slugCompact: slugCompact,
                titleLower: titleLower,
                domainHost: host,
                aliasesLower: aliasesLower,
                categoriesLower: categoriesLower
            ))

            if let host, byHost[host] == nil {
                byHost[host] = brand
            }
            if byTitle[titleLower] == nil {
                byTitle[titleLower] = brand
            }
            for alias in aliasesLower where byAlias[alias] == nil {
                byAlias[alias] = brand
            }
        }

        self.searchEntries = entries
        self.brandByDomainHost = byHost
        self.brandByLowerTitle = byTitle
        self.brandByLowerAlias = byAlias
    }

    // MARK: - Public Catalog Queries

    public func stats() -> TheSVGCatalogStats {
        ensureLoaded()
        lock.lock()
        let bundledCount = bundledBrands.count
        let mergedCount = mergedBrands.count
        let overlayAdded = max(0, mergedCount - bundledCount)
        let variantCount = mergedBrands.reduce(0) { $0 + $1.variants.count }
        let bundledDate = bundledAtString
        lock.unlock()

        let lastChecked = UserDefaults.standard.object(forKey: Self.lastCheckedKey) as? Date
        let lastUpdated = UserDefaults.standard.object(forKey: Self.lastUpdatedKey) as? Date

        return TheSVGCatalogStats(
            bundledBrandCount: bundledCount,
            updatedOverlayBrandCount: overlayAdded,
            totalBrandCount: mergedCount,
            totalVariantCount: variantCount,
            bundledDateText: bundledDate,
            lastCheckedAt: lastChecked,
            lastUpdatedAt: lastUpdated
        )
    }

    public func brand(slug: String) -> TheSVGBrand? {
        ensureLoaded()
        lock.lock()
        defer { lock.unlock() }
        return brandBySlug[slug.lowercased()]
    }

    public func featuredBrands() -> [TheSVGBrand] {
        ensureLoaded()
        lock.lock()
        defer { lock.unlock() }
        var result: [TheSVGBrand] = []
        for slug in Self.featuredSlugs {
            if let brand = brandBySlug[slug] {
                result.append(brand)
            }
        }
        return result
    }

    /// Reads the raw SVG string for `(slug, variant)` 100% offline (overlay first, then binary pack).
    public func loadSVGString(slug: String, variant: String) -> String? {
        ensureLoaded()

        lock.lock()
        let hasOverlayForSlug = overlayBrands[slug] != nil
        let reader = packReader
        lock.unlock()

        // 1. Check incremental update overlay on disk only when an overlay exists for this slug
        if hasOverlayForSlug {
            let overlayURL = overlaySVGFileURL(slug: slug, variant: variant)
            if let data = try? Data(contentsOf: overlayURL),
               let text = String(data: data, encoding: .utf8),
               text.contains("<svg") {
                return text
            }
        }

        // 2. O(1) memory-mapped read inside bundled binary pack
        if let data = reader?.readSVGData(slug: slug, variant: variant),
           let text = String(data: data, encoding: .utf8),
           text.contains("<svg") {
            return text
        }
        return nil
    }

    /// Returns whether a `(slug, variant)` SVG is already stored locally (bundled or overlay).
    public func hasLocalSVG(slug: String, variant: String) -> Bool {
        ensureLoaded()
        lock.lock()
        let hasOverlayForSlug = overlayBrands[slug] != nil
        let reader = packReader
        lock.unlock()

        if hasOverlayForSlug,
           FileManager.default.fileExists(atPath: overlaySVGFileURL(slug: slug, variant: variant).path) {
            return true
        }
        return reader?.contains(slug: slug, variant: variant) ?? false
    }

    /// Instant offline fuzzy search across all 8,153+ brands (title, slug, aliases, domain, categories).
    public func search(query: String, limit: Int = 60) -> [TheSVGBrand] {
        ensureLoaded()
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return featuredBrands() }

        let normalizedDomain = BrandfetchService.normalizeDomain(raw)
        let compactQuery = raw.filter { $0.isLetter || $0.isNumber }

        lock.lock()
        let entries = searchEntries
        lock.unlock()

        var scored: [(brand: TheSVGBrand, score: Int)] = []
        scored.reserveCapacity(64)

        for entry in entries {
            let slugLower = entry.slugLower
            let titleLower = entry.titleLower
            var score = 0

            if slugLower == raw || titleLower == raw {
                score = 1000
            } else if let host = entry.domainHost, host == normalizedDomain || host == raw {
                score = 960
            } else if entry.aliasesLower.contains(raw) {
                score = 920
            } else if slugLower.hasPrefix(raw) || titleLower.hasPrefix(raw) {
                score = 780 - min(80, abs(titleLower.count - raw.count))
            } else if !compactQuery.isEmpty && entry.slugCompact == compactQuery {
                score = 880
            } else if entry.aliasesLower.contains(where: { $0.hasPrefix(raw) }) {
                score = 700
            } else if titleLower.contains(raw) || slugLower.contains(raw) {
                score = 520 - min(80, abs(titleLower.count - raw.count))
            } else if entry.aliasesLower.contains(where: { $0.contains(raw) }) {
                score = 460
            } else if entry.categoriesLower.contains(where: { $0.contains(raw) }) {
                score = 260
            }

            if score > 0 {
                scored.append((entry.brand, score))
            }
        }

        scored.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.brand.title.count != $1.brand.title.count { return $0.brand.title.count < $1.brand.title.count }
            return $0.brand.title.localizedCaseInsensitiveCompare($1.brand.title) == .orderedAscending
        }

        return Array(scored.prefix(limit).map(\.brand))
    }

    /// High-confidence offline brand matcher for Email Scanner auto-enrichment.
    /// Matches by domain first, then cleaned brand title / aliases, avoiding false positives on generic bills.
    public func findBestMatch(title: String, website: String = "") -> TheSVGBrand? {
        ensureLoaded()
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && Self.isGenericPersonalBillTitle(trimmedTitle) {
            return nil
        }

        lock.lock()
        let bySlug = brandBySlug
        let byHost = brandByDomainHost
        let byTitle = brandByLowerTitle
        let byAlias = brandByLowerAlias
        lock.unlock()

        // 1. Exact website domain match (O(1))
        let trimmedWeb = website.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedWeb.isEmpty {
            let normalizedHost = BrandfetchService.normalizeDomain(trimmedWeb)
            if !normalizedHost.isEmpty {
                if let hostMatch = byHost[normalizedHost] {
                    return hostMatch
                }
                let rootLabel = normalizedHost.split(separator: ".").first.map(String.init) ?? ""
                if rootLabel.count >= 3, let slugMatch = bySlug[rootLabel] {
                    return slugMatch
                }
            }
        }

        // 2. Exact title / cleaned title / alias match (O(1))
        guard !trimmedTitle.isEmpty else { return nil }
        let cleaned = Self.stripSubscriptionNoise(from: trimmedTitle)
        let cleanedLower = cleaned.lowercased()
        let candidates = Array(NSOrderedSet(array: [
            trimmedTitle.lowercased(),
            cleanedLower,
            cleanedLower.replacingOccurrences(of: " ", with: "-"),
            cleanedLower.replacingOccurrences(of: " ", with: "")
        ].filter { $0.count >= 2 })) as? [String] ?? []

        for candidate in candidates {
            if let exactSlug = bySlug[candidate] {
                return exactSlug
            }
            if let exactTitle = byTitle[candidate] {
                return exactTitle
            }
            if let exactAlias = byAlias[candidate] {
                return exactAlias
            }
        }

        // 3. First prominent word match (e.g., "Spotify Premium Family" -> "spotify")
        let firstWord = cleanedLower.split(separator: " ").first.map(String.init) ?? ""
        if firstWord.count >= 4 {
            if let slugMatch = bySlug[firstWord] {
                return slugMatch
            }
            if let titleMatch = byTitle[firstWord] {
                return titleMatch
            }
        }

        return nil
    }

    public static func isGenericPersonalBillTitle(_ rawTitle: String) -> Bool {
        let lower = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let genericTerms = [
            "rent", "mortgage", "electricity", "electric bill", "water bill", "gas bill",
            "property tax", "hoa", "childcare", "daycare", "tuition", "allowance",
            "groceries", "parking", "condo fee", "car loan", "student loan", "landlord"
        ]
        return genericTerms.contains(where: { lower == $0 || lower.contains($0) })
    }

    public static func stripSubscriptionNoise(from rawTitle: String) -> String {
        let noiseWords: Set<String> = [
            "premium", "pro", "plus", "standard", "basic", "family", "individual",
            "student", "business", "enterprise", "team", "ultimate", "unlimited",
            "subscription", "membership", "plan", "billing", "invoice", "receipt",
            "monthly", "yearly", "annual", "inc", "inc.", "llc", "ltd", "ltd.", "corp"
        ]
        let tokens = rawTitle
            .replacingOccurrences(of: "(", with: " ")
            .replacingOccurrences(of: ")", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let filtered = tokens.filter { !noiseWords.contains($0.lowercased()) }
        let joined = filtered.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? rawTitle.trimmingCharacters(in: .whitespacesAndNewlines) : joined
    }

    // MARK: - Incremental Update Engine (Settings)

    /// Pure diff helper (also unit-testable) comparing remote registry entries against current local availability.
    public static func computeUpdateDiff(
        remoteBrands: [TheSVGBrand],
        localBrandSlugs: Set<String>,
        hasLocalVariant: (_ slug: String, _ variant: String) -> Bool
    ) -> TheSVGUpdateCheckResult {
        var newBrandCount = 0
        var newVariantCount = 0
        var pending: [TheSVGPendingBrandUpdate] = []

        for remote in remoteBrands {
            let isBrandNew = !localBrandSlugs.contains(remote.slug)
            let missingVariants = remote.variants.filter { !hasLocalVariant(remote.slug, $0) }
            if !missingVariants.isEmpty {
                if isBrandNew {
                    newBrandCount += 1
                }
                newVariantCount += missingVariants.count
                pending.append(TheSVGPendingBrandUpdate(brand: remote, missingVariants: missingVariants))
            }
        }

        return TheSVGUpdateCheckResult(
            remoteTotal: remoteBrands.count,
            currentTotal: localBrandSlugs.count,
            newBrandCount: newBrandCount,
            newVariantCount: newVariantCount,
            pendingUpdates: pending
        )
    }

    /// Checks `https://thesvg.org/api/registry.json` for newly added brand logos and variants.
    public func checkForUpdates(session: URLSession = .shared) async throws -> TheSVGUpdateCheckResult {
        ensureLoaded()

        var request = URLRequest(url: Self.remoteRegistryURL, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw TheSVGUpdateError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TheSVGUpdateError.invalidResponse
        }
        guard http.statusCode == 200 else {
            throw TheSVGUpdateError.httpError(http.statusCode)
        }

        guard let dto = try? JSONDecoder().decode(RemoteTheSVGRegistryDTO.self, from: data) else {
            throw TheSVGUpdateError.decodingFailed
        }

        let remoteBrands = dto.icons.compactMap { $0.toBrand() }
        UserDefaults.standard.set(Date(), forKey: Self.lastCheckedKey)

        let localSlugs = lock.withLock { Set(brandBySlug.keys) }

        return Self.computeUpdateDiff(
            remoteBrands: remoteBrands,
            localBrandSlugs: localSlugs,
            hasLocalVariant: { [weak self] slug, variant in
                self?.hasLocalSVG(slug: slug, variant: variant) ?? false
            }
        )
    }

    /// Downloads newly added brand SVGs into the offline overlay store so they work 100% offline.
    @discardableResult
    public func downloadUpdates(
        _ checkResult: TheSVGUpdateCheckResult,
        session: URLSession = .shared,
        onProgress: @escaping @MainActor (_ completed: Int, _ total: Int) -> Void = { _, _ in }
    ) async -> Int {
        ensureLoaded()
        guard !checkResult.pendingUpdates.isEmpty else { return 0 }

        struct DownloadJob: Sendable {
            let brand: TheSVGBrand
            let variant: String
        }

        let jobs: [DownloadJob] = checkResult.pendingUpdates.flatMap { update in
            update.missingVariants.map { DownloadJob(brand: update.brand, variant: $0) }
        }
        let totalJobs = jobs.count
        guard totalJobs > 0 else { return 0 }

        var succeededBrands: [String: (brand: TheSVGBrand, variants: [String])] = [:]
        var completed = 0
        var downloadedCount = 0

        // Batch concurrent downloads cleanly (max 8 in flight)
        let batchSize = 8
        for batchStart in stride(from: 0, to: totalJobs, by: batchSize) {
            if Task.isCancelled { break }
            let batchEnd = min(batchStart + batchSize, totalJobs)
            let batch = Array(jobs[batchStart..<batchEnd])

            let batchResults = await withTaskGroup(of: (DownloadJob, Data?).self) { group in
                for job in batch {
                    group.addTask {
                        let encodedSlug = job.brand.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? job.brand.slug
                        let encodedVariant = job.variant.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? job.variant
                        guard let url = URL(string: "\(Self.remoteIconBaseURL)/\(encodedSlug)/\(encodedVariant).svg") else {
                            return (job, nil)
                        }
                        var req = URLRequest(url: url, timeoutInterval: 15)
                        req.httpMethod = "GET"
                        do {
                            let (data, resp) = try await session.data(for: req)
                            if let http = resp as? HTTPURLResponse,
                               (200...299).contains(http.statusCode),
                               let text = String(data: data, encoding: .utf8),
                               text.contains("<svg") {
                                return (job, data)
                            }
                        } catch {}
                        return (job, nil)
                    }
                }

                var collected: [(DownloadJob, Data?)] = []
                for await pair in group {
                    collected.append(pair)
                }
                return collected
            }

            for (job, svgData) in batchResults {
                completed += 1
                if let svgData {
                    let dest = overlaySVGFileURL(slug: job.brand.slug, variant: job.variant)
                    try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if (try? svgData.write(to: dest, options: .atomic)) != nil {
                        downloadedCount += 1
                        var entry = succeededBrands[job.brand.slug] ?? (job.brand, [])
                        if !entry.variants.contains(job.variant) {
                            entry.variants.append(job.variant)
                        }
                        succeededBrands[job.brand.slug] = entry
                    }
                }
            }

            await onProgress(completed, totalJobs)
        }

        if !succeededBrands.isEmpty {
            let overlaySnapshot = lock.withLock { () -> [TheSVGBrand] in
                for (slug, item) in succeededBrands {
                    let existing = overlayBrands[slug]
                    var variants = existing?.variants ?? []
                    for v in item.variants where !variants.contains(v) {
                        variants.append(v)
                    }
                    overlayBrands[slug] = TheSVGBrand(
                        slug: slug,
                        title: item.brand.title,
                        aliases: item.brand.aliases,
                        categories: item.brand.categories,
                        hex: item.brand.hex,
                        url: item.brand.url,
                        variants: variants
                    )
                }
                let snapshot = Array(overlayBrands.values)
                rebuildMergedIndexLocked()
                return snapshot
            }

            if let encoded = try? JSONEncoder().encode(overlaySnapshot) {
                try? encoded.write(to: overlayRegistryURL, options: .atomic)
            }
            UserDefaults.standard.set(Date(), forKey: Self.lastUpdatedKey)
        }

        return downloadedCount
    }

    public func resetDownloadedUpdates() {
        ensureLoaded()
        try? FileManager.default.removeItem(at: overlayRegistryURL)
        try? FileManager.default.removeItem(at: overlaySVGsDirURL)
        UserDefaults.standard.removeObject(forKey: Self.lastUpdatedKey)

        lock.lock()
        overlayBrands.removeAll()
        rebuildMergedIndexLocked()
        lock.unlock()
    }
}
