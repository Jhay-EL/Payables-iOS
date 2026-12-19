//
//  WidgetSummaryCalculator.swift
//  PayablesWidgetShared
//
//  Pure, deterministic calculation and formatting logic ported faithfully from
//  Android Payables' WidgetUtils.kt for sorting, filtering, currency conversion,
//  relative due text, and Medium / Small / Lock Screen summaries.
//

import Foundation

public struct WidgetItemWithDueInfo: Identifiable, Hashable, Sendable {
    public var id: UUID { item.id }
    public let item: WidgetPayableItem
    public let daysUntil: Int
    public let formattedAmount: String

    public init(item: WidgetPayableItem, daysUntil: Int, formattedAmount: String) {
        self.item = item
        self.daysUntil = daysUntil
        self.formattedAmount = formattedAmount
    }
}

public struct WidgetNextDueSummary: Equatable, Sendable {
    public let item: WidgetPayableItem?
    public let dueDate: Date?
    public let daysUntil: Int?
    public let formattedAmount: String

    public init(item: WidgetPayableItem?, dueDate: Date?, daysUntil: Int?, formattedAmount: String) {
        self.item = item
        self.dueDate = dueDate
        self.daysUntil = daysUntil
        self.formattedAmount = formattedAmount
    }
}

public struct WidgetMediumSummary: Equatable, Sendable {
    public let formattedAmount: String
    public let primaryLabel: String
    public let count: Int
    public let countLabel: String
    public let upcomingItems: [WidgetItemWithDueInfo]

    public init(
        formattedAmount: String,
        primaryLabel: String,
        count: Int,
        countLabel: String,
        upcomingItems: [WidgetItemWithDueInfo]
    ) {
        self.formattedAmount = formattedAmount
        self.primaryLabel = primaryLabel
        self.count = count
        self.countLabel = countLabel
        self.upcomingItems = upcomingItems
    }
}

public enum WidgetSummaryCalculator {
    /// Baseline reference rates matching `CurrencyConverter.standardRatesToUSD` (value of 1 unit in USD).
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

    // MARK: - Active-Cycle Price & Currency Conversion

    /// Resolves the effective amount & currency for `item` as of `today` (respecting price history and end date).
    public static func activePrice(
        for item: WidgetPayableItem,
        asOf today: Date,
        calendar: Calendar = .current
    ) -> (amount: Double, currencyCode: String) {
        guard !item.priceHistory.isEmpty else {
            return (item.amount, item.currencyCode)
        }

        let startOfToday = calendar.startOfDay(for: today)
        let lookupDate: Date
        if let endDate = item.endDate {
            let startOfEnd = calendar.startOfDay(for: endDate)
            lookupDate = startOfToday > startOfEnd ? startOfEnd : startOfToday
        } else {
            lookupDate = startOfToday
        }

        let sorted = item.priceHistory.sorted { $0.effectiveDate < $1.effectiveDate }
        if let match = sorted.last(where: { calendar.startOfDay(for: $0.effectiveDate) <= lookupDate }) {
            return (match.amount, match.currencyCode)
        }
        return (item.amount, item.currencyCode)
    }

