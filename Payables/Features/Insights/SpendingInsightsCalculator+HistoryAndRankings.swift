//
//  SpendingInsightsCalculator+HistoryAndRankings.swift
//  Payables
//

import Foundation

extension SpendingInsightsCalculator {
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

}
