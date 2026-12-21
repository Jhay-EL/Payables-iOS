//
//  AppleIntelligenceEmailScannerService.swift
//  Payables
//
//  100% on-device subscription & bill extraction strictly powered by Apple Intelligence
//  (FoundationModels SystemLanguageModel + @Generable structured outputs),
//  with optional Brandfetch logo & brand color enrichment.
//

import Foundation
import Observation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Apple Intelligence Availability Status

public nonisolated enum AppleIntelligenceAvailabilityStatus: Equatable, Sendable {
    case available
    case appleIntelligenceNotEnabled
    case modelNotReady
    case deviceNotEligible
    case unavailable(String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var badgeTitle: String {
        switch self {
        case .available:
            return "Apple Intelligence Ready"
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence Off"
        case .modelNotReady:
            return "Model Preparing"
        case .deviceNotEligible:
            return "Device Not Supported"
        case .unavailable:
            return "Apple Intelligence Unavailable"
        }
    }

    public var detailedExplanation: String {
        switch self {
        case .available:
            return "On-device Apple Intelligence (FoundationModels) is ready offline. Your emails are analyzed strictly on this device."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence is turned off on this device. Enable Apple Intelligence in System Settings to scan emails privately on-device."
        case .modelNotReady:
            return "Apple Intelligence on-device models are currently downloading or preparing. Wait until setup finishes, then try scanning again."
        case .deviceNotEligible:
            return "This device does not support Apple Intelligence. AI Email Scanner strictly requires on-device Apple Intelligence and never sends emails to cloud servers."
        case .unavailable(let reason):
            return reason
        }
    }
}

public nonisolated enum EmailScannerError: LocalizedError, Sendable {
    case appleIntelligenceUnavailable(AppleIntelligenceAvailabilityStatus)
    case noEnabledAccounts
    case scanFailed(String)

    public var errorDescription: String? {
        switch self {
        case .appleIntelligenceUnavailable(let status):
            return status.detailedExplanation
        case .noEnabledAccounts:
            return "No enabled email accounts found. Add and enable an account first."
        case .scanFailed(let message):
            return message
        }
    }
}

// MARK: - Apple Intelligence @Generable Schemas

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct GeneratedEmailScanResult {
    @Guide(description: "True ONLY if this email is an actual payment receipt, invoice, renewal notice, or paid subscription confirmation. False for promotions, newsletters, shipping notices, or account alerts.")
    var isBillingEmail: Bool

    @Guide(description: "Subscriptions or bills found in this email. Leave empty if isBillingEmail is false.")
    var subscriptions: [GeneratedEmailSubscription]
}

@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct GeneratedEmailSubscription {
    @Guide(description: "Clean merchant or service name, e.g. Netflix, Spotify, iCloud+, Adobe Creative Cloud.")
    var title: String

    @Guide(description: "Short plan or tier label if mentioned, e.g. Premium, Family, 200GB, Pro. Empty string if none.")
    var planDetails: String

    @Guide(description: "Numeric charge amount as decimal string without currency symbol, e.g. 15.99.")
    var amount: String

    @Guide(description: "3-letter ISO 4217 currency code, e.g. USD, EUR, GBP, CAD, AUD, JPY, CHF, INR.")
    var currencyCode: String

    @Guide(description: "Billing frequency: exactly one of Weekly, Monthly, Quarterly, or Yearly.")
    var billingCycle: String

    @Guide(description: "Payment or renewal date in YYYY-MM-DD format.")
    var billingDateIso: String

    @Guide(description: "True if this is a recurring subscription or recurring bill; false for a one-time invoice.")
    var isRecurring: Bool

    @Guide(description: "Best matching category from the user's allowed categories list, or empty string if unsure.")
    var suggestedCategory: String

    @Guide(description: "Detected payment method or card/provider (e.g. Apple Pay, PayPal, Visa, Credit Card), or empty string if unknown.")
    var suggestedPaymentMethod: String

    @Guide(description: "Merchant root domain without https://, e.g. netflix.com or spotify.com.")
    var website: String

    @Guide(description: "Brief helpful note if relevant (e.g. trial ending, renewal notice), otherwise empty string.")
    var notes: String

    @Guide(description: "Primary brand hex color in #RRGGBB format, e.g. #E50914 for Netflix or #1DB954 for Spotify.")
    var brandColorHex: String

    @Guide(description: "Confidence score from 0.0 to 1.0 indicating how clearly this email represents a real bill or subscription.")
    var confidence: Double
}
#endif

// MARK: - Normalized Raw Extraction Input (Testable Bridge)

public nonisolated struct RawExtractedSubscription: Sendable {
    public let title: String
    public let planDetails: String
    public let amountText: String
    public let currencyText: String
    public let billingCycleText: String
    public let billingDateIso: String
    public let isRecurring: Bool
    public let suggestedCategory: String
    public let suggestedPaymentMethod: String
    public let website: String
    public let notes: String
    public let brandColorHex: String
    public let confidence: Double

    public init(
        title: String,
        planDetails: String = "",
        amountText: String,
        currencyText: String = "",
        billingCycleText: String = "Monthly",
        billingDateIso: String = "",
        isRecurring: Bool = true,
        suggestedCategory: String = "",
        suggestedPaymentMethod: String = "",
        website: String = "",
        notes: String = "",
        brandColorHex: String = "",
        confidence: Double = 0.85
    ) {
        self.title = title
        self.planDetails = planDetails
        self.amountText = amountText
        self.currencyText = currencyText
        self.billingCycleText = billingCycleText
        self.billingDateIso = billingDateIso
        self.isRecurring = isRecurring
        self.suggestedCategory = suggestedCategory
        self.suggestedPaymentMethod = suggestedPaymentMethod
        self.website = website
        self.notes = notes
        self.brandColorHex = brandColorHex
        self.confidence = confidence
    }
}

// MARK: - Apple Intelligence Email Scanner Service

@Observable
@MainActor
public final class AppleIntelligenceEmailScannerService {
    public static let shared = AppleIntelligenceEmailScannerService()

    public static let maxPromptSnippetCharacters = 900
    public static let defaultMaxLLMInferencesPerScan = 50
    public static let lowPowerMaxLLMInferencesPerScan = 25
    private static let nonBillingCacheKey = "payables_ai_scanned_non_billing_ids_v1"
    private static let nonBillingCacheTTL: TimeInterval = 30 * 24 * 3600
    private static let maxNonBillingCacheEntries = 500
    private static let maxConcurrentBrandfetchRequests = 4

    private init() {}

    /// Clears the persisted non-billing message ID cache so all messages are re-analyzed on next scan.
    public func clearScannedCache(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Self.nonBillingCacheKey)
    }

    static func loadNonBillingCache(
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> [String: TimeInterval] {
        guard let data = defaults.data(forKey: nonBillingCacheKey),
              let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else {
            return [:]
        }
        let cutoff = now.timeIntervalSince1970 - nonBillingCacheTTL
        return decoded.filter { $0.value >= cutoff }
    }

    static func saveNonBillingCache(
        _ cache: [String: TimeInterval],
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) {
        let cutoff = now.timeIntervalSince1970 - nonBillingCacheTTL
        var pruned = cache.filter { $0.value >= cutoff }
        if pruned.count > maxNonBillingCacheEntries {
            let newest = pruned.sorted { $0.value > $1.value }.prefix(maxNonBillingCacheEntries)
            pruned = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(pruned) {
            defaults.set(data, forKey: nonBillingCacheKey)
        }
    }

    /// Selects and prioritizes emails for on-device LLM inference: skips previously confirmed
    /// non-billing message IDs, ranks highest-signal receipts first, and applies a battery-safe cap.
    public static func selectCandidatesForInference(
        emails: [FilteredEmailMessage],
        nonBillingCache: [String: TimeInterval],
        maxInferences: Int
    ) -> [FilteredEmailMessage] {
        let unseen = emails.filter { nonBillingCache[$0.messageId] == nil }
        guard unseen.count > maxInferences else { return unseen }
        let scored = unseen.enumerated().map { (idx, email) in
            (email: email, score: EmailPreFilter.billingSignalScore(for: email), originalIndex: idx)
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.originalIndex < rhs.originalIndex
            }
            .prefix(maxInferences)
            .map(\.email)
    }

    /// Inspects live on-device Apple Intelligence (`SystemLanguageModel.default`) availability.
    public var availabilityStatus: AppleIntelligenceAvailabilityStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled:
                    return .appleIntelligenceNotEnabled
                case .modelNotReady:
                    return .modelNotReady
                case .deviceNotEligible:
                    return .deviceNotEligible
                @unknown default:
                    return .unavailable("Apple Intelligence is currently unavailable on this device.")
                }
            @unknown default:
                return .unavailable("Apple Intelligence is currently unavailable on this device.")
            }
        }
        #endif
        return .deviceNotEligible
    }

    public var isAppleIntelligenceReady: Bool {
        availabilityStatus.isAvailable
    }

    // MARK: - Strictly On-Device Extraction

    /// Analyzes pre-filtered, PII-redacted emails strictly on-device via Apple Intelligence (`FoundationModels`).
    /// Throws `EmailScannerError.appleIntelligenceUnavailable` if Apple Intelligence is not `.available`.
    public func extractSubscriptions(
        emails: [FilteredEmailMessage],
        existingCategoryNames: [String],
        existingPaymentMethods: [String],
        defaultCurrency: String,
        onEmailProgress: @escaping @MainActor (Int, Int) -> Void = { _, _ in }
    ) async throws -> [DetectedSubscription] {
        let status = availabilityStatus
        guard status.isAvailable else {
            throw EmailScannerError.appleIntelligenceUnavailable(status)
        }
        guard !emails.isEmpty else { return [] }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let allowedCategories = existingCategoryNames.isEmpty
                ? "Subscriptions, Entertainment, Utilities, Cloud & Tech"
                : existingCategoryNames.joined(separator: ", ")
            let knownMethods = existingPaymentMethods.isEmpty
                ? "Apple Pay, PayPal, Credit Card, Debit Card, Bank Transfer"
                : Array(existingPaymentMethods.prefix(12)).joined(separator: ", ")

            let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            let inferenceLimit = isLowPower
                ? Self.lowPowerMaxLLMInferencesPerScan
                : Self.defaultMaxLLMInferencesPerScan

            var nonBillingCache = Self.loadNonBillingCache()
            var nonBillingCacheDirty = false
            let prioritizedEmails = Self.selectCandidatesForInference(
                emails: emails,
                nonBillingCache: nonBillingCache,
                maxInferences: inferenceLimit
            )
            guard !prioritizedEmails.isEmpty else { return [] }

            var collected: [DetectedSubscription] = []
            let scanTimestamp = Date().timeIntervalSince1970

            defer {
                if nonBillingCacheDirty {
                    Self.saveNonBillingCache(nonBillingCache)
                }
            }

            for (index, email) in prioritizedEmails.enumerated() {
                try Task.checkCancellation()

                // Thermal protection: stop cleanly on critical thermal pressure and pace gently on serious heat
                let thermalState = ProcessInfo.processInfo.thermalState
                if thermalState == .critical {
                    break
                } else if thermalState == .serious && index > 0 {
                    try? await Task.sleep(for: .milliseconds(250))
                    try Task.checkCancellation()
                }

                onEmailProgress(index + 1, prioritizedEmails.count)

                let prompt = Self.buildSingleEmailPrompt(
                    email: email,
                    allowedCategories: allowedCategories,
                    knownMethods: knownMethods,
                    defaultCurrency: defaultCurrency
                )

                do {
                    // Use a fresh session per email to prevent context bloat and cross-email leakage.
                    let session = LanguageModelSession(
                        instructions: """
                        You are a privacy-first on-device financial receipt parser inside a subscription tracker app.
                        Extract real paid subscriptions, recurring bills, or invoices accurately.
                        Ignore promotions, newsletters, password resets, shipping alerts, and unpaid quotes.
                        """
                    )
                    let response = try await session.respond(to: prompt, generating: GeneratedEmailScanResult.self)
                    let result = response.content

                    guard result.isBillingEmail else {
                        nonBillingCache[email.messageId] = scanTimestamp
                        nonBillingCacheDirty = true
                        continue
                    }

                    var extractedAnyForEmail = false
                    for rawItem in result.subscriptions {
                        let bridge = RawExtractedSubscription(
                            title: rawItem.title,
                            planDetails: rawItem.planDetails,
                            amountText: rawItem.amount,
                            currencyText: rawItem.currencyCode,
                            billingCycleText: rawItem.billingCycle,
                            billingDateIso: rawItem.billingDateIso,
                            isRecurring: rawItem.isRecurring,
                            suggestedCategory: rawItem.suggestedCategory,
                            suggestedPaymentMethod: rawItem.suggestedPaymentMethod,
                            website: rawItem.website,
                            notes: rawItem.notes,
                            brandColorHex: rawItem.brandColorHex,
                            confidence: rawItem.confidence
                        )
                        if let normalized = Self.normalizeDetectedSubscription(
                            bridge,
                            sourceEmail: email,
                            existingCategoryNames: existingCategoryNames,
                            existingPaymentMethods: existingPaymentMethods,
                            defaultCurrency: defaultCurrency
                        ) {
                            collected.append(normalized)
                            extractedAnyForEmail = true
                        }
                    }

                    if !extractedAnyForEmail {
                        nonBillingCache[email.messageId] = scanTimestamp
                        nonBillingCacheDirty = true
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Skip malformed or safety-refused individual email without aborting the batch
                    continue
                }
            }

            return collected
        }
        #endif

        throw EmailScannerError.appleIntelligenceUnavailable(.deviceNotEligible)
    }

    // MARK: - Brand Logo & Color Enrichment (theSVG Offline First -> Brandfetch Fallback)

    /// Enriches reviewed items with official brand logos & colors:
    /// 1. Searches the bundled offline theSVG catalog first (zero API key, instant, offline).
    /// 2. Falls back to Brandfetch Brand API for unmatched brands when a Brandfetch key is configured.
    public func enrichWithBrandAssets(
        items: [ReviewedSubscriptionItem],
        onProgress: @escaping @MainActor (Int, Int) -> Void = { _, _ in }
    ) async -> [ReviewedSubscriptionItem] {
        guard !items.isEmpty else {
            return items
        }

        // Release offscreen WKWebView helper processes immediately once enrichment finishes
        defer { SVGRasterizer.shared.releaseIdleRenderers() }

        let brandfetchEnabled = BrandfetchKeyStore.isConfigured
        var enriched = items
        var completedCount = 0

        struct OfflineAssetResult {
            let fileName: String
            let host: String?
            let hex: String?
        }

        var offlineSlugCache: [String: OfflineAssetResult] = [:]
        var unmatchedForBrandfetch: [(index: Int, query: String, title: String)] = []

        // Phase 1: Offline theSVG Brand Catalog (O(1) lookup + per-slug deduplication)
        for idx in enriched.indices {
            if Task.isCancelled { break }
            let item = enriched[idx]
            var didMatchOffline = false

            if let svgBrand = TheSVGCatalogService.shared.findBestMatch(
                title: item.detected.title,
                website: item.detected.website
            ) {
                let variant = svgBrand.primaryVariant
                let slugKey = "\(svgBrand.slug)/\(variant)"

                if let cached = offlineSlugCache[slugKey] {
                    var updated = item
                    updated.detected.customIconFileName = cached.fileName
                    if let host = cached.host, updated.detected.website.isEmpty {
                        updated.detected.website = host
                    }
                    if let hex = cached.hex {
                        updated.detected.brandColorHex = hex
                        updated.detected.brandColorsCSV = hex
                    }
                    enriched[idx] = updated
                    didMatchOffline = true
                } else if let svgString = TheSVGCatalogService.shared.loadSVGString(
                    slug: svgBrand.slug,
                    variant: variant
                ) {
                    let monoColor = variant.lowercased() == "mono"
                        ? (svgBrand.normalizedHexColor ?? "#111111")
                        : nil
                    if let pngData = await SVGRasterizer.shared.renderPNGData(
                        svgString: svgString,
                        cacheKey: "thesvg_\(svgBrand.slug)_\(variant)",
                        pixelSize: 512,
                        currentColorHex: monoColor
                    ),
                       let savedFileName = CustomIconsStore.shared.saveImageData(
                           pngData,
                           name: svgBrand.title,
                           brandColorHexes: svgBrand.brandColorHexes
                       ) {
                        let validHex = svgBrand.normalizedHexColor.flatMap { Self.isValidHexColor($0) ? $0 : nil }
                        offlineSlugCache[slugKey] = OfflineAssetResult(
                            fileName: savedFileName,
                            host: svgBrand.domainHost,
                            hex: validHex
                        )

                        var updated = item
                        updated.detected.customIconFileName = savedFileName
                        if let host = svgBrand.domainHost, updated.detected.website.isEmpty {
                            updated.detected.website = host
                        }
                        if let hex = validHex {
                            updated.detected.brandColorHex = hex
                            updated.detected.brandColorsCSV = hex
                        }
                        enriched[idx] = updated
                        didMatchOffline = true
                    }
                }
            }

            if didMatchOffline || !brandfetchEnabled {
                completedCount += 1
                onProgress(completedCount, enriched.count)
            } else {
                let query = item.detected.website.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? item.detected.title
                    : item.detected.website
                unmatchedForBrandfetch.append((idx, query, item.detected.title))
            }
        }

        // Phase 2: Bounded concurrent Brandfetch fallback (deduplicated by query, max 4 in flight)
        if brandfetchEnabled && !unmatchedForBrandfetch.isEmpty && !Task.isCancelled {
            struct BrandfetchResolvedAsset: Sendable {
                let domain: String
                let colorHexes: [String]
                let primaryHex: String?
                let savedFileName: String?
            }

            // Deduplicate unique normalized queries so repeated merchants hit Brandfetch only once
            var uniqueQueries: [(key: String, query: String, title: String)] = []
            var seenQueryKeys = Set<String>()
            for entry in unmatchedForBrandfetch {
                let key = entry.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if seenQueryKeys.insert(key).inserted {
                    uniqueQueries.append((key, entry.query, entry.title))
                }
            }

            var resolvedByQueryKey: [String: BrandfetchResolvedAsset] = [:]

            for batchStart in stride(from: 0, to: uniqueQueries.count, by: Self.maxConcurrentBrandfetchRequests) {
                if Task.isCancelled { break }
                let batchEnd = min(batchStart + Self.maxConcurrentBrandfetchRequests, uniqueQueries.count)
                let batch = Array(uniqueQueries[batchStart..<batchEnd])

                let batchResults = await withTaskGroup(of: (String, BrandfetchResolvedAsset?).self) { group in
                    for spec in batch {
                        group.addTask {
                            let outcome = await BrandfetchService.searchBrands(query: spec.query)
                            guard case .success(let results) = outcome, let brand = results.first else {
                                return (spec.key, nil)
                            }
                            let colorHexes = brand.colors
                                .map(\.hex)
                                .filter { Self.isValidHexColor($0) }
                            var primaryHex: String? = nil
                            if let accent = brand.colors.first(where: { $0.type.lowercased() == "accent" || $0.type.lowercased() == "vibrant" })?.hex,
                               Self.isValidHexColor(accent) {
                                primaryHex = accent
                            } else if let firstHex = colorHexes.first {
                                primaryHex = firstHex
                            }

                            let preferredLogo = brand.logos.first(where: { $0.type.lowercased() == "icon" })
                                ?? brand.logos.first(where: { $0.type.lowercased() == "symbol" })
                                ?? brand.logos.first
                            var savedFileName: String? = nil
                            if let logoSrc = preferredLogo?.formats.first(where: \.isNativelyRenderable)?.src
                                ?? preferredLogo?.formats.first?.src {
                                savedFileName = await BrandfetchService.downloadAndCacheLogo(
                                    from: logoSrc,
                                    brandName: spec.title,
                                    brandColorHexes: colorHexes
                                )
                            }

                            return (
                                spec.key,
                                BrandfetchResolvedAsset(
                                    domain: brand.domain,
                                    colorHexes: colorHexes,
                                    primaryHex: primaryHex,
                                    savedFileName: savedFileName
                                )
                            )
                        }
                    }

                    var collected: [(String, BrandfetchResolvedAsset?)] = []
                    for await pair in group {
                        collected.append(pair)
                    }
                    return collected
                }

                for (key, asset) in batchResults {
                    if let asset {
                        resolvedByQueryKey[key] = asset
                    }
                }
            }

            for entry in unmatchedForBrandfetch {
                let key = entry.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let asset = resolvedByQueryKey[key] {
                    var updated = enriched[entry.index]
                    if !asset.domain.isEmpty, updated.detected.website.isEmpty {
                        updated.detected.website = asset.domain
                    }
                    if !asset.colorHexes.isEmpty {
                        updated.detected.brandColorsCSV = asset.colorHexes.joined(separator: ",")
                    }
                    if let primaryHex = asset.primaryHex {
                        updated.detected.brandColorHex = primaryHex
                    }
                    if let savedFileName = asset.savedFileName {
                        updated.detected.customIconFileName = savedFileName
                    }
                    enriched[entry.index] = updated
                }
                completedCount += 1
                onProgress(completedCount, enriched.count)
            }
        }

        return enriched
    }

    // MARK: - Pure Testable Helpers

    public nonisolated static func buildSingleEmailPrompt(
        email: FilteredEmailMessage,
        allowedCategories: String,
        knownMethods: String,
        defaultCurrency: String
    ) -> String {
        let compactSnippet = String(email.bodySnippet.prefix(maxPromptSnippetCharacters))
        return """
        Analyze this redacted email and extract any paid subscription, recurring bill, or invoice.
        Default currency if unspecified: \(defaultCurrency)
        Allowed categories: [\(allowedCategories)]
        Known payment methods: [\(knownMethods)]
        Billing cycle options: Weekly, Monthly, Quarterly, Yearly.

        From: \(email.sender)
        Date: \(email.dateIso)
        Subject: \(email.subject)
        Body:
        \(compactSnippet)
        """
    }

    public nonisolated static func normalizeDetectedSubscription(
        _ raw: RawExtractedSubscription,
        sourceEmail: FilteredEmailMessage,
        existingCategoryNames: [String],
        existingPaymentMethods: [String],
        defaultCurrency: String
    ) -> DetectedSubscription? {
        let cleanedTitle = raw.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanedTitle.count >= 2 else { return nil }

        guard let amount = parsePositiveDecimal(raw.amountText), amount > 0 else {
            return nil
        }

        let currency = normalizeCurrencyCode(raw.currencyText, fallback: defaultCurrency)
        let cycle = normalizeBillingCycle(raw.billingCycleText)
        let dateIso = DetectedSubscription.parseISODate(raw.billingDateIso) != nil
            ? String(raw.billingDateIso.prefix(10))
            : sourceEmail.dateIso

        let matchedCategory = matchCaseInsensitive(raw.suggestedCategory, in: existingCategoryNames) ?? ""
        let cleanedMethod = raw.suggestedPaymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchedMethod: String
        if cleanedMethod.isEmpty || cleanedMethod.caseInsensitiveCompare("Not set") == .orderedSame {
            matchedMethod = ""
        } else {
            matchedMethod = matchCaseInsensitive(cleanedMethod, in: existingPaymentMethods) ?? cleanedMethod
        }

        let normalizedWebsite = SubscriptionDeduplicator.normalizeDomain(raw.website)
        let validColor = isValidHexColor(raw.brandColorHex) ? raw.brandColorHex.uppercased() : "#007AFF"
        let clampedConfidence = min(max(raw.confidence, 0.0), 1.0)

        return DetectedSubscription(
            title: cleanedTitle,
            planDetails: raw.planDetails.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            currencyCode: currency,
            billingCycle: cycle,
            billingDateIso: dateIso,
            endDateIso: nil,
            isRecurring: raw.isRecurring,
            suggestedCategory: matchedCategory,
            suggestedPaymentMethod: matchedMethod,
            website: normalizedWebsite,
            notes: raw.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            brandColorHex: validColor,
            iconName: suggestedSymbol(forCategory: matchedCategory),
            confidence: clampedConfidence,
            sourceSubject: sourceEmail.subject,
            sourceSender: sourceEmail.sender,
            sourceDate: sourceEmail.dateIso,
            receiptCount: 1
        )
    }

    public nonisolated static func parsePositiveDecimal(_ raw: String) -> Decimal? {
        let filtered = raw.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard !filtered.isEmpty else { return nil }

        let normalized: String
        if filtered.contains(",") && filtered.contains(".") {
            // Decide which is decimal separator based on last occurrence
            if let lastComma = filtered.lastIndex(of: ","), let lastDot = filtered.lastIndex(of: ".") {
                if lastComma > lastDot {
                    normalized = filtered.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                } else {
                    normalized = filtered.replacingOccurrences(of: ",", with: "")
                }
            } else {
                normalized = filtered
            }
        } else if filtered.contains(",") {
            let parts = filtered.split(separator: ",")
            if parts.count == 2 && parts[1].count <= 2 {
                normalized = filtered.replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = filtered.replacingOccurrences(of: ",", with: "")
            }
        } else {
            normalized = filtered
        }

        guard let value = Decimal(string: normalized), value > 0 else { return nil }
        return value
    }

    public nonisolated static func normalizeCurrencyCode(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "$", "US$": return "USD"
        case "€": return "EUR"
        case "£": return "GBP"
        case "¥": return "JPY"
        case "₹": return "INR"
        case "₱": return "PHP"
        default: break
        }
        let upper = trimmed.uppercased()
        if upper.count == 3 && upper.allSatisfy(\.isLetter) {
            return upper
        }
        return fallback.uppercased()
    }

    public nonisolated static func normalizeBillingCycle(_ raw: String) -> BillingCycle {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("week") { return .weekly }
        if lower.contains("quarter") || lower.contains("3 month") { return .quarterly }
        if lower.contains("year") || lower.contains("annual") { return .yearly }
        return .monthly
    }

    public nonisolated static func isValidHexColor(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 7, trimmed.hasPrefix("#") else { return false }
        let hexChars = CharacterSet(charactersIn: "0123456789ABCDEFabcdef")
        return trimmed.dropFirst().unicodeScalars.allSatisfy { hexChars.contains($0) }
    }

    private nonisolated static func matchCaseInsensitive(_ value: String, in list: [String]) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return list.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    private nonisolated static func suggestedSymbol(forCategory category: String) -> String {
        let lower = category.lowercased()
        if lower.contains("entertain") || lower.contains("stream") || lower.contains("video") { return "film.fill" }
        if lower.contains("music") || lower.contains("audio") { return "music.note" }
        if lower.contains("cloud") || lower.contains("tech") || lower.contains("software") { return "cloud.fill" }
        if lower.contains("utilit") || lower.contains("electric") || lower.contains("internet") { return "bolt.fill" }
        if lower.contains("hous") || lower.contains("rent") { return "house.fill" }
        if lower.contains("health") || lower.contains("fit") || lower.contains("gym") { return "heart.fill" }
        if lower.contains("food") || lower.contains("drink") { return "fork.knife" }
        if lower.contains("game") { return "gamecontroller.fill" }
        if lower.contains("news") || lower.contains("media") { return "newspaper.fill" }
        return "creditcard.fill"
    }
}
