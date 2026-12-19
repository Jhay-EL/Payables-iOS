//
//  CurrencyConversionAndApiTests.swift
//  PayablesTests
//
//  Tests covering all 33 Android-matched FreecurrencyAPI currencies,
//  FreecurrencyApiClient key precedence / error classification / keyless fallback / HRK peg,
//  CurrencyExchangeService local re-basing / demand gating / coalescing / cooldowns / migration,
//  and CurrencyConverter cross-rate & missing-rate behavior.
//

import Foundation
import Testing
@testable import Payables

// MARK: - Deterministic Mock URLProtocol

private final class CurrencyMockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (statusCode: Int, headers: [String: String], body: String)

    private static let lock = NSLock()
    private static var handlers: [String: Handler] = [:]

    static func register(sessionID: String, handler: @escaping Handler) {
        lock.lock()
        handlers[sessionID] = handler
        lock.unlock()
    }

    static func unregister(sessionID: String) {
        lock.lock()
        handlers.removeValue(forKey: sessionID)
        lock.unlock()
    }

    private static func handler(for request: URLRequest) -> Handler? {
        guard let sessionID = request.value(forHTTPHeaderField: "X-Test-Session-ID") else {
            return nil
        }
        lock.lock()
        let h = handlers[sessionID]
        lock.unlock()
        return h
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "X-Test-Session-ID") != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (statusCode, headers, body) = try handler(request)
            let url = request.url ?? URL(string: "https://mock.local")!
            let response = HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func makeMockSession(
    handler: @escaping CurrencyMockURLProtocol.Handler
) -> (session: URLSession, sessionID: String) {
    let sessionID = UUID().uuidString
    CurrencyMockURLProtocol.register(sessionID: sessionID, handler: handler)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [CurrencyMockURLProtocol.self]
    config.httpAdditionalHeaders = ["X-Test-Session-ID": sessionID]
    return (URLSession(configuration: config), sessionID)
}

private final class LockedRecorder<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [T] = []

    func append(_ value: T) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [T] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }

    func clear() {
        lock.lock()
        values.removeAll()
        lock.unlock()
    }
}

private final class MutableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        self.current = start
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

// MARK: - Tests

@Suite(.serialized)
struct CurrencyConversionAndApiTests {

    private func makeEphemeralDefaults() -> (UserDefaults, String) {
        let suiteName = "CurrencyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    @Test func currencyListMatchesFreecurrencySupported33Currencies() {
        let expectedCodes = [
            "USD", "EUR", "JPY", "GBP", "AUD", "CAD", "CHF", "CNY", "HKD", "NZD",
            "SEK", "KRW", "SGD", "NOK", "MXN", "INR", "RUB", "ZAR", "TRY", "BRL",
            "DKK", "PLN", "THB", "IDR", "HUF", "CZK", "ILS", "MYR", "PHP", "RON",
            "BGN", "HRK", "ISK"
        ]
        #expect(CurrencyOption.supported.count == 33)
        #expect(CurrencyOption.supported.map(\.code) == expectedCodes)

        #expect(CurrencyOption.isSupported("eur"))
        #expect(CurrencyOption.isSupported(" PHP "))
        #expect(CurrencyOption.isSupported("HRK"))
        #expect(CurrencyOption.isSupported("ISK"))
        #expect(!CurrencyOption.isSupported("AED"))
        #expect(!CurrencyOption.isSupported("TWD"))
        #expect(!CurrencyOption.isSupported("PKR"))
        #expect(!CurrencyOption.isSupported("NGN"))

        #expect(CurrencyOption.search("zloty").map(\.code) == ["PLN"])
        #expect(CurrencyOption.search("₱").map(\.code) == ["PHP"])
        #expect(CurrencyOption.search("CA$").map(\.code) == ["CAD"])
    }

