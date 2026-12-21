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
            frankfurterV2RatesURL: "",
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

    @Test func frankfurterV2PrimaryV1FailoverAndHrkBgnPegs() async {
        final class Flags: @unchecked Sendable {
            var failV2 = false
        }
        let flags = Flags()
        let seenURLs = LockedRecorder<String>()

        let (session, sessionID) = makeMockSession { request in
            let urlString = request.url?.absoluteString ?? ""
            let path = request.url?.path ?? ""
            seenURLs.append(urlString)

            switch path {
            case "/v2/rates":
                if flags.failV2 {
                    return (503, [:], "{}")
                }
                return (
                    200,
                    [:],
                    """
                    [
                      {"date":"2026-12-21","base":"EUR","quote":"USD","rate":1.08},
                      {"date":"2026-12-21","base":"EUR","quote":"PHP","rate":64.2},
                      {"date":"2026-12-21","base":"EUR","quote":"RUB","rate":89.5},
                      {"date":"2026-12-21","base":"EUR","quote":"AAVE","rate":0.01}
                    ]
                    """
                )
            case "/v1/latest":
                return (200, [:], #"{"amount":1.0,"base":"EUR","date":"2026-12-21","rates":{"USD":1.11,"PHP":64.0}}"#)
            default:
                return (404, [:], "{}")
            }
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "",
            statusURL: "",
            defaultFallbackKeyProvider: { "" },
            fawazCdnBaseURL: "",
            fawazMirrorBaseURL: "",
            frankfurterV2RatesURL: "https://mock.local/v2/rates",
            frankfurterLatestURL: "https://mock.local/v1/latest"
        )

        // 1. Frankfurter v2 primary: parses flat array, sends quotes= filter, filters unsupported crypto, fills HRK & BGN pegs
        let v2Res = await client.fetchFrankfurterRates(baseCurrency: "EUR")
        if case .success(let table, let dateStr) = v2Res {
            #expect(table.source == .frankfurter)
            #expect(table.baseCurrency == "EUR")
            #expect(dateStr == "2026-12-21")
            #expect(abs((table.rates["USD"] ?? 0) - 1.08) < 0.0001)
            #expect(abs((table.rates["PHP"] ?? 0) - 64.2) < 0.0001)
            #expect(abs((table.rates["RUB"] ?? 0) - 89.5) < 0.0001)
            #expect(abs((table.rates["HRK"] ?? 0) - FreecurrencyApiClient.eurToHrkFixedPeg) < 0.0001)
            #expect(abs((table.rates["BGN"] ?? 0) - FreecurrencyApiClient.eurToBgnFixedPeg) < 0.0001)
            #expect(table.rates["AAVE"] == nil)
        } else {
            Issue.record("Expected Frankfurter v2 success, got \(v2Res)")
        }
        #expect(seenURLs.snapshot().last?.contains("quotes=") == true)

        // 2. HRK and BGN base queries query EUR and cross-rebase via exact fixed EUR pegs
        let hrkRes = await client.fetchFrankfurterRates(baseCurrency: "HRK")
        if case .success(let table, _) = hrkRes {
            #expect(table.baseCurrency == "HRK")
            #expect(abs((table.rates["HRK"] ?? 0) - 1.0) < 0.0001)
            #expect(abs((table.rates["EUR"] ?? 0) - (1.0 / FreecurrencyApiClient.eurToHrkFixedPeg)) < 0.0001)
            #expect(abs((table.rates["USD"] ?? 0) - (1.08 / FreecurrencyApiClient.eurToHrkFixedPeg)) < 0.0001)
        } else {
            Issue.record("Expected HRK v2 success, got \(hrkRes)")
        }

        let bgnRes = await client.fetchFrankfurterRates(baseCurrency: "BGN")
        if case .success(let table, _) = bgnRes {
            #expect(table.baseCurrency == "BGN")
            #expect(abs((table.rates["BGN"] ?? 0) - 1.0) < 0.0001)
            #expect(abs((table.rates["EUR"] ?? 0) - (1.0 / FreecurrencyApiClient.eurToBgnFixedPeg)) < 0.0001)
            #expect(abs((table.rates["USD"] ?? 0) - (1.08 / FreecurrencyApiClient.eurToBgnFixedPeg)) < 0.0001)
        } else {
            Issue.record("Expected BGN v2 success, got \(bgnRes)")
        }

        // 3. v2 outage fails over automatically to Frankfurter v1 with HRK & BGN pegs preserved
        flags.failV2 = true
        let v1Res = await client.fetchFrankfurterRates(baseCurrency: "EUR")
        if case .success(let table, _) = v1Res {
            #expect(table.source == .frankfurter)
            #expect(abs((table.rates["USD"] ?? 0) - 1.11) < 0.0001)
            #expect(abs((table.rates["HRK"] ?? 0) - FreecurrencyApiClient.eurToHrkFixedPeg) < 0.0001)
            #expect(abs((table.rates["BGN"] ?? 0) - FreecurrencyApiClient.eurToBgnFixedPeg) < 0.0001)
        } else {
            Issue.record("Expected Frankfurter v1 failover success, got \(v1Res)")
        }
    }

    @MainActor
    @Test func currencyExchangeServicePrimaryFrankfurterAndFallbackCascade() async {
        final class Flags: @unchecked Sendable {
            var failFrankfurter = false
            var failFreecurrencyWith429 = false
            var failFawazCdn = false
        }
        let flags = Flags()
        let hits = LockedRecorder<String>()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_766_100_000))

        let (session, sessionID) = makeMockSession { request in
            let path = request.url?.path ?? ""
            hits.append(path)

            switch path {
            case "/v2/rates":
                if flags.failFrankfurter { return (503, [:], "{}") }
                return (
                    200,
                    [:],
                    #"[{"date":"2026-12-21","base":"EUR","quote":"USD","rate":1.12},{"date":"2026-12-21","base":"EUR","quote":"PHP","rate":65.0}]"#
                )
            case "/frankfurter/v1/latest":
                return (503, [:], "{}")
            case "/fc/v1/latest":
                if flags.failFreecurrencyWith429 { return (429, [:], #"{"message":"Rate limit"}"#) }
                return (200, [:], #"{"data":{"EUR":1.0,"USD":1.14,"PHP":66.0}}"#)
            case "/cdn/eur.json":
                if flags.failFawazCdn { return (503, [:], "{}") }
                return (200, [:], #"{"date":"2026-12-21","eur":{"usd":1.15,"php":67.0}}"#)
            case "/mirror/eur.json":
                return (200, [:], #"{"date":"2026-12-21","eur":{"usd":1.16,"php":68.0}}"#)
            default:
                return (404, [:], "{}")
            }
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let (defaults, suiteName) = makeEphemeralDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/fc/v1/latest",
            statusURL: "https://mock.local/fc/v1/status",
            defaultFallbackKeyProvider: { "fc-fallback-key" },
            fawazCdnBaseURL: "https://mock.local/cdn",
            fawazMirrorBaseURL: "https://mock.local/mirror",
            frankfurterV2RatesURL: "https://mock.local/v2/rates",
            frankfurterLatestURL: "https://mock.local/frankfurter/v1/latest",
            clock: { clock.now() }
        )

        let service = CurrencyExchangeService(
            apiClient: client,
            defaults: defaults,
            customApiKeyProvider: { "fc-fallback-key" },
            fallbackEnabled: true,
            clock: { clock.now() }
        )

        // 1. Primary Frankfurter succeeds with 0 calls to FreecurrencyAPI or fawazahmed0
        let primary = await service.refreshRates(baseCurrency: "EUR", force: true)
        if case .success(let table, _) = primary {
            #expect(table.source == .frankfurter)
            #expect(abs((table.rates["USD"] ?? 0) - 1.12) < 0.0001)
        } else {
            Issue.record("Expected primary Frankfurter success")
        }
        #expect(hits.snapshot() == ["/v2/rates"])

        // 2. Frankfurter fails -> falls back to FreecurrencyAPI (Fallback #1)
        hits.clear()
        flags.failFrankfurter = true
        let fcFallback = await service.refreshRates(baseCurrency: "EUR", force: true)
        if case .success(let table, _) = fcFallback {
            #expect(table.source == .freecurrency)
            #expect(abs((table.rates["USD"] ?? 0) - 1.14) < 0.0001)
        } else {
            Issue.record("Expected FreecurrencyAPI fallback success")
        }
        #expect(hits.snapshot() == ["/v2/rates", "/frankfurter/v1/latest", "/fc/v1/latest"])

        // 3. Frankfurter fails & FreecurrencyAPI 429 -> falls back to fawazahmed0 CDN (Fallback #2)
        hits.clear()
        flags.failFreecurrencyWith429 = true
        let fawazCdn = await service.refreshRates(baseCurrency: "EUR", force: true)
        if case .success(let table, _) = fawazCdn {
            #expect(table.source == .fawazahmed0)
            #expect(abs((table.rates["USD"] ?? 0) - 1.15) < 0.0001)
        } else {
            Issue.record("Expected fawazahmed0 CDN fallback success")
        }

        // 4. Subsequent refresh during 6h 429 cooldown skips FreecurrencyAPI and fails over CDN -> mirror
        hits.clear()
        flags.failFawazCdn = true
        let fawazMirror = await service.refreshRates(baseCurrency: "EUR", force: true)
        if case .success(let table, _) = fawazMirror {
            #expect(table.source == .fawazahmed0)
            #expect(abs((table.rates["USD"] ?? 0) - 1.16) < 0.0001)
        } else {
            Issue.record("Expected fawazahmed0 mirror fallback success")
        }
        #expect(!hits.snapshot().contains("/fc/v1/latest"))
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
            frankfurterV2RatesURL: "",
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

            if path == "/v2/rates" {
                return (
                    200,
                    [:],
                    #"[{"date":"2026-12-20","base":"EUR","quote":"USD","rate":1.10},{"date":"2026-12-20","base":"EUR","quote":"PHP","rate":62.0}]"#
                )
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
            frankfurterV2RatesURL: "https://mock.local/v2/rates",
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

    @MainActor
    @Test func offlineNetworkErrorShortCircuitsFallbackCascadeImmediately() async {
        let hits = LockedRecorder<String>()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_766_200_000))

        let (session, sessionID) = makeMockSession { request in
            hits.append(request.url?.path ?? "")
            throw URLError(.notConnectedToInternet)
        }
        defer { CurrencyMockURLProtocol.unregister(sessionID: sessionID) }

        let (defaults, suiteName) = makeEphemeralDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FreecurrencyApiClient(
            session: session,
            latestURL: "https://mock.local/fc/v1/latest",
            statusURL: "https://mock.local/fc/v1/status",
            defaultFallbackKeyProvider: { "fc-key" },
            fawazCdnBaseURL: "https://mock.local/cdn",
            fawazMirrorBaseURL: "https://mock.local/mirror",
            frankfurterV2RatesURL: "https://mock.local/v2/rates",
            frankfurterLatestURL: "https://mock.local/v1/latest",
            clock: { clock.now() }
        )

        let service = CurrencyExchangeService(
            apiClient: client,
            defaults: defaults,
            customApiKeyProvider: { "fc-key" },
            fallbackEnabled: true,
            clock: { clock.now() }
        )

        let outcome = await service.refreshRates(baseCurrency: "EUR", force: true)
        #expect(outcome != nil)
        #expect(outcome.map(FreecurrencyApiClient.isOfflineFailure) == true)
        // Must bail out on the very first offline error without cascading through v1, FreecurrencyAPI, CDN, and mirror
        #expect(hits.snapshot() == ["/v2/rates"])
    }
}
