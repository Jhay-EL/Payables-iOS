//
//  SpendingInsightsModels.swift
//  Payables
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

