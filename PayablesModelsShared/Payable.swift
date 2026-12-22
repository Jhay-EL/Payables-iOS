//
//  Payable.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData
import SwiftUI

struct PayablePriceHistoryEntry: Codable, Hashable, Identifiable {
    var id: TimeInterval { effectiveDate.timeIntervalSince1970 }
    var effectiveDate: Date
    var amount: Decimal
    var currencyCode: String
}

public enum PayablePaymentStatusOverride: String, Codable, Hashable, Sendable {
    case paid
    case unpaid
}

@Model
final class Payable {
    var id: UUID = UUID()
    var title: String = ""
    var planDetails: String = ""
    var amount: Decimal = 0.0
    var currencyCode: String = "USD"
    var billingCycleRaw: String = BillingCycle.monthly.rawValue
    var startDate: Date = Date()
    var nextDueDate: Date = Date()
    var endDate: Date? = nil
    var paidThroughDate: Date? = nil
    var isRecurring: Bool = true
    var isPaused: Bool = false
    var pausedAt: Date? = nil
    var isFinished: Bool = false
    var finishedAt: Date? = nil
    var notes: String = ""
    var websiteURLString: String = ""
    var iconName: String = "creditcard.fill"
    var customIconFileName: String? = nil
    @Attribute(.externalStorage) var customIconData: Data? = nil
    var brandColorsCSV: String? = nil
    var hexColor: String = "#007AFF"
    var priceHistoryData: Data? = nil
    var paymentStatusOverridesData: Data? = nil
    var notificationDismissedAt: Date? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var category: Category?
    var paymentMethod: PaymentMethod?

    /// In-memory memoization box for JSON-encoded history/override blobs to avoid
    /// repeating `JSONDecoder().decode` on every SwiftUI scroll frame or sort comparison.
    private final class DecodedBlobCache {
        var lastPriceHistoryData: Data?
        var decodedPriceHistory: [PayablePriceHistoryEntry] = []
        var lastOverridesData: Data?
        var decodedOverrides: [String: PayablePaymentStatusOverride] = [:]
    }

    @Transient private var decodedCache = DecodedBlobCache()

    init(
        id: UUID = UUID(),
        title: String,
        planDetails: String = "",
        amount: Decimal,
        currencyCode: String = "USD",
        billingCycle: BillingCycle = .monthly,
        startDate: Date = Date(),
        endDate: Date? = nil,
        paidThroughDate: Date? = nil,
        isRecurring: Bool = true,
        isPaused: Bool = false,
        isFinished: Bool = false,
        notes: String = "",
        websiteURLString: String = "",
        iconName: String = "creditcard.fill",
        customIconFileName: String? = nil,
        customIconData: Data? = nil,
        brandColorsCSV: String? = nil,
        hexColor: String = "#007AFF",
        priceHistoryData: Data? = nil,
        paymentStatusOverridesData: Data? = nil,
        category: Category? = nil,
        paymentMethod: PaymentMethod? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.planDetails = planDetails
        self.amount = amount
        self.currencyCode = currencyCode
        self.billingCycleRaw = billingCycle.rawValue
        self.startDate = startDate
        self.endDate = isRecurring ? endDate : nil
        self.paidThroughDate = paidThroughDate
        self.isRecurring = isRecurring
        self.isPaused = isPaused
        self.isFinished = isFinished
        self.notes = notes
        self.websiteURLString = websiteURLString
        self.iconName = iconName
        self.customIconFileName = customIconFileName
        #if !os(watchOS)
        self.customIconData = customIconData ?? CustomIconsStore.shared.loadPNGData(fileName: customIconFileName)
        #else
        self.customIconData = customIconData
        #endif
        self.brandColorsCSV = brandColorsCSV
        self.hexColor = hexColor
        self.priceHistoryData = priceHistoryData
        self.paymentStatusOverridesData = paymentStatusOverridesData
        self.category = category
        self.paymentMethod = paymentMethod
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.nextDueDate = Self.resolveDisplayDueDate(
            startDate: startDate,
            cycle: billingCycle,
            isRecurring: isRecurring,
            endDate: isRecurring ? endDate : nil,
            paidThroughDate: paidThroughDate
        )
    }

