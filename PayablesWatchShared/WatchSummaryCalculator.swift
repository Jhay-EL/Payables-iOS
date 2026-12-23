//
//  WatchSummaryCalculator.swift
//  PayablesWatchShared
//
//  Pure, deterministic pricing, currency conversion, date-window filtering,
//  optimistic mutation transitions, reconciliation, and Smart Stack relevance
//  logic shared across iPhone, Apple Watch, Watch Complications, and unit tests.
//

import Foundation

public nonisolated struct WatchResolvedPrice: Equatable, Sendable {
    public let amount: Decimal
    public let currencyCode: String

    public init(amount: Decimal, currencyCode: String) {
        self.amount = amount
        self.currencyCode = currencyCode
    }
}

public nonisolated struct WatchOverviewMetrics: Equatable, Sendable {
    public let defaultCurrency: String
    public let activeCount: Int
    public let pausedCount: Int
    public let finishedCount: Int
    public let overdueCount: Int
    public let dueTodayCount: Int
    public let dueThisWeekCount: Int
    public let dueThisMonthCount: Int
    public let monthlyTotal: Decimal
    public let dueThisWeekTotal: Decimal
    public let dueThisMonthTotal: Decimal
    public let formattedMonthlyTotal: String
    public let formattedDueThisWeekTotal: String
    public let formattedDueThisMonthTotal: String
    public let nextDueItem: WatchPayableRecord?
    public let nextDueDaysUntil: Int?
    public let nextDueFormattedAmount: String
    public let smartStackRelevanceScore: Float

    public init(
        defaultCurrency: String,
        activeCount: Int,
        pausedCount: Int,
        finishedCount: Int,
        overdueCount: Int,
        dueTodayCount: Int,
        dueThisWeekCount: Int,
        dueThisMonthCount: Int,
        monthlyTotal: Decimal,
        dueThisWeekTotal: Decimal,
        dueThisMonthTotal: Decimal = 0,
        formattedMonthlyTotal: String,
        formattedDueThisWeekTotal: String,
        formattedDueThisMonthTotal: String = "",
        nextDueItem: WatchPayableRecord?,
        nextDueDaysUntil: Int?,
        nextDueFormattedAmount: String,
        smartStackRelevanceScore: Float
    ) {
        self.defaultCurrency = defaultCurrency
        self.activeCount = activeCount
        self.pausedCount = pausedCount
        self.finishedCount = finishedCount
        self.overdueCount = overdueCount
        self.dueTodayCount = dueTodayCount
        self.dueThisWeekCount = dueThisWeekCount
        self.dueThisMonthCount = dueThisMonthCount
        self.monthlyTotal = monthlyTotal
        self.dueThisWeekTotal = dueThisWeekTotal
        self.dueThisMonthTotal = dueThisMonthTotal
        self.formattedMonthlyTotal = formattedMonthlyTotal
        self.formattedDueThisWeekTotal = formattedDueThisWeekTotal
        self.formattedDueThisMonthTotal = formattedDueThisMonthTotal
        self.nextDueItem = nextDueItem
        self.nextDueDaysUntil = nextDueDaysUntil
        self.nextDueFormattedAmount = nextDueFormattedAmount
        self.smartStackRelevanceScore = smartStackRelevanceScore
    }
}

