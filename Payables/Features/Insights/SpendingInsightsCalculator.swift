//
//  SpendingInsightsCalculator.swift
//  Payables
//

import Foundation

// MARK: - Calculator

enum SpendingInsightsCalculator {
    static let daysPerWeek = 7.0
    static let daysPerMonth = 30.4375
    static let daysPerQuarter = 91.3125
    static let daysPerYear = 365.25
    static let maxOccurrenceIterations = 1000
    static let maxHistoricalIterations = 5000
    static let trendThreshold = 0.05

    static func decimalToDouble(_ value: Decimal) -> Double {
        let doubleValue = NSDecimalNumber(decimal: value).doubleValue
        return doubleValue.isFinite ? doubleValue : 0.0
    }

    // MARK: - Price History Resolution

    /// Deduplicates entries falling on the same calendar day (keeping the latest) and sorts ascending.
    static func normalizePriceHistory(
        _ entries: [PayablePriceHistoryEntry],
        calendar: Calendar = .current
    ) -> [PayablePriceHistoryEntry] {
        guard !entries.isEmpty else { return [] }
        var byDay: [Date: PayablePriceHistoryEntry] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.effectiveDate)
            byDay[day] = entry
        }
        return byDay.values.sorted { $0.effectiveDate < $1.effectiveDate }
    }

    /// Resolves the effective price and currency for `payable` on `date`.
    static func resolvePriceEntry(
        for date: Date,
        payable: Payable,
        calendar: Calendar = .current
    ) -> (amount: Double, currencyCode: String) {
        let history = payable.priceHistory
        guard !history.isEmpty else {
            return (decimalToDouble(payable.amount), payable.currencyCode)
        }
        let normalized = normalizePriceHistory(history, calendar: calendar)
        let targetDay = calendar.startOfDay(for: date)
        let match = normalized.last { calendar.startOfDay(for: $0.effectiveDate) <= targetDay }
            ?? normalized.first!
        return (decimalToDouble(match.amount), match.currencyCode)
    }

    static func activeLookupDate(
        for payable: Payable,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        if let endDate = payable.endDate,
           calendar.startOfDay(for: today) > calendar.startOfDay(for: endDate) {
            return endDate
        }
        return today
    }

    /// Resolves `payable`'s price at `date` (or active lookup date) converted to `mainCurrency`.
    /// Returns `nil` when conversion is unavailable so totals never mix unconverted currencies.
    static func resolvedMainCurrencyAmount(
        for payable: Payable,
        mainCurrency: String,
        on date: Date? = nil,
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Double? {
        let lookupDate = date ?? activeLookupDate(for: payable, calendar: calendar)
        let resolved = resolvePriceEntry(for: lookupDate, payable: payable, calendar: calendar)
        return CurrencyConverter.convertIfAvailable(
            amount: resolved.amount,
            from: resolved.currencyCode,
            to: mainCurrency,
            liveRatesPerUSD: liveRatesPerUSD
        )
    }

    // MARK: - Timeframe Scaling & Run Rate

    /// Scales an ongoing recurring `amountValue` from `billingCycle` into `timeframe`.
    /// Non-recurring (one-time) payables contribute `0.0` to recurring run-rate averages.
    static func scaleAmountForTimeframe(
        amountValue: Double,
        billingCycle: BillingCycle,
        timeframe: SpendingTimeframe,
        isRecurring: Bool = true
    ) -> Double {
        guard isRecurring else { return 0.0 }
        let dailyAmount: Double
        switch billingCycle {
        case .weekly:
            dailyAmount = amountValue / daysPerWeek
        case .monthly:
            dailyAmount = amountValue / daysPerMonth
        case .quarterly:
            dailyAmount = amountValue / daysPerQuarter
        case .yearly:
            dailyAmount = amountValue / daysPerYear
        }
        switch timeframe {
        case .daily:
            return dailyAmount
        case .weekly:
            return dailyAmount * daysPerWeek
        case .monthly:
            return dailyAmount * daysPerMonth
        case .yearly:
            return dailyAmount * daysPerYear
        }
    }

    static func monthlyEquivalentCost(
        for payable: Payable,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Double {
        let lookupDate = activeLookupDate(for: payable, today: today, calendar: calendar)
        guard let amount = resolvedMainCurrencyAmount(
            for: payable,
            mainCurrency: mainCurrency,
            on: lookupDate,
            calendar: calendar,
            liveRatesPerUSD: liveRatesPerUSD
        ) else {
            return 0.0
        }
        return scaleAmountForTimeframe(
            amountValue: amount,
            billingCycle: payable.billingCycle,
            timeframe: .monthly,
            isRecurring: payable.isRecurring
        )
    }

    static func averageCost(
        activePayables: [Payable],
        timeframe: SpendingTimeframe,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Double {
        activePayables.reduce(0.0) { total, payable in
            guard payable.isRecurring else { return total }
            let lookupDate = activeLookupDate(for: payable, today: today, calendar: calendar)
            guard let amount = resolvedMainCurrencyAmount(
                for: payable,
                mainCurrency: mainCurrency,
                on: lookupDate,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            ) else {
                return total
            }
            return total + scaleAmountForTimeframe(
                amountValue: amount,
                billingCycle: payable.billingCycle,
                timeframe: timeframe,
                isRecurring: true
            )
        }
    }


    // MARK: - Private Helpers

    static func computeTrend(
        projectedMonthlyAvg: Double,
        currentMonthlyRunRate: Double
    ) -> ForecastTrend {
        if currentMonthlyRunRate <= 0.0 {
            return projectedMonthlyAvg > 0.0 ? .up : .stable
        }
        let ratio = projectedMonthlyAvg / currentMonthlyRunRate
        if ratio > (1.0 + trendThreshold) {
            return .up
        } else if ratio < (1.0 - trendThreshold) {
            return .down
        } else {
            return .stable
        }
    }
}