    // MARK: - Computed Properties

    var priceHistory: [PayablePriceHistoryEntry] {
        get {
            guard let data = priceHistoryData else {
                if decodedCache.lastPriceHistoryData != nil {
                    decodedCache.lastPriceHistoryData = nil
                    decodedCache.decodedPriceHistory = []
                }
                return []
            }
            if decodedCache.lastPriceHistoryData == data {
                return decodedCache.decodedPriceHistory
            }
            let decoded = (try? JSONDecoder().decode([PayablePriceHistoryEntry].self, from: data)) ?? []
            decodedCache.lastPriceHistoryData = data
            decodedCache.decodedPriceHistory = decoded
            return decoded
        }
        set {
            let sorted = newValue.sorted { $0.effectiveDate < $1.effectiveDate }
            if sorted.isEmpty {
                priceHistoryData = nil
                decodedCache.lastPriceHistoryData = nil
                decodedCache.decodedPriceHistory = []
            } else {
                let encoded = try? JSONEncoder().encode(sorted)
                priceHistoryData = encoded
                decodedCache.lastPriceHistoryData = encoded
                decodedCache.decodedPriceHistory = encoded != nil ? sorted : []
            }
        }
    }

    var paymentStatusOverrides: [String: PayablePaymentStatusOverride] {
        get {
            guard let data = paymentStatusOverridesData else {
                if decodedCache.lastOverridesData != nil {
                    decodedCache.lastOverridesData = nil
                    decodedCache.decodedOverrides = [:]
                }
                return [:]
            }
            if decodedCache.lastOverridesData == data {
                return decodedCache.decodedOverrides
            }
            let decoded = (try? JSONDecoder().decode([String: PayablePaymentStatusOverride].self, from: data)) ?? [:]
            decodedCache.lastOverridesData = data
            decodedCache.decodedOverrides = decoded
            return decoded
        }
        set {
            if newValue.isEmpty {
                paymentStatusOverridesData = nil
                decodedCache.lastOverridesData = nil
                decodedCache.decodedOverrides = [:]
            } else {
                let encoded = try? JSONEncoder().encode(newValue)
                paymentStatusOverridesData = encoded
                decodedCache.lastOverridesData = encoded
                decodedCache.decodedOverrides = encoded != nil ? newValue : [:]
            }
        }
    }