    /// Converts `item`'s active-cycle amount to `mainCurrency`.
    /// Returns `nil` if the payable uses a foreign currency and no conversion rate is available.
    public static func convertAmountOrNull(
        item: WidgetPayableItem,
        mainCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Double? {
        let resolved = activePrice(for: item, asOf: today, calendar: calendar)
        let normalizedSource = resolved.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedTarget = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalizedSource.isEmpty, !normalizedTarget.isEmpty else { return nil }
        if normalizedSource == normalizedTarget {
            return resolved.amount
        }

        if let sourceRate = ratesPerUSD[normalizedSource],
           let targetRate = ratesPerUSD[normalizedTarget],
           sourceRate > 0,
           targetRate > 0 {
            return (resolved.amount / sourceRate) * targetRate
        }

        if let sourceToUSD = standardRatesToUSD[normalizedSource],
           let targetToUSD = standardRatesToUSD[normalizedTarget],
           sourceToUSD > 0,
           targetToUSD > 0 {
            return (resolved.amount * sourceToUSD) / targetToUSD
        }

        return nil
    }

    /// Converts `item` to `mainCurrency`, returning `0.0` for unconverted foreign items so totals never mix currencies.
    public static func convertAmount(
        item: WidgetPayableItem,
        mainCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Double {
        convertAmountOrNull(
            item: item,
            mainCurrency: mainCurrency,
            ratesPerUSD: ratesPerUSD,
            today: today,
            calendar: calendar
        ) ?? 0.0
    }

    // MARK: - Sorting & Filtering (Matches Android WidgetUtils.kt)

    public static func daysUntil(dueDate: Date, today: Date = Date(), calendar: Calendar = .current) -> Int {
        let startToday = calendar.startOfDay(for: today)
        let startDue = calendar.startOfDay(for: dueDate)
        return calendar.dateComponents([.day], from: startToday, to: startDue).day ?? 0
    }

    public static func sortPayablesByDueDate(
        _ items: [WidgetPayableItem],
        calendar: Calendar = .current
    ) -> [WidgetPayableItem] {
        items.sorted { lhs, rhs in
            let lhsDay = calendar.startOfDay(for: lhs.nextDueDate)
            let rhsDay = calendar.startOfDay(for: rhs.nextDueDate)
            if lhsDay != rhsDay {
                return lhsDay < rhsDay
            }
            let titleCompare = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleCompare != .orderedSame {
                return titleCompare == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func filterPayables(
        _ sortedItems: [WidgetPayableItem],
        filter: WidgetPayablesFilter,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [WidgetPayableItem] {
        let startOfToday = calendar.startOfDay(for: today)
        switch filter {
        case .all:
            return sortedItems
        case .thisWeek:
            guard let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfToday) else {
                return sortedItems
            }
            return sortedItems.filter { item in
                let dueDay = calendar.startOfDay(for: item.nextDueDate)
                return dueDay >= startOfToday && dueDay <= endOfWeek
            }
        case .thisMonth:
            guard let monthInterval = calendar.dateInterval(of: .month, for: startOfToday),
                  let endOfMonth = calendar.date(byAdding: .day, value: -1, to: monthInterval.end) else {
                return sortedItems
            }
            let endDay = calendar.startOfDay(for: endOfMonth)
            return sortedItems.filter { item in
                let dueDay = calendar.startOfDay(for: item.nextDueDate)
                return dueDay >= startOfToday && dueDay <= endDay
            }
        }
    }

    // MARK: - Currency & Relative Due Text Formatting

    public static func formatCurrency(
        amount: Double,
        currencyCode: String,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let code = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let safeCode = code.isEmpty ? "USD" : code
        let style = FloatingPointFormatStyle<Double>.Currency(code: safeCode, locale: locale)
            .precision(.fractionLength(2))
        return amount.formatted(style)
    }

    /// Exact port of Android `WidgetUtils.formatDueText(daysUntil, withDuePrefix, capitalizeUnit)`.
    public static func formatDueText(
        daysUntil: Int,
        withDuePrefix: Bool = false,
        capitalizeUnit: Bool = false
    ) -> String {
        if daysUntil < 0 {
            return "Overdue"
        }
        if daysUntil == 0 {
            return withDuePrefix ? "Due today" : "Today"
        }
        if daysUntil == 1 {
            return withDuePrefix ? "Due tomorrow" : "Tomorrow"
        }
        if daysUntil < 7 {
            if withDuePrefix {
                return "Due in \(daysUntil) days"
            }
            return capitalizeUnit ? "\(daysUntil) Days" : "\(daysUntil) days"
        }
        if daysUntil < 30 {
            let weeks = daysUntil / 7
            if withDuePrefix {
                return weeks == 1 ? "Due in 1 week" : "Due in \(weeks) weeks"
            }
            if weeks == 1 {
                return capitalizeUnit ? "1 Week" : "1 week"
            }
            return capitalizeUnit ? "\(weeks) Weeks" : "\(weeks) weeks"
        }
        let months = daysUntil / 30
        if withDuePrefix {
            return months == 1 ? "Due in 1 month" : "Due in \(months) months"
        }
        if months == 1 {
            return capitalizeUnit ? "1 Month" : "1 month"
        }
        return capitalizeUnit ? "\(months) Months" : "\(months) months"
    }

    // MARK: - Summaries (Small / Lock Screen & Medium / Large)

    public static func buildNextDueSummary(
        snapshot: WidgetSnapshot,
        today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> WidgetNextDueSummary {
        let sorted = sortPayablesByDueDate(snapshot.items, calendar: calendar)
        guard let next = sorted.first else {
            return WidgetNextDueSummary(
                item: nil,
                dueDate: nil,
                daysUntil: nil,
                formattedAmount: formatCurrency(amount: 0.0, currencyCode: snapshot.defaultCurrency, locale: locale)
            )
        }

        let formattedNextAmount = formattedDisplayAmount(
            for: next,
            mainCurrency: snapshot.defaultCurrency,
            ratesPerUSD: snapshot.liveRatesPerUSD,
            today: today,
            calendar: calendar,
            locale: locale
        )
        let days = daysUntil(dueDate: next.nextDueDate, today: today, calendar: calendar)
        return WidgetNextDueSummary(
            item: next,
            dueDate: next.nextDueDate,
            daysUntil: days,
            formattedAmount: formattedNextAmount
        )
    }

    public static func buildMediumSummary(
        snapshot: WidgetSnapshot,
        config: WidgetAppearanceConfig,
        today: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> WidgetMediumSummary {
        let sorted = sortPayablesByDueDate(snapshot.items, calendar: calendar)
        let filtered = filterPayables(sorted, filter: config.payablesFilter, today: today, calendar: calendar)

        let upcomingWithDueInfo = filtered.map { item in
            WidgetItemWithDueInfo(
                item: item,
                daysUntil: daysUntil(dueDate: item.nextDueDate, today: today, calendar: calendar),
                formattedAmount: formattedDisplayAmount(
                    for: item,
                    mainCurrency: snapshot.defaultCurrency,
                    ratesPerUSD: snapshot.liveRatesPerUSD,
                    today: today,
                    calendar: calendar,
                    locale: locale
                )
            )
        }

        let countLabel: String
        switch config.payablesFilter {
        case .all:
            countLabel = "Total Active"
        case .thisWeek:
            countLabel = "This Week"
        case .thisMonth:
            countLabel = config.showTomorrow ? "This Month" : "Due Soon"
        }

        if config.showTomorrow {
            let formattedNext: String
            if let first = filtered.first {
                formattedNext = formattedDisplayAmount(
                    for: first,
                    mainCurrency: snapshot.defaultCurrency,
                    ratesPerUSD: snapshot.liveRatesPerUSD,
                    today: today,
                    calendar: calendar,
                    locale: locale
                )
            } else {
                formattedNext = formatCurrency(amount: 0.0, currencyCode: snapshot.defaultCurrency, locale: locale)
            }

            return WidgetMediumSummary(
                formattedAmount: formattedNext,
                primaryLabel: "Next Due",
                count: filtered.count,
                countLabel: countLabel,
                upcomingItems: upcomingWithDueInfo
            )
        } else {
            let totalFiltered = filtered.reduce(0.0) { partial, item in
                partial + convertAmount(
                    item: item,
                    mainCurrency: snapshot.defaultCurrency,
                    ratesPerUSD: snapshot.liveRatesPerUSD,
                    today: today,
                    calendar: calendar
                )
            }

            let primaryLabel: String
            switch config.payablesFilter {
            case .all:
                primaryLabel = "All Active"
            case .thisWeek:
                primaryLabel = "This Week"
            case .thisMonth:
                let formatter = DateFormatter()
                formatter.calendar = calendar
                formatter.locale = locale
                formatter.dateFormat = "LLLL yyyy"
                primaryLabel = formatter.string(from: today)
            }

            return WidgetMediumSummary(
                formattedAmount: formatCurrency(amount: totalFiltered, currencyCode: snapshot.defaultCurrency, locale: locale),
                primaryLabel: primaryLabel,
                count: filtered.count,
                countLabel: countLabel,
                upcomingItems: upcomingWithDueInfo
            )
        }
    }

    private static func formattedDisplayAmount(
        for item: WidgetPayableItem,
        mainCurrency: String,
        ratesPerUSD: [String: Double],
        today: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        if let converted = convertAmountOrNull(
            item: item,
            mainCurrency: mainCurrency,
            ratesPerUSD: ratesPerUSD,
            today: today,
            calendar: calendar
        ) {
            return formatCurrency(amount: converted, currencyCode: mainCurrency, locale: locale)
        }
        let active = activePrice(for: item, asOf: today, calendar: calendar)
        return formatCurrency(amount: active.amount, currencyCode: active.currencyCode, locale: locale)
    }
}
