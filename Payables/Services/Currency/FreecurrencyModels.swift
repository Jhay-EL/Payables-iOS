//
//  FreecurrencyModels.swift
//  Payables
//

import Foundation

// MARK: - Preferred Provider Setting

/// User-selectable primary exchange-rate service (with the other service acting as automatic fallback).
public nonisolated enum CurrencyExchangeProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case frankfurter = "frankfurter"
    case freecurrency = "freecurrency"

    public static let storageKey = "currencyExchangeProvider"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .frankfurter:
            return "Frankfurter"
        case .freecurrency:
            return "FreecurrencyAPI"
        }
    }

    public var subtitle: String {
        switch self {
        case .frankfurter:
            return "Open-source central bank rates · No API key"
        case .freecurrency:
            return "Cloud FX API · Requires API key"
        }
    }

    public var iconName: String {
        switch self {
        case .frankfurter:
            return "globe.europe.africa.fill"
        case .freecurrency:
            return "key.fill"
        }
    }

    public var endpointDescription: String {
        switch self {
        case .frankfurter:
            return "api.frankfurter.dev (v2 · v1 failover)"
        case .freecurrency:
            return "api.freecurrencyapi.com (v1)"
        }
    }

    public var homepageURL: URL? {
        switch self {
        case .frankfurter:
            return URL(string: "https://github.com/lineofflight/frankfurter")
        case .freecurrency:
            return URL(string: "https://app.freecurrencyapi.com/register")
        }
    }

    public var homepageLinkTitle: String {
        switch self {
        case .frankfurter:
            return "Frankfurter on GitHub"
        case .freecurrency:
            return "Open FreecurrencyAPI"
        }
    }

    public var fallbackOrder: [CurrencyExchangeProvider] {
        switch self {
        case .frankfurter:
            return [.frankfurter, .freecurrency]
        case .freecurrency:
            return [.freecurrency, .frankfurter]
        }
    }

    public var correspondingSource: CurrencyRateSource {
        switch self {
        case .frankfurter: return .frankfurter
        case .freecurrency: return .freecurrency
        }
    }

    public static func current(from defaults: UserDefaults = .standard) -> CurrencyExchangeProvider {
        let raw = defaults.string(forKey: storageKey) ?? ""
        return CurrencyExchangeProvider(rawValue: raw) ?? .frankfurter
    }
}

// MARK: - Rate Source & Cache Models

public nonisolated enum CurrencyRateSource: String, Codable, CaseIterable, Sendable {
    case frankfurter
    case freecurrency

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?.lowercased() ?? ""
        self = CurrencyRateSource(rawValue: raw) ?? .frankfurter
    }

    public var displayName: String {
        switch self {
        case .frankfurter:
            return "Frankfurter (v2)"
        case .freecurrency:
            return "FreecurrencyAPI"
        }
    }

    public var shortName: String {
        switch self {
        case .frankfurter:
            return "Frankfurter"
        case .freecurrency:
            return "FreecurrencyAPI"
        }
    }

    public func label(forPreferred preferred: CurrencyExchangeProvider) -> String {
        if preferred.correspondingSource == self {
            return shortName
        }
        return "\(shortName) (Fallback)"
    }
}

/// Cached exchange rate table relative to `baseCurrency` (`1 baseCurrency = rate targetCurrency`).
public nonisolated struct CachedExchangeRateTable: Codable, Equatable, Sendable {
    public static let cacheDuration: TimeInterval = 48 * 60 * 60

    public let baseCurrency: String
    public let rates: [String: Double]
    public let lastUpdatedAt: Date
    public let source: CurrencyRateSource

    public init(
        baseCurrency: String,
        rates: [String: Double],
        lastUpdatedAt: Date,
        source: CurrencyRateSource
    ) {
        let normalizedBase = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var normalizedRates: [String: Double] = [:]
        normalizedRates.reserveCapacity(rates.count + 1)
        for (rawCode, value) in rates {
            let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty, value.isFinite, value > 0 else { continue }
            normalizedRates[code] = value
        }
        if !normalizedBase.isEmpty {
            normalizedRates[normalizedBase] = 1.0
        }
        self.baseCurrency = normalizedBase
        self.rates = normalizedRates
        self.lastUpdatedAt = lastUpdatedAt
        self.source = source
    }

    public func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(lastUpdatedAt) > Self.cacheDuration
    }

    /// Derives `ratesPerUSD` (units of each currency per 1 USD) for compatibility with widgets and insights.
    public func ratesPerUSD() -> [String: Double] {
        guard !rates.isEmpty else { return [:] }
        if baseCurrency == "USD" {
            var copy = rates
            copy["USD"] = 1.0
            return copy
        }
        guard let usdPerBase = rates["USD"], usdPerBase.isFinite, usdPerBase > 0 else {
            return [:]
        }
        var derived: [String: Double] = ["USD": 1.0]
        for (code, ratePerBase) in rates {
            guard ratePerBase.isFinite, ratePerBase > 0 else { continue }
            derived[code] = (code == "USD") ? 1.0 : (ratePerBase / usdPerBase)
        }
        if derived[baseCurrency] == nil {
            derived[baseCurrency] = 1.0 / usdPerBase
        }
        return derived
    }
}

