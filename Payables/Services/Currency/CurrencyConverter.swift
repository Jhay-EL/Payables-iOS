//
//  CurrencyConverter.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import Observation

/// Provides currency conversion, local cross-rate re-basing, and exchange rate formatting
/// mirroring Android Payables' `Payable.resolveCurrencyConversion` and `CurrencyExchangeRepository`.
public struct CurrencyConverter {
    /// Result of converting an amount from `source` currency to `target` (main) currency.
    public struct CurrencyConversion: Equatable, Sendable {
        /// Converted value in the target (main) currency.
        public let convertedPrice: Double
        /// Units of target (main) currency per 1 unit of source currency.
        public let displayRate: Double

        public init(convertedPrice: Double, displayRate: Double) {
            self.convertedPrice = convertedPrice
            self.displayRate = displayRate
        }
    }

    /// Baseline offline reference rates relative to 1.0 USD (used only when live cached rates lack the pair).
    public static let standardRatesToUSD: [String: Decimal] = [
        "USD": 1.0,
        "EUR": 1.08,   // 1 EUR = 1.08 USD
        "GBP": 1.28,   // 1 GBP = 1.28 USD
        "CAD": 0.74,   // 1 CAD = 0.74 USD
        "AUD": 0.66,   // 1 AUD = 0.66 USD
        "JPY": 0.0067, // 1 JPY = 0.0067 USD
        "CHF": 1.13,   // 1 CHF = 1.13 USD
        "INR": 0.012   // 1 INR = 0.012 USD
    ]

