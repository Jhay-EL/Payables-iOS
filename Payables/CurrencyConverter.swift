//
//  CurrencyConverter.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import Observation

/// Provides currency conversion and exchange rate calculations for multi-currency subscriptions.
public struct CurrencyConverter {
    /// Baseline exchange rates relative to 1.0 USD.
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

    /// Converts an amount from one currency to another using standard reference rates.
    public static func convert(amount: Decimal, from source: String, to target: String) -> Decimal {
        guard source != target else { return amount }

        guard let sourceRateToUSD = standardRatesToUSD[source],
              let targetRateToUSD = standardRatesToUSD[target],
              targetRateToUSD > 0 else {
            return amount
        }

        // Convert source amount -> USD amount -> target currency amount
        let amountInUSD = amount * sourceRateToUSD
        let convertedAmount = amountInUSD / targetRateToUSD

        return convertedAmount
    }

    /// Returns whether conversion between `source` and `target` is possible using live rates or standard fallback rates.
    public static func canConvert(
        from source: String,
        to target: String,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Bool {
        convertIfAvailable(amount: 1.0, from: source, to: target, liveRatesPerUSD: liveRatesPerUSD) != nil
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

/// Fetches and caches live FX rates relative to USD from keyless public endpoints for multi-currency insights.
@Observable
@MainActor
public final class CurrencyExchangeService {
    public static let shared = CurrencyExchangeService()

    private let ratesStorageKey = "payables_live_fx_rates_usd_v1"
    private let updatedAtStorageKey = "payables_live_fx_updated_at_v1"
    private let refreshIntervalSeconds: TimeInterval = 12 * 60 * 60

    public var ratesPerUSD: [String: Double] = [:]
    public var isRefreshing: Bool = false
    public var lastUpdated: Date? = nil

    private init() {
        loadFromStorage()
    }

    private func loadFromStorage() {
        if let data = UserDefaults.standard.data(forKey: ratesStorageKey),
           let decoded = try? JSONDecoder().decode([String: Double].self, from: data) {
            ratesPerUSD = decoded
        }
        let timestamp = UserDefaults.standard.double(forKey: updatedAtStorageKey)
        if timestamp > 0 {
            lastUpdated = Date(timeIntervalSince1970: timestamp)
        }
    }

    private func saveToStorage() {
        if let data = try? JSONEncoder().encode(ratesPerUSD) {
            UserDefaults.standard.set(data, forKey: ratesStorageKey)
        }
        if let lastUpdated {
            UserDefaults.standard.set(lastUpdated.timeIntervalSince1970, forKey: updatedAtStorageKey)
        }
    }

    /// Refreshes rates only if no cached rates exist or the cache is older than 12 hours.
    public func ensureRatesLoaded() async {
        let isStale: Bool
        if let lastUpdated {
            isStale = Date().timeIntervalSince(lastUpdated) >= refreshIntervalSeconds
        } else {
            isStale = true
        }
        if ratesPerUSD.isEmpty || isStale {
            await refreshRates()
        }
    }

    /// Fetches latest FX rates relative to 1 USD, falling back to Frankfurter if needed.
    public func refreshRates() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if let fawazRates = await fetchFawazAhmedRates(), !fawazRates.isEmpty {
            ratesPerUSD = fawazRates
            lastUpdated = Date()
            saveToStorage()
            return
        }

        if let frankfurterRates = await fetchFrankfurterRates(), !frankfurterRates.isEmpty {
            ratesPerUSD = frankfurterRates
            lastUpdated = Date()
            saveToStorage()
        }
    }

    private func fetchFawazAhmedRates() async -> [String: Double]? {
        guard let url = URL(string: "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let usdDict = json["usd"] as? [String: Any] else {
                return nil
            }
            var parsed: [String: Double] = ["USD": 1.0]
            for (key, value) in usdDict {
                if let num = value as? Double, num > 0 {
                    parsed[key.uppercased()] = num
                } else if let nsNum = value as? NSNumber, nsNum.doubleValue > 0 {
                    parsed[key.uppercased()] = nsNum.doubleValue
                }
            }
            return parsed.count > 1 ? parsed : nil
        } catch {
            return nil
        }
    }

    private func fetchFrankfurterRates() async -> [String: Double]? {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=USD") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ratesDict = json["rates"] as? [String: Any] else {
                return nil
            }
            var parsed: [String: Double] = ["USD": 1.0]
            for (key, value) in ratesDict {
                if let num = value as? Double, num > 0 {
                    parsed[key.uppercased()] = num
                } else if let nsNum = value as? NSNumber, nsNum.doubleValue > 0 {
                    parsed[key.uppercased()] = nsNum.doubleValue
                }
            }
            return parsed.count > 1 ? parsed : nil
        } catch {
            return nil
        }
    }
}
