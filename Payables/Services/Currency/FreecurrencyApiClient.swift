//
//  FreecurrencyApiClient.swift
//  Payables
//

import Foundation

// MARK: - HTTP Client

/// Service for fetching exchange rates using Frankfurter (`lineofflight/frankfurter` v2 with v1 failover)
/// as primary keyless source, plus FreecurrencyAPI v1 and `fawazahmed0/currency-api` CDN/mirror fallbacks.
public nonisolated final class FreecurrencyApiClient: Sendable {
    public static let defaultFrankfurterV2RatesURL = "https://api.frankfurter.dev/v2/rates"
    public static let defaultFrankfurterLatestURL = "https://api.frankfurter.dev/v1/latest"
    public static let defaultLatestURL = "https://api.freecurrencyapi.com/v1/latest"
    public static let defaultStatusURL = "https://api.freecurrencyapi.com/v1/status"
    public static let defaultFawazCdnBaseURL = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies"
    public static let defaultFawazMirrorBaseURL = "https://latest.currency-api.pages.dev/v1/currencies"
    public static let eurToHrkFixedPeg = 7.53450
    public static let eurToBgnFixedPeg = 1.95583
    public static let offlineErrorMessage = "No internet connection."
    private static let fixedEurPegs: [String: Double] = [
        "HRK": eurToHrkFixedPeg,
        "BGN": eurToBgnFixedPeg
    ]
    private static let requestTimeout: TimeInterval = 8

    /// Returns `true` when `error` indicates the device has no active network connectivity
    /// (Airplane Mode, Wi-Fi/cellular off, data disallowed) so callers avoid cascading across
    /// multiple fallback hosts and wasting radio wake-ups.
    public static func isOfflineError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return true
        default:
            return false
        }
    }

    public static func isOfflineFailure(_ result: CurrencyFetchResult) -> Bool {
        if case .networkError(let message) = result {
            return message == offlineErrorMessage
        }
        return false
    }

    private static func mapNetworkError(_ error: Error) -> CurrencyFetchResult {
        if isOfflineError(error) {
            return .networkError(offlineErrorMessage)
        }
        return .networkError(error.localizedDescription)
    }

    private let session: URLSession
    private let latestURL: String
    private let statusURL: String
    private let defaultFallbackKeyProvider: @Sendable () -> String
    private let fawazCdnBaseURL: String
    private let fawazMirrorBaseURL: String
    private let frankfurterV2RatesURL: String
    private let frankfurterLatestURL: String
    private let clock: @Sendable () -> Date

    public init(
        session: URLSession = .shared,
        latestURL: String = FreecurrencyApiClient.defaultLatestURL,
        statusURL: String = FreecurrencyApiClient.defaultStatusURL,
        defaultFallbackKeyProvider: @escaping @Sendable () -> String = { FreecurrencyKeyStore.builtInApiKey },
        fawazCdnBaseURL: String = FreecurrencyApiClient.defaultFawazCdnBaseURL,
        fawazMirrorBaseURL: String = FreecurrencyApiClient.defaultFawazMirrorBaseURL,
        frankfurterV2RatesURL: String = FreecurrencyApiClient.defaultFrankfurterV2RatesURL,
        frankfurterLatestURL: String = FreecurrencyApiClient.defaultFrankfurterLatestURL,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.session = session
        self.latestURL = latestURL
        self.statusURL = statusURL
        self.defaultFallbackKeyProvider = defaultFallbackKeyProvider
        self.fawazCdnBaseURL = fawazCdnBaseURL
        self.fawazMirrorBaseURL = fawazMirrorBaseURL
        self.frankfurterV2RatesURL = frankfurterV2RatesURL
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

    /// Fetches latest rates from Frankfurter (`lineofflight/frankfurter`):
    /// 1. Primary: Frankfurter v2 (`/v2/rates?base=<BASE>&quotes=<CODES>`)
    /// 2. Failover: Frankfurter v1 (`/v1/latest?base=<BASE>`)
    /// Applies legally fixed EUR conversion pegs for legacy Eurozone currencies (`HRK`, `BGN`).
    public func fetchFrankfurterRates(baseCurrency: String) async -> CurrencyFetchResult {
        let normalizedBase = baseCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard CurrencyOption.isSupported(normalizedBase) else {
            return .unsupportedCurrency(normalizedBase)
        }

        var lastFailure: CurrencyFetchResult?
        let trimmedV2 = frankfurterV2RatesURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedV2.isEmpty {
            let v2Result = await fetchFromFrankfurterV2(endpoint: trimmedV2, normalizedBase: normalizedBase)
            if case .success = v2Result {
                return v2Result
            }
            if Self.isOfflineFailure(v2Result) {
                return v2Result
            }
            lastFailure = v2Result
        }

        let trimmedV1 = frankfurterLatestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedV1.isEmpty {
            let v1Result = await fetchFromFrankfurterV1(endpoint: trimmedV1, normalizedBase: normalizedBase)
            if case .success = v1Result {
                return v1Result
            }
            lastFailure = v1Result
        }

        return lastFailure ?? .networkError("Frankfurter FX endpoint unavailable")
    }

    /// Fetches exchange rates from keyless `fawazahmed0/currency-api` (jsDelivr CDN -> Cloudflare Pages mirror).
    public func fetchFawazahmed0FallbackRates(baseCurrency: String) async -> CurrencyFetchResult {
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
            if Self.isOfflineFailure(result) {
                return result
            }
            lastFailure = result
        }

        return lastFailure ?? .networkError("fawazahmed0 FX fallback unavailable")
    }

    /// Fetches exchange rates from keyless public FX endpoints without an API key or FreecurrencyAPI quota:
    /// 1. `fawazahmed0/currency-api` (jsDelivr CDN → Cloudflare Pages mirror)
    /// 2. `frankfurter.dev` (v2 → v1, with fixed EUR pegs for `HRK` & `BGN`)
    public func fetchPublicFallbackRates(baseCurrency: String) async -> CurrencyFetchResult {
        let fawazResult = await fetchFawazahmed0FallbackRates(baseCurrency: baseCurrency)
        if case .success = fawazResult {
            return fawazResult
        }
        if Self.isOfflineFailure(fawazResult) {
            return fawazResult
        }
        let frankfurterResult = await fetchFrankfurterRates(baseCurrency: baseCurrency)
        if case .success = frankfurterResult {
            return frankfurterResult
        }
        return frankfurterResult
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
            return (Self.mapNetworkError(error), .error, nil)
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
            return Self.mapNetworkError(error)
        }
    }

    private func fetchFromFrankfurterV2(
        endpoint: String,
        normalizedBase: String
    ) async -> CurrencyFetchResult {
        // Legacy Eurozone currencies (HRK, BGN) use EUR as query base and are re-based via fixed EUR pegs.
        let queryBase = Self.fixedEurPegs[normalizedBase] != nil ? "EUR" : normalizedBase
        guard var components = URLComponents(string: endpoint) else {
            return .networkError("Invalid Frankfurter v2 URL")
        }
        let quoteCodes = CurrencyOption.supported
            .map(\.code)
            .filter { $0 != queryBase && Self.fixedEurPegs[$0] == nil }
            .joined(separator: ",")

        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "base", value: queryBase))
        if !quoteCodes.isEmpty {
            items.append(URLQueryItem(name: "quotes", value: quoteCodes))
        }
        components.queryItems = items

        guard let url = components.url else {
            return .networkError("Invalid Frankfurter v2 request URL")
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

            let itemsDTO = try JSONDecoder().decode([FrankfurterV2RateDTO].self, from: data)
            var rawRates: [String: Double] = [:]
            var latestDate: String?
            for entry in itemsDTO {
                let code = entry.quote.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if entry.rate.isFinite && entry.rate > 0 {
                    rawRates[code] = entry.rate
                }
                if let date = entry.date, !date.isEmpty {
                    if let current = latestDate {
                        if date > current { latestDate = date }
                    } else {
                        latestDate = date
                    }
                }
            }

            return finalizeFrankfurterRates(
                rawRates: rawRates,
                queryBase: queryBase,
                normalizedBase: normalizedBase,
                dateString: latestDate
            )
        } catch {
            return Self.mapNetworkError(error)
        }
    }

    private func fetchFromFrankfurterV1(
        endpoint: String,
        normalizedBase: String
    ) async -> CurrencyFetchResult {
        // Legacy Eurozone currencies (HRK, BGN) use EUR as query base and are re-based via fixed EUR pegs.
        let queryBase = Self.fixedEurPegs[normalizedBase] != nil ? "EUR" : normalizedBase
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
            return finalizeFrankfurterRates(
                rawRates: dto.rates,
                queryBase: queryBase,
                normalizedBase: normalizedBase,
                dateString: dto.date
            )
        } catch {
            return Self.mapNetworkError(error)
        }
    }

    private func finalizeFrankfurterRates(
        rawRates: [String: Double],
        queryBase: String,
        normalizedBase: String,
        dateString: String?
    ) -> CurrencyFetchResult {
        var filtered: [String: Double] = [:]
        for (rawCode, value) in rawRates {
            let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard CurrencyOption.supportedCodes.contains(code), value.isFinite, value > 0 else { continue }
            filtered[code] = value
        }
        filtered[queryBase] = 1.0

        if let eurRate = filtered["EUR"], eurRate > 0 {
            for (peggedCode, pegPerEur) in Self.fixedEurPegs where filtered[peggedCode] == nil {
                filtered[peggedCode] = eurRate * pegPerEur
            }
        }

        var finalRates: [String: Double]
        if let basePeg = Self.fixedEurPegs[normalizedBase] {
            let peggedPerEur = filtered[normalizedBase] ?? basePeg
            finalRates = [:]
            for (code, rate) in filtered {
                finalRates[code] = (code == normalizedBase) ? 1.0 : (rate / peggedPerEur)
            }
            finalRates[normalizedBase] = 1.0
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
        return .success(table: table, lastUpdatedAtString: dateString)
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

private nonisolated struct FrankfurterV2RateDTO: Decodable {
    let date: String?
    let base: String?
    let quote: String
    let rate: Double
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
