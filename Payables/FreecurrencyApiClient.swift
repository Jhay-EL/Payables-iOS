//
//  FreecurrencyApiClient.swift
//  Payables
//
//  Mirrors Android Payables' CurrencyApiService & encrypted key storage:
//  - Primary: FreecurrencyAPI v1 (/v1/latest & /v1/status)
//  - Keyless public fallbacks: fawazahmed0/currency-api (jsDelivr CDN -> Cloudflare Pages mirror)
//    and frankfurter.dev (ECB reference rates with Croatia's fixed EUR/HRK peg)
//  - Keychain storage for user-configured FreecurrencyAPI key + local usage tracking
//

import Foundation
import Security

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

// MARK: - Keychain API Key Storage

public nonisolated enum FreecurrencyKeyStore {
    private static let service = "com.app.payables.freecurrency"
    private static let account = "api_key"
    private static let fallbackDefaultsKey = "freecurrency_custom_api_key_fallback"
    private static let hasKeyFlagKey = "freecurrency_has_custom_api_key"

    /// Optional built-in key supplied at build time via `Info.plist` (`FREECURRENCY_API_KEY`).
    public static var builtInApiKey: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "FREECURRENCY_API_KEY") as? String
        return FreecurrencyApiClient.sanitizeApiKey(raw)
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
            let sanitized = FreecurrencyApiClient.sanitizeApiKey(key)
            if !sanitized.isEmpty {
                return sanitized
            }
        }
        #if DEBUG
        let fallback = UserDefaults.standard.string(forKey: fallbackDefaultsKey)
        return FreecurrencyApiClient.sanitizeApiKey(fallback)
        #else
        return ""
        #endif
    }

    public static func saveCustomApiKey(_ rawKey: String) {
        let sanitized = FreecurrencyApiClient.sanitizeApiKey(rawKey)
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
            UserDefaults.standard.removeObject(forKey: fallbackDefaultsKey)
        } else {
            #if DEBUG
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

    public static var hasCustomKey: Bool {
        !loadCustomApiKey().isEmpty
    }

    public static var effectiveApiKey: String {
        let custom = loadCustomApiKey()
        return custom.isEmpty ? builtInApiKey : custom
    }

    public static var isConfigured: Bool {
        !effectiveApiKey.isEmpty
    }
}

// MARK: - HTTP Client