    public static func paymentDayKey(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    public func setPaymentStatus(
        _ overrideStatus: PayablePaymentStatusOverride?,
        for date: Date,
        calendar: Calendar = .current
    ) {
        let key = Self.paymentDayKey(for: date, calendar: calendar)
        var updated = paymentStatusOverrides
        if let overrideStatus {
            updated[key] = overrideStatus
        } else {
            updated.removeValue(forKey: key)
        }
        paymentStatusOverrides = updated
        updatedAt = Date()
    }

    var billingCycle: BillingCycle {
        get { BillingCycle(rawValue: billingCycleRaw) ?? .monthly }
        set { billingCycleRaw = newValue.rawValue }
    }

    var color: Color {
        Color(hex: hexColor)
    }

    var brandColorHexes: [String] {
        get {
            guard let csv = brandColorsCSV, !csv.isEmpty else { return [] }
            return csv
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        set {
            let cleaned = newValue
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            brandColorsCSV = cleaned.isEmpty ? nil : cleaned.joined(separator: ",")
        }
    }

    // MARK: - Active Price & Price History Logic (Android Parity)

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

    /// Resolves the price history entry effective on `date`, matching Android `Payable.resolvePriceEntryForDate`.
    static func resolvePriceEntry(
        for date: Date,
        fallbackAmount: Decimal,
        fallbackCurrencyCode: String,
        priceHistory: [PayablePriceHistoryEntry],
        calendar: Calendar = .current
    ) -> PayablePriceHistoryEntry {
        let targetDay = calendar.startOfDay(for: date)
        guard !priceHistory.isEmpty else {
            return PayablePriceHistoryEntry(
                effectiveDate: targetDay,
                amount: fallbackAmount,
                currencyCode: fallbackCurrencyCode
            )
        }
        let normalized = normalizePriceHistory(priceHistory, calendar: calendar)
        if let matched = normalized.last(where: { calendar.startOfDay(for: $0.effectiveDate) <= targetDay }) {
            return matched
        }
        return normalized[0]
    }

    /// Applies a price change effective on `effectiveDate` (or clears history when `effectiveDate == nil` for "All payments").
    static func applyPriceChange(
        existingStartDate: Date,
        existingAmount: Decimal,
        existingCurrencyCode: String,
        existingPriceHistory: [PayablePriceHistoryEntry],
        newAmount: Decimal,
        newCurrencyCode: String,
        effectiveDate: Date?,
        calendar: Calendar = .current
    ) -> [PayablePriceHistoryEntry] {
        guard let effectiveDate else { return [] }
        let effectiveDay = calendar.startOfDay(for: effectiveDate)
        let existingStartDay = calendar.startOfDay(for: existingStartDate)

        var updated = normalizePriceHistory(existingPriceHistory, calendar: calendar)
        if updated.isEmpty && existingStartDay < effectiveDay {
            updated.append(
                PayablePriceHistoryEntry(
                    effectiveDate: existingStartDay,
                    amount: existingAmount,
                    currencyCode: existingCurrencyCode
                )
            )
        }
        updated.removeAll { calendar.startOfDay(for: $0.effectiveDate) >= effectiveDay }
        updated.append(
            PayablePriceHistoryEntry(
                effectiveDate: effectiveDay,
                amount: newAmount,
                currencyCode: newCurrencyCode
            )
        )
        return normalizePriceHistory(updated, calendar: calendar)
    }

    /// Rebases existing price history when the billing start date moves earlier or later.
    static func rebaseInitialHistoryDate(
        _ priceHistory: [PayablePriceHistoryEntry],
        oldStartDate: Date,
        newStartDate: Date,
        calendar: Calendar = .current
    ) -> [PayablePriceHistoryEntry] {
        let oldStartDay = calendar.startOfDay(for: oldStartDate)
        let newStartDay = calendar.startOfDay(for: newStartDate)
        guard !priceHistory.isEmpty, oldStartDay != newStartDay else { return priceHistory }

        let normalized = normalizePriceHistory(priceHistory, calendar: calendar)
        guard !normalized.isEmpty else { return [] }

        if newStartDay < oldStartDay {
            var updated = normalized
            let first = updated[0]
            if calendar.startOfDay(for: first.effectiveDate) >= oldStartDay {
                updated[0] = PayablePriceHistoryEntry(
                    effectiveDate: newStartDay,
                    amount: first.amount,
                    currencyCode: first.currencyCode
                )
            }
            return normalizePriceHistory(updated, calendar: calendar)
        }

        // Moving startDate forward: collapse history <= newStartDay into the active entry at start
        let activeAtNewStart = normalized.last {
            calendar.startOfDay(for: $0.effectiveDate) <= newStartDay
        } ?? normalized[0]
        let futureEntries = normalized.filter {
            calendar.startOfDay(for: $0.effectiveDate) > newStartDay
        }
        guard !futureEntries.isEmpty else { return [] }
        let startEntry = PayablePriceHistoryEntry(
            effectiveDate: newStartDay,
            amount: activeAtNewStart.amount,
            currencyCode: activeAtNewStart.currencyCode
        )
        return normalizePriceHistory([startEntry] + futureEntries, calendar: calendar)
    }

    /// Computes the persisted price history on save, matching Android `Payable.resolveUpdatedPriceHistoryOnSave`.
    static func resolveUpdatedPriceHistoryOnSave(
        isRecurring: Bool,
        oldStartDate: Date,
        newStartDate: Date,
        oldAmount: Decimal,
        oldCurrencyCode: String,
        existingPriceHistory: [PayablePriceHistoryEntry],
        newAmount: Decimal,
        newCurrencyCode: String,
        applyPriceChangeOption: Bool,
        effectiveDate: Date?,
        endDate: Date? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [PayablePriceHistoryEntry] {
        let todayDay = calendar.startOfDay(for: today)
        let newStartDay = calendar.startOfDay(for: newStartDate)
        if !isRecurring || newStartDay > todayDay {
            return []
        }

        let endDay = endDate.map { calendar.startOfDay(for: $0) }
        let rebased = rebaseInitialHistoryDate(
            existingPriceHistory,
            oldStartDate: oldStartDate,
            newStartDate: newStartDate,
            calendar: calendar
        ).filter { entry in
            guard let endDay else { return true }
            return calendar.startOfDay(for: entry.effectiveDate) <= endDay
        }

        if !applyPriceChangeOption {
            if rebased.count == 1,
               let only = rebased.first,
               only.amount == newAmount,
               only.currencyCode.uppercased() == newCurrencyCode.uppercased() {
                return []
            }
            return rebased
        }

        guard let effectiveDate else { return [] }

        var boundedEffectiveDay = max(calendar.startOfDay(for: effectiveDate), newStartDay)
        if let endDay, boundedEffectiveDay > endDay {
            boundedEffectiveDay = endDay
        }

        let updated = applyPriceChange(
            existingStartDate: newStartDay,
            existingAmount: oldAmount,
            existingCurrencyCode: oldCurrencyCode,
            existingPriceHistory: rebased,
            newAmount: newAmount,
            newCurrencyCode: newCurrencyCode,
            effectiveDate: boundedEffectiveDay,
            calendar: calendar
        )
        if updated.count == 1,
           let only = updated.first,
           calendar.startOfDay(for: only.effectiveDate) <= newStartDay,
           only.amount == newAmount,
           only.currencyCode.uppercased() == newCurrencyCode.uppercased() {
            return []
        }
        return updated
    }

    /// Returns the most recent billing cycle date on or before `today` (clamped by `endDate`).
    static func latestCycleDateOnOrBefore(
        startDate: Date,
        cycle: BillingCycle,
        isRecurring: Bool = true,
        endDate: Date? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let startDay = calendar.startOfDay(for: startDate)
        let todayDay = calendar.startOfDay(for: today)
        if startDay > todayDay { return nil }
        if !isRecurring { return startDay }

        let endDay = endDate.map { calendar.startOfDay(for: $0) }
        var current = startDay
        for _ in 0..<5_000 {
            let next = calendar.startOfDay(for: cycle.advance(date: current, calendar: calendar))
            if next <= current || next > todayDay {
                return current
            }
            if let endDay, next > endDay {
                return current
            }
            current = next
        }
        return current
    }

    /// Resolves the due/billing date for UI display without advancing one-time payables,
    /// skipping cycles already paid via `paidThroughDate`, and without advancing past `endDate`.
    static func resolveDisplayDueDate(
        startDate: Date,
        cycle: BillingCycle,
        isRecurring: Bool = true,
        endDate: Date? = nil,
        today: Date = Date(),
        paidThroughDate: Date? = nil,
        calendar: Calendar = .current
    ) -> Date {
        guard isRecurring else { return startDate }
        let startDay = calendar.startOfDay(for: startDate)
        let endDay = endDate.map { calendar.startOfDay(for: $0) }
        if let endDay, endDay <= startDay { return startDate }

        let todayDay = calendar.startOfDay(for: today)
        let paidThroughDay = paidThroughDate.map { calendar.startOfDay(for: $0) }
        var current = startDate
        for _ in 0..<5_000 {
            let currentDay = calendar.startOfDay(for: current)
            let shouldAdvance = currentDay < todayDay || (paidThroughDay != nil && currentDay <= paidThroughDay!)
            guard shouldAdvance else { break }
            let candidate = cycle.advance(date: current, calendar: calendar)
            let candidateDay = calendar.startOfDay(for: candidate)
            if candidateDay <= currentDay { break }
            if let endDay, candidateDay > endDay {
                return current
            }
            current = candidate
        }
        return current
    }

    /// Clamps a candidate effective date to `[startDate, endDate]`.
    static func clampEffectiveDate(
        _ candidate: Date,
        startDate: Date,
        endDate: Date?,
        calendar: Calendar = .current
    ) -> Date {
        let startDay = calendar.startOfDay(for: startDate)
        var clamped = max(calendar.startOfDay(for: candidate), startDay)
        if let endDate {
            let endDay = calendar.startOfDay(for: endDate)
            if clamped > endDay {
                clamped = endDay
            }
        }
        return clamped
    }

    func activeLookupDate(today: Date = Date(), calendar: Calendar = .current) -> Date {
        let todayDay = calendar.startOfDay(for: today)
        if let endDate {
            let endDay = calendar.startOfDay(for: endDate)
            if todayDay > endDay {
                return endDay
            }
        }
        return todayDay
    }

    func activePriceEntry(on date: Date = Date(), calendar: Calendar = .current) -> PayablePriceHistoryEntry {
        let lookupDate = activeLookupDate(today: date, calendar: calendar)
        guard priceHistoryData != nil else {
            return PayablePriceHistoryEntry(
                effectiveDate: lookupDate,
                amount: amount,
                currencyCode: currencyCode
            )
        }
        return Self.resolvePriceEntry(
            for: lookupDate,
            fallbackAmount: amount,
            fallbackCurrencyCode: currencyCode,
            priceHistory: priceHistory,
            calendar: calendar
        )
    }

    var activeAmount: Decimal {
        guard priceHistoryData != nil else { return amount }
        return activePriceEntry().amount
    }

    var activeCurrencyCode: String {
        guard priceHistoryData != nil else { return currencyCode }
        return activePriceEntry().currencyCode
    }

    /// Returns the next future scheduled price change entry (if any exists before `endDate` and differs from the active price).
    func nextScheduledPriceChange(
        after date: Date = Date(),
        calendar: Calendar = .current
    ) -> PayablePriceHistoryEntry? {
        guard !isPaused, !isFinished else { return nil }
        let history = priceHistory
        guard !history.isEmpty else { return nil }
        let todayDay = calendar.startOfDay(for: date)
        let endDay = endDate.map { calendar.startOfDay(for: $0) }
        let normalized = Self.normalizePriceHistory(history, calendar: calendar)
        guard let nextEntry = normalized.first(where: { entry in
            let entryDay = calendar.startOfDay(for: entry.effectiveDate)
            let withinEnd = endDay == nil || entryDay <= endDay!
            return entryDay > todayDay && withinEnd
        }) else {
            return nil
        }
        let active = activePriceEntry(on: date, calendar: calendar)
        let differs = nextEntry.amount != active.amount ||
            nextEntry.currencyCode.uppercased() != active.currencyCode.uppercased()
        return differs ? nextEntry : nil
    }

    var formattedAmount: String {
        if priceHistoryData == nil {
            return amount.formatted(.currency(code: currencyCode))
        }
        let active = activePriceEntry()
        return active.amount.formatted(.currency(code: active.currencyCode))
    }

    var monthlyEquivalentAmount: Decimal {
        billingCycle.monthlyEquivalent(for: activeAmount)
    }

    #if !os(watchOS)
    /// Converts monthly equivalent into user's primary/target currency.
    func convertedMonthlyEquivalent(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal {
        let effectiveAmount: Decimal
        let effectiveCurrency: String
        if priceHistoryData == nil {
            effectiveAmount = amount
            effectiveCurrency = currencyCode
        } else {
            let active = activePriceEntry()
            effectiveAmount = active.amount
            effectiveCurrency = active.currencyCode
        }
        return CurrencyConverter.convert(
            amount: billingCycle.monthlyEquivalent(for: effectiveAmount),
            from: effectiveCurrency,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Converts monthly equivalent into target currency, returning `nil` when no rate is available.
    func convertedMonthlyEquivalentIfAvailable(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal? {
        let effectiveAmount: Decimal
        let effectiveCurrency: String
        if priceHistoryData == nil {
            effectiveAmount = amount
            effectiveCurrency = currencyCode
        } else {
            let active = activePriceEntry()
            effectiveAmount = active.amount
            effectiveCurrency = active.currencyCode
        }
        return CurrencyConverter.convertDecimalIfAvailable(
            amount: billingCycle.monthlyEquivalent(for: effectiveAmount),
            from: effectiveCurrency,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Returns converted amount string if the payable currency differs from target currency and a rate exists.
    func convertedAmountString(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> String? {
        let effectiveAmount: Decimal
        let effectiveCurrency: String
        if priceHistoryData == nil {
            effectiveAmount = amount
            effectiveCurrency = currencyCode
        } else {
            let active = activePriceEntry()
            effectiveAmount = active.amount
            effectiveCurrency = active.currencyCode
        }
        guard effectiveCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() !=
              targetCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else {
            return nil
        }
        guard let converted = CurrencyConverter.convertDecimalIfAvailable(
            amount: effectiveAmount,
            from: effectiveCurrency,
            to: targetCurrency,
            rateTable: rateTable
        ) else {
            return nil
        }
        return "≈ \(converted.formatted(.currency(code: targetCurrency)))"
    }
    #endif

    /// Active payables are neither paused nor finished.
    var isActive: Bool {
        !isPaused && !isFinished
    }

    var daysUntilDue: Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let due = calendar.startOfDay(for: nextDueDate)
        return calendar.dateComponents([.day], from: today, to: due).day ?? 0
    }

    var isOverdue: Bool {
        !isPaused && !isFinished && daysUntilDue < 0
    }

    var isDueToday: Bool {
        !isPaused && !isFinished && daysUntilDue == 0
    }

    var isDueSoon: Bool {
        !isPaused && !isFinished && daysUntilDue >= 0 && daysUntilDue <= 3
    }

    var relativeDueDateString: String {
        if isFinished {
            return "Completed"
        }
        if isPaused {
            return "Paused"
        }

        let days = daysUntilDue
        if days < 0 {
            let absDays = abs(days)
            return absDays == 1 ? "1 day overdue" : "\(absDays) days overdue"
        } else if days == 0 {
            return "Today"
        } else if days == 1 {
            return "Tomorrow"
        } else if days < 7 {
            return "In \(days) days"
        } else if days < 14 {
            return "In 1 week"
        } else if days < 30 {
            let weeks = days / 7
            return "In \(weeks) weeks"
        } else if days < 60 {
            return "In 1 month"
        } else if days < 365 {
            let months = days / 30
            return "In \(months) months"
        } else {
            return nextDueDate.formatted(date: .abbreviated, time: .omitted)
        }
    }

    // MARK: - State Transitions & Operations

    public func markAsPaid(currentDate: Date = Date(), calendar: Calendar = .current) {
        guard isRecurring else {
            paidThroughDate = startDate
            setPaymentStatus(.paid, for: startDate, calendar: calendar)
            isFinished = true
            finishedAt = currentDate
            updatedAt = currentDate
            return
        }

        let paidCycleDate = nextDueDate
        paidThroughDate = paidCycleDate
        // Clear any manual "Not Paid" override on this cycle if present
        let key = Self.paymentDayKey(for: paidCycleDate, calendar: calendar)
        if paymentStatusOverrides[key] == .unpaid {
            var updated = paymentStatusOverrides
            updated.removeValue(forKey: key)
            paymentStatusOverrides = updated
        }
        let nextDate = billingCycle.advance(date: paidCycleDate, calendar: calendar)
        if let end = endDate, calendar.startOfDay(for: nextDate) > calendar.startOfDay(for: end) {
            isFinished = true
            finishedAt = currentDate
        } else {
            nextDueDate = nextDate
        }
        updatedAt = currentDate
    }

    public func togglePause(currentDate: Date = Date()) {
        if isPaused {
            isPaused = false
            pausedAt = nil
            nextDueDate = Self.resolveDisplayDueDate(
                startDate: isRecurring ? nextDueDate : startDate,
                cycle: billingCycle,
                isRecurring: isRecurring,
                endDate: endDate,
                today: currentDate,
                paidThroughDate: paidThroughDate
            )
        } else {
            isPaused = true
            pausedAt = currentDate
        }
        updatedAt = currentDate
    }

    public func toggleFinished(currentDate: Date = Date()) {
        if isFinished {
            isFinished = false
            finishedAt = nil
            paidThroughDate = nil
            nextDueDate = Self.resolveDisplayDueDate(
                startDate: startDate,
                cycle: billingCycle,
                isRecurring: isRecurring,
                endDate: endDate,
                today: currentDate,
                paidThroughDate: nil
            )
        } else {
            isFinished = true
            finishedAt = currentDate
        }
        updatedAt = currentDate
    }

    public func markNotificationDismissed(at date: Date = Date()) {
        if let existing = notificationDismissedAt, existing >= date {
            return
        }
        notificationDismissedAt = date
        updatedAt = date
    }
}
