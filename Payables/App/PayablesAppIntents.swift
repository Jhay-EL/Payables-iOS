//
//  PayablesAppIntents.swift
//  Payables
//
//  Native Apple App Intents & App Shortcuts backed by Payables' live SwiftData
//  database and cached live FX rates, with lock-screen authentication and
//  `siriShortcutsEnabled` privacy enforcement.
//

import AppIntents
import Foundation
import SwiftUI

// MARK: - 1. Check Upcoming Payables (Hands-Free Read + Snippet)

public nonisolated struct GetUpcomingPayablesIntent: AppIntent {
    public static var title: LocalizedStringResource = "Check Upcoming Payables"
    public static var description = IntentDescription(
        "Lists your live upcoming, overdue, or active subscriptions and bills with totals converted to your primary currency.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = false
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Timeframe", default: .thisWeek)
    public var timeframe: PayableTimeframeAppEnum

    public static var parameterSummary: some ParameterSummary {
        Summary("Check \(\.$timeframe) payables")
    }

    public init() {}

    public init(timeframe: PayableTimeframeAppEnum = .thisWeek) {
        self.timeframe = timeframe
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<[PayableEntity]> & ProvidesDialog & ShowsSnippetView {
        let store = PayablesIntentDataStore.shared
        let result = try store.fetchPayables(timeframe: timeframe.intentTimeframe)
        let redact = store.isBiometricLockActive
        let entities = result.items.map { PayableEntity(snapshot: $0, redactAmountInSpotlight: redact) }

        let spoken: String
        if result.items.isEmpty {
            spoken = "You have no payables \(timeframe.intentTimeframe.spokenPeriodLabel)."
        } else {
            let preview = result.items.prefix(3).map { "\($0.title) (\($0.formattedAmount), \($0.relativeDueDate))" }
            let plural = result.items.count == 1 ? "payable" : "payables"
            if result.items.count == 1, let only = result.items.first {
                spoken = "You have 1 payable \(timeframe.intentTimeframe.spokenPeriodLabel): \(only.title) for \(only.formattedAmount), due \(only.relativeDueDate)."
            } else {
                spoken = "You have \(result.items.count) \(plural) \(timeframe.intentTimeframe.spokenPeriodLabel) totaling \(result.formattedConvertedTotal), including \(preview.joined(separator: ", "))."
            }
        }

        return .result(
            value: entities,
            dialog: IntentDialog(stringLiteral: spoken),
            view: UpcomingPayablesSnippetView(
                timeframeTitle: timeframe.intentTimeframe.displayTitle,
                items: result.items,
                formattedTotal: result.formattedConvertedTotal,
                unconvertedCount: result.unconvertedCount
            )
        )
    }
}

// MARK: - 2. Get Spending Summary (Hands-Free Monthly/Yearly Totals)

public nonisolated struct GetSpendingSummaryIntent: AppIntent {
    public static var title: LocalizedStringResource = "Get Spending Summary"
    public static var description = IntentDescription(
        "Reports your live recurring monthly and yearly spend across all active payables.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = false
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<PayablesSpendingSummaryEntity> & ProvidesDialog & ShowsSnippetView {
        let summary = try PayablesIntentDataStore.shared.computeSpendingSummary()
        let entity = PayablesSpendingSummaryEntity(snapshot: summary)

        let spoken: String
        if summary.activeCount == 0 {
            spoken = "You don't have any active payables right now."
        } else if summary.dueThisWeekCount > 0 {
            let duePlural = summary.dueThisWeekCount == 1 ? "payable" : "payables"
            spoken = "Across \(summary.activeCount) active payables, your recurring spend is \(summary.formattedMonthlyTotal) per month, or \(summary.formattedYearlyTotal) per year. You have \(summary.dueThisWeekCount) \(duePlural) due this week totaling \(summary.formattedDueThisWeekTotal)."
        } else {
            spoken = "Across \(summary.activeCount) active payables, your recurring spend is \(summary.formattedMonthlyTotal) per month, or \(summary.formattedYearlyTotal) per year, with nothing due this week."
        }

        return .result(
            value: entity,
            dialog: IntentDialog(stringLiteral: spoken),
            view: SpendingSummarySnippetView(summary: summary)
        )
    }
}

// MARK: - 3. Check Specific Payable Due Date

public nonisolated struct CheckPayableDueDateIntent: AppIntent {
    public static var title: LocalizedStringResource = "Check Payable Due Date"
    public static var description = IntentDescription(
        "Checks the next due date, active amount, and billing cycle for a specific payable.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = false
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Payable", requestValueDialog: IntentDialog("Which payable would you like to check?"))
    public var payable: PayableEntity

    public static var parameterSummary: some ParameterSummary {
        Summary("Check when \(\.$payable) is due")
    }

    public init() {}

    public init(payable: PayableEntity) {
        self.payable = payable
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<PayableEntity> & ProvidesDialog & ShowsSnippetView {
        let store = PayablesIntentDataStore.shared
        let snapshot = try store.fetchPayable(id: payable.id)
        let entity = PayableEntity(snapshot: snapshot, redactAmountInSpotlight: store.isBiometricLockActive)

        let dueText = snapshot.nextDueDate.formatted(date: .abbreviated, time: .omitted)
        let spoken: String
        if snapshot.isFinished {
            spoken = "\(snapshot.title) (\(snapshot.formattedAmount)) is marked as completed."
        } else if snapshot.isPaused {
            spoken = "\(snapshot.title) (\(snapshot.formattedAmount)) is currently paused."
        } else {
            spoken = "\(snapshot.title) is \(snapshot.formattedAmount) and is due \(dueText) (\(snapshot.relativeDueDate))."
        }

        return .result(
            value: entity,
            dialog: IntentDialog(stringLiteral: spoken),
            view: PayableStatusSnippetView(snapshot: snapshot)
        )
    }
}

// MARK: - 4. Mark Payable as Paid (Interactive Confirmation + Full Sync)

public nonisolated struct MarkPayableAsPaidIntent: AppIntent {
    public static var title: LocalizedStringResource = "Mark Payable as Paid"
    public static var description = IntentDescription(
        "Marks an active payable as paid, advances its next due date, and updates reminders, widgets, and Calendar.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = false
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Payable", requestValueDialog: IntentDialog("Which payable did you pay?"))
    public var payable: PayableEntity

    public static var parameterSummary: some ParameterSummary {
        Summary("Mark \(\.$payable) as paid")
    }

    public init() {}

    public init(payable: PayableEntity) {
        self.payable = payable
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<PayableEntity> & ProvidesDialog & ShowsSnippetView {
        let store = PayablesIntentDataStore.shared
        let current = try store.fetchPayable(id: payable.id)
        guard !current.isPaused && !current.isFinished else {
            throw PayablesIntentError.payableAlreadyInactive(current.title)
        }

        try await requestConfirmation(
            result: .result(
                dialog: IntentDialog("Mark \(current.title) (\(current.formattedAmount)) as paid?")
            )
        )

        let updated = try store.markPayableAsPaid(id: payable.id)
        let entity = PayableEntity(snapshot: updated, redactAmountInSpotlight: store.isBiometricLockActive)

        let spoken: String
        if updated.isFinished {
            spoken = "Marked \(updated.title) as paid and completed."
        } else {
            let nextFormatted = updated.nextDueDate.formatted(date: .abbreviated, time: .omitted)
            spoken = "Marked \(updated.title) as paid. The next due date is \(nextFormatted)."
        }

        return .result(
            value: entity,
            dialog: IntentDialog(stringLiteral: spoken),
            view: PayableStatusSnippetView(snapshot: updated, actionBannerText: "Marked as Paid")
        )
    }
}

// MARK: - 5. Add New Payable (Voice & Shortcuts Automation)

public nonisolated struct AddPayableIntent: AppIntent {
    public static var title: LocalizedStringResource = "Add Payable"
    public static var description = IntentDescription(
        "Creates a new subscription or bill in Payables and schedules reminders automatically.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = false
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Name", requestValueDialog: IntentDialog("What is the name of the bill or subscription?"))
    public var title: String

    @Parameter(title: "Amount", requestValueDialog: IntentDialog("How much is it?"))
    public var amount: Double

    @Parameter(title: "Billing Cycle", default: .monthly)
    public var billingCycle: BillingCycleAppEnum

    @Parameter(title: "Currency Code", description: "Optional 3-letter ISO currency code such as USD or EUR.")
    public var currencyCode: String?

    @Parameter(title: "Start Date", description: "Optional first due date. Defaults to today.")
    public var startDate: Date?

    @Parameter(title: "Recurring", default: true)
    public var isRecurring: Bool

    @Parameter(title: "Notes")
    public var notes: String?

    public static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$title) for \(\.$amount) \(\.$billingCycle)") {
            \.$currencyCode
            \.$startDate
            \.$isRecurring
            \.$notes
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<PayableEntity> & ProvidesDialog & ShowsSnippetView {
        let store = PayablesIntentDataStore.shared
        let decimalAmount = Decimal(string: String(format: "%.2f", amount)) ?? Decimal(amount)
        let created = try store.addPayable(
            title: title,
            amount: decimalAmount,
            currencyCode: currencyCode,
            billingCycle: billingCycle.modelCycle,
            startDate: startDate ?? Date(),
            isRecurring: isRecurring,
            notes: notes ?? ""
        )
        let entity = PayableEntity(snapshot: created, redactAmountInSpotlight: store.isBiometricLockActive)
        let dueText = created.nextDueDate.formatted(date: .abbreviated, time: .omitted)

        return .result(
            value: entity,
            dialog: IntentDialog("Added \(created.title) for \(created.formattedAmount), due \(dueText)."),
            view: PayableStatusSnippetView(snapshot: created, actionBannerText: "Added to Payables")
        )
    }
}

// MARK: - 6. Open Specific Payable (Powers Spotlight Tap & Shortcuts Open)

public nonisolated struct OpenPayableIntent: OpenIntent {
    public static var title: LocalizedStringResource = "Open Payable"
    public static var description = IntentDescription(
        "Opens a specific subscription or bill directly inside Payables.",
        categoryName: "Bills & Subscriptions"
    )
    public static var openAppWhenRun: Bool = true
    public static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Payable")
    public var target: PayableEntity

    public init() {}

    public init(target: PayableEntity) {
        self.target = target
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        let store = PayablesIntentDataStore.shared
        try store.requireEnabled()
        store.requestOpen(.payable(id: target.id))
        return .result()
    }
}

// MARK: - App Shortcuts Provider for Siri & Spotlight

public nonisolated struct PayablesShortcutsProvider: AppShortcutsProvider {
    public static var shortcutTileColor: ShortcutTileColor = .blue

    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetUpcomingPayablesIntent(),
            phrases: [
                "Check my \(.applicationName)",
                "Show upcoming bills in \(.applicationName)",
                "What subscriptions are due in \(.applicationName)",
                "Show \(\.$timeframe) bills in \(.applicationName)"
            ],
            shortTitle: "Upcoming Payables",
            systemImageName: "calendar.badge.clock"
        )

        AppShortcut(
            intent: GetSpendingSummaryIntent(),
            phrases: [
                "How much do I spend in \(.applicationName)",
                "Show my spending summary in \(.applicationName)"
            ],
            shortTitle: "Spending Summary",
            systemImageName: "chart.pie.fill"
        )

        AppShortcut(
            intent: CheckPayableDueDateIntent(),
            phrases: [
                "When is \(\.$payable) due in \(.applicationName)",
                "Check \(\.$payable) in \(.applicationName)"
            ],
            shortTitle: "Check Due Date",
            systemImageName: "magnifyingglass"
        )

        AppShortcut(
            intent: MarkPayableAsPaidIntent(),
            phrases: [
                "Mark \(\.$payable) as paid in \(.applicationName)"
            ],
            shortTitle: "Mark as Paid",
            systemImageName: "checkmark.circle.fill"
        )

        AppShortcut(
            intent: AddPayableIntent(),
            phrases: [
                "Add a bill in \(.applicationName)",
                "Add a subscription in \(.applicationName)"
            ],
            shortTitle: "Add Payable",
            systemImageName: "plus.circle.fill"
        )
    }
}