// MARK: - API Results & Quota Models

public nonisolated enum CurrencyFetchResult: Equatable, Sendable {
    case success(table: CachedExchangeRateTable, lastUpdatedAtString: String?)
    case missingApiKey
    case invalidApiKey
    case rateLimitExceeded
    case unsupportedCurrency(String)
    case httpError(Int)
    case networkError(String)
}

public nonisolated struct FreecurrencyQuotaSnapshot: Codable, Equatable, Sendable {
    public let used: Int64?
    public let limit: Int64?
    public let remaining: Int64?
    public let planName: String?
    public let renewsAt: String?
    public let isApproximate: Bool
    public let isCustomKey: Bool
    public let keyFingerprint: String
    public let fetchedAt: Date

    public init(
        used: Int64?,
        limit: Int64?,
        remaining: Int64?,
        planName: String?,
        renewsAt: String?,
        isApproximate: Bool,
        isCustomKey: Bool,
        keyFingerprint: String,
        fetchedAt: Date
    ) {
        self.used = used
        self.limit = limit
        self.remaining = remaining
        self.planName = planName
        self.renewsAt = renewsAt
        self.isApproximate = isApproximate
        self.isCustomKey = isCustomKey
        self.keyFingerprint = keyFingerprint
        self.fetchedAt = fetchedAt
    }
}

public nonisolated enum CurrencyQuotaResult: Equatable, Sendable {
    case success(FreecurrencyQuotaSnapshot)
    case missingApiKey
    case invalidApiKey
    case httpError(Int)
    case networkError(String)
}

public nonisolated enum FreecurrencyCallStatus: String, Codable, Equatable, Sendable {
    case ok
    case rateLimited
    case invalidKey
    case error

    public var displayLabel: String {
        switch self {
        case .ok: return "Success"
        case .rateLimited: return "Rate limited (429)"
        case .invalidKey: return "Invalid key"
        case .error: return "Error"
        }
    }
}

public nonisolated struct FreecurrencyUsageStats: Codable, Equatable, Sendable {
    public var currentMonthKey: String = ""
    public var currentDayKey: String = ""
    public var requestsThisMonth: Int = 0
    public var requestsToday: Int = 0
    public var totalRequests: Int = 0
    public var rateLimitHitsThisMonth: Int = 0
    public var lastRequestAt: Date? = nil
    public var lastStatus: FreecurrencyCallStatus? = nil
    public var lastErrorDetail: String? = nil
    public var remoteQuota: FreecurrencyQuotaSnapshot? = nil

    public init() {}

    public mutating func rolloverIfNeeded(now: Date = Date(), calendar: Calendar = .current) {
        let comps = calendar.dateComponents([.year, .month, .day], from: now)
        let monthKey = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
        let dayKey = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
        if currentMonthKey != monthKey {
            currentMonthKey = monthKey
            requestsThisMonth = 0
            rateLimitHitsThisMonth = 0
        }
        if currentDayKey != dayKey {
            currentDayKey = dayKey
            requestsToday = 0
        }
    }

    public mutating func recordRequest(
        status: FreecurrencyCallStatus,
        errorDetail: String? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        rolloverIfNeeded(now: now, calendar: calendar)
        requestsThisMonth += 1
        requestsToday += 1
        totalRequests += 1
        if status == .rateLimited {
            rateLimitHitsThisMonth += 1
        }
        lastRequestAt = now
        lastStatus = status
        lastErrorDetail = errorDetail
    }

    public static func keyFingerprint(for key: String) -> String {
        let trimmed = FreecurrencyApiClient.sanitizeApiKey(key)
        guard !trimmed.isEmpty else { return "" }
        // Deterministic lightweight fingerprint (never stores the raw key)
        var hash: UInt64 = 14695981039346656037
        for byte in trimmed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}