    /// Converts an amount from one currency to another using live `rateTable` when supplied,
    /// falling back to `standardRatesToUSD`, or returning `amount` only when no rate is known.
    public static func convert(
        amount: Decimal,
        from source: String,
        to target: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal {
        let normalizedSource = source.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalizedSource != normalizedTarget else { return amount }

        if let table = rateTable {
            let numeric = NSDecimalNumber(decimal: amount).doubleValue
            if let live = resolveConversion(
                amount: numeric,
                from: normalizedSource,
                to: normalizedTarget,
                rateTable: table
            ) {
                return Decimal(live.convertedPrice)
            }
        }

        guard let sourceRateToUSD = standardRatesToUSD[normalizedSource],
              let targetRateToUSD = standardRatesToUSD[normalizedTarget],
              targetRateToUSD > 0 else {
            return amount
        }

        // Convert source amount -> USD amount -> target currency amount
        let amountInUSD = amount * sourceRateToUSD
        return amountInUSD / targetRateToUSD
    }

    /// Converts `amount` from `source` to `target` using `rateTable` (direct, cross-rate, or inverse),
    /// matching Android's `Payable.resolveCurrencyConversion`. Returns `nil` when `source == target`
    /// or when the table does not contain sufficient rates for the pair.
    public nonisolated static func resolveConversion(
        amount: Double,
        from sourceCurrency: String,
        to mainCurrency: String,
        rateTable: CachedExchangeRateTable?
    ) -> CurrencyConversion? {
        guard let rateTable else { return nil }
        let normalizedFrom = sourceCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedMain = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedFrom.isEmpty, !normalizedMain.isEmpty, normalizedFrom != normalizedMain else {
            return nil
        }

        let base = rateTable.baseCurrency.uppercased()
        let rates = rateTable.rates

        if let fromRate = rates[normalizedFrom], fromRate.isFinite, fromRate > 0 {
            if base == normalizedMain {
                return CurrencyConversion(
                    convertedPrice: amount / fromRate,
                    displayRate: 1.0 / fromRate
                )
            }
            if let toRate = rates[normalizedMain], toRate.isFinite, toRate > 0 {
                let displayRate = toRate / fromRate
                return CurrencyConversion(
                    convertedPrice: amount * displayRate,
                    displayRate: displayRate
                )
            }
        }

        if base == normalizedFrom, let toRate = rates[normalizedMain], toRate.isFinite, toRate > 0 {
            return CurrencyConversion(
                convertedPrice: amount * toRate,
                displayRate: toRate
            )
        }

        return nil
    }

    /// Re-bases a cached exchange rate table from its existing base currency to `newBaseCurrency`
    /// using cross-rate division (`rate(X per newBase) = rate(X per oldBase) / rate(newBase per oldBase)`),
    /// preserving the original `lastUpdatedAt` timestamp and `source` with 0 API calls.
    public nonisolated static func rebaseRatesLocally(
        _ existing: CachedExchangeRateTable,
        to newBaseCurrency: String
    ) -> CachedExchangeRateTable? {
        guard !existing.rates.isEmpty else { return nil }
        let targetBase = newBaseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !targetBase.isEmpty else { return nil }
        guard let pivot = existing.rates[targetBase], pivot.isFinite, pivot > 0 else {
            return nil
        }

        let oldBase = existing.baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var rebased: [String: Double] = [:]
        rebased.reserveCapacity(existing.rates.count + 1)

        for (rawCode, rate) in existing.rates {
            let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard rate.isFinite, rate > 0 else { continue }
            rebased[code] = (code == targetBase) ? 1.0 : (rate / pivot)
        }
        rebased[targetBase] = 1.0
        if !oldBase.isEmpty && rebased[oldBase] == nil {
            rebased[oldBase] = 1.0 / pivot
        }

        return CachedExchangeRateTable(
            baseCurrency: targetBase,
            rates: rebased,
            lastUpdatedAt: existing.lastUpdatedAt,
            source: existing.source
        )
    }

    /// Returns whether conversion between `source` and `target` is possible using live rates or standard fallback rates.
    public static func canConvert(
        from source: String,
        to target: String,
        liveRatesPerUSD: [String: Double]? = nil,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Bool {
        if let rateTable {
            return convertIfAvailable(amount: 1.0, from: source, to: target, rateTable: rateTable) != nil
        }
        return convertIfAvailable(amount: 1.0, from: source, to: target, liveRatesPerUSD: liveRatesPerUSD) != nil
    }

    /// Converts `amount` from `source` to `target` using `rateTable` when available, falling back
    /// to `standardRatesToUSD` only for the 8 offline reference currencies. Returns `nil` when unavailable.
    public nonisolated static func convertIfAvailable(
        amount: Double,
        from source: String,
        to target: String,
        rateTable: CachedExchangeRateTable?
    ) -> Double? {
        let normalizedSource = source.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedSource.isEmpty, !normalizedTarget.isEmpty else { return nil }
        if normalizedSource == normalizedTarget {
            return amount
        }

        if let live = resolveConversion(
            amount: amount,
            from: normalizedSource,
            to: normalizedTarget,
            rateTable: rateTable
        ) {
            return live.convertedPrice
        }

        if let sourceRateToUSD = standardRatesToUSD[normalizedSource],
           let targetRateToUSD = standardRatesToUSD[normalizedTarget],
           targetRateToUSD > 0 {
            let sourceDouble = NSDecimalNumber(decimal: sourceRateToUSD).doubleValue
            let targetDouble = NSDecimalNumber(decimal: targetRateToUSD).doubleValue
            guard sourceDouble > 0, targetDouble > 0 else { return nil }
            return (amount * sourceDouble) / targetDouble
        }

        return nil
    }

    /// Decimal convenience wrapper returning `nil` when no conversion rate is available.
    public nonisolated static func convertDecimalIfAvailable(
        amount: Decimal,
        from source: String,
        to target: String,
        rateTable: CachedExchangeRateTable?
    ) -> Decimal? {
        let normalizedSource = source.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedSource.isEmpty, !normalizedTarget.isEmpty else { return nil }
        if normalizedSource == normalizedTarget {
            return amount
        }

        if let live = resolveConversion(
            amount: NSDecimalNumber(decimal: amount).doubleValue,
            from: normalizedSource,
            to: normalizedTarget,
            rateTable: rateTable
        ) {
            return Decimal(live.convertedPrice)
        }

        if let sourceRateToUSD = standardRatesToUSD[normalizedSource],
           let targetRateToUSD = standardRatesToUSD[normalizedTarget],
           targetRateToUSD > 0 {
            return (amount * sourceRateToUSD) / targetRateToUSD
        }

        return nil
    }

    /// Converts `amount` from `source` to `target` using `liveRatesPerUSD` (units of currency per 1 USD)
    /// when available, falling back to `standardRatesToUSD`. Returns `nil` when either currency has no rate.
    public static func convertIfAvailable(
        amount: Double,
        from source: String,
        to target: String,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Double? {
        let normalizedSource = source.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedSource.isEmpty, !normalizedTarget.isEmpty else { return nil }
        if normalizedSource == normalizedTarget {
            return amount
        }

        if let liveRates = liveRatesPerUSD,
           let sourceRate = liveRates[normalizedSource],
           let targetRate = liveRates[normalizedTarget],
           sourceRate > 0,
           targetRate > 0 {
            return (amount / sourceRate) * targetRate
        }

        if let sourceRateToUSD = standardRatesToUSD[normalizedSource],
           let targetRateToUSD = standardRatesToUSD[normalizedTarget],
           targetRateToUSD > 0 {
            let sourceDouble = NSDecimalNumber(decimal: sourceRateToUSD).doubleValue
            let targetDouble = NSDecimalNumber(decimal: targetRateToUSD).doubleValue
            guard sourceDouble > 0, targetDouble > 0 else { return nil }
            return (amount * sourceDouble) / targetDouble
        }

        return nil
    }

    private nonisolated final class ExchangeRateFormatterCache: @unchecked Sendable {
        static let shared = ExchangeRateFormatterCache()
        private let lock = NSLock()
        private var formatters: [String: NumberFormatter] = [:]

        func format(_ value: Double, maxFractionDigits: Int, locale: Locale) -> String {
            let key = "\(locale.identifier)_\(maxFractionDigits)"
            lock.lock()
            let formatter: NumberFormatter
            if let cached = formatters[key] {
                formatter = cached
            } else {
                let created = NumberFormatter()
                created.locale = locale
                created.numberStyle = .decimal
                created.minimumFractionDigits = 2
                created.maximumFractionDigits = maxFractionDigits
                if formatters.count >= 16 {
                    formatters.removeAll(keepingCapacity: true)
                }
                formatters[key] = created
                formatter = created
            }
            let text = formatter.string(from: NSNumber(value: value))
            lock.unlock()
            return text ?? String(format: maxFractionDigits == 4 ? "%.4f" : "%.2f", value)
        }
    }

    /// Formats an exchange rate matching Android's `ViewPayableScreen`: `1 <MAIN> = <X> <FROM>`.
    public static func formatExchangeRate(
        payableCurrency: String,
        mainCurrency: String,
        displayRate: Double,
        locale: Locale = .current
    ) -> String? {
        guard displayRate.isFinite, displayRate > 0 else { return nil }
        let invertedRate = 1.0 / displayRate
        guard invertedRate.isFinite, invertedRate > 0 else { return nil }

        let maxDigits = invertedRate < 0.1 ? 4 : 2
        let formattedNumber = ExchangeRateFormatterCache.shared.format(
            invertedRate,
            maxFractionDigits: maxDigits,
            locale: locale
        )
        return "1 \(mainCurrency.uppercased()) = \(formattedNumber) \(payableCurrency.uppercased())"
    }

    /// Formats an amount in a given currency code.
    public static func format(amount: Decimal, currencyCode: String) -> String {
        amount.formatted(.currency(code: currencyCode))
    }

    /// Formats a `Double` amount in a given currency code with optional fraction digits.
    public static func format(double: Double, currencyCode: String, showDecimals: Bool = true) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: currencyCode)
            .precision(.fractionLength(showDecimals ? 2 : 0))
        return double.formatted(style)
    }
}

/// Manages live FX rates with 48-hour caching, Frankfurter (`lineofflight/frankfurter` v2/v1) +
/// FreecurrencyAPI fallback, zero-API-call local cross-rate re-basing, foreign-currency
/// demand gating, single-flight coalescing, and error/rate-limit cooldown backoff.
@Observable
@MainActor
public final class CurrencyExchangeService {
    public static let shared = CurrencyExchangeService()