/// Service for fetching exchange rates from FreecurrencyAPI v1, with automatic fallback to
/// keyless public FX endpoints (`fawazahmed0/currency-api` CDN/mirror and `frankfurter.dev` / ECB).
public nonisolated final class FreecurrencyApiClient: Sendable {
    public static let defaultLatestURL = "https://api.freecurrencyapi.com/v1/latest"
    public static let defaultStatusURL = "https://api.freecurrencyapi.com/v1/status"
    public static let defaultFawazCdnBaseURL = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies"
    public static let defaultFawazMirrorBaseURL = "https://latest.currency-api.pages.dev/v1/currencies"
    public static let defaultFrankfurterLatestURL = "https://api.frankfurter.dev/v1/latest"
    public static let eurToHrkFixedPeg = 7.53450
    private static let requestTimeout: TimeInterval = 8

    private let session: URLSession
    private let latestURL: String
    private let statusURL: String
    private let defaultFallbackKeyProvider: @Sendable () -> String
    private let fawazCdnBaseURL: String
    private let fawazMirrorBaseURL: String
    private let frankfurterLatestURL: String
    private let clock: @Sendable () -> Date

    public init(
        session: URLSession = .shared,
        latestURL: String = FreecurrencyApiClient.defaultLatestURL,
        statusURL: String = FreecurrencyApiClient.defaultStatusURL,
        defaultFallbackKeyProvider: @escaping @Sendable () -> String = { FreecurrencyKeyStore.builtInApiKey },
        fawazCdnBaseURL: String = FreecurrencyApiClient.defaultFawazCdnBaseURL,
        fawazMirrorBaseURL: String = FreecurrencyApiClient.defaultFawazMirrorBaseURL,
        frankfurterLatestURL: String = FreecurrencyApiClient.defaultFrankfurterLatestURL,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.session = session
        self.latestURL = latestURL
        self.statusURL = statusURL
        self.defaultFallbackKeyProvider = defaultFallbackKeyProvider
        self.fawazCdnBaseURL = fawazCdnBaseURL
        self.fawazMirrorBaseURL = fawazMirrorBaseURL
        self.frankfurterLatestURL = frankfurterLatestURL
        self.clock = clock
    }

    public static func sanitizeApiKey(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// Fetches latest rates from FreecurrencyAPI using `apiKey` if non-blank, otherwise falling back
    /// to the optional built-in `Info.plist` key.
    public func fetchLatestRates(
        baseCurrency: String,
        apiKey: String? = nil
    ) async -> (result: CurrencyFetchResult, callStatus: FreecurrencyCallStatus?, quotaFromHeaders: FreecurrencyQuotaSnapshot?) {
        let customSanitized = Self.sanitizeApiKey(apiKey)
        let isCustomKey = !customSanitized.isEmpty
        let effectiveKey = isCustomKey ? customSanitized : Self.sanitizeApiKey(defaultFallbackKeyProvider())
        guard !effectiveKey.isEmpty else {
            return (.missingApiKey, nil, nil)
        }
        return await requestRates(baseCurrency: baseCurrency, key: effectiveKey, isCustomKey: isCustomKey)
    }

    /// Validates a user-supplied custom FreecurrencyAPI key directly without falling back to the
    /// built-in key or keyless public endpoints.
    public func validateApiKey(
        _ apiKey: String,
        baseCurrency: String = "EUR"
    ) async -> (result: CurrencyFetchResult, callStatus: FreecurrencyCallStatus?, quotaFromHeaders: FreecurrencyQuotaSnapshot?) {
        let sanitized = Self.sanitizeApiKey(apiKey)
        guard !sanitized.isEmpty else {
            return (.missingApiKey, nil, nil)
        }
        let normalized = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let probeCurrency = CurrencyOption.isSupported(normalized) ? normalized : "EUR"
        return await requestRates(baseCurrency: probeCurrency, key: sanitized, isCustomKey: true)
    }

    /// Queries FreecurrencyAPI's zero-cost `/v1/status` endpoint for live monthly quota & plan info.
    public func fetchQuotaStatus(apiKey: String? = nil) async -> CurrencyQuotaResult {
        let customSanitized = Self.sanitizeApiKey(apiKey)
        let isCustomKey = !customSanitized.isEmpty
        let effectiveKey = isCustomKey ? customSanitized : Self.sanitizeApiKey(defaultFallbackKeyProvider())
        guard !effectiveKey.isEmpty else {
            return .missingApiKey
        }
        guard let url = URL(string: statusURL) else {
            return .networkError("Invalid status URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.requestTimeout
        request.setValue(effectiveKey, forHTTPHeaderField: "apikey")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Invalid HTTP response")
            }

            switch http.statusCode {
            case 200:
                let dto = try JSONDecoder().decode(FreecurrencyStatusDTO.self, from: data)
                let month = dto.quotas?.month
                let limit = month?.total
                let used = month?.used
                let remaining = month?.remaining ?? {
                    if let limit, let used {
                        return max(limit - used, 0)
                    }
                    return nil
                }()
                let snapshot = FreecurrencyQuotaSnapshot(
                    used: used,
                    limit: limit,
                    remaining: remaining,
                    planName: dto.plan?.name,
                    renewsAt: dto.plan?.renewsAt,
                    isApproximate: false,
                    isCustomKey: isCustomKey,
                    keyFingerprint: FreecurrencyUsageStats.keyFingerprint(for: effectiveKey),
                    fetchedAt: clock()
                )
                return .success(snapshot)
            case 401, 403:
                return .invalidApiKey
            default:
                return .httpError(http.statusCode)
            }
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    /// Fetches exchange rates from keyless public FX endpoints without an API key or FreecurrencyAPI quota:
    /// 1. `fawazahmed0/currency-api` (jsDelivr CDN → Cloudflare Pages mirror)
    /// 2. `frankfurter.dev` (ECB reference rates with Croatia's fixed EUR/HRK peg)
    public func fetchPublicFallbackRates(baseCurrency: String) async -> CurrencyFetchResult {
        let normalizedBase = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard CurrencyOption.isSupported(normalizedBase) else {
            return .unsupportedCurrency(normalizedBase)
        }

        var uniqueFawazEndpoints: [String] = []
        for raw in [fawazCdnBaseURL, fawazMirrorBaseURL] {
            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !trimmed.isEmpty && !uniqueFawazEndpoints.contains(trimmed) {
                uniqueFawazEndpoints.append(trimmed)
            }
        }

        var lastFailure: CurrencyFetchResult?
        for endpoint in uniqueFawazEndpoints {
            let result = await fetchFromFawazahmed0(baseEndpoint: endpoint, normalizedBase: normalizedBase)
            if case .success = result {
                return result
            }
            lastFailure = result
        }

        let trimmedFrankfurter = frankfurterLatestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFrankfurter.isEmpty {
            let result = await fetchFromFrankfurter(endpoint: trimmedFrankfurter, normalizedBase: normalizedBase)
            if case .success = result {
                return result
            }
            lastFailure = result
        }

        return lastFailure ?? .networkError("Public FX fallback unavailable")
    }

    // MARK: - Private Requests

    private func requestRates(
        baseCurrency: String,
        key: String,
        isCustomKey: Bool
    ) async -> (result: CurrencyFetchResult, callStatus: FreecurrencyCallStatus?, quotaFromHeaders: FreecurrencyQuotaSnapshot?) {
        let normalizedBase = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard CurrencyOption.isSupported(normalizedBase) else {
            return (.unsupportedCurrency(normalizedBase), nil, nil)
        }

        guard var components = URLComponents(string: latestURL) else {
            return (.networkError("Invalid FreecurrencyAPI URL"), .error, nil)
        }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "base_currency", value: normalizedBase))
        components.queryItems = items

        guard let url = components.url else {
            return (.networkError("Invalid FreecurrencyAPI request URL"), .error, nil)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.requestTimeout
        request.setValue(key, forHTTPHeaderField: "apikey")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (.networkError("Invalid HTTP response"), .error, nil)
            }

            let quotaSnapshot = parseQuotaHeaders(from: http, key: key, isCustomKey: isCustomKey)

            switch http.statusCode {
            case 200:
                let dto = try JSONDecoder().decode(FreecurrencyLatestDTO.self, from: data)
                var filtered: [String: Double] = [:]
                for (rawCode, value) in dto.data {
                    let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    guard value.isFinite, value > 0 else { continue }
                    filtered[code] = value
                }
                guard !filtered.isEmpty else {
                    return (.httpError(200), .error, quotaSnapshot)
                }
                filtered[normalizedBase] = 1.0
                let table = CachedExchangeRateTable(
                    baseCurrency: normalizedBase,
                    rates: filtered,
                    lastUpdatedAt: clock(),
                    source: .freecurrency
                )
                return (.success(table: table, lastUpdatedAtString: dto.meta?.lastUpdatedAt), .ok, quotaSnapshot)
            case 401, 403:
                return (.invalidApiKey, .invalidKey, quotaSnapshot)
            case 429:
                return (.rateLimitExceeded, .rateLimited, quotaSnapshot)
            case 422:
                return (.unsupportedCurrency(normalizedBase), .error, quotaSnapshot)
            default:
                return (.httpError(http.statusCode), .error, quotaSnapshot)
            }
        } catch {
            return (.networkError(error.localizedDescription), .error, nil)
        }
    }

    private func fetchFromFawazahmed0(
        baseEndpoint: String,
        normalizedBase: String
    ) async -> CurrencyFetchResult {
        let baseLower = normalizedBase.lowercased()
        guard let url = URL(string: "\(baseEndpoint)/\(baseLower).json") else {
            return .networkError("Invalid fawazahmed0 URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.requestTimeout

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Invalid HTTP response")
            }
            guard http.statusCode == 200 else {
                return .httpError(http.statusCode)
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ratesDict = root[baseLower] as? [String: Any] else {
                return .httpError(200)
            }

            let dateString = root["date"] as? String
            var filtered: [String: Double] = [:]
            for (rawCode, rawValue) in ratesDict {
                let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard CurrencyOption.supportedCodes.contains(code) else { continue }
                let numeric: Double?
                if let d = rawValue as? Double {
                    numeric = d
                } else if let n = rawValue as? NSNumber {
                    numeric = n.doubleValue
                } else {
                    numeric = nil
                }
                guard let value = numeric, value.isFinite, value > 0 else { continue }
                filtered[code] = value
            }
            filtered[normalizedBase] = 1.0
            guard filtered.count > 1 else {
                return .httpError(200)
            }

            let table = CachedExchangeRateTable(
                baseCurrency: normalizedBase,
                rates: filtered,
                lastUpdatedAt: clock(),
                source: .fawazahmed0
            )
            return .success(table: table, lastUpdatedAtString: dateString)
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private func fetchFromFrankfurter(
        endpoint: String,
        normalizedBase: String
    ) async -> CurrencyFetchResult {
        // Croatia adopted EUR on Jan 1, 2023; ECB/Frankfurter no longer lists HRK directly.
        let queryBase = normalizedBase == "HRK" ? "EUR" : normalizedBase
        guard var components = URLComponents(string: endpoint) else {
            return .networkError("Invalid Frankfurter URL")
        }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "base", value: queryBase))
        components.queryItems = items

        guard let url = components.url else {
            return .networkError("Invalid Frankfurter request URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.requestTimeout

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Invalid HTTP response")
            }
            guard http.statusCode == 200 else {
                return .httpError(http.statusCode)
            }

            let dto = try JSONDecoder().decode(FrankfurterLatestDTO.self, from: data)
            var filtered: [String: Double] = [:]
            for (rawCode, value) in dto.rates {
                let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard CurrencyOption.supportedCodes.contains(code), value.isFinite, value > 0 else { continue }
                filtered[code] = value
            }
            filtered[queryBase] = 1.0

            if filtered["HRK"] == nil, let eurRate = filtered["EUR"], eurRate > 0 {
                filtered["HRK"] = eurRate * Self.eurToHrkFixedPeg
            }

            var finalRates: [String: Double]
            if normalizedBase == "HRK" {
                let hrkPerEur = filtered["HRK"] ?? Self.eurToHrkFixedPeg
                finalRates = [:]
                for (code, rate) in filtered {
                    finalRates[code] = (code == "HRK") ? 1.0 : (rate / hrkPerEur)
                }
            } else {
                finalRates = filtered
                finalRates[normalizedBase] = 1.0
            }

            guard finalRates.count > 1 else {
                return .httpError(200)
            }

            let table = CachedExchangeRateTable(
                baseCurrency: normalizedBase,
                rates: finalRates,
                lastUpdatedAt: clock(),
                source: .frankfurter
            )
            return .success(table: table, lastUpdatedAtString: dto.date)
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private func parseQuotaHeaders(
        from response: HTTPURLResponse,
        key: String,
        isCustomKey: Bool
    ) -> FreecurrencyQuotaSnapshot? {
        let limit = headerInt64(response, name: "x-ratelimit-limit-quota-month")
        let remaining = headerInt64(response, name: "x-ratelimit-remaining-quota-month")
        guard limit != nil || remaining != nil else { return nil }
        let used: Int64?
        if let limit, let remaining {
            used = max(limit - remaining, 0)
        } else {
            used = nil
        }
        return FreecurrencyQuotaSnapshot(
            used: used,
            limit: limit,
            remaining: remaining,
            planName: nil,
            renewsAt: nil,
            isApproximate: false,
            isCustomKey: isCustomKey,
            keyFingerprint: FreecurrencyUsageStats.keyFingerprint(for: key),
            fetchedAt: clock()
        )
    }

    private func headerInt64(_ response: HTTPURLResponse, name: String) -> Int64? {
        for (rawKey, rawValue) in response.allHeaderFields {
            if let key = rawKey as? String, key.caseInsensitiveCompare(name) == .orderedSame {
                let text = String(describing: rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
                return Int64(text)
            }
        }
        return nil
    }
}

// MARK: - DTOs

private nonisolated struct FreecurrencyLatestDTO: Decodable {
    let meta: FreecurrencyMetaDTO?
    let data: [String: Double]

    enum CodingKeys: String, CodingKey {
        case meta
        case data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        meta = try container.decodeIfPresent(FreecurrencyMetaDTO.self, forKey: .meta)
        data = try container.decodeIfPresent([String: Double].self, forKey: .data) ?? [:]
    }
}

private nonisolated struct FreecurrencyMetaDTO: Decodable {
    let lastUpdatedAt: String?

    enum CodingKeys: String, CodingKey {
        case lastUpdatedAt = "last_updated_at"
    }
}

private nonisolated struct FreecurrencyStatusDTO: Decodable {
    let quotas: FreecurrencyQuotasDTO?
    let plan: FreecurrencyPlanDTO?
}

private nonisolated struct FreecurrencyQuotasDTO: Decodable {
    let month: FreecurrencyMonthQuotaDTO?
}

private nonisolated struct FreecurrencyMonthQuotaDTO: Decodable {
    let total: Int64?
    let used: Int64?
    let remaining: Int64?
}

private nonisolated struct FreecurrencyPlanDTO: Decodable {
    let name: String?
    let status: String?
    let renewsAt: String?

    enum CodingKeys: String, CodingKey {
        case name
        case status
        case renewsAt = "renews_at"
    }
}

private nonisolated struct FrankfurterLatestDTO: Decodable {
    let amount: Double?
    let base: String?
    let date: String?
    let rates: [String: Double]

    enum CodingKeys: String, CodingKey {
        case amount
        case base
        case date
        case rates
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        amount = try container.decodeIfPresent(Double.self, forKey: .amount)
        base = try container.decodeIfPresent(String.self, forKey: .base)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        rates = try container.decodeIfPresent([String: Double].self, forKey: .rates) ?? [:]
    }
}