    @Test func freecurrencyApiClientKeyPrecedenceValidationAndErrorClassification() async {
        let seenKeys = LockedRecorder<String>()
        let (session, sessionID) = makeMockSession { request in
            let apiKey = request.value(forHTTPHeaderField: "apikey") ?? ""
            seenKeys.append(apiKey)

            if request.url?.path == "/v1/status" {
                return (
                    200,
                    [:],
                    """
                    {"quotas":{"month":{"total":5000,"used":120,"remaining":4880}},"plan":{"name":"Free","renews_at":"2027-01-01T00:00:00Z"}}
                    """
                )
            }

            switch apiKey {
            case "custom-valid":
                return (
                    200,
                    [
                        "x-ratelimit-limit-quota-month": "5000",
                        "x-ratelimit-remaining-quota-month": "4999"
                    ],
                    """
                    {"meta":{"last_updated_at":"2026-12-20T00:00:00Z"},"data":{"EUR":1.0,"USD":1.15}}
                    """
                )
            case "default-valid":
                return (200, [:], #"{"data":{"EUR":1.0,"USD":1.10}}"#)
            case "bad-401":
                return (401, [:], #"{"message":"Unauthorized"}"#)
            case "bad-403":
                return (403, [:], #"{"message":"Forbidden"}"#)
            case "limit-429":
                return (429, [:], #"{"message":"Rate limit"}"#)
            default:
                return (500, [:], "{}")
            }
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/v1/latest",
            statusURL: "https://mock.local/v1/status",
            defaultFallbackKeyProvider: { "default-valid" },
            fawazCdnBaseURL: "",
            fawazMirrorBaseURL: "",
            frankfurterLatestURL: ""
        )

        // Custom key sanitized and takes precedence over built-in default
        let customRes = await client.fetchLatestRates(baseCurrency: "EUR", apiKey: "  custom-valid \n ")
        if case .success(let table, _) = customRes.result {
            #expect(table.baseCurrency == "EUR")
            #expect(table.source == .freecurrency)
            #expect(abs((table.rates["USD"] ?? 0) - 1.15) < 0.0001)
        } else {
            Issue.record("Expected success for custom key, got \(customRes.result)")
        }
        #expect(seenKeys.snapshot().last == "custom-valid")
        #expect(customRes.quotaFromHeaders?.limit == 5000)
        #expect(customRes.quotaFromHeaders?.used == 1)
        #expect(customRes.quotaFromHeaders?.remaining == 4999)

        // Blank custom key falls back to built-in default
        let defaultRes = await client.fetchLatestRates(baseCurrency: "EUR", apiKey: "   ")
        if case .success(let table, _) = defaultRes.result {
            #expect(abs((table.rates["USD"] ?? 0) - 1.10) < 0.0001)
        } else {
            Issue.record("Expected success for default key, got \(defaultRes.result)")
        }
        #expect(seenKeys.snapshot().last == "default-valid")

        // validateApiKey never falls back to built-in default on blank input
        let blankValidation = await client.validateApiKey("   ", baseCurrency: "EUR")
        #expect(blankValidation.result == .missingApiKey)

        // Auth & quota classification
        #expect((await client.validateApiKey("bad-401", baseCurrency: "EUR")).result == .invalidApiKey)
        #expect((await client.validateApiKey("bad-403", baseCurrency: "EUR")).result == .invalidApiKey)
        #expect((await client.validateApiKey("limit-429", baseCurrency: "EUR")).result == .rateLimitExceeded)

        // Unsupported currency short-circuits without hitting server
        let countBefore = seenKeys.snapshot().count
        let unsupported = await client.fetchLatestRates(baseCurrency: "AED", apiKey: "custom-valid")
        #expect(unsupported.result == .unsupportedCurrency("AED"))
        #expect(seenKeys.snapshot().count == countBefore)

        // /v1/status quota parsing
        let quotaRes = await client.fetchQuotaStatus(apiKey: "custom-valid")
        if case .success(let snapshot) = quotaRes {
            #expect(snapshot.limit == 5000)
            #expect(snapshot.used == 120)
            #expect(snapshot.remaining == 4880)
            #expect(snapshot.planName == "Free")
        } else {
            Issue.record("Expected quota success, got \(quotaRes)")
        }

        // Missing both custom & built-in key returns .missingApiKey
        let keylessClient = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/v1/latest",
            statusURL: "https://mock.local/v1/status",
            defaultFallbackKeyProvider: { "" }
        )
        #expect((await keylessClient.fetchLatestRates(baseCurrency: "EUR", apiKey: "")).result == .missingApiKey)
    }

    @Test func freecurrencyApiClientPublicFallbackAndHrkPeg() async {
        final class Flags: @unchecked Sendable {
            var failCdn = false
            var failMirror = false
        }
        let flags = Flags()

        let (session, sessionID) = makeMockSession { request in
            let path = request.url?.path ?? ""
            switch path {
            case "/v1/latest":
                return (429, [:], #"{"message":"Quota exceeded"}"#)
            case "/cdn/eur.json":
                return flags.failCdn
                    ? (503, [:], "{}")
                    : (200, [:], #"{"date":"2026-12-20","eur":{"usd":1.08,"php":62.5,"hrk":7.5345,"btc":0.00001}}"#)
            case "/mirror/eur.json":
                return flags.failMirror
                    ? (500, [:], "{}")
                    : (200, [:], #"{"date":"2026-12-20","eur":{"usd":1.09,"php":63.0,"hrk":7.5345}}"#)
            case "/frankfurter/latest":
                return (200, [:], #"{"amount":1.0,"base":"EUR","date":"2026-12-20","rates":{"USD":1.11,"PHP":64.0}}"#)
            default:
                return (404, [:], "{}")
            }
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/v1/latest",
            statusURL: "https://mock.local/v1/status",
            defaultFallbackKeyProvider: { "fc-key" },
            fawazCdnBaseURL: "https://mock.local/cdn",
            fawazMirrorBaseURL: "https://mock.local/mirror",
            frankfurterLatestURL: "https://mock.local/frankfurter/latest"
        )

        // 1. CDN returns filtered rates (unsupported BTC excluded)
        let cdnRes = await client.fetchPublicFallbackRates(baseCurrency: "EUR")
        if case .success(let table, _) = cdnRes {
            #expect(table.source == .fawazahmed0)
            #expect(abs((table.rates["USD"] ?? 0) - 1.08) < 0.0001)
            #expect(abs((table.rates["PHP"] ?? 0) - 62.5) < 0.0001)
            #expect(table.rates["BTC"] == nil)
        } else {
            Issue.record("Expected CDN fallback success, got \(cdnRes)")
        }

        // 2. CDN outage fails over to mirror
        flags.failCdn = true
        let mirrorRes = await client.fetchPublicFallbackRates(baseCurrency: "EUR")
        if case .success(let table, _) = mirrorRes {
            #expect(table.source == .fawazahmed0)
            #expect(abs((table.rates["USD"] ?? 0) - 1.09) < 0.0001)
        } else {
            Issue.record("Expected mirror fallback success, got \(mirrorRes)")
        }

        // 3. Both fawazahmed0 endpoints down falls back to Frankfurter + fixed HRK peg
        flags.failMirror = true
        let frankRes = await client.fetchPublicFallbackRates(baseCurrency: "EUR")
        if case .success(let table, _) = frankRes {
            #expect(table.source == .frankfurter)
            #expect(abs((table.rates["USD"] ?? 0) - 1.11) < 0.0001)
            #expect(abs((table.rates["HRK"] ?? 0) - FreecurrencyApiClient.eurToHrkFixedPeg) < 0.0001)
        } else {
            Issue.record("Expected Frankfurter fallback success, got \(frankRes)")
        }

        // 4. HRK base query on Frankfurter derives cross-rates via fixed EUR peg
        let hrkRes = await client.fetchPublicFallbackRates(baseCurrency: "HRK")
        if case .success(let table, _) = hrkRes {
            #expect(table.baseCurrency == "HRK")
            #expect(abs((table.rates["HRK"] ?? 0) - 1.0) < 0.0001)
            #expect(abs((table.rates["EUR"] ?? 0) - (1.0 / FreecurrencyApiClient.eurToHrkFixedPeg)) < 0.0001)
        } else {
            Issue.record("Expected HRK cross-rate fallback success, got \(hrkRes)")
        }
    }

    @MainActor
    @Test func currencyExchangeServiceRebaseDemandGateCooldownAndCoalescing() async {
        final class State: @unchecked Sendable {
            var activeKey = "initial-key"
            var forceFailAll = false
        }
        let state = State()
        let hits = LockedRecorder<String>()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_766_000_000))

        let (session, sessionID) = makeMockSession { request in
            let path = request.url?.path ?? ""
            let apiKey = request.value(forHTTPHeaderField: "apikey") ?? ""
            hits.append("\(path):\(apiKey)")

            if state.forceFailAll {
                return (503, [:], "{}")
            }

            if path == "/v1/latest" {
                switch apiKey {
                case "initial-key":
                    return (200, [:], #"{"data":{"EUR":1.0,"USD":1.10,"PHP":62.0}}"#)
                case "new-custom-key":
                    return (200, [:], #"{"data":{"EUR":1.0,"USD":1.25,"PHP":70.0}}"#)
                case "invalid-key":
                    return (401, [:], #"{"message":"Invalid"}"#)
                default:
                    return (429, [:], #"{"message":"Rate limit"}"#)
                }
            }
            if path == "/cdn/eur.json" {
                return (200, [:], #"{"date":"2026-12-20","eur":{"usd":1.08,"php":61.0}}"#)
            }
            return (404, [:], "{}")
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let (defaults, suiteName) = makeEphemeralDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/v1/latest",
            statusURL: "https://mock.local/v1/status",
            defaultFallbackKeyProvider: { "initial-key" },
            fawazCdnBaseURL: "https://mock.local/cdn",
            fawazMirrorBaseURL: "",
            frankfurterLatestURL: "",
            clock: { clock.now() }
        )

        let service = CurrencyExchangeService(
            apiClient: client,
            defaults: defaults,
            customApiKeyProvider: { state.activeKey },
            fallbackEnabled: true,
            clock: { clock.now() }
        )

        // Demand gate: skip fetch when no foreign-currency payables exist
        _ = await service.ensureRatesLoaded(mainCurrency: "EUR", hasForeignPayables: false)
        #expect(hits.snapshot().isEmpty)

        // Concurrent ensureRatesLoaded calls coalesce into a single HTTP request
        hits.clear()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask { @MainActor in
                    _ = await service.ensureRatesLoaded(mainCurrency: "EUR", hasForeignPayables: true)
                }
            }
        }
        #expect(hits.snapshot().count == 1)
        #expect(service.cachedBaseCurrency == "EUR")
        #expect(abs((service.rateTable?.rates["PHP"] ?? 0) - 62.0) < 0.0001)

        // Local cross-rate re-base on default currency switch makes 0 API calls and preserves timestamp/source
        let originalTimestamp = service.lastUpdated
        let originalSource = service.lastSource
        hits.clear()
        _ = await service.handleDefaultCurrencyChanged(to: "USD", hasForeignPayables: true)
        #expect(hits.snapshot().isEmpty)
        #expect(service.cachedBaseCurrency == "USD")
        #expect(service.lastUpdated == originalTimestamp)
        #expect(service.lastSource == originalSource)
        #expect(abs((service.rateTable?.rates["EUR"] ?? 0) - (1.0 / 1.10)) < 0.0001)
        #expect(abs((service.rateTable?.rates["PHP"] ?? 0) - (62.0 / 1.10)) < 0.0001)

        // Invalid custom key validation preserves existing cached rates
        let invalidOutcome = await service.validateAndRefreshWithKey("invalid-key", mainCurrency: "EUR")
        #expect(invalidOutcome == .invalidApiKey)
        #expect(service.cachedBaseCurrency == "USD")

        // Valid custom key validation atomically updates cached rates
        let validOutcome = await service.validateAndRefreshWithKey("new-custom-key", mainCurrency: "EUR")
        if case .success(let table, _) = validOutcome {
            #expect(abs((table.rates["USD"] ?? 0) - 1.25) < 0.0001)
        } else {
            Issue.record("Expected success for new-custom-key")
        }
        #expect(service.cachedBaseCurrency == "EUR")

        // Manual refresh within 5 minutes is throttled
        hits.clear()
        _ = await service.refreshRates(baseCurrency: "EUR")
        #expect(service.lastRefreshWasThrottled)
        #expect(hits.snapshot().isEmpty)

        // Dual failure triggers 15-minute cooldown after advancing past cache TTL
        clock.advance(by: 49 * 60 * 60)
        state.forceFailAll = true
        hits.clear()
        _ = await service.ensureRatesLoaded(mainCurrency: "EUR", hasForeignPayables: true)
        let failCount = hits.snapshot().count
        #expect(failCount >= 1)
        _ = await service.ensureRatesLoaded(mainCurrency: "EUR", hasForeignPayables: true)
        #expect(hits.snapshot().count == failCount)

        // Legacy USD cache migrates cleanly on init
        let (legacyDefaults, legacySuite) = makeEphemeralDefaults()
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        let legacyData = try! JSONEncoder().encode(["USD": 1.0, "PHP": 58.0])
        legacyDefaults.set(legacyData, forKey: "payables_live_fx_rates_usd_v1")
        legacyDefaults.set(clock.now().timeIntervalSince1970, forKey: "payables_live_fx_updated_at_v1")

        let migratedService = CurrencyExchangeService(
            apiClient: client,
            defaults: legacyDefaults,
            customApiKeyProvider: { "" },
            fallbackEnabled: true,
            clock: { clock.now() }
        )
        #expect(migratedService.cachedBaseCurrency == "USD")
        #expect(abs((migratedService.rateTable?.rates["PHP"] ?? 0) - 58.0) < 0.0001)
    }

    @Test func currencyConverterResolveConversionAndNoOneToOneFallbackForUnknownCurrency() {
        let table = CachedExchangeRateTable(
            baseCurrency: "EUR",
            rates: ["EUR": 1.0, "USD": 1.10, "PHP": 66.0],
            lastUpdatedAt: Date(),
            source: .freecurrency
        )

        // Direct conversion: 660 PHP -> 10 EUR
        let phpToEur = CurrencyConverter.resolveConversion(amount: 660, from: "PHP", to: "EUR", rateTable: table)
        #expect(phpToEur != nil)
        #expect(abs((phpToEur?.convertedPrice ?? 0) - 10.0) < 0.0001)
        #expect(abs((phpToEur?.displayRate ?? 0) - (1.0 / 66.0)) < 0.0001)

        // Inverse conversion: 10 EUR -> 11 USD
        let eurToUsd = CurrencyConverter.resolveConversion(amount: 10, from: "EUR", to: "USD", rateTable: table)
        #expect(eurToUsd != nil)
        #expect(abs((eurToUsd?.convertedPrice ?? 0) - 11.0) < 0.0001)

        // Cross-rate conversion: 66 PHP -> 1.10 USD
        let phpToUsd = CurrencyConverter.resolveConversion(amount: 66, from: "PHP", to: "USD", rateTable: table)
        #expect(phpToUsd != nil)
        #expect(abs((phpToUsd?.convertedPrice ?? 0) - 1.10) < 0.0001)

        // Same currency returns nil from resolveConversion
        #expect(CurrencyConverter.resolveConversion(amount: 50, from: "EUR", to: "EUR", rateTable: table) == nil)

        // Currency outside table & standardRatesToUSD returns nil (never silently falls back to 1:1)
        #expect(CurrencyConverter.convertIfAvailable(amount: 500, from: "ISK", to: "PHP", rateTable: table) == nil)
        #expect(CurrencyConverter.convertDecimalIfAvailable(amount: 500, from: "ISK", to: "PHP", rateTable: table) == nil)

        // Derived ratesPerUSD matches cross-rates
        let usdRates = table.ratesPerUSD()
        #expect(abs((usdRates["USD"] ?? 0) - 1.0) < 0.0001)
        #expect(abs((usdRates["EUR"] ?? 0) - (1.0 / 1.10)) < 0.0001)
        #expect(abs((usdRates["PHP"] ?? 0) - (66.0 / 1.10)) < 0.0001)
    }
}