    public static let rateTableStorageKey = "payables_cached_rate_table_v2"
    public static let usageStatsStorageKey = "payables_freecurrency_usage_v1"
    private static let legacyRatesStorageKey = "payables_live_fx_rates_usd_v1"
    private static let legacyUpdatedAtStorageKey = "payables_live_fx_updated_at_v1"

    public static let errorCooldown: TimeInterval = 15 * 60            // 15 minutes
    public static let rateLimitCooldown: TimeInterval = 6 * 60 * 60    // 6 hours
    public static let manualRefreshThrottle: TimeInterval = 5 * 60     // 5 minutes

    public private(set) var rateTable: CachedExchangeRateTable?
    public private(set) var isRefreshing: Bool = false
    public private(set) var lastErrorMessage: String?
    public private(set) var lastRefreshWasThrottled: Bool = false
    public private(set) var usageStats: FreecurrencyUsageStats = FreecurrencyUsageStats()

    /// Derived USD-base map for compatibility with widgets and `SpendingInsightsCalculator`.
    public var ratesPerUSD: [String: Double] {
        rateTable?.ratesPerUSD() ?? [:]
    }

    public var lastUpdated: Date? {
        rateTable?.lastUpdatedAt
    }

    public var lastSource: CurrencyRateSource? {
        rateTable?.source
    }

