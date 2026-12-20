//
//  SpendingInsightsCalculator.swift
//  Payables
//
//  Pure calculation engine for Spending Insights, mirroring Android's SpendingInsightsCalculator.kt.
//

import Foundation

// MARK: - Domain Types

public enum SpendingTimeframe: String, CaseIterable, Identifiable, Hashable, Sendable {
    case daily = "Daily"
    case weekly = "Weekly"
    case monthly = "Monthly"
    case yearly = "Yearly"

    public var id: String { rawValue }

    public var displayName: String { rawValue }

    public var averageTitle: String {
        switch self {
        case .daily: return "Average Daily Cost"
        case .weekly: return "Average Weekly Cost"
        case .monthly: return "Average Monthly Cost"
        case .yearly: return "Average Yearly Cost"
        }
    }
}

public enum BreakdownDimension: String, CaseIterable, Identifiable, Hashable, Sendable {
    case category = "Category"
    case paymentMethod = "Payment"
    case billingCycle = "Cycle"

    public var id: String { rawValue }

    public var label: String { rawValue }
}

public enum ForecastTrend: Hashable, Sendable {
    case up
    case down
    case stable
}

public struct InsightsYearMonth: Hashable, Comparable, Identifiable, Sendable {
    public let year: Int
    public let month: Int

    public var id: String { String(format: "%04d-%02d", year, month) }

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(date: Date, calendar: Calendar = .current) {
        let comps = calendar.dateComponents([.year, .month], from: date)
        self.year = comps.year ?? 1970
        self.month = comps.month ?? 1
    }

    public static func < (lhs: InsightsYearMonth, rhs: InsightsYearMonth) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }

    public func addingMonths(_ offset: Int) -> InsightsYearMonth {
        let totalMonths = (year * 12) + (month - 1) + offset
        let newYear = totalMonths >= 0 ? totalMonths / 12 : (totalMonths - 11) / 12
        let newMonth = (totalMonths - (newYear * 12)) + 1
        return InsightsYearMonth(year: newYear, month: newMonth)
    }

    public func firstDayDate(calendar: Calendar = .current) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        return calendar.date(from: comps) ?? Date()
    }

    public func shortMonthLabel(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let date = firstDayDate(calendar: calendar)
        return date.formatted(.dateTime.month(.abbreviated).locale(locale))
    }

    public func narrowMonthLabel(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let date = firstDayDate(calendar: calendar)
        return date.formatted(.dateTime.month(.narrow).locale(locale))
    }

    public func fullMonthYearLabel(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let date = firstDayDate(calendar: calendar)
        return date.formatted(.dateTime.month(.wide).year().locale(locale))
    }
}

public struct MonthlyCashFlowPoint: Identifiable, Hashable, Sendable {
    public var id: String { month.id }
    public let month: InsightsYearMonth
    public let amount: Double
    public let paymentCount: Int
}

public struct SpendingForecast: Sendable {
    public let forecast3Months: Double
    public let forecast6Months: Double
    public let forecast1Year: Double
    public let trend3Months: ForecastTrend
    public let trend6Months: ForecastTrend
    public let trend1Year: ForecastTrend
    public let dueRemainingThisMonth: Double
    public let dueNextMonth: Double
    public let monthlyTimeline: [MonthlyCashFlowPoint]
}

public enum RankedCostType: Hashable, Sendable {
    case annualized
    case remaining
    case oneTime
}

struct RankedPayable: Identifiable {
    var id: UUID { payable.id }
    let payable: Payable
    let rankedCost: Double
    let costType: RankedCostType
}

public struct HistoricalSpendSummary: Sendable {
    public let paidThisMonth: Double
    public let paidYearToDate: Double
    public let paidAllTime: Double
    public let totalPaymentsCount: Int
}

struct PriceChangeInsight: Identifiable {
    let id: String
    let payable: Payable
    let previousAmount: Double
    let previousCurrency: String
    let newAmount: Double
    let newCurrency: String
    let deltaInMainCurrency: Double?
    let effectiveDate: Date
    let billingCycleLabel: String
    let billingCycleShortLabel: String
}

