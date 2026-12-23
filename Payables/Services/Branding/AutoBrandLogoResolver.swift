//
//  AutoBrandLogoResolver.swift
//  Payables
//
//  On-device Apple Intelligence + configured Brand Logo provider (theSVG Offline / Brandfetch)
//  auto-resolver used when creating a new payable. Works across iOS, iPadOS, and macOS.
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Resolution Models

public struct AutoBrandLogoResult: Equatable, Sendable {
    public let fileName: String
    public let brandColorHexes: [String]
    public let matchedBrandName: String
    public let provider: BrandGeneratorProvider
    public let domainHost: String?
    public let usedAppleIntelligence: Bool

    public init(
        fileName: String,
        brandColorHexes: [String],
        matchedBrandName: String,
        provider: BrandGeneratorProvider,
        domainHost: String? = nil,
        usedAppleIntelligence: Bool
    ) {
        self.fileName = fileName
        self.brandColorHexes = brandColorHexes
        self.matchedBrandName = matchedBrandName
        self.provider = provider
        self.domainHost = domainHost
        self.usedAppleIntelligence = usedAppleIntelligence
    }
}

public struct ResolvedBrandQuery: Equatable, Sendable {
    public let isRecognizableBrand: Bool
    public let canonicalBrandName: String
    public let officialDomain: String
    public let usedAppleIntelligence: Bool
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct BrandIdentificationOutput {
    @Guide(description: "True if this is a recognizable commercial brand, subscription service, app, telecom, or company; false for generic personal bills like rent, groceries, allowance, babysitter, or haircut.")
    var isRecognizableBrand: Bool

    @Guide(description: "The clean canonical brand or service name without plan tier words like Pro, Plus, Family, or Monthly, e.g. 'YouTube Music', 'OpenAI', 'Microsoft', 'Glovo', 'Netflix', 'Adobe', 'PlayStation'.")
    var canonicalBrandName: String

    @Guide(description: "Primary official root website domain for this brand without https:// or path, e.g. 'netflix.com', 'openai.com', 'glovoapp.com', 'spotify.com'. Empty string if unknown or not a brand.")
    var officialDomain: String
}
#endif

// MARK: - Auto Brand Logo Resolver

public enum AutoBrandLogoResolver {

    /// Resolves a brand logo automatically for a typed payable name using Apple Intelligence
    /// and the user's selected Brand Logo provider in Settings (theSVG Offline or Brandfetch).
    /// Returns `nil` when no matching brand logo is available so the user can pick a custom icon.
    public static func resolve(
        query rawQuery: String,
        website rawWebsite: String = "",
        preferredProvider: BrandGeneratorProvider = BrandGeneratorProvider.current,
        useAppleIntelligence: Bool = true
    ) async -> AutoBrandLogoResult? {
        let trimmedQuery = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWebsite = rawWebsite.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.count >= 2 else { return nil }
        guard !TheSVGCatalogService.isGenericPersonalBillTitle(trimmedQuery) else { return nil }
        guard !Task.isCancelled else { return nil }

        switch preferredProvider {
        case .theSVG:
            return await resolveTheSVGFirst(
                query: trimmedQuery,
                website: trimmedWebsite,
                useAppleIntelligence: useAppleIntelligence
            )

        case .brandfetch:
            return await resolveBrandfetchFirst(
                query: trimmedQuery,
                website: trimmedWebsite,
                useAppleIntelligence: useAppleIntelligence
            )
        }
    }

    // MARK: - Provider Pipelines

