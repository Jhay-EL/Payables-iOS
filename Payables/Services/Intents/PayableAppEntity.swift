//
//  PayableAppEntity.swift
//  Payables
//
//  AppEntity, IndexedEntity (CoreSpotlight), URLRepresentableEntity, AppEnum,
//  and EntityQuery types exposing live Payables data to Siri, Shortcuts, and Spotlight.
//

import AppIntents
import CoreSpotlight
import Foundation

// MARK: - App Enums for Siri & Shortcuts Parameters

public nonisolated enum PayableTimeframeAppEnum: String, AppEnum, Sendable {
    case thisWeek
    case thisMonth
    case overdue
    case allActive

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Timeframe"

    public static var caseDisplayRepresentations: [PayableTimeframeAppEnum: DisplayRepresentation] = [
        .thisWeek: DisplayRepresentation(title: "This Week", image: .init(systemName: "calendar.badge.clock")),
        .thisMonth: DisplayRepresentation(title: "This Month", image: .init(systemName: "calendar")),
        .overdue: DisplayRepresentation(title: "Overdue", image: .init(systemName: "exclamationmark.circle.fill")),
        .allActive: DisplayRepresentation(title: "All Active", image: .init(systemName: "list.bullet.rectangle"))
    ]

    public var intentTimeframe: PayableIntentTimeframe {
        switch self {
        case .thisWeek: return .thisWeek
        case .thisMonth: return .thisMonth
        case .overdue: return .overdue
        case .allActive: return .allActive
        }
    }
}

public nonisolated enum BillingCycleAppEnum: String, AppEnum, Sendable {
    case weekly
    case monthly
    case quarterly
    case yearly

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Billing Cycle"

    public static var caseDisplayRepresentations: [BillingCycleAppEnum: DisplayRepresentation] = [
        .weekly: DisplayRepresentation(title: "Weekly"),
        .monthly: DisplayRepresentation(title: "Monthly"),
        .quarterly: DisplayRepresentation(title: "Quarterly"),
        .yearly: DisplayRepresentation(title: "Yearly")
    ]

    public var modelCycle: BillingCycle {
        switch self {
        case .weekly: return .weekly
        case .monthly: return .monthly
        case .quarterly: return .quarterly
        case .yearly: return .yearly
        }
    }
}

// MARK: - Payable AppEntity (Siri, Shortcuts & CoreSpotlight)

public nonisolated struct PayableEntity: AppEntity, IndexedEntity, URLRepresentableEntity, Hashable, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Payable"),
        numericFormat: "\(placeholder: .int) payables"
    )

    public static var defaultQuery = PayableEntityQuery()

    public static var urlRepresentation: URLRepresentation {
        "payables://payable/\(.id)"
    }

    public let id: UUID

    @Property(title: "Name")
    public var title: String

    @Property(title: "Formatted Amount")
    public var formattedAmount: String

    @Property(title: "Amount")
    public var amount: Double

    @Property(title: "Currency")
    public var currencyCode: String

    @Property(title: "Billing Cycle")
    public var billingCycle: String

    @Property(title: "Next Due Date")
    public var nextDueDate: Date

    @Property(title: "Due Status")
    public var relativeDueDate: String

    @Property(title: "Category")
    public var categoryName: String

    @Property(title: "Payment Method")
    public var paymentMethodName: String

    @Property(title: "Status")
    public var statusLabel: String

    @Property(title: "Recurring")
    public var isRecurring: Bool

    public let iconName: String
    public let hexColor: String
    public let isOverdue: Bool
    public let redactAmountInSpotlight: Bool

    public init(snapshot: PayableIntentSnapshot, redactAmountInSpotlight: Bool = false) {
        self.id = snapshot.id
        self.iconName = snapshot.iconName
        self.hexColor = snapshot.hexColor
        self.isOverdue = snapshot.isOverdue
        self.redactAmountInSpotlight = redactAmountInSpotlight
        self.title = snapshot.title
        self.formattedAmount = snapshot.formattedAmount
        self.amount = NSDecimalNumber(decimal: snapshot.activeAmount).doubleValue
        self.currencyCode = snapshot.activeCurrencyCode
        self.billingCycle = snapshot.isRecurring ? snapshot.billingCycle.displayName : "One-time"
        self.nextDueDate = snapshot.nextDueDate
        self.relativeDueDate = snapshot.relativeDueDate
        self.categoryName = snapshot.categoryName
        self.paymentMethodName = snapshot.paymentMethodName
        self.statusLabel = snapshot.statusLabel
        self.isRecurring = snapshot.isRecurring
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: title),
            subtitle: LocalizedStringResource(stringLiteral: "\(formattedAmount) · \(relativeDueDate)"),
            image: .init(systemName: iconName)
        )
    }

    public var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = title
        attributes.displayName = title
        attributes.relatedUniqueIdentifier = id.uuidString

        var parts: [String] = []
        if !redactAmountInSpotlight {
            parts.append(formattedAmount)
        }
        parts.append(billingCycle)
        parts.append(relativeDueDate)
        if !categoryName.isEmpty {
            parts.append(categoryName)
        }
        attributes.contentDescription = parts.joined(separator: " · ")

        var keywords = [title, billingCycle, "payable", "bill", "subscription"]
        if !categoryName.isEmpty {
            keywords.append(categoryName)
        }
        attributes.keywords = keywords
        return attributes
    }

    public static func == (lhs: PayableEntity, rhs: PayableEntity) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.formattedAmount == rhs.formattedAmount
            && lhs.nextDueDate == rhs.nextDueDate
            && lhs.statusLabel == rhs.statusLabel
            && lhs.redactAmountInSpotlight == rhs.redactAmountInSpotlight
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Payable Entity Query

