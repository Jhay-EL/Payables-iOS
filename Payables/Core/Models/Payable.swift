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
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var category: Category?
    var paymentMethod: PaymentMethod?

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
        self.customIconData = customIconData ?? CustomIconsStore.shared.loadPNGData(fileName: customIconFileName)
        self.brandColorsCSV = brandColorsCSV
        self.hexColor = hexColor
        self.priceHistoryData = priceHistoryData
        self.category = category
        self.paymentMethod = paymentMethod
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.nextDueDate = isRecurring ? billingCycle.calculateNextDueDate(from: startDate) : startDate
    }

    // MARK: - Computed Properties

    var priceHistory: [PayablePriceHistoryEntry] {
        get {
            guard let data = priceHistoryData else { return [] }
            return (try? JSONDecoder().decode([PayablePriceHistoryEntry].self, from: data)) ?? []
        }
        set {
            let sorted = newValue.sorted { $0.effectiveDate < $1.effectiveDate }
            priceHistoryData = try? JSONEncoder().encode(sorted)
        }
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

    var formattedAmount: String {
        amount.formatted(.currency(code: currencyCode))
    }

    var monthlyEquivalentAmount: Decimal {
        billingCycle.monthlyEquivalent(for: amount)
    }

    /// Converts monthly equivalent into user's primary/target currency.
    func convertedMonthlyEquivalent(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal {
        CurrencyConverter.convert(
            amount: monthlyEquivalentAmount,
            from: currencyCode,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Converts monthly equivalent into target currency, returning `nil` when no rate is available.
    func convertedMonthlyEquivalentIfAvailable(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> Decimal? {
        CurrencyConverter.convertDecimalIfAvailable(
            amount: monthlyEquivalentAmount,
            from: currencyCode,
            to: targetCurrency,
            rateTable: rateTable
        )
    }

    /// Returns converted amount string if the payable currency differs from target currency and a rate exists.
    func convertedAmountString(
        targetCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> String? {
        guard currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() !=
              targetCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else {
            return nil
        }
        guard let converted = CurrencyConverter.convertDecimalIfAvailable(
            amount: amount,
            from: currencyCode,
            to: targetCurrency,
            rateTable: rateTable
        ) else {
            return nil
        }
        return "≈ \(converted.formatted(.currency(code: targetCurrency)))"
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
            isFinished = true
            finishedAt = currentDate
            updatedAt = currentDate
            return
        }

        let paidCycleDate = nextDueDate
        paidThroughDate = paidCycleDate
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
            nextDueDate = billingCycle.calculateNextDueDate(from: nextDueDate, relativeTo: currentDate)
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
            nextDueDate = billingCycle.calculateNextDueDate(from: startDate, relativeTo: currentDate)
        } else {
            isFinished = true
            finishedAt = currentDate
        }
        updatedAt = currentDate
    }
}
