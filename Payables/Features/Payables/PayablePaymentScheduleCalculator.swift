//
//  PayablePaymentScheduleCalculator.swift
//  Payables
//
//  Computes chronological payment history, fixed-term payment plans / installments,
//  and historical total paid using the exact scheduling and price-history rules
//  from Android Payables (ViewPayableScreen & Payable.kt), plus per-date manual
//  Paid / Not Paid status overrides.
//

import Foundation

public struct PayablePaymentScheduleItem: Identifiable, Hashable, Sendable {
    public enum Status: String, Hashable, Sendable {
        case paid
        case unpaid
        case scheduled
    }

    public let installmentNumber: Int
    public let date: Date
    public let status: Status
    public let amount: Decimal
    public let currencyCode: String
    public let isManuallyOverridden: Bool
    public let isAfterToday: Bool

    public var id: String {
        "\(installmentNumber)-\(Int(date.timeIntervalSince1970))"
    }

    public var isPaid: Bool {
        status == .paid
    }

    public var isUnpaid: Bool {
        status == .unpaid
    }

    public var isUpcoming: Bool {
        status == .scheduled
    }

    public var formattedAmount: String {
        amount.formatted(.currency(code: currencyCode))
    }
}

public struct PayablePaymentPlanSummary: Sendable {
    public enum Kind: Sendable {
        case paymentPlan      // Recurring with a fixed endDate (installments / finite term)
        case paymentHistory   // Ongoing recurring subscription (no endDate)
        case oneTime          // Single one-time payable
    }

    public let kind: Kind
    /// Ordered matching Android: Past/settled items (most recent first) followed by Scheduled items (chronological).
    public let items: [PayablePaymentScheduleItem]
    public let paidItems: [PayablePaymentScheduleItem]
    public let unpaidItems: [PayablePaymentScheduleItem]
    public let scheduledItems: [PayablePaymentScheduleItem]

    public let totalPaidAmount: Decimal
    public let totalPaidCurrencyCode: String

    public let remainingScheduledAmount: Decimal
    public let remainingScheduledCurrencyCode: String

    public let totalExpectedCount: Int
    public let statusBannerText: String?

    public var paidCount: Int { paidItems.count }
    public var unpaidCount: Int { unpaidItems.count }
    public var scheduledCount: Int { scheduledItems.count }

    public var completionProgress: Double {
        guard totalExpectedCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(paidCount) / Double(totalExpectedCount)))
    }

    public var formattedTotalPaid: String {
        totalPaidAmount.formatted(.currency(code: totalPaidCurrencyCode))
    }

    public var formattedRemainingScheduled: String {
        remainingScheduledAmount.formatted(.currency(code: remainingScheduledCurrencyCode))
    }

    public var sectionTitle: String {
        switch kind {
        case .paymentPlan: return "Payment Plan"
        case .paymentHistory: return "Payment History"
        case .oneTime: return "Payment"
        }
    }
}

enum PayablePaymentScheduleCalculator {
    private static let maxCycleIterations = 2_000

