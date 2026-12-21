//
//  PayableFilter.swift
//  Payables
//
//  Shared filtering and date-range helpers matching Android Payables logic.
//

import Foundation

/// Defines the active scope for the Payables list view, matching Android's Dashboard -> Payables navigation.
enum PayableFilter: Hashable, Identifiable {
    case all
    case thisWeek
    case thisMonth
    case paused
    case finished
    case category(id: UUID, name: String)

    var id: String {
        switch self {
        case .all: return "all"
        case .thisWeek: return "thisWeek"
        case .thisMonth: return "thisMonth"
        case .paused: return "paused"
        case .finished: return "finished"
        case .category(let id, _): return "category-\(id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case .all: return "All"
        case .thisWeek: return "This Week"
        case .thisMonth: return "This Month"
        case .paused: return "Paused"
        case .finished: return "Finished"
        case .category(_, let name): return name
        }
    }

    var totalHeaderTitle: String {
        switch self {
        case .paused: return "Paused Payables"
        case .finished: return "Finished Payables"
        default: return "Total Payable"
        }
    }

    var defaultTotalSubtitle: String {
        switch self {
        case .all: return "Monthly expenses"
        case .thisWeek: return "Due this week"
        case .thisMonth: return "Due this month"
        case .paused: return "Paused expenses"
        case .finished: return "Completed expenses"
        case .category: return "Category total"
        }
    }

    var isPausedList: Bool {
        if case .paused = self { return true }
        return false
    }

    var isFinishedList: Bool {
        if case .finished = self { return true }
        return false
    }

    var categoryID: UUID? {
        if case .category(let id, _) = self { return id }
        return nil
    }

    /// Filters a list of payables according to this scope.
    func apply(to payables: [Payable], now: Date = Date(), calendar: Calendar = .current) -> [Payable] {
        switch self {
        case .all:
            return payables.filter { $0.isActive }
        case .thisWeek:
            return payables.filter { $0.isActive && $0.isDueThisWeek(relativeTo: now, calendar: calendar) }
        case .thisMonth:
            return payables.filter { $0.isActive && $0.isDueThisMonth(relativeTo: now, calendar: calendar) }
        case .paused:
            return payables.filter { $0.isPaused && !$0.isFinished }
        case .finished:
            return payables.filter { $0.isFinished }
        case .category(let id, _):
            return payables.filter { $0.isActive && $0.category?.id == id }
        }
    }
}

extension Payable {
    /// Active payables are neither paused nor finished.
    var isActive: Bool {
        !isPaused && !isFinished
    }

    /// True if `nextDueDate` falls between today (inclusive) and today + 6 days (inclusive), matching Android.
    func isDueThisWeek(relativeTo referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        let startOfToday = calendar.startOfDay(for: referenceDate)
        guard let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfToday) else { return false }
        let dueDay = calendar.startOfDay(for: nextDueDate)
        return dueDay >= startOfToday && dueDay <= endOfWeek
    }

    /// True if `nextDueDate` falls between today (inclusive) and the last day of the current month (inclusive), matching Android.
    func isDueThisMonth(relativeTo referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        let startOfToday = calendar.startOfDay(for: referenceDate)
        guard let monthInterval = calendar.dateInterval(of: .month, for: startOfToday),
              let endOfMonth = calendar.date(byAdding: .day, value: -1, to: monthInterval.end) else {
            return false
        }
        let dueDay = calendar.startOfDay(for: nextDueDate)
        return dueDay >= startOfToday && dueDay <= calendar.startOfDay(for: endOfMonth)
    }

    /// Converts the active-cycle bill amount into the target currency.
    func convertedAmount(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal {
        let active = activePriceEntry()
        return CurrencyConverter.convert(
            amount: active.amount,
            from: active.currencyCode,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Converts the active-cycle bill amount into the target currency, returning `nil` when no rate is available.
    func convertedAmountIfAvailable(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal? {
        let active = activePriceEntry()
        return CurrencyConverter.convertDecimalIfAvailable(
            amount: active.amount,
            from: active.currencyCode,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Previews what the next due date will be if marked as paid (returns nil if this payment finishes the payable).
    func previewNextDueDateAfterPayment(calendar: Calendar = .current) -> Date? {
        guard isRecurring else { return nil }
        let nextDate = billingCycle.advance(date: nextDueDate, calendar: calendar)
        if let end = endDate, calendar.startOfDay(for: nextDate) > calendar.startOfDay(for: end) {
            return nil
        }
        return nextDate
    }
}