    private static func resolveTheSVGFirst(
        query: String,
        website: String,
        useAppleIntelligence: Bool
    ) async -> AutoBrandLogoResult? {
        // 1. Instant direct lookup in offline theSVG catalog
        if let directBrand = TheSVGCatalogService.shared.findBestMatch(title: query, website: website),
           let result = await materializeTheSVGBrand(directBrand, usedAppleIntelligence: false) {
            return result
        }

        guard !Task.isCancelled else { return nil }

        // 2. Use Apple Intelligence to canonicalize abbreviations / product names / domains
        //    (e.g. "YT Music" -> "YouTube Music", "MS 365" -> "Microsoft", "ChatGPT Plus" -> "OpenAI")
        let identified = useAppleIntelligence
            ? await identifyBrandWithAppleIntelligence(query: query, website: website)
            : nil

        guard !Task.isCancelled else { return nil }

        if let identified {
            guard identified.isRecognizableBrand else {
                return nil
            }

            if let aiBrand = findTheSVGMatch(
                canonicalName: identified.canonicalBrandName,
                domain: identified.officialDomain.isEmpty ? website : identified.officialDomain
            ),
               let result = await materializeTheSVGBrand(aiBrand, usedAppleIntelligence: identified.usedAppleIntelligence) {
                return result
            }
        }

        guard !Task.isCancelled else { return nil }

        // 3. Secondary fallback: Brandfetch API (only if configured in Settings)
        if BrandfetchKeyStore.isConfigured {
            let lookupQuery = preferredBrandfetchLookupQuery(
                rawQuery: query,
                rawWebsite: website,
                identified: identified
            )
            let displayName = identified?.canonicalBrandName.isEmpty == false
                ? identified!.canonicalBrandName
                : TheSVGCatalogService.stripSubscriptionNoise(from: query)

            if let result = await fetchFromBrandfetch(
                query: lookupQuery,
                brandDisplayName: displayName,
                usedAppleIntelligence: identified?.usedAppleIntelligence ?? false
            ) {
                return result
            }
        }

        return nil
    }

    private static func resolveBrandfetchFirst(
        query: String,
        website: String,
        useAppleIntelligence: Bool
    ) async -> AutoBrandLogoResult? {
        // 1. Use Apple Intelligence first to obtain the exact official domain & brand name for Brandfetch
        let identified = useAppleIntelligence
            ? await identifyBrandWithAppleIntelligence(query: query, website: website)
            : nil

        guard !Task.isCancelled else { return nil }

        if let identified, !identified.isRecognizableBrand {
            return nil
        }

        // 2. Primary configured provider: Brandfetch (if API key is configured)
        if BrandfetchKeyStore.isConfigured {
            let lookupQuery = preferredBrandfetchLookupQuery(
                rawQuery: query,
                rawWebsite: website,
                identified: identified
            )
            let displayName = identified?.canonicalBrandName.isEmpty == false
                ? identified!.canonicalBrandName
                : TheSVGCatalogService.stripSubscriptionNoise(from: query)

            if let result = await fetchFromBrandfetch(
                query: lookupQuery,
                brandDisplayName: displayName,
                usedAppleIntelligence: identified?.usedAppleIntelligence ?? false
            ) {
                return result
            }
        }

        guard !Task.isCancelled else { return nil }

        // 3. Graceful fallback to offline theSVG catalog if Brandfetch had no match or no key
        if let directBrand = TheSVGCatalogService.shared.findBestMatch(title: query, website: website),
           let result = await materializeTheSVGBrand(directBrand, usedAppleIntelligence: false) {
            return result
        }

        if let identified,
           let aiBrand = findTheSVGMatch(
               canonicalName: identified.canonicalBrandName,
               domain: identified.officialDomain.isEmpty ? website : identified.officialDomain
           ),
           let result = await materializeTheSVGBrand(aiBrand, usedAppleIntelligence: identified.usedAppleIntelligence) {
            return result
        }

        return nil
    }

    // MARK: - Apple Intelligence Identification