public nonisolated struct PayableEntityQuery: EntityStringQuery, EnumerableEntityQuery, Sendable {
    public init() {}

    public func entities(for identifiers: [UUID]) async throws -> [PayableEntity] {
        try await MainActor.run {
            let store = PayablesIntentDataStore.shared
            let redact = store.isBiometricLockActive
            return try store.fetchPayables(ids: identifiers).map {
                PayableEntity(snapshot: $0, redactAmountInSpotlight: redact)
            }
        }
    }

    public func entities(matching string: String) async throws -> [PayableEntity] {
        try await MainActor.run {
            let store = PayablesIntentDataStore.shared
            let redact = store.isBiometricLockActive
            return try store.searchPayables(matching: string).map {
                PayableEntity(snapshot: $0, redactAmountInSpotlight: redact)
            }
        }
    }

    public func suggestedEntities() async throws -> [PayableEntity] {
        try await MainActor.run {
            let store = PayablesIntentDataStore.shared
            let redact = store.isBiometricLockActive
            return try store.fetchSuggestedActivePayables(limit: 25).map {
                PayableEntity(snapshot: $0, redactAmountInSpotlight: redact)
            }
        }
    }

    public func allEntities() async throws -> [PayableEntity] {
        try await MainActor.run {
            let store = PayablesIntentDataStore.shared
            guard store.isShortcutsEnabled else { return [] }
            let redact = store.isBiometricLockActive
            return try store.fetchPayables(timeframe: .allActive).items.map {
                PayableEntity(snapshot: $0, redactAmountInSpotlight: redact)
            }
        }
    }
}

// MARK: - Spending Summary Transient Entity (Shortcuts Automation Output)

public nonisolated struct PayablesSpendingSummaryEntity: TransientAppEntity, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Spending Summary"

    @Property(title: "Monthly Total")
    public var monthlyTotal: Double

    @Property(title: "Yearly Total")
    public var yearlyTotal: Double

    @Property(title: "Due This Week Total")
    public var dueThisWeekTotal: Double

    @Property(title: "Active Payables")
    public var activeCount: Int

    @Property(title: "Due This Week Count")
    public var dueThisWeekCount: Int

    @Property(title: "Overdue Count")
    public var overdueCount: Int

    @Property(title: "Currency")
    public var currencyCode: String

    @Property(title: "Formatted Monthly Total")
    public var formattedMonthlyTotal: String

    @Property(title: "Formatted Yearly Total")
    public var formattedYearlyTotal: String

    @Property(title: "Formatted Due This Week Total")
    public var formattedDueThisWeekTotal: String

    public init() {
        self.monthlyTotal = 0
        self.yearlyTotal = 0
        self.dueThisWeekTotal = 0
        self.activeCount = 0
        self.dueThisWeekCount = 0
        self.overdueCount = 0
        self.currencyCode = "USD"
        self.formattedMonthlyTotal = "$0.00"
        self.formattedYearlyTotal = "$0.00"
        self.formattedDueThisWeekTotal = "$0.00"
    }

    public init(snapshot: SpendingSummarySnapshot) {
        self.monthlyTotal = NSDecimalNumber(decimal: snapshot.monthlyTotal).doubleValue
        self.yearlyTotal = NSDecimalNumber(decimal: snapshot.yearlyTotal).doubleValue
        self.dueThisWeekTotal = NSDecimalNumber(decimal: snapshot.dueThisWeekTotal).doubleValue
        self.activeCount = snapshot.activeCount
        self.dueThisWeekCount = snapshot.dueThisWeekCount
        self.overdueCount = snapshot.overdueCount
        self.currencyCode = snapshot.mainCurrency
        self.formattedMonthlyTotal = snapshot.formattedMonthlyTotal
        self.formattedYearlyTotal = snapshot.formattedYearlyTotal
        self.formattedDueThisWeekTotal = snapshot.formattedDueThisWeekTotal
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: "\(formattedMonthlyTotal)/month"),
            subtitle: LocalizedStringResource(stringLiteral: "\(formattedYearlyTotal)/year · \(activeCount) active"),
            image: .init(systemName: "chart.pie.fill")
        )
    }
}