    /// Builds the full payment plan / history summary for a `Payable`, matching Android Payables logic
    /// and honoring any per-date manual Paid / Not Paid status overrides.
    static func buildSummary(
        for payable: Payable,
        defaultCurrency: String,
        rateTable: CachedExchangeRateTable? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> PayablePaymentPlanSummary {
        let todayDay = calendar.startOfDay(for: today)
        let startDay = calendar.startOfDay(for: payable.startDate)
        let plannedEndDay = payable.endDate.map { calendar.startOfDay(for: $0) }
        let paidThroughDay = resolveEffectivePaidThroughDay(
            for: payable,
            todayDay: todayDay,
            startDay: startDay,
            calendar: calendar
        )
        let normalizedHistory = normalizePriceHistory(payable.priceHistory, calendar: calendar)
        let statusOverrides = payable.paymentStatusOverrides

        let isInactive = payable.isPaused || payable.isFinished
        let eventCutoffDay: Date? = {
            if payable.isFinished {
                return payable.finishedAt.map { calendar.startOfDay(for: $0) } ?? todayDay
            } else if payable.isPaused {
                return payable.pausedAt.map { calendar.startOfDay(for: $0) } ?? todayDay
            } else {
                return nil
            }
        }()

        let statusBanner: String? = {
            if payable.isFinished {
                return "Finished — no further payments"
            } else if payable.isPaused {
                return "Paused — no upcoming payments"
            } else {
                return nil
            }
        }()

        let kind: PayablePaymentPlanSummary.Kind = {
            if !payable.isRecurring {
                return .oneTime
            } else if payable.endDate != nil {
                return .paymentPlan
            } else {
                return .paymentHistory
            }
        }()

        func resolveItemStatus(
            for date: Date,
            dateDay: Date,
            defaultUpcoming: Bool
        ) -> (status: PayablePaymentScheduleItem.Status, isOverridden: Bool) {
            let key = Payable.paymentDayKey(for: date, calendar: calendar)
            if let overrideValue = statusOverrides[key] {
                switch overrideValue {
                case .paid: return (.paid, true)
                case .unpaid: return (.unpaid, true)
                }
            }
            return (defaultUpcoming ? .scheduled : .paid, false)
        }

        // 1. Build chronological payment items (matching ViewPayableScreen.calculatePaymentDates)
        var chronologicalItems: [PayablePaymentScheduleItem] = []

        if !payable.isRecurring {
            let key = Payable.paymentDayKey(for: payable.startDate, calendar: calendar)
            let hasExplicitOverride = statusOverrides[key] != nil
            let isPaid = (paidThroughDay != nil && startDay <= paidThroughDay!)
            let excludedByInactiveCutoff = (eventCutoffDay != nil && startDay > eventCutoffDay! && !isPaid && !hasExplicitOverride)
            if !excludedByInactiveCutoff {
                let defaultUpcoming = !isInactive && !isPaid && startDay > todayDay
                let resolvedStatus = resolveItemStatus(
                    for: payable.startDate,
                    dateDay: startDay,
                    defaultUpcoming: defaultUpcoming
                )
                let resolvedPrice = resolvePrice(
                    for: startDay,
                    fallbackAmount: payable.amount,
                    fallbackCurrency: payable.currencyCode,
                    normalizedHistory: normalizedHistory,
                    calendar: calendar
                )
                chronologicalItems.append(
                    PayablePaymentScheduleItem(
                        installmentNumber: 1,
                        date: payable.startDate,
                        status: resolvedStatus.status,
                        amount: resolvedPrice.amount,
                        currencyCode: resolvedPrice.currencyCode,
                        isManuallyOverridden: resolvedStatus.isOverridden,
                        isAfterToday: startDay > todayDay
                    )
                )
            }
        } else {
            let baseEndDay: Date = {
                if let eventCutoffDay {
                    if let plannedEndDay, plannedEndDay < eventCutoffDay {
                        return plannedEndDay
                    }
                    return eventCutoffDay
                } else if let plannedEndDay {
                    return plannedEndDay
                } else {
                    return todayDay
                }
            }()

            let effectiveEndDay: Date = {
                if !payable.isPaused, let paidThroughDay, paidThroughDay > baseEndDay {
                    if let plannedEndDay, paidThroughDay > plannedEndDay {
                        return plannedEndDay
                    }
                    return paidThroughDay
                }
                return baseEndDay
            }()

            var currentDate = payable.startDate
            var index = 1
            while calendar.startOfDay(for: currentDate) <= effectiveEndDay && index <= maxCycleIterations {
                let currentDay = calendar.startOfDay(for: currentDate)
                let isPaid = (paidThroughDay != nil && currentDay <= paidThroughDay!)
                let defaultUpcoming = !isInactive && !isPaid && currentDay > todayDay
                let resolvedStatus = resolveItemStatus(
                    for: currentDate,
                    dateDay: currentDay,
                    defaultUpcoming: defaultUpcoming
                )
                let resolvedPrice = resolvePrice(
                    for: currentDay,
                    fallbackAmount: payable.amount,
                    fallbackCurrency: payable.currencyCode,
                    normalizedHistory: normalizedHistory,
                    calendar: calendar
                )
                chronologicalItems.append(
                    PayablePaymentScheduleItem(
                        installmentNumber: index,
                        date: currentDate,
                        status: resolvedStatus.status,
                        amount: resolvedPrice.amount,
                        currencyCode: resolvedPrice.currencyCode,
                        isManuallyOverridden: resolvedStatus.isOverridden,
                        isAfterToday: currentDay > todayDay
                    )
                )
                let next = payable.billingCycle.advance(date: currentDate, calendar: calendar)
                if calendar.startOfDay(for: next) <= currentDay {
                    break
                }
                currentDate = next
                index += 1
            }
        }

        // Order matching Android:
        // Past / manually marked items (Paid & Not Paid) keep reverse-chronological order so
        // toggling a date between Paid and Not Paid never jumps its position, followed by
        // Scheduled items chronologically.
        let historyItems = Array(chronologicalItems.filter { !$0.isUpcoming }.reversed())
        let scheduledItems = chronologicalItems.filter { $0.isUpcoming }
        let orderedItems = historyItems + scheduledItems

        let paidItems = historyItems.filter { $0.isPaid }
        let unpaidItems = historyItems.filter { $0.isUnpaid }

        // 2. Calculate Total Paid (strictly Paid items; excludes any date marked Not Paid)
        let activeCurrency = payable.activeCurrencyCode
        let totalPaid = aggregateAmount(
            items: paidItems,
            payableCurrency: activeCurrency,
            defaultCurrency: defaultCurrency,
            rateTable: rateTable
        )

        // 3. Calculate Remaining Total (Scheduled + Unpaid installments)
        let remainingItems = unpaidItems + scheduledItems
        let remainingScheduled = aggregateAmount(
            items: remainingItems,
            payableCurrency: activeCurrency,
            defaultCurrency: defaultCurrency,
            rateTable: rateTable
        )

        return PayablePaymentPlanSummary(
            kind: kind,
            items: orderedItems,
            paidItems: paidItems,
            unpaidItems: unpaidItems,
            scheduledItems: scheduledItems,
            totalPaidAmount: totalPaid.amount,
            totalPaidCurrencyCode: totalPaid.currencyCode,
            remainingScheduledAmount: remainingScheduled.amount,
            remainingScheduledCurrencyCode: remainingScheduled.currencyCode,
            totalExpectedCount: chronologicalItems.count,
            statusBannerText: statusBanner
        )
    }

    // MARK: - Internal Helpers

    private static func resolveEffectivePaidThroughDay(
        for payable: Payable,
        todayDay: Date,
        startDay: Date,
        calendar: Calendar
    ) -> Date? {
        if let explicit = payable.paidThroughDate {
            return calendar.startOfDay(for: explicit)
        }

        // Backward-compatibility for existing iOS payables marked paid before `paidThroughDate` existed:
        // only infer paid-through if nextDueDate was genuinely advanced beyond the expected next due date.
        if payable.isRecurring && !payable.isPaused && !payable.isFinished {
            let expectedNextDue = calendar.startOfDay(
                for: payable.billingCycle.calculateNextDueDate(
                    from: payable.startDate,
                    relativeTo: todayDay,
                    calendar: calendar
                )
            )
            let actualNextDue = calendar.startOfDay(for: payable.nextDueDate)
            if actualNextDue > expectedNextDue {
                let previousCycle = calendar.startOfDay(
                    for: payable.billingCycle.stepBack(date: payable.nextDueDate, calendar: calendar)
                )
                if previousCycle >= todayDay && previousCycle >= startDay {
                    return previousCycle
                }
            }
        }

        if !payable.isRecurring && payable.isFinished {
            return startDay
        }

        return nil
    }

    private static func normalizePriceHistory(
        _ entries: [PayablePriceHistoryEntry],
        calendar: Calendar
    ) -> [(day: Date, entry: PayablePriceHistoryEntry)] {
        guard !entries.isEmpty else { return [] }
        var byDay: [Date: PayablePriceHistoryEntry] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.effectiveDate)
            byDay[day] = entry
        }
        return byDay
            .map { (day: $0.key, entry: $0.value) }
            .sorted { $0.day < $1.day }
    }

    private static func resolvePrice(
        for targetDay: Date,
        fallbackAmount: Decimal,
        fallbackCurrency: String,
        normalizedHistory: [(day: Date, entry: PayablePriceHistoryEntry)],
        calendar: Calendar
    ) -> (amount: Decimal, currencyCode: String) {
        guard !normalizedHistory.isEmpty else {
            return (fallbackAmount, fallbackCurrency)
        }
        if let matched = normalizedHistory.last(where: { $0.day <= targetDay }) {
            return (matched.entry.amount, matched.entry.currencyCode)
        }
        let first = normalizedHistory[0].entry
        return (first.amount, first.currencyCode)
    }

    private static func aggregateAmount(
        items: [PayablePaymentScheduleItem],
        payableCurrency: String,
        defaultCurrency: String,
        rateTable: CachedExchangeRateTable?
    ) -> (amount: Decimal, currencyCode: String) {
        let normalizedPayable = payableCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedDefault = defaultCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        guard !items.isEmpty else {
            let emptyCurrency = (normalizedPayable != normalizedDefault &&
                                 CurrencyConverter.convertDecimalIfAvailable(
                                     amount: 1,
                                     from: normalizedPayable,
                                     to: normalizedDefault,
                                     rateTable: rateTable
                                 ) != nil)
                ? normalizedDefault
                : normalizedPayable
            return (0, emptyCurrency)
        }

        let hasForeignEntry = items.contains {
            $0.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != normalizedDefault
        }

        if hasForeignEntry {
            var convertedSum: Decimal = 0
            var allConverted = true
            for item in items {
                let code = item.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if code == normalizedDefault {
                    convertedSum += item.amount
                } else if let converted = CurrencyConverter.convertDecimalIfAvailable(
                    amount: item.amount,
                    from: code,
                    to: normalizedDefault,
                    rateTable: rateTable
                ) {
                    convertedSum += converted
                } else {
                    allConverted = false
                    break
                }
            }
            if allConverted {
                return (convertedSum, normalizedDefault)
            }
        }

        var nativeSum: Decimal = 0
        for item in items {
            let code = item.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if code == normalizedPayable {
                nativeSum += item.amount
            } else if let converted = CurrencyConverter.convertDecimalIfAvailable(
                amount: item.amount,
                from: code,
                to: normalizedPayable,
                rateTable: rateTable
            ) {
                nativeSum += converted
            } else {
                nativeSum += item.amount
            }
        }
        return (nativeSum, normalizedPayable)
    }
}