    static func identifyBrandWithAppleIntelligence(
        query: String,
        website: String
    ) async -> ResolvedBrandQuery? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability {
            do {
                let session = LanguageModelSession(
                    instructions: """
                    You identify commercial brands, subscription services, apps, and companies from short user-entered payable names.
                    Strip plan tiers (Pro, Plus, Premium, Family, Individual, Standard, Monthly, Yearly).
                    Expand common abbreviations (e.g. 'YT' -> 'YouTube', 'MS 365' -> 'Microsoft', 'PSN' -> 'PlayStation', 'ChatGPT' -> 'OpenAI', 'iCloud' -> 'Apple', 'AWS' -> 'Amazon Web Services', 'Adobe CC' -> 'Adobe').
                    If the entry is a generic personal expense (e.g. Rent, Mortgage, Haircut, Groceries, Mom, Allowance, Babysitter, Car Wash), set isRecognizableBrand to false.
                    """
                )
                let prompt = website.isEmpty
                    ? "Identify the brand and official root domain for this payable name: \(query)"
                    : "Identify the brand and official root domain for this payable name: \(query) (website: \(website))"

                let response = try await session.respond(
                    to: prompt,
                    generating: BrandIdentificationOutput.self
                )
                let output = response.content
                let cleanName = output.canonicalBrandName.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanDomain = sanitizeDomain(output.officialDomain)

                return ResolvedBrandQuery(
                    isRecognizableBrand: output.isRecognizableBrand,
                    canonicalBrandName: cleanName.isEmpty ? query : cleanName,
                    officialDomain: cleanDomain,
                    usedAppleIntelligence: true
                )
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    // MARK: - Catalog & Brandfetch Helpers

    private static func findTheSVGMatch(canonicalName: String, domain: String) -> TheSVGBrand? {
        if let direct = TheSVGCatalogService.shared.findBestMatch(title: canonicalName, website: domain) {
            return direct
        }

        let trimmed = canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let lower = trimmed.lowercased()
        let compact = lower.replacingOccurrences(of: " ", with: "")

        let candidates = TheSVGCatalogService.shared.search(query: trimmed, limit: 8)
        for brand in candidates {
            let brandTitle = brand.title.lowercased()
            let brandSlug = brand.slug.lowercased()
            if brandTitle == lower || brandSlug == lower || brandSlug == compact {
                return brand
            }
            if brand.aliases.contains(where: { $0.lowercased() == lower }) {
                return brand
            }
        }
        return nil
    }

    private static func materializeTheSVGBrand(
        _ brand: TheSVGBrand,
        usedAppleIntelligence: Bool
    ) async -> AutoBrandLogoResult? {
        let variant = brand.primaryVariant
        guard let svgString = TheSVGCatalogService.shared.loadSVGString(
            slug: brand.slug,
            variant: variant
        ) else {
            return nil
        }

        let monoColor = variant.lowercased() == "mono"
            ? (brand.normalizedHexColor ?? "#111111")
            : nil

        guard let pngData = await SVGRasterizer.shared.renderPNGData(
            svgString: svgString,
            cacheKey: "thesvg_\(brand.slug)_\(variant)",
            pixelSize: 512,
            currentColorHex: monoColor
        ) else {
            return nil
        }

        guard !Task.isCancelled else { return nil }

        guard let savedFileName = CustomIconsStore.shared.saveImageData(
            pngData,
            name: brand.title,
            brandColorHexes: brand.brandColorHexes
        ) else {
            return nil
        }

        return AutoBrandLogoResult(
            fileName: savedFileName,
            brandColorHexes: brand.brandColorHexes,
            matchedBrandName: brand.title,
            provider: .theSVG,
            domainHost: brand.domainHost,
            usedAppleIntelligence: usedAppleIntelligence
        )
    }

    private static func fetchFromBrandfetch(
        query: String,
        brandDisplayName: String,
        usedAppleIntelligence: Bool
    ) async -> AutoBrandLogoResult? {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let outcome = await BrandfetchService.searchBrands(query: query)
        guard !Task.isCancelled else { return nil }
        guard case .success(let results) = outcome, let brand = results.first else {
            return nil
        }

        let colorHexes = brand.colors
            .map(\.hex)
            .compactMap { BrandGenerationProposal.normalizeHex($0) }

        let preferredLogo = brand.logos.first(where: { $0.type.lowercased() == "icon" })
            ?? brand.logos.first(where: { $0.type.lowercased() == "symbol" })
            ?? brand.logos.first

        guard let logoSrc = preferredLogo?.formats.first(where: \.isNativelyRenderable)?.src
            ?? preferredLogo?.formats.first?.src else {
            return nil
        }

        guard let savedFileName = await BrandfetchService.downloadAndCacheLogo(
            from: logoSrc,
            brandName: brand.name.isEmpty ? brandDisplayName : brand.name,
            brandColorHexes: colorHexes
        ) else {
            return nil
        }

        guard !Task.isCancelled else { return nil }

        return AutoBrandLogoResult(
            fileName: savedFileName,
            brandColorHexes: colorHexes,
            matchedBrandName: brand.name.isEmpty ? brandDisplayName : brand.name,
            provider: .brandfetch,
            domainHost: brand.domain.isEmpty ? nil : brand.domain,
            usedAppleIntelligence: usedAppleIntelligence
        )
    }

    private static func preferredBrandfetchLookupQuery(
        rawQuery: String,
        rawWebsite: String,
        identified: ResolvedBrandQuery?
    ) -> String {
        if !rawWebsite.isEmpty {
            return rawWebsite
        }
        if let aiDomain = identified?.officialDomain, !aiDomain.isEmpty {
            return aiDomain
        }
        if let aiName = identified?.canonicalBrandName, !aiName.isEmpty {
            return aiName
        }
        return TheSVGCatalogService.stripSubscriptionNoise(from: rawQuery)
    }

    private static func sanitizeDomain(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains(".") else { return "" }
        return BrandfetchService.normalizeDomain(trimmed)
    }
}