struct ExpiringPayableInfo: Identifiable {
    var id: UUID { payable.id }
    let payable: Payable
    let endDate: Date
    let daysRemaining: Int
    let monthlyDropOff: Double
}

struct PausedAndExpiringSummary {
    let pausedCount: Int
    let monthlySavedFromPaused: Double
    let yearlySavedFromPaused: Double
    let expiringSoon: [ExpiringPayableInfo]
}

public struct DashboardInsightsSummary: Sendable {
    public let monthlyTotal: Double
    public let activeRecurringCount: Int
    public let topCategoryName: String?
    public let topCategoryAmount: Double
}

public struct YtdMonthComparisonPoint: Identifiable, Hashable, Sendable {
    public var id: Int { monthNumber }
    public let monthNumber: Int
    public let currentYearAmount: Double
    public let previousYearAmount: Double
}

public struct YtdComparisonSummary: Sendable {
    public let currentYear: Int
    public let previousYear: Int
    public let currentYearYtdTotal: Double
    public let previousYearSamePeriodTotal: Double
    public let previousYearFullTotal: Double
    public let ytdDeltaAmount: Double
    public let ytdDeltaPercent: Double?
    public let monthlyComparison: [YtdMonthComparisonPoint]
    public let currentMonthlyRunRate: Double
    public let originalMonthlyBaseline: Double
    public let annualizedHikeImpact: Double
}

struct PriceHikeImpactItem: Identifiable {
    var id: UUID { payable.id }
    let payable: Payable
    let previousMonthlyMain: Double
    let currentMonthlyMain: Double
    let previousCycleRaw: Double
    let previousCycleCurrency: String
    let currentCycleRaw: Double
    let currentCycleCurrency: String
    let percentChange: Double
    let annualizedDeltaMain: Double
    let effectiveDate: Date
}

