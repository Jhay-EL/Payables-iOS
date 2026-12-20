//
//  FreecurrencyModels.swift
//  Payables
//

import Foundation

// MARK: - Rate Source & Cache Models

public nonisolated enum CurrencyRateSource: String, Codable, CaseIterable, Sendable {
    case freecurrency
    case fawazahmed0
    case frankfurter

    public var displayName: String {
        switch self {
        case .freecurrency:
            return "FreecurrencyAPI"
        case .fawazahmed0:
            return "fawazahmed0 Currency API (Fallback)"
        case .frankfurter:
            return "Frankfurter / ECB (Fallback)"
        }
    }

    public var shortName: String {
        switch self {
        case .freecurrency:
            return "FreecurrencyAPI"
        case .fawazahmed0:
            return "fawazahmed0 (Fallback)"
        case .frankfurter:
            return "Frankfurter / ECB (Fallback)"
        }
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

