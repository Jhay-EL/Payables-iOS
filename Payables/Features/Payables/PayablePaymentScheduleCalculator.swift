//
//  PayablePaymentScheduleCalculator.swift
//  Payables
//
//  Computes chronological payment history, fixed-term payment plans / installments,
//  and historical total paid using the exact scheduling and price-history rules
//  from Android Payables (ViewPayableScreen & Payable.kt).
//

import Foundation

public struct PayablePaymentScheduleItem: Identifiable, Hashable, Sendable {
    public enum Status: String, Hashable, Sendable {
        case paid
        case scheduled
    }

    public let installmentNumber: Int
    public let date: Date
    public let status: Status
    public let amount: Decimal
    public let currencyCode: String

    public var id: String {
        "\(installmentNumber)-\(Int(date.timeIntervalSince1970))-\(status.rawValue)"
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
    /// Ordered matching Android: Paid items (most recent first) followed by Scheduled items (chronological).
    public let items: [PayablePaymentScheduleItem]
    public let paidItems: [PayablePaymentScheduleItem]
    public let scheduledItems: [PayablePaymentScheduleItem]

    public let totalPaidAmount: Decimal
    public let totalPaidCurrencyCode: String

    public let remainingScheduledAmount: Decimal
    public let remainingScheduledCurrencyCode: String

    public let totalExpectedCount: Int
    public let statusBannerText: String?

    public var paidCount: Int { paidItems.count }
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

    /// Builds the full payment plan / history summary for a `Payable`, matching Android Payables logic.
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

        // 1. Build chronological payment items (matching ViewPayableScreen.calculatePaymentDates)
        var chronologicalItems: [PayablePaymentScheduleItem] = []

        if !payable.isRecurring {
            let isPaid = (paidThroughDay != nil && startDay <= paidThroughDay!)
            let excludedByInactiveCutoff = (eventCutoffDay != nil && startDay > eventCutoffDay! && !isPaid)
            if !excludedByInactiveCutoff {
                let isUpcoming = !isInactive && !isPaid && startDay > todayDay
                let resolved = resolvePrice(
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
                        status: isUpcoming ? .scheduled : .paid,
                        amount: resolved.amount,
                        currencyCode: resolved.currencyCode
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
                let isUpcoming = !isInactive && !isPaid && currentDay > todayDay
                let resolved = resolvePrice(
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
                        status: isUpcoming ? .scheduled : .paid,
                        amount: resolved.amount,
                        currencyCode: resolved.currencyCode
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

        // Order matching Android: Paid items (most recent first), followed by Scheduled items chronologically
        let paidItems = Array(chronologicalItems.filter { !$0.isUpcoming }.reversed())
        let scheduledItems = chronologicalItems.filter { $0.isUpcoming }
        let orderedItems = paidItems + scheduledItems

        // 2. Calculate Total Paid (matching ViewPayableScreen.calculateTotalPaid)
        let totalPaid = aggregateAmount(
            items: paidItems,
            payableCurrency: payable.currencyCode,
            defaultCurrency: defaultCurrency,
            rateTable: rateTable
        )

        // 3. Calculate Remaining Scheduled Total
        let remainingScheduled = aggregateAmount(
            items: scheduledItems,
            payableCurrency: payable.currencyCode,
            defaultCurrency: defaultCurrency,
            rateTable: rateTable
        )

        return PayablePaymentPlanSummary(
            kind: kind,
            items: orderedItems,
            paidItems: paidItems,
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