extension BillingCycle {
    public var shortLabel: String {
        switch self {
        case .weekly: return "wk"
        case .monthly: return "mo"
        case .quarterly: return "qtr"
        case .yearly: return "yr"
        }
    }
}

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

    // MARK: - Spending Breakdown

    static func breakdownKey(for payable: Payable, dimension: BreakdownDimension) -> String {
        switch dimension {
        case .category:
            let name = payable.category?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? "Not set" : name
        case .paymentMethod:
            let title = payable.paymentMethod?.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return title.isEmpty ? "Not set" : title
        case .billingCycle:
            return payable.billingCycle.rawValue
        }
    }

    /// Groups active recurring `activePayables` by `dimension`, normalized to `timeframe`,
    /// omitting zero-amount and unconverted foreign entries.
    static func calculateBreakdown(
        activePayables: [Payable],
        dimension: BreakdownDimension,
        timeframe: SpendingTimeframe,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> [String: Double] {
        var totals: [String: Double] = [:]
        for payable in activePayables {
            guard payable.isRecurring else { continue }
            let lookupDate = activeLookupDate(for: payable, today: today, calendar: calendar)
            guard let amount = resolvedMainCurrencyAmount(
                for: payable,
                mainCurrency: mainCurrency,
                on: lookupDate,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            ) else {
                continue
            }
            let scaled = scaleAmountForTimeframe(
                amountValue: amount,
                billingCycle: payable.billingCycle,
                timeframe: timeframe,
                isRecurring: true
            )
            guard scaled > 0.0 else { continue }
            let key = breakdownKey(for: payable, dimension: dimension)
            totals[key, default: 0.0] += scaled
        }
        return totals
    }

    static func payablesMatchingBreakdownKey(
        activePayables: [Payable],
        dimension: BreakdownDimension,
        key: String,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> [Payable] {
        activePayables
            .filter { $0.isRecurring && breakdownKey(for: $0, dimension: dimension) == key }
            .sorted {
                monthlyEquivalentCost(
                    for: $0,
                    mainCurrency: mainCurrency,
                    today: today,
                    calendar: calendar,
                    liveRatesPerUSD: liveRatesPerUSD
                ) > monthlyEquivalentCost(
                    for: $1,
                    mainCurrency: mainCurrency,
                    today: today,
                    calendar: calendar,
                    liveRatesPerUSD: liveRatesPerUSD
                )
            }
    }

    // MARK: - Spending Forecast & Cash Flow

    /// Projects actual scheduled cash-flow totals over the next 3M, 6M, and 1Y windows
    /// `[today, today + n months)`, plus remaining-this-month, next-month, and a 12-month timeline.
    static func calculateSpendingForecast(
        activePayables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> SpendingForecast {
        let todayDay = calendar.startOfDay(for: today)
        let currentMonth = InsightsYearMonth(date: todayDay, calendar: calendar)
        let nextMonth = currentMonth.addingMonths(1)
        let nextMonthFirstDay = nextMonth.firstDayDate(calendar: calendar)
        let endOfCurrentMonth = calendar.date(byAdding: .day, value: -1, to: nextMonthFirstDay) ?? todayDay
        let endOfNextMonthExclusive = nextMonth.addingMonths(1).firstDayDate(calendar: calendar)
        let horizon3End = calendar.date(byAdding: .month, value: 3, to: todayDay) ?? todayDay
        let horizon6End = calendar.date(byAdding: .month, value: 6, to: todayDay) ?? todayDay
        let horizon12End = calendar.date(byAdding: .month, value: 12, to: todayDay) ?? todayDay

        var total3M = 0.0
        var total6M = 0.0
        var total1Y = 0.0
        var dueRemainingThisMonth = 0.0
        var dueNextMonth = 0.0

        var monthlyOrderedKeys: [InsightsYearMonth] = []
        var monthlyTotals: [InsightsYearMonth: (amount: Double, count: Int)] = [:]
        for offset in 0..<12 {
            let ym = currentMonth.addingMonths(offset)
            monthlyOrderedKeys.append(ym)
            monthlyTotals[ym] = (0.0, 0)
        }

        let maxEndExclusive = max(endOfNextMonthExclusive, horizon12End)

        for payable in activePayables {
            forEachScheduledOccurrence(
                payable: payable,
                windowStart: todayDay,
                windowEndExclusive: maxEndExclusive,
                mainCurrency: mainCurrency,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            ) { date, amount in
                if date < horizon3End { total3M += amount }
                if date < horizon6End { total6M += amount }
                if date < horizon12End {
                    total1Y += amount
                    let ym = InsightsYearMonth(date: date, calendar: calendar)
                    if let existing = monthlyTotals[ym] {
                        monthlyTotals[ym] = (existing.amount + amount, existing.count + 1)
                    }
                }
                if date <= endOfCurrentMonth {
                    dueRemainingThisMonth += amount
                } else if InsightsYearMonth(date: date, calendar: calendar) == nextMonth {
                    dueNextMonth += amount
                }
            }
        }

        let timeline = monthlyOrderedKeys.map { ym in
            let stats = monthlyTotals[ym] ?? (0.0, 0)
            return MonthlyCashFlowPoint(month: ym, amount: stats.amount, paymentCount: stats.count)
        }

        let monthlyRunRate = activePayables.reduce(0.0) { total, payable in
            total + monthlyEquivalentCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: todayDay,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
        }

        return SpendingForecast(
            forecast3Months: total3M,
            forecast6Months: total6M,
            forecast1Year: total1Y,
            trend3Months: computeTrend(projectedMonthlyAvg: total3M / 3.0, currentMonthlyRunRate: monthlyRunRate),
            trend6Months: computeTrend(projectedMonthlyAvg: total6M / 6.0, currentMonthlyRunRate: monthlyRunRate),
            trend1Year: computeTrend(projectedMonthlyAvg: total1Y / 12.0, currentMonthlyRunRate: monthlyRunRate),
            dueRemainingThisMonth: dueRemainingThisMonth,
            dueNextMonth: dueNextMonth,
            monthlyTimeline: timeline
        )
    }

    private static func forEachScheduledOccurrence(
        payable: Payable,
        windowStart: Date,
        windowEndExclusive: Date,
        mainCurrency: String,
        calendar: Calendar,
        liveRatesPerUSD: [String: Double]?,
        onOccurrence: (Date, Double) -> Void
    ) {
        let endDay = payable.endDate.map { calendar.startOfDay(for: $0) }
        if let endDay, endDay < windowStart { return }

        let firstDue = calendar.startOfDay(for: payable.nextDueDate)
        if !payable.isRecurring {
            let withinEnd = (endDay == nil) || (firstDue <= endDay!)
            if firstDue >= windowStart && firstDue < windowEndExclusive && withinEnd {
                let amount = resolvedMainCurrencyAmount(
                    for: payable,
                    mainCurrency: mainCurrency,
                    on: firstDue,
                    calendar: calendar,
                    liveRatesPerUSD: liveRatesPerUSD
                ) ?? 0.0
                onOccurrence(firstDue, amount)
            }
            return
        }

        var currentDue = firstDue
        var guardCount = 0
        while currentDue < windowStart && guardCount < maxOccurrenceIterations {
            let next = calendar.startOfDay(for: payable.billingCycle.advance(date: currentDue, calendar: calendar))
            if let endDay, next > endDay {
                currentDue = next
                break
            }
            currentDue = next
            guardCount += 1
        }

        var count = 0
        while currentDue < windowEndExclusive &&
                (endDay == nil || currentDue <= endDay!) &&
                count < maxOccurrenceIterations {
            let amount = resolvedMainCurrencyAmount(
                for: payable,
                mainCurrency: mainCurrency,
                on: currentDue,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            ) ?? 0.0
            onOccurrence(currentDue, amount)
            currentDue = calendar.startOfDay(for: payable.billingCycle.advance(date: currentDue, calendar: calendar))
            count += 1
        }
    }

    // MARK: - Historical Spend & Price Changes

    private static func forEachHistoricalOccurrence(
        allPayables: [Payable],
        mainCurrency: String,
        today: Date,
        calendar: Calendar,
        liveRatesPerUSD: [String: Double]?,
        onOccurrence: (Payable, Date, Double) -> Void
    ) {
        let todayDay = calendar.startOfDay(for: today)
        for payable in allPayables {
            let startDay = calendar.startOfDay(for: payable.startDate)
            let statusCutoff: Date
            if payable.isPaused, let pausedAt = payable.pausedAt {
                statusCutoff = min(calendar.startOfDay(for: pausedAt), todayDay)
            } else if payable.isFinished, let finishedAt = payable.finishedAt {
                statusCutoff = min(calendar.startOfDay(for: finishedAt), todayDay)
            } else {
                statusCutoff = todayDay
            }

            let cutoffDate: Date
            if let endDate = payable.endDate {
                cutoffDate = min(statusCutoff, calendar.startOfDay(for: endDate))
            } else {
                cutoffDate = statusCutoff
            }

            if startDay > cutoffDate { continue }

            if !payable.isRecurring {
                let amount = resolvedMainCurrencyAmount(
                    for: payable,
                    mainCurrency: mainCurrency,
                    on: startDay,
                    calendar: calendar,
                    liveRatesPerUSD: liveRatesPerUSD
                ) ?? 0.0
                onOccurrence(payable, startDay, amount)
            } else {
                var currentDate = startDay
                var iterations = 0
                while currentDate <= cutoffDate && iterations < maxHistoricalIterations {
                    let amount = resolvedMainCurrencyAmount(
                        for: payable,
                        mainCurrency: mainCurrency,
                        on: currentDate,
                        calendar: calendar,
                        liveRatesPerUSD: liveRatesPerUSD
                    ) ?? 0.0
                    onOccurrence(payable, currentDate, amount)
                    currentDate = calendar.startOfDay(for: payable.billingCycle.advance(date: currentDate, calendar: calendar))
                    iterations += 1
                }
            }
        }
    }

    static func calculateHistoricalSpend(
        allPayables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> HistoricalSpendSummary {
        let currentYear = calendar.component(.year, from: today)
        let currentMonth = InsightsYearMonth(date: today, calendar: calendar)
        var paidThisMonth = 0.0
        var paidYtd = 0.0
        var paidAllTime = 0.0
        var count = 0

        forEachHistoricalOccurrence(
            allPayables: allPayables,
            mainCurrency: mainCurrency,
            today: today,
            calendar: calendar,
            liveRatesPerUSD: liveRatesPerUSD
        ) { _, date, amount in
            paidAllTime += amount
            if calendar.component(.year, from: date) == currentYear {
                paidYtd += amount
            }
            if InsightsYearMonth(date: date, calendar: calendar) == currentMonth {
                paidThisMonth += amount
            }
            count += 1
        }

        return HistoricalSpendSummary(
            paidThisMonth: paidThisMonth,
            paidYearToDate: paidYtd,
            paidAllTime: paidAllTime,
            totalPaymentsCount: count
        )
    }

    static func extractRecentPriceChanges(
        allPayables: [Payable],
        mainCurrency: String,
        limit: Int = 5,
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> [PriceChangeInsight] {
        guard limit > 0 else { return [] }
        var results: [PriceChangeInsight] = []

        for payable in allPayables {
            let normalized = normalizePriceHistory(payable.priceHistory, calendar: calendar)
            guard normalized.count >= 2 else { continue }
            let prev = normalized[normalized.count - 2]
            let curr = normalized[normalized.count - 1]

            let prevRaw = decimalToDouble(prev.amount)
            let currRaw = decimalToDouble(curr.amount)

            if prev.currencyCode.uppercased() == curr.currencyCode.uppercased(),
               abs(currRaw - prevRaw) < 0.0001 {
                continue
            }

            let prevMain = CurrencyConverter.convertIfAvailable(
                amount: prevRaw,
                from: prev.currencyCode,
                to: mainCurrency,
                liveRatesPerUSD: liveRatesPerUSD
            )
            let currMain = CurrencyConverter.convertIfAvailable(
                amount: currRaw,
                from: curr.currencyCode,
                to: mainCurrency,
                liveRatesPerUSD: liveRatesPerUSD
            )
            let deltaMain: Double? = if let prevMain, let currMain { currMain - prevMain } else { nil }

            results.append(
                PriceChangeInsight(
                    id: "\(payable.id.uuidString)-\(curr.effectiveDate.timeIntervalSince1970)",
                    payable: payable,
                    previousAmount: prevRaw,
                    previousCurrency: prev.currencyCode,
                    newAmount: currRaw,
                    newCurrency: curr.currencyCode,
                    deltaInMainCurrency: deltaMain,
                    effectiveDate: curr.effectiveDate,
                    billingCycleLabel: payable.isRecurring ? payable.billingCycle.displayName : "One-time",
                    billingCycleShortLabel: payable.isRecurring ? payable.billingCycle.shortLabel : "1x"
                )
            )
        }

        return Array(results.sorted { $0.effectiveDate > $1.effectiveDate }.prefix(limit))
    }

    // MARK: - Paused Savings & Expiring Soon

    static func calculatePausedAndExpiring(
        allPayables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        horizonDays: Int = 90,
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> PausedAndExpiringSummary {
        let todayDay = calendar.startOfDay(for: today)
        let paused = allPayables.filter { $0.isPaused && !$0.isFinished }
        let monthlySaved = paused.reduce(0.0) { total, payable in
            total + monthlyEquivalentCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: todayDay,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
        }

        let horizonEnd = calendar.date(byAdding: .day, value: horizonDays, to: todayDay) ?? todayDay
        let expiring = allPayables
            .filter { $0.isActive }
            .compactMap { payable -> ExpiringPayableInfo? in
                guard let rawEnd = payable.endDate else { return nil }
                let endDay = calendar.startOfDay(for: rawEnd)
                guard endDay >= todayDay && endDay <= horizonEnd else { return nil }
                let daysRemaining = calendar.dateComponents([.day], from: todayDay, to: endDay).day ?? 0
                return ExpiringPayableInfo(
                    payable: payable,
                    endDate: endDay,
                    daysRemaining: daysRemaining,
                    monthlyDropOff: monthlyEquivalentCost(
                        for: payable,
                        mainCurrency: mainCurrency,
                        today: todayDay,
                        calendar: calendar,
                        liveRatesPerUSD: liveRatesPerUSD
                    )
                )
            }
            .sorted { $0.endDate < $1.endDate }

        return PausedAndExpiringSummary(
            pausedCount: paused.count,
            monthlySavedFromPaused: monthlySaved,
            yearlySavedFromPaused: monthlySaved * 12.0,
            expiringSoon: expiring
        )
    }

    // MARK: - Top 5 Most Expensive

    static func estimateAnnualOrRemainingCost(
        for payable: Payable,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> (cost: Double, type: RankedCostType) {
        let todayDay = calendar.startOfDay(for: today)
        let lookupDate = activeLookupDate(for: payable, today: todayDay, calendar: calendar)
        let baseAmount = resolvedMainCurrencyAmount(
            for: payable,
            mainCurrency: mainCurrency,
            on: lookupDate,
            calendar: calendar,
            liveRatesPerUSD: liveRatesPerUSD
        ) ?? 0.0
        let endDay = payable.endDate.map { calendar.startOfDay(for: $0) }

        if !payable.isRecurring {
            if let endDay, endDay < todayDay {
                return (0.0, .oneTime)
            }
            return (baseAmount, .oneTime)
        }

        if let endDay {
            if endDay < todayDay {
                return (0.0, .remaining)
            }
            var currentDue = calendar.startOfDay(for: payable.nextDueDate)
            var guardCount = 0
            while currentDue < todayDay && currentDue <= endDay && guardCount < maxOccurrenceIterations {
                currentDue = calendar.startOfDay(for: payable.billingCycle.advance(date: currentDue, calendar: calendar))
                guardCount += 1
            }
            var total = 0.0
            var count = 0
            while currentDue <= endDay && count < maxOccurrenceIterations {
                total += resolvedMainCurrencyAmount(
                    for: payable,
                    mainCurrency: mainCurrency,
                    on: currentDue,
                    calendar: calendar,
                    liveRatesPerUSD: liveRatesPerUSD
                ) ?? 0.0
                count += 1
                currentDue = calendar.startOfDay(for: payable.billingCycle.advance(date: currentDue, calendar: calendar))
            }
            return (total, .remaining)
        }

        let annualized = scaleAmountForTimeframe(
            amountValue: baseAmount,
            billingCycle: payable.billingCycle,
            timeframe: .yearly,
            isRecurring: true
        )
        return (annualized, .annualized)
    }

    static func topExpensivePayables(
        activePayables: [Payable],
        limit: Int = 5,
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> [RankedPayable] {
        guard limit > 0 else { return [] }
        let ranked = activePayables.map { payable in
            let (cost, type) = estimateAnnualOrRemainingCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: today,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
            return RankedPayable(payable: payable, rankedCost: cost, costType: type)
        }
        return Array(
            ranked.sorted { lhs, rhs in
                if abs(lhs.rankedCost - rhs.rankedCost) > 0.0001 {
                    return lhs.rankedCost > rhs.rankedCost
                }
                return lhs.payable.title.localizedCaseInsensitiveCompare(rhs.payable.title) == .orderedAscending
            }.prefix(limit)
        )
    }

    // MARK: - Unconverted Currency Detection & Dashboard Summary

    static func countUnconvertedPayables(
        payables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> Int {
        let normalizedMain = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return payables.filter { payable in
            let lookupDate = activeLookupDate(for: payable, today: today, calendar: calendar)
            let resolved = resolvePriceEntry(for: lookupDate, payable: payable, calendar: calendar)
            let curr = resolved.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard curr != normalizedMain else { return false }
            return CurrencyConverter.convertIfAvailable(
                amount: resolved.amount,
                from: curr,
                to: normalizedMain,
                liveRatesPerUSD: liveRatesPerUSD
            ) == nil
        }.count
    }

    static func summarizeForDashboard(
        activePayables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> DashboardInsightsSummary {
        var monthlyTotal = 0.0
        var recurringCount = 0
        var categoryTotals: [String: Double] = [:]

        for payable in activePayables {
            guard payable.isRecurring else { continue }
            let monthly = monthlyEquivalentCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: today,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
            monthlyTotal += monthly
            recurringCount += 1
            if monthly > 0.0 {
                let categoryName = payable.category?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let key = categoryName.isEmpty ? "Uncategorized" : categoryName
                categoryTotals[key, default: 0.0] += monthly
            }
        }

        let topEntry = categoryTotals.max { $0.value < $1.value }
        return DashboardInsightsSummary(
            monthlyTotal: monthlyTotal,
            activeRecurringCount: recurringCount,
            topCategoryName: topEntry?.key,
            topCategoryAmount: topEntry?.value ?? 0.0
        )
    }

    // MARK: - YTD Comparison & Price Hike Impact

    static func calculateYtdComparison(
        allPayables: [Payable],
        mainCurrency: String,
        today: Date = Date(),
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> YtdComparisonSummary {
        let currentYear = calendar.component(.year, from: today)
        let previousYear = currentYear - 1
        let previousYearSameDate = calendar.startOfDay(
            for: calendar.date(byAdding: .year, value: -1, to: today) ?? today
        )

        var currentYtd = 0.0
        var previousSamePeriod = 0.0
        var previousFull = 0.0
        var currentByMonth = Array(repeating: 0.0, count: 12)
        var previousByMonth = Array(repeating: 0.0, count: 12)

        forEachHistoricalOccurrence(
            allPayables: allPayables,
            mainCurrency: mainCurrency,
            today: today,
            calendar: calendar,
            liveRatesPerUSD: liveRatesPerUSD
        ) { _, date, amount in
            let year = calendar.component(.year, from: date)
            let month = calendar.component(.month, from: date)
            guard (1...12).contains(month) else { return }
            if year == currentYear {
                currentYtd += amount
                currentByMonth[month - 1] += amount
            } else if year == previousYear {
                previousFull += amount
                previousByMonth[month - 1] += amount
                if date <= previousYearSameDate {
                    previousSamePeriod += amount
                }
            }
        }

        let activeRecurring = allPayables.filter { $0.isActive && $0.isRecurring }
        let currentMonthlyRunRate = activeRecurring.reduce(0.0) { total, payable in
            total + monthlyEquivalentCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: today,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
        }
        let originalMonthlyBaseline = activeRecurring.reduce(0.0) { total, payable in
            let normalized = normalizePriceHistory(payable.priceHistory, calendar: calendar)
            if let earliest = normalized.first,
               let earliestMain = CurrencyConverter.convertIfAvailable(
                   amount: decimalToDouble(earliest.amount),
                   from: earliest.currencyCode,
                   to: mainCurrency,
                   liveRatesPerUSD: liveRatesPerUSD
               ) {
                return total + scaleAmountForTimeframe(
                    amountValue: earliestMain,
                    billingCycle: payable.billingCycle,
                    timeframe: .monthly,
                    isRecurring: true
                )
            }
            return total + monthlyEquivalentCost(
                for: payable,
                mainCurrency: mainCurrency,
                today: today,
                calendar: calendar,
                liveRatesPerUSD: liveRatesPerUSD
            )
        }

        let ytdDelta = currentYtd - previousSamePeriod
        let ytdDeltaPct: Double? = previousSamePeriod > 0.0 ? (ytdDelta / previousSamePeriod) * 100.0 : nil
        let monthlyPoints = (1...12).map { month in
            YtdMonthComparisonPoint(
                monthNumber: month,
                currentYearAmount: currentByMonth[month - 1],
                previousYearAmount: previousByMonth[month - 1]
            )
        }

        return YtdComparisonSummary(
            currentYear: currentYear,
            previousYear: previousYear,
            currentYearYtdTotal: currentYtd,
            previousYearSamePeriodTotal: previousSamePeriod,
            previousYearFullTotal: previousFull,
            ytdDeltaAmount: ytdDelta,
            ytdDeltaPercent: ytdDeltaPct,
            monthlyComparison: monthlyPoints,
            currentMonthlyRunRate: currentMonthlyRunRate,
            originalMonthlyBaseline: originalMonthlyBaseline,
            annualizedHikeImpact: (currentMonthlyRunRate - originalMonthlyBaseline) * 12.0
        )
    }

    static func extractPriceHikeImpacts(
        allPayables: [Payable],
        mainCurrency: String,
        calendar: Calendar = .current,
        liveRatesPerUSD: [String: Double]? = nil
    ) -> [PriceHikeImpactItem] {
        var results: [PriceHikeImpactItem] = []
        for payable in allPayables {
            let normalized = normalizePriceHistory(payable.priceHistory, calendar: calendar)
            guard normalized.count >= 2 else { continue }
            let prev = normalized[normalized.count - 2]
            let curr = normalized[normalized.count - 1]
            let prevRaw = decimalToDouble(prev.amount)
            let currRaw = decimalToDouble(curr.amount)

            guard let prevMain = CurrencyConverter.convertIfAvailable(
                amount: prevRaw,
                from: prev.currencyCode,
                to: mainCurrency,
                liveRatesPerUSD: liveRatesPerUSD
            ),
            let currMain = CurrencyConverter.convertIfAvailable(
                amount: currRaw,
                from: curr.currencyCode,
                to: mainCurrency,
                liveRatesPerUSD: liveRatesPerUSD
            ),
            currMain > prevMain + 0.0001 else {
                continue
            }

            let prevMonthly = payable.isRecurring
                ? scaleAmountForTimeframe(amountValue: prevMain, billingCycle: payable.billingCycle, timeframe: .monthly, isRecurring: true)
                : prevMain
            let currMonthly = payable.isRecurring
                ? scaleAmountForTimeframe(amountValue: currMain, billingCycle: payable.billingCycle, timeframe: .monthly, isRecurring: true)
                : currMain
            let pct = prevMain > 0.0 ? ((currMain - prevMain) / prevMain) * 100.0 : 0.0
            let annualized = payable.isRecurring ? (currMonthly - prevMonthly) * 12.0 : (currMain - prevMain)

            results.append(
                PriceHikeImpactItem(
                    payable: payable,
                    previousMonthlyMain: prevMonthly,
                    currentMonthlyMain: currMonthly,
                    previousCycleRaw: prevRaw,
                    previousCycleCurrency: prev.currencyCode,
                    currentCycleRaw: currRaw,
                    currentCycleCurrency: curr.currencyCode,
                    percentChange: pct,
                    annualizedDeltaMain: annualized,
                    effectiveDate: curr.effectiveDate
                )
            )
        }
        return results.sorted { $0.annualizedDeltaMain > $1.annualizedDeltaMain }
    }

    // MARK: - Chart Display Helpers

    /// Maps full display names to concise horizontal-axis tick labels while preserving distinctness on collisions.
    static func compactAxisLabels(for displayNames: [String]) -> [String: String] {
        var uniqueNames: [String] = []
        var seen = Set<String>()
        for name in displayNames {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !seen.contains(trimmed) {
                seen.insert(trimmed)
                uniqueNames.append(trimmed)
            }
        }

        var candidates: [String: String] = [:]
        var candidateCounts: [String: Int] = [:]

        for name in uniqueNames {
            let candidate = shortenAxisLabelCandidate(name)
            candidates[name] = candidate
            candidateCounts[candidate.lowercased(), default: 0] += 1
        }

        var result: [String: String] = [:]
        for original in displayNames {
            let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = candidates[trimmed] ?? trimmed
            if (candidateCounts[candidate.lowercased()] ?? 0) == 1 && !candidate.isEmpty {
                result[original] = candidate
            } else {
                result[original] = trimmed
            }
        }
        return result
    }

    private static func shortenAxisLabelCandidate(_ name: String) -> String {
        guard !name.isEmpty else { return "" }
        let separators = ["&", "/", " - ", " – ", " — "]
        var firstSegment = name
        for sep in separators {
            if let range = firstSegment.range(of: sep) {
                firstSegment = String(firstSegment[..<range.lowerBound])
            }
        }
        if let andRange = firstSegment.range(of: " and ", options: .caseInsensitive) {
            firstSegment = String(firstSegment[..<andRange.lowerBound])
        }
        let cleaned = firstSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return name }
        let firstWord = cleaned.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? cleaned
        return firstWord.isEmpty ? name : firstWord
    }

    // MARK: - Private Helpers

    private static func computeTrend(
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
