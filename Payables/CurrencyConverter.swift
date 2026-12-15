//
//  CurrencyConverter.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation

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

    /// Formats an amount in a given currency code.
    public static func format(amount: Decimal, currencyCode: String) -> String {
        amount.formatted(.currency(code: currencyCode))
    }
}