    public var cachedBaseCurrency: String? {
        rateTable?.baseCurrency
    }

    public var quotaSnapshot: FreecurrencyQuotaSnapshot? {
        usageStats.remoteQuota
    }

    private let apiClient: FreecurrencyApiClient
    private let defaults: UserDefaults
    private let customApiKeyProvider: @Sendable () -> String
    private let preferredProvider: @Sendable () -> CurrencyExchangeProvider
    private let fallbackEnabled: Bool
    private let clock: @Sendable () -> Date

    private var nextAllowedAutoFetchAt: Date = .distantPast
    private var blockedApiKey: String?
    private var freecurrencyCooldownUntil: Date = .distantPast
    private var activeRefreshTask: Task<CurrencyFetchResult?, Never>?

    private init() {
        self.apiClient = FreecurrencyApiClient()
        self.defaults = .standard
        self.customApiKeyProvider = { FreecurrencyKeyStore.loadCustomApiKey() }
        self.preferredProvider = { CurrencyExchangeProvider.current() }
        self.fallbackEnabled = true
        self.clock = { Date() }
        loadFromStorage()
    }

    /// Injectable initializer for unit tests.
    init(
        apiClient: FreecurrencyApiClient,
        defaults: UserDefaults,
        customApiKeyProvider: @escaping @Sendable () -> String,
        preferredProvider: @escaping @Sendable () -> CurrencyExchangeProvider = { .frankfurter },
        fallbackEnabled: Bool = true,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.apiClient = apiClient
        self.defaults = defaults
        self.customApiKeyProvider = customApiKeyProvider
        self.preferredProvider = preferredProvider
        self.fallbackEnabled = fallbackEnabled
        self.clock = clock
        loadFromStorage()
    }

    /// Reads the latest cached rate table from `UserDefaults` on any actor/thread (for background summaries).
    public nonisolated static func loadCachedRateTable(
        from defaults: UserDefaults = .standard
    ) -> CachedExchangeRateTable? {
        if let data = defaults.data(forKey: rateTableStorageKey),
           let decoded = try? JSONDecoder().decode(CachedExchangeRateTable.self, from: data) {
            return decoded
        }
        return loadLegacyRateTable(from: defaults)
    }

    private nonisolated static func loadLegacyRateTable(
        from defaults: UserDefaults
    ) -> CachedExchangeRateTable? {
        guard let data = defaults.data(forKey: legacyRatesStorageKey),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data),
              !decoded.isEmpty else {
            return nil
        }
        let timestamp = defaults.double(forKey: legacyUpdatedAtStorageKey)
        let date = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : Date(timeIntervalSince1970: 0)
        return CachedExchangeRateTable(
            baseCurrency: "USD",
            rates: decoded,
            lastUpdatedAt: date,
            source: .frankfurter
        )
    }

    private func loadFromStorage() {
        if let data = defaults.data(forKey: Self.rateTableStorageKey),
           let decoded = try? JSONDecoder().decode(CachedExchangeRateTable.self, from: data) {
            rateTable = decoded
        } else if let migrated = Self.loadLegacyRateTable(from: defaults) {
            rateTable = migrated
            saveRateTable(migrated)
        }

        if let statsData = defaults.data(forKey: Self.usageStatsStorageKey),
           var decodedStats = try? JSONDecoder().decode(FreecurrencyUsageStats.self, from: statsData) {
            decodedStats.rolloverIfNeeded(now: clock())
            usageStats = decodedStats
        }
    }