public nonisolated enum WatchSummaryCalculator {
    /// Placeholder displayed when Wrist Privacy hides amounts on Watch or Complications.
    public static let maskedAmountPlaceholder = "••••"

    /// Baseline offline reference rates matching `CurrencyConverter.standardRatesToUSD` (value of 1 unit in USD).
    public static let standardRatesToUSD: [String: Double] = [
        "USD": 1.0,
        "EUR": 1.08,
        "GBP": 1.28,
        "CAD": 0.74,
        "AUD": 0.66,
        "JPY": 0.0067,
        "CHF": 1.13,
        "INR": 0.012
    ]

    // MARK: - Active Price & Currency Conversion

    public static func activePrice(
        for record: WatchPayableRecord,
        asOf today: Date = Date(),
        calendar: Calendar = .current
    ) -> WatchResolvedPrice {
        guard !record.priceHistory.isEmpty else {
            return WatchResolvedPrice(amount: record.amount, currencyCode: record.currencyCode)
        }

        let startOfToday = calendar.startOfDay(for: today)
        let lookupDate: Date
        if let endDate = record.endDate {
            let startOfEnd = calendar.startOfDay(for: endDate)
            lookupDate = startOfToday > startOfEnd ? startOfEnd : startOfToday
        } else {
            lookupDate = startOfToday
        }

        let sorted = record.priceHistory.sorted { $0.effectiveDate < $1.effectiveDate }
        if let match = sorted.last(where: { calendar.startOfDay(for: $0.effectiveDate) <= lookupDate }) {
            return WatchResolvedPrice(amount: match.amount, currencyCode: match.currencyCode)
        }
        return WatchResolvedPrice(amount: sorted[0].amount, currencyCode: sorted[0].currencyCode)
    }

    /// Converts `amount` from `sourceCurrency` into `targetCurrency` using live `ratesPerUSD` with offline fallback.
    /// Returns `nil` when currencies differ and no conversion rate exists (never silently mixes currencies).
    public static func convertAmountIfAvailable(
        _ amount: Decimal,
        from sourceCurrency: String,
        to targetCurrency: String,
        ratesPerUSD: [String: Double]
    ) -> Decimal? {
        let normalizedSource = sourceCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = targetCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedSource.isEmpty, !normalizedTarget.isEmpty else { return nil }
        if normalizedSource == normalizedTarget {
            return amount
        }

        let numericAmount = NSDecimalNumber(decimal: amount).doubleValue
        if let sourceRate = ratesPerUSD[normalizedSource],
           let targetRate = ratesPerUSD[normalizedTarget],
           sourceRate.isFinite, targetRate.isFinite,
           sourceRate > 0, targetRate > 0 {
            let converted = (numericAmount / sourceRate) * targetRate
            return Decimal(converted)
        }

        if let sourceToUSD = standardRatesToUSD[normalizedSource],
           let targetToUSD = standardRatesToUSD[normalizedTarget],
           sourceToUSD > 0, targetToUSD > 0 {
            let converted = (numericAmount * sourceToUSD) / targetToUSD
            return Decimal(converted)
        }

        return nil
    }

    public static func convertedAmountString(
        for record: WatchPayableRecord,
        targetCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> String? {
        let resolved = activePrice(for: record, asOf: today, calendar: calendar)
        let normSource = resolved.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normTarget = targetCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normSource != normTarget else { return nil }
        guard let converted = convertAmountIfAvailable(
            resolved.amount,
            from: normSource,
            to: normTarget,
            ratesPerUSD: ratesPerUSD
        ) else {
            return nil
        }
        return "≈ \(formatCurrency(converted, currencyCode: normTarget, locale: locale))"
    }

    // MARK: - Formatting

    public static func formatCurrency(
        _ amount: Decimal,
        currencyCode: String,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let cleaned = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let safeCode = cleaned.isEmpty ? "USD" : cleaned
        let style = Decimal.FormatStyle.Currency(code: safeCode, locale: locale)
            .precision(.fractionLength(2))
        return amount.formatted(style)
    }

    public static func formattedNativeAmount(
        for record: WatchPayableRecord,
        asOf today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let resolved = activePrice(for: record, asOf: today, calendar: calendar)
        return formatCurrency(resolved.amount, currencyCode: resolved.currencyCode, locale: locale)
    }

    public static func formattedDisplayAmount(
        for record: WatchPayableRecord,
        mainCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let resolved = activePrice(for: record, asOf: today, calendar: calendar)
        if let converted = convertAmountIfAvailable(
            resolved.amount,
            from: resolved.currencyCode,
            to: mainCurrency,
            ratesPerUSD: ratesPerUSD
        ) {
            return formatCurrency(converted, currencyCode: mainCurrency, locale: locale)
        }
        return formatCurrency(resolved.amount, currencyCode: resolved.currencyCode, locale: locale)
    }

    /// Compact due badge label optimized for small Apple Watch capsules.
    public static func compactDueLabel(daysUntil: Int, isPaused: Bool = false, isFinished: Bool = false) -> String {
        if isFinished { return "Done" }
        if isPaused { return "Paused" }
        if daysUntil < 0 {
            let late = abs(daysUntil)
            return late == 1 ? "1d late" : "\(late)d late"
        }
        if daysUntil == 0 { return "Today" }
        if daysUntil == 1 { return "Tomorrow" }
        if daysUntil < 7 { return "In \(daysUntil)d" }
        if daysUntil < 30 {
            let weeks = daysUntil / 7
            return "In \(weeks)w"
        }
        let months = daysUntil / 30
        return "In \(months)mo"
    }

    /// Extra-compact gauge/circular complication token (e.g. "!", "0d", "3d", "2w").
    public static func circularDueToken(daysUntil: Int) -> String {
        if daysUntil < 0 { return "!" }
        if daysUntil == 0 { return "0d" }
        if daysUntil < 14 { return "\(daysUntil)d" }
        if daysUntil < 60 { return "\(daysUntil / 7)w" }
        return "\(daysUntil / 30)m"
    }

    // MARK: - Date Windows & Sorting

    public static func daysUntilDue(
        for record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let startToday = calendar.startOfDay(for: today)
        let startDue = calendar.startOfDay(for: record.nextDueDate)
        return calendar.dateComponents([.day], from: startToday, to: startDue).day ?? 0
    }

    public static func isOverdue(
        _ record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        record.isActive && daysUntilDue(for: record, today: today, calendar: calendar) < 0
    }

    public static func isDueToday(
        _ record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        record.isActive && daysUntilDue(for: record, today: today, calendar: calendar) == 0
    }

    public static func isDueThisWeek(
        _ record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard record.isActive else { return false }
        let startOfToday = calendar.startOfDay(for: today)
        guard let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfToday) else { return false }
        let dueDay = calendar.startOfDay(for: record.nextDueDate)
        return dueDay >= startOfToday && dueDay <= endOfWeek
    }

    public static func isDueThisMonth(
        _ record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard record.isActive else { return false }
        let startOfToday = calendar.startOfDay(for: today)
        guard let monthInterval = calendar.dateInterval(of: .month, for: startOfToday),
              let endOfMonth = calendar.date(byAdding: .day, value: -1, to: monthInterval.end) else {
            return false
        }
        let dueDay = calendar.startOfDay(for: record.nextDueDate)
        return dueDay >= startOfToday && dueDay <= calendar.startOfDay(for: endOfMonth)
    }

    /// Stable ascending sort by `nextDueDate` matching iPhone `DashboardView.upcomingPayments`
    /// so same-day bills preserve their exact iPhone/SwiftData order.
    public static func sortByDueDate(
        _ records: [WatchPayableRecord],
        calendar: Calendar = .current
    ) -> [WatchPayableRecord] {
        records.sorted { $0.nextDueDate < $1.nextDueDate }
    }

    public static func filter(
        _ records: [WatchPayableRecord],
        scope: WatchScope,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [WatchPayableRecord] {
        let sorted = sortByDueDate(records, calendar: calendar)
        switch scope {
        case .thisWeek:
            return sorted.filter { isDueThisWeek($0, today: today, calendar: calendar) }
        case .thisMonth:
            return sorted.filter { isDueThisMonth($0, today: today, calendar: calendar) }
        case .allActive:
            return sorted.filter { $0.isActive }
        case .paused:
            return sorted.filter { $0.isPaused && !$0.isFinished }
        case .finished:
            return sorted.filter { $0.isFinished }
        }
    }

    /// Items surfaced in the Watch dashboard "Up Next" section, filtered by the user's
    /// configured `WatchUpNextWindow` (overdue bills always surface first).
    public static func upNextItems(
        from records: [WatchPayableRecord],
        window: WatchUpNextWindow = .thisMonth,
        today: Date = Date(),
        calendar: Calendar = .current,
        limit: Int = 6
    ) -> [WatchPayableRecord] {
        let activeSorted = sortByDueDate(records.filter { $0.isActive }, calendar: calendar)
        switch window {
        case .thisWeek:
            let upcoming = activeSorted.filter {
                isOverdue($0, today: today, calendar: calendar) ||
                isDueThisWeek($0, today: today, calendar: calendar)
            }
            return Array(upcoming.prefix(limit))

        case .thisMonth:
            let upcoming = activeSorted.filter {
                isOverdue($0, today: today, calendar: calendar) ||
                isDueThisMonth($0, today: today, calendar: calendar)
            }
            if !upcoming.isEmpty {
                return Array(upcoming.prefix(limit))
            }
            return Array(activeSorted.prefix(min(limit, 5)))

        case .allActive:
            return Array(activeSorted.prefix(limit))
        }
    }

    /// Returns `true` when an active recurring bill has already been marked paid for its current cycle,
    /// preventing duplicate "Mark Paid" taps until the next cycle approaches.
    public static func isPaidForCurrentCycle(
        _ record: WatchPayableRecord,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard record.isActive, let paidThrough = record.paidThroughDate else {
            return false
        }
        let todayDay = calendar.startOfDay(for: today)
        let paidThroughDay = calendar.startOfDay(for: paidThrough)
        if paidThroughDay >= todayDay {
            return true
        }
        let dueDay = calendar.startOfDay(for: record.nextDueDate)
        let daysToNextDue = calendar.dateComponents([.day], from: todayDay, to: dueDay).day ?? 0
        let reopenWindowDays = (record.billingCycle == .weekly) ? 2 : 7
        return daysToNextDue > reopenWindowDays
    }

    // MARK: - Overview Metrics & Smart Stack Relevance

    public static func summarize(
        snapshot: WatchSnapshot,
        today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> WatchOverviewMetrics {
        let activeSorted = sortByDueDate(snapshot.payables.filter { $0.isActive }, calendar: calendar)
        let pausedCount = snapshot.payables.filter { $0.isPaused && !$0.isFinished }.count
        let finishedCount = snapshot.payables.filter { $0.isFinished }.count

        let overdueItems = activeSorted.filter { isOverdue($0, today: today, calendar: calendar) }
        let dueTodayItems = activeSorted.filter { isDueToday($0, today: today, calendar: calendar) }
        let dueThisWeekItems = activeSorted.filter { isDueThisWeek($0, today: today, calendar: calendar) }
        let dueThisMonthItems = activeSorted.filter { isDueThisMonth($0, today: today, calendar: calendar) }

        var monthlyTotal: Decimal = 0
        for item in activeSorted where item.isRecurring {
            let resolved = activePrice(for: item, asOf: today, calendar: calendar)
            let monthlyNative = item.billingCycle.monthlyEquivalent(for: resolved.amount)
            if let converted = convertAmountIfAvailable(
                monthlyNative,
                from: resolved.currencyCode,
                to: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD
            ) {
                monthlyTotal += converted
            }
        }

        var dueThisWeekTotal: Decimal = 0
        for item in dueThisWeekItems {
            let resolved = activePrice(for: item, asOf: today, calendar: calendar)
            if let converted = convertAmountIfAvailable(
                resolved.amount,
                from: resolved.currencyCode,
                to: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD
            ) {
                dueThisWeekTotal += converted
            }
        }

        var dueThisMonthTotal: Decimal = 0
        for item in dueThisMonthItems {
            let resolved = activePrice(for: item, asOf: today, calendar: calendar)
            if let converted = convertAmountIfAvailable(
                resolved.amount,
                from: resolved.currencyCode,
                to: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD
            ) {
                dueThisMonthTotal += converted
            }
        }

        let nextItem = activeSorted.first
        let nextDays = nextItem.map { daysUntilDue(for: $0, today: today, calendar: calendar) }
        let nextFormattedAmount: String
        if let nextItem {
            nextFormattedAmount = formattedDisplayAmount(
                for: nextItem,
                mainCurrency: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD,
                today: today,
                calendar: calendar,
                locale: locale
            )
        } else {
            nextFormattedAmount = formatCurrency(0, currencyCode: snapshot.defaultCurrency, locale: locale)
        }

        let relevanceScore = smartStackRelevanceScore(
            overdueCount: overdueItems.count,
            dueTodayCount: dueTodayItems.count,
            nextDueDaysUntil: nextDays,
            dueThisWeekCount: dueThisWeekItems.count,
            boostEnabled: snapshot.preferences.smartStackUrgentBoost
        )

        return WatchOverviewMetrics(
            defaultCurrency: snapshot.defaultCurrency,
            activeCount: activeSorted.count,
            pausedCount: pausedCount,
            finishedCount: finishedCount,
            overdueCount: overdueItems.count,
            dueTodayCount: dueTodayItems.count,
            dueThisWeekCount: dueThisWeekItems.count,
            dueThisMonthCount: dueThisMonthItems.count,
            monthlyTotal: monthlyTotal,
            dueThisWeekTotal: dueThisWeekTotal,
            dueThisMonthTotal: dueThisMonthTotal,
            formattedMonthlyTotal: formatCurrency(monthlyTotal, currencyCode: snapshot.defaultCurrency, locale: locale),
            formattedDueThisWeekTotal: formatCurrency(dueThisWeekTotal, currencyCode: snapshot.defaultCurrency, locale: locale),
            formattedDueThisMonthTotal: formatCurrency(dueThisMonthTotal, currencyCode: snapshot.defaultCurrency, locale: locale),
            nextDueItem: nextItem,
            nextDueDaysUntil: nextDays,
            nextDueFormattedAmount: nextFormattedAmount,
            smartStackRelevanceScore: relevanceScore
        )
    }

    public static func smartStackRelevanceScore(
        overdueCount: Int,
        dueTodayCount: Int,
        nextDueDaysUntil: Int?,
        dueThisWeekCount: Int,
        boostEnabled: Bool
    ) -> Float {
        guard boostEnabled else { return 10 }
        if overdueCount > 0 {
            return 100
        } else if dueTodayCount > 0 {
            return 85
        } else if let nextDueDaysUntil, nextDueDaysUntil == 1 {
            return 70
        } else if dueThisWeekCount > 0 {
            return 45
        } else {
            return 10
        }
    }

    public static func totalConvertedAmount(
        for records: [WatchPayableRecord],
        mainCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Decimal {
        records.reduce(Decimal(0)) { partial, record in
            let resolved = activePrice(for: record, asOf: today, calendar: calendar)
            let converted = convertAmountIfAvailable(
                resolved.amount,
                from: resolved.currencyCode,
                to: mainCurrency,
                ratesPerUSD: ratesPerUSD
            ) ?? 0
            return partial + converted
        }
    }

    // MARK: - Deterministic Optimistic State Transitions (Parity with Payable.swift)

    public static func resolveDisplayDueDate(
        startDate: Date,
        cycle: WatchBillingCycle,
        isRecurring: Bool,
        endDate: Date?,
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

    /// Previews what the next due date will be if marked as paid (returns nil if this payment finishes the bill).
    public static func previewNextDueDateAfterPayment(
        for record: WatchPayableRecord,
        calendar: Calendar = .current
    ) -> Date? {
        guard record.isRecurring else { return nil }
        let nextDate = record.billingCycle.advance(date: record.nextDueDate, calendar: calendar)
        if let end = record.endDate, calendar.startOfDay(for: nextDate) > calendar.startOfDay(for: end) {
            return nil
        }
        return nextDate
    }

    /// Applies a single `WatchMutationCommand` optimistically to a `WatchSnapshot` using exact `Payable.swift` rules.
    public static func applyOptimisticCommand(
        _ command: WatchMutationCommand,
        to snapshot: WatchSnapshot,
        calendar: Calendar = .current
    ) -> WatchSnapshot {
        guard let index = snapshot.payables.firstIndex(where: { $0.id == command.payableID }) else {
            return snapshot
        }

        var updatedSnapshot = snapshot
        var item = updatedSnapshot.payables[index]

        switch command.action {
        case .markAsPaid:
            guard item.isActive else { return snapshot }
            guard !isPaidForCurrentCycle(item, today: command.createdAt, calendar: calendar) else {
                return snapshot
            }
            if !item.isRecurring {
                item.paidThroughDate = item.startDate
                item.isFinished = true
            } else {
                let paidCycleDate = item.nextDueDate
                item.paidThroughDate = paidCycleDate
                let nextDate = item.billingCycle.advance(date: paidCycleDate, calendar: calendar)
                if let end = item.endDate, calendar.startOfDay(for: nextDate) > calendar.startOfDay(for: end) {
                    item.isFinished = true
                } else {
                    item.nextDueDate = nextDate
                }
            }
            item.updatedAt = command.createdAt

        case .togglePause:
            guard !item.isFinished else { return snapshot }
            if item.isPaused {
                item.isPaused = false
                item.nextDueDate = resolveDisplayDueDate(
                    startDate: item.isRecurring ? item.nextDueDate : item.startDate,
                    cycle: item.billingCycle,
                    isRecurring: item.isRecurring,
                    endDate: item.endDate,
                    today: command.createdAt,
                    paidThroughDate: item.paidThroughDate,
                    calendar: calendar
                )
            } else {
                item.isPaused = true
            }
            item.updatedAt = command.createdAt

        case .toggleFinished:
            if item.isFinished {
                item.isFinished = false
                item.paidThroughDate = nil
                item.nextDueDate = resolveDisplayDueDate(
                    startDate: item.startDate,
                    cycle: item.billingCycle,
                    isRecurring: item.isRecurring,
                    endDate: item.endDate,
                    today: command.createdAt,
                    paidThroughDate: nil,
                    calendar: calendar
                )
            } else {
                item.isFinished = true
            }
            item.updatedAt = command.createdAt

        case .dismissNotification:
            if let existing = item.notificationDismissedAt, existing >= command.createdAt {
                return snapshot
            }
            item.notificationDismissedAt = command.createdAt
            item.updatedAt = command.createdAt
        }

        updatedSnapshot.payables[index] = item
        return updatedSnapshot
    }

    /// Reconciles an authoritative iPhone snapshot with any local queued Watch commands:
    /// - Drops pending commands already confirmed in `authoritativeSnapshot.acknowledgedCommandIDs`
    /// - Replays any still-unacknowledged commands in chronological order so Watch UI never flickers backward.
    public static func reconcile(
        authoritativeSnapshot: WatchSnapshot,
        pendingCommands: [WatchMutationCommand],
        calendar: Calendar = .current
    ) -> (effectiveSnapshot: WatchSnapshot, remainingCommands: [WatchMutationCommand]) {
        let ackSet = Set(authoritativeSnapshot.acknowledgedCommandIDs)
        let remaining = pendingCommands
            .filter { !ackSet.contains($0.id) }
            .sorted { $0.createdAt < $1.createdAt }

        var effective = authoritativeSnapshot
        for command in remaining {
            effective = applyOptimisticCommand(command, to: effective, calendar: calendar)
        }
        return (effective, remaining)
    }

    // MARK: - Dual-Channel Merge (WatchConnectivity + Direct iCloud / CloudKit)

    public nonisolated enum SyncSource: String, Equatable, Sendable {
        case none
        case iPhone
        case iCloud
        case iCloudAndiPhone

        public var label: String {
            switch self {
            case .none: return "Not synced"
            case .iPhone: return "iPhone"
            case .iCloud: return "iCloud"
            case .iCloudAndiPhone: return "iCloud & iPhone"
            }
        }
    }

    /// Merges an optional WatchConnectivity snapshot (from iPhone) with live records fetched directly
    /// from the Watch's SwiftData + Private CloudKit store, preserving iPhone preferences (currency, FX rates,
    /// accent color, custom icon keys & light-backing hints) while merging per-record by `updatedAt` so
    /// concurrent edits across iPhone and Watch never clobber each other.
    ///
    /// Returns both `baseSnapshot` (pre-pending-command authoritative state, safe to persist to disk) and
    /// `effectiveSnapshot` (post-reconciliation state with `remainingCommands` applied once for display).
    public static func mergeDualChannelSnapshot(
        watchConnectivitySnapshot: WatchSnapshot?,
        cloudRecords: [WatchPayableRecord],
        cloudUpdatedAt: Date?,
        fallbackCurrency: String = "USD",
        fallbackPreferences: WatchPreferences = .default,
        pendingCommands: [WatchMutationCommand],
        calendar: Calendar = .current
    ) -> (
        baseSnapshot: WatchSnapshot?,
        effectiveSnapshot: WatchSnapshot?,
        remainingCommands: [WatchMutationCommand],
        source: SyncSource
    ) {
        let hasWC = watchConnectivitySnapshot != nil
        let hasCloud = !cloudRecords.isEmpty

        if !hasWC && !hasCloud {
            return (nil, nil, pendingCommands, .none)
        }

        if let wc = watchConnectivitySnapshot, !hasCloud {
            let reconciled = reconcile(
                authoritativeSnapshot: wc,
                pendingCommands: pendingCommands,
                calendar: calendar
            )
            return (wc, reconciled.effectiveSnapshot, reconciled.remainingCommands, .iPhone)
        }

        if !hasWC && hasCloud {
            let resolvedCurrency = dominantCurrency(from: cloudRecords) ?? fallbackCurrency
            let generated = cloudUpdatedAt ?? cloudRecords.map(\.updatedAt).max() ?? Date()
            let cloudSnapshot = WatchSnapshot(
                schemaVersion: 1,
                generatedAt: generated,
                defaultCurrency: resolvedCurrency,
                liveRatesPerUSD: [:],
                accentColorHex: nil,
                payables: cloudRecords,
                acknowledgedCommandIDs: [],
                preferences: fallbackPreferences
            )
            let reconciled = reconcile(
                authoritativeSnapshot: cloudSnapshot,
                pendingCommands: pendingCommands,
                calendar: calendar
            )
            return (cloudSnapshot, reconciled.effectiveSnapshot, reconciled.remainingCommands, .iCloud)
        }

        // Both channels have data: preserve iPhone prefs/FX/accent/icon metadata and merge records per-ID by updatedAt.
        let wc = watchConnectivitySnapshot!
        let wcLatest = max(wc.generatedAt, wc.payables.map(\.updatedAt).max() ?? .distantPast)
        let ckLatest = max(cloudUpdatedAt ?? .distantPast, cloudRecords.map(\.updatedAt).max() ?? .distantPast)

        let wcByID = Dictionary(uniqueKeysWithValues: wc.payables.map { ($0.id, $0) })
        let ckByID = Dictionary(uniqueKeysWithValues: cloudRecords.map { ($0.id, $0) })

        func mergeIconMetadata(into cloudRecord: WatchPayableRecord, from phoneRecord: WatchPayableRecord?) -> WatchPayableRecord {
            guard let phoneRecord else { return cloudRecord }
            var copy = cloudRecord
            if copy.customIconKey == nil || copy.customIconKey?.isEmpty == true {
                copy.customIconKey = phoneRecord.customIconKey
                copy.iconNeedsLightBacking = phoneRecord.iconNeedsLightBacking
            } else if copy.customIconKey == phoneRecord.customIconKey && !copy.iconNeedsLightBacking {
                copy.iconNeedsLightBacking = phoneRecord.iconNeedsLightBacking
            }
            return copy
        }

        var merged = wc
        if ckLatest > wcLatest {
            // CloudKit has newer overall membership (e.g. standalone Watch/iPad/Mac add/delete)
            merged.payables = cloudRecords.map { ckRecord in
                if let wcRecord = wcByID[ckRecord.id], wcRecord.updatedAt > ckRecord.updatedAt {
                    return wcRecord
                }
                return mergeIconMetadata(into: ckRecord, from: wcByID[ckRecord.id])
            }
            merged.generatedAt = ckLatest
        } else {
            // WatchConnectivity snapshot is equal or fresher (authoritative membership for deletions),
            // while still preserving any individual record that was mutated more recently via Watch CloudKit.
            merged.payables = wc.payables.map { wcRecord in
                if let ckRecord = ckByID[wcRecord.id], ckRecord.updatedAt > wcRecord.updatedAt {
                    return mergeIconMetadata(into: ckRecord, from: wcRecord)
                }
                return wcRecord
            }
            if let newestRecordDate = merged.payables.map(\.updatedAt).max(), newestRecordDate > merged.generatedAt {
                merged.generatedAt = newestRecordDate
            }
        }

        let reconciled = reconcile(
            authoritativeSnapshot: merged,
            pendingCommands: pendingCommands,
            calendar: calendar
        )
        return (merged, reconciled.effectiveSnapshot, reconciled.remainingCommands, .iCloudAndiPhone)
    }

    private static func dominantCurrency(from records: [WatchPayableRecord]) -> String? {
        let codes = records
            .map { $0.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { $0.count == 3 }
        guard !codes.isEmpty else { return nil }
        var counts: [String: Int] = [:]
        for code in codes {
            counts[code, default: 0] += 1
        }
        return counts.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key > rhs.key
        }?.key
    }

    // MARK: - Cross-Device Delivered Notification Reconciliation

    /// Returns `true` when an already-delivered notification for a payable should be cleared
    /// from Notification Center (because the bill became inactive, was paid for that cycle,
    /// or its reminder was dismissed on another device at or after `deliveredDate`).
    public static func shouldClearDeliveredNotification(
        deliveredDate: Date,
        isActive: Bool,
        paidThroughDate: Date?,
        notificationDismissedAt: Date?,
        calendar: Calendar = .current
    ) -> Bool {
        if !isActive {
            return true
        }
        if let dismissedAt = notificationDismissedAt, dismissedAt >= deliveredDate {
            return true
        }
        if let paidThrough = paidThroughDate,
           calendar.startOfDay(for: deliveredDate) <= calendar.startOfDay(for: paidThrough) {
            return true
        }
        return false
    }
}
