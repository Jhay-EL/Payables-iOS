//
//  SpendingInsightsCalculator+BreakdownAndForecast.swift
//  Payables
//

import Foundation

extension SpendingInsightsCalculator {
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

}