    private func saveRateTable(_ table: CachedExchangeRateTable, syncLegacy: Bool = true) {
        rateTable = table
        if let data = try? JSONEncoder().encode(table) {
            defaults.set(data, forKey: Self.rateTableStorageKey)
        }
        // Keep legacy USD keys synchronized when fresh rates arrive (skip on local cross-rate rebases
        // where USD-normalized values are unchanged).
        if syncLegacy {
            let usdRates = table.ratesPerUSD()
            if !usdRates.isEmpty, let legacyData = try? JSONEncoder().encode(usdRates) {
                defaults.set(legacyData, forKey: Self.legacyRatesStorageKey)
                defaults.set(table.lastUpdatedAt.timeIntervalSince1970, forKey: Self.legacyUpdatedAtStorageKey)
            }
        }
    }

    private func saveUsageStats() {
        if let data = try? JSONEncoder().encode(usageStats) {
            defaults.set(data, forKey: Self.usageStatsStorageKey)
        }
    }

    // MARK: - Conversion Helpers

    public func resolveConversion(
        amount: Double,
        from sourceCurrency: String,
        to mainCurrency: String
    ) -> CurrencyConverter.CurrencyConversion? {
        CurrencyConverter.resolveConversion(
            amount: amount,
            from: sourceCurrency,
            to: mainCurrency,
            rateTable: rateTable
        )
    }

    public func convertAmountIfAvailable(
        _ amount: Decimal,
        from sourceCurrency: String,
        to mainCurrency: String
    ) -> Decimal? {
        CurrencyConverter.convertDecimalIfAvailable(
            amount: amount,
            from: sourceCurrency,
            to: mainCurrency,
            rateTable: rateTable
        )
    }

    // MARK: - Cache- & Demand-Aware Sync

    /// Ensures cached rates exist and match `mainCurrency`.
    /// 1. If fresh cache uses another base currency, re-bases locally with 0 API calls.
    /// 2. If fresh cache already matches `mainCurrency`, returns immediately.
    /// 3. If `!hasForeignPayables`, skips the network call (demand gating).
    /// 4. Honors failure/429 cooldowns and coalesces concurrent callers into a single request.
    @discardableResult
    public func ensureRatesLoaded(
        mainCurrency: String = "USD",
        hasForeignPayables: Bool = true
    ) async -> CurrencyFetchResult? {
        let normalizedBase = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard CurrencyOption.isSupported(normalizedBase) else {
            return .unsupportedCurrency(normalizedBase)
        }

        if let activeRefreshTask {
            return await activeRefreshTask.value
        }

        let now = clock()
        if let current = rateTable, !current.isStale(now: now) {
            if current.baseCurrency != normalizedBase {
                if let rebased = CurrencyConverter.rebaseRatesLocally(current, to: normalizedBase) {
                    saveRateTable(rebased, syncLegacy: false)
                    lastErrorMessage = nil
                    return nil
                }
            } else {
                return nil
            }
        }

        if !hasForeignPayables {
            return nil
        }

        let currentKey = FreecurrencyApiClient.sanitizeApiKey(customApiKeyProvider())
        if !fallbackEnabled, let blockedApiKey, blockedApiKey == currentKey {
            return nil
        }
        if now < nextAllowedAutoFetchAt {
            return nil
        }

        let task = Task<CurrencyFetchResult?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            return await self.performRefresh(baseCurrency: normalizedBase)
        }
        activeRefreshTask = task
        let outcome = await task.value
        activeRefreshTask = nil
        return outcome
    }

    /// Re-bases locally when fresh, or fetches if stale and foreign-currency payables exist.
    @discardableResult
    public func handleDefaultCurrencyChanged(
        to newCurrency: String,
        hasForeignPayables: Bool
    ) async -> CurrencyFetchResult? {
        await ensureRatesLoaded(mainCurrency: newCurrency, hasForeignPayables: hasForeignPayables)
    }

    /// Manual UI refresh (throttled to once every 5 minutes for the same base currency unless `force == true`).
    @discardableResult
    public func refreshRates(
        baseCurrency: String,
        force: Bool = false
    ) async -> CurrencyFetchResult? {
        let normalizedBase = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard CurrencyOption.isSupported(normalizedBase) else {
            return .unsupportedCurrency(normalizedBase)
        }

        if let activeRefreshTask {
            return await activeRefreshTask.value
        }

        let now = clock()
        if !force,
           let current = rateTable,
           current.baseCurrency == normalizedBase,
           now.timeIntervalSince(current.lastUpdatedAt) < Self.manualRefreshThrottle {
            lastRefreshWasThrottled = true
            lastErrorMessage = nil
            return .success(table: current, lastUpdatedAtString: nil)
        }

        lastRefreshWasThrottled = false
        let task = Task<CurrencyFetchResult?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            return await self.performRefresh(baseCurrency: normalizedBase)
        }
        activeRefreshTask = task
        let outcome = await task.value
        activeRefreshTask = nil
        return outcome
    }

    /// Bypasses freshness and cooldown checks after a custom API key change or revert-to-default.
    @discardableResult
    public func refreshForUpdatedApiKey(mainCurrency: String) async -> CurrencyFetchResult {
        nextAllowedAutoFetchAt = .distantPast
        blockedApiKey = nil
        freecurrencyCooldownUntil = .distantPast
        let result = await refreshRates(baseCurrency: mainCurrency, force: true)
        return result ?? .networkError("Exchange rate refresh failed")
    }

    /// Refreshes rates immediately when the user switches the preferred exchange-rate provider.
    @discardableResult
    public func refreshForProviderChange(baseCurrency: String) async -> CurrencyFetchResult? {
        nextAllowedAutoFetchAt = .distantPast
        return await refreshRates(baseCurrency: baseCurrency, force: true)
    }

    /// Validates a user-supplied FreecurrencyAPI key strictly against `mainCurrency` (no built-in or
    /// keyless fallback) and atomically replaces the cached table on success.
    public func validateAndRefreshWithKey(
        _ apiKey: String,
        mainCurrency: String
    ) async -> CurrencyFetchResult {
        let normalized = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let effectiveBase = CurrencyOption.isSupported(normalized) ? normalized : "EUR"

        isRefreshing = true
        defer { isRefreshing = false }

        let sanitized = FreecurrencyApiClient.sanitizeApiKey(apiKey)
        let response = await apiClient.validateApiKey(sanitized, baseCurrency: effectiveBase)
        recordApiCall(
            callStatus: response.callStatus,
            quotaFromHeaders: response.quotaFromHeaders,
            errorDetail: errorDetail(for: response.result)
        )

        if case .success(let table, _) = response.result {
            nextAllowedAutoFetchAt = .distantPast
            blockedApiKey = nil
            freecurrencyCooldownUntil = .distantPast
            lastErrorMessage = nil
            saveRateTable(table)
        }
        return response.result
    }

    /// Queries FreecurrencyAPI's zero-cost `/v1/status` endpoint for live monthly quota & plan info.
    public func refreshQuotaStatus(apiKey: String? = nil) async -> CurrencyQuotaResult {
        let effectiveKeyInput = apiKey ?? customApiKeyProvider()
        let result = await apiClient.fetchQuotaStatus(apiKey: effectiveKeyInput)
        if case .success(let snapshot) = result {
            usageStats.remoteQuota = snapshot
            saveUsageStats()
        }
        return result
    }

    public func resetUsageStats() {
        let preservedQuota = usageStats.remoteQuota
        usageStats = FreecurrencyUsageStats()
        usageStats.remoteQuota = preservedQuota
        saveUsageStats()
    }

    // MARK: - Private Refresh Pipeline

    private func performRefresh(baseCurrency: String) async -> CurrencyFetchResult {
        isRefreshing = true
        lastErrorMessage = nil
        defer { isRefreshing = false }

        let primary = preferredProvider()
        let chain = fallbackEnabled ? primary.fallbackOrder : [primary]
        var primaryFailure: CurrencyFetchResult?
        var lastFailure: CurrencyFetchResult?

        for (index, provider) in chain.enumerated() {
            let result: CurrencyFetchResult?

            switch provider {
            case .frankfurter:
                result = await apiClient.fetchFrankfurterRates(baseCurrency: baseCurrency)

            case .freecurrency:
                let now = clock()
                let customKey = customApiKeyProvider()
                let sanitizedCustomKey = FreecurrencyApiClient.sanitizeApiKey(customKey)
                let skipFreecurrency = fallbackEnabled && (
                    (blockedApiKey != nil && blockedApiKey == sanitizedCustomKey) ||
                    now < freecurrencyCooldownUntil
                )
                if skipFreecurrency {
                    result = nil
                } else {
                    let response = await apiClient.fetchLatestRates(baseCurrency: baseCurrency, apiKey: customKey)
                    recordApiCall(
                        callStatus: response.callStatus,
                        quotaFromHeaders: response.quotaFromHeaders,
                        errorDetail: errorDetail(for: response.result)
                    )
                    switch response.result {
                    case .success:
                        blockedApiKey = nil
                        freecurrencyCooldownUntil = .distantPast
                    case .rateLimitExceeded:
                        freecurrencyCooldownUntil = now.addingTimeInterval(Self.rateLimitCooldown)
                    case .missingApiKey, .invalidApiKey:
                        blockedApiKey = sanitizedCustomKey
                    case .unsupportedCurrency, .httpError, .networkError:
                        break
                    }
                    result = response.result
                }
            }

            guard let result else { continue }

            switch result {
            case .success(let table, _):
                nextAllowedAutoFetchAt = .distantPast
                lastErrorMessage = nil
                saveRateTable(table)
                return result
            case .unsupportedCurrency:
                lastErrorMessage = "Currency \(baseCurrency) is not supported."
                return result
            case .networkError where FreecurrencyApiClient.isOfflineFailure(result):
                // Device is offline: bail out immediately instead of waking the radio for fallback hosts.
                nextAllowedAutoFetchAt = clock().addingTimeInterval(Self.errorCooldown)
                lastErrorMessage = "Unable to refresh exchange rates. Check your internet connection."
                return result
            default:
                if index == 0 {
                    primaryFailure = result
                }
                lastFailure = result
            }
        }

        let now = clock()
        if !fallbackEnabled, case .rateLimitExceeded = primaryFailure {
            nextAllowedAutoFetchAt = now.addingTimeInterval(Self.rateLimitCooldown)
        } else {
            nextAllowedAutoFetchAt = now.addingTimeInterval(Self.errorCooldown)
        }
        lastErrorMessage = "Unable to refresh exchange rates. Check your internet connection."
        return primaryFailure ?? lastFailure ?? .networkError("Exchange rate refresh failed")
    }

    private func recordApiCall(
        callStatus: FreecurrencyCallStatus?,
        quotaFromHeaders: FreecurrencyQuotaSnapshot?,
        errorDetail: String?
    ) {
        var didChange = false
        if let quotaFromHeaders {
            let existing = usageStats.remoteQuota
            let preserved = (existing?.keyFingerprint == quotaFromHeaders.keyFingerprint) ? existing : nil
            usageStats.remoteQuota = FreecurrencyQuotaSnapshot(
                used: quotaFromHeaders.used,
                limit: quotaFromHeaders.limit,
                remaining: quotaFromHeaders.remaining,
                planName: preserved?.planName,
                renewsAt: preserved?.renewsAt,
                isApproximate: quotaFromHeaders.isApproximate,
                isCustomKey: quotaFromHeaders.isCustomKey,
                keyFingerprint: quotaFromHeaders.keyFingerprint,
                fetchedAt: quotaFromHeaders.fetchedAt
            )
            didChange = true
        }
        if let callStatus {
            usageStats.recordRequest(status: callStatus, errorDetail: errorDetail, now: clock())
            didChange = true
        }
        if didChange {
            saveUsageStats()
        }
    }

    private func errorDetail(for result: CurrencyFetchResult) -> String? {
        switch result {
        case .success, .missingApiKey: return nil
        case .invalidApiKey: return "Invalid API key"
        case .rateLimitExceeded: return "HTTP 429"
        case .unsupportedCurrency(let code): return "Unsupported currency \(code)"
        case .httpError(let code): return "HTTP \(code)"
        case .networkError(let msg): return msg
        }
    }
}
