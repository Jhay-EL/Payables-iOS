//
//  PayablesIntentDataStore.swift
//  Payables
//
//  Shared @MainActor live-data bridge between Apple App Intents (Siri, Shortcuts, Spotlight)
//  and Payables' live SwiftData ModelContainer, respecting user privacy settings,
//  active price history, and cached live FX rates with zero network calls.
//

import AppIntents
import Foundation
import Observation
import SwiftData

// MARK: - Intent Errors

public nonisolated enum PayablesIntentError: Error, CustomLocalizedStringResourceConvertible, Equatable, Sendable {
    case shortcutsDisabled
    case dataUnavailable
    case payableNotFound
    case payableAlreadyInactive(String)
    case invalidTitle
    case invalidAmount

    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .shortcutsDisabled:
            return "Siri & Spotlight Shortcuts are turned off in Payables Settings. Turn them back on to check or manage payables hands-free."
        case .dataUnavailable:
            return "Payables could not load your database right now. Open Payables and try again."
        case .payableNotFound:
            return "I couldn't find that payable in your library."
        case .payableAlreadyInactive(let title):
            return "\(title) is already paused or finished."
        case .invalidTitle:
            return "Please provide a name for the payable."
        case .invalidAmount:
            return "Please provide an amount greater than zero."
        }
    }
}

// MARK: - Lightweight Sendable Snapshots (Test & Intent Bridge)

public nonisolated struct PayableIntentSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let planDetails: String
    public let activeAmount: Decimal
    public let activeCurrencyCode: String
    public let formattedAmount: String
    public let billingCycle: BillingCycle
    public let nextDueDate: Date
    public let relativeDueDate: String
    public let isRecurring: Bool
    public let isPaused: Bool
    public let isFinished: Bool
    public let isOverdue: Bool
    public let categoryName: String
    public let paymentMethodName: String
    public let hexColor: String
    public let iconName: String

    public var statusLabel: String {
        if isFinished { return "Finished" }
        if isPaused { return "Paused" }
        if isOverdue { return "Overdue" }
        return "Active"
    }
}

public nonisolated struct SpendingSummarySnapshot: Equatable, Sendable {
    public let mainCurrency: String
    public let activeCount: Int
    public let monthlyTotal: Decimal
    public let yearlyTotal: Decimal
    public let dueThisWeekCount: Int
    public let dueThisWeekTotal: Decimal
    public let overdueCount: Int
    public let formattedMonthlyTotal: String
    public let formattedYearlyTotal: String
    public let formattedDueThisWeekTotal: String
}

public nonisolated struct UpcomingPayablesResultSnapshot: Equatable, Sendable {
    public let items: [PayableIntentSnapshot]
    public let mainCurrency: String
    public let convertedTotal: Decimal
    public let formattedConvertedTotal: String
    public let unconvertedCount: Int
}

public nonisolated enum PayableIntentTimeframe: String, CaseIterable, Sendable {
    case thisWeek
    case thisMonth
    case overdue
    case allActive

    public var displayTitle: String {
        switch self {
        case .thisWeek: return "This Week"
        case .thisMonth: return "This Month"
        case .overdue: return "Overdue"
        case .allActive: return "All Active"
        }
    }

    public var spokenPeriodLabel: String {
        switch self {
        case .thisWeek: return "due this week"
        case .thisMonth: return "due this month"
        case .overdue: return "overdue"
        case .allActive: return "active"
        }
    }
}

// MARK: - Shared Live Data Store for App Intents

@Observable
@MainActor
public final class PayablesIntentDataStore {
    public static let shared = PayablesIntentDataStore()

    public static let siriShortcutsEnabledKey = "siriShortcutsEnabled"
    public static let biometricLockEnabledKey = "biometricLockEnabled"
    public static let defaultCurrencyKey = "defaultCurrency"

    /// Pending navigation deep link triggered by `OpenPayableIntent` or Spotlight handoff.
    var pendingDeepLink: WidgetDeepLink? = nil

    private var modelContainer: ModelContainer?
    private let defaults: UserDefaults
    private let rateTableProvider: @MainActor () -> CachedExchangeRateTable?
    private let performSideEffects: Bool

    private init() {
        self.defaults = .standard
        self.rateTableProvider = {
            CurrencyExchangeService.shared.rateTable ?? CurrencyExchangeService.loadCachedRateTable()
        }
        self.performSideEffects = true
    }

    /// Injectable initializer for unit tests using an isolated in-memory `ModelContainer`.
    init(
        modelContainer: ModelContainer,
        defaults: UserDefaults,
        rateTableProvider: @escaping @MainActor () -> CachedExchangeRateTable? = { nil },
        performSideEffects: Bool = false
    ) {
        self.modelContainer = modelContainer
        self.defaults = defaults
        self.rateTableProvider = rateTableProvider
        self.performSideEffects = performSideEffects
    }

    /// Wires the live SwiftData `ModelContainer` created by `PayablesApp`.
    public func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    // MARK: - Preference & Privacy Gates

    public nonisolated static func isSiriShortcutsEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: siriShortcutsEnabledKey) == nil {
            return true
        }
        return defaults.bool(forKey: siriShortcutsEnabledKey)
    }

    public nonisolated static func isBiometricLockEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: biometricLockEnabledKey)
    }

    public var isShortcutsEnabled: Bool {
        Self.isSiriShortcutsEnabled(defaults: defaults)
    }

    public var isBiometricLockActive: Bool {
        Self.isBiometricLockEnabled(defaults: defaults)
    }

    public var mainCurrency: String {
        let stored = defaults.string(forKey: Self.defaultCurrencyKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if let stored, !stored.isEmpty {
            return stored
        }
        return CurrencyOption.detectedRegionalCurrencyCode()
    }

    func requireEnabled() throws {
        guard isShortcutsEnabled else {
            throw PayablesIntentError.shortcutsDisabled
        }
    }

    private func requireContext() throws -> ModelContext {
        guard let container = modelContainer else {
            throw PayablesIntentError.dataUnavailable
        }
        return container.mainContext
    }

    // MARK: - Live Queries

    public func fetchPayables(
        timeframe: PayableIntentTimeframe,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> UpcomingPayablesResultSnapshot {
        try requireEnabled()
        let context = try requireContext()
        let all = (try? context.fetch(FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)]))) ?? []
        let todayStart = calendar.startOfDay(for: now)

        let filtered: [Payable]
        switch timeframe {
        case .thisWeek:
            filtered = all.filter { $0.isActive && $0.isDueThisWeek(relativeTo: now, calendar: calendar) }
        case .thisMonth:
            filtered = all.filter { $0.isActive && $0.isDueThisMonth(relativeTo: now, calendar: calendar) }
        case .overdue:
            filtered = all.filter { $0.isActive && calendar.startOfDay(for: $0.nextDueDate) < todayStart }
        case .allActive:
            filtered = all.filter { $0.isActive }
        }

        let sorted = filtered.sorted { lhs, rhs in
            if lhs.nextDueDate != rhs.nextDueDate {
                return lhs.nextDueDate < rhs.nextDueDate
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        let currency = mainCurrency
        let rateTable = rateTableProvider()
        var convertedTotal = Decimal(0)
        var unconvertedCount = 0

        let snapshots: [PayableIntentSnapshot] = sorted.map { payable in
            let entry = payable.activePriceEntry(on: now, calendar: calendar)
            if let converted = CurrencyConverter.convertDecimalIfAvailable(
                amount: entry.amount,
                from: entry.currencyCode,
                to: currency,
                rateTable: rateTable
            ) {
                convertedTotal += converted
            } else {
                unconvertedCount += 1
            }
            return Self.makeSnapshot(from: payable, now: now, calendar: calendar)
        }

        return UpcomingPayablesResultSnapshot(
            items: snapshots,
            mainCurrency: currency,
            convertedTotal: convertedTotal,
            formattedConvertedTotal: convertedTotal.formatted(.currency(code: currency)),
            unconvertedCount: unconvertedCount
        )
    }

    public func fetchPayables(
        ids: [UUID],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [PayableIntentSnapshot] {
        try requireEnabled()
        guard !ids.isEmpty else { return [] }
        let context = try requireContext()
        let all = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        let byId = Dictionary(all.map { ($0.id, $0) }) { lhs, rhs in
            lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        }
        return ids.compactMap { id in
            byId[id].map { Self.makeSnapshot(from: $0, now: now, calendar: calendar) }
        }
    }

    public func fetchPayable(
        id: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> PayableIntentSnapshot {
        try requireEnabled()
        let context = try requireContext()
        let descriptor = FetchDescriptor<Payable>(predicate: #Predicate<Payable> { $0.id == id })
        guard let payable = (try? context.fetch(descriptor))?.first else {
            throw PayablesIntentError.payableNotFound
        }
        return Self.makeSnapshot(from: payable, now: now, calendar: calendar)
    }

    public func searchPayables(
        matching query: String,
        includeInactive: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [PayableIntentSnapshot] {
        try requireEnabled()
        let context = try requireContext()
        let all = (try? context.fetch(FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)]))) ?? []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let candidates = all.filter { payable in
            if !includeInactive && !payable.isActive { return false }
            guard !trimmed.isEmpty else { return true }
            if payable.title.lowercased().contains(trimmed) { return true }
            if payable.planDetails.lowercased().contains(trimmed) { return true }
            if let cat = payable.category?.name.lowercased(), cat.contains(trimmed) { return true }
            return false
        }

        return candidates.map { Self.makeSnapshot(from: $0, now: now, calendar: calendar) }
    }

    public func fetchSuggestedActivePayables(
        limit: Int = 25,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [PayableIntentSnapshot] {
        guard isShortcutsEnabled else { return [] }
        guard let container = modelContainer else { return [] }
        let all = (try? container.mainContext.fetch(FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)]))) ?? []
        return all
            .filter { $0.isActive }
            .prefix(limit)
            .map { Self.makeSnapshot(from: $0, now: now, calendar: calendar) }
    }

    public func computeSpendingSummary(
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> SpendingSummarySnapshot {
        try requireEnabled()
        let context = try requireContext()
        let all = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        let active = all.filter { $0.isActive }
        let currency = mainCurrency
        let rateTable = rateTableProvider()
        let todayStart = calendar.startOfDay(for: now)

        var monthlyTotal = Decimal(0)
        var dueThisWeekCount = 0
        var dueThisWeekTotal = Decimal(0)
        var overdueCount = 0

        for payable in active {
            let entry = payable.activePriceEntry(on: now, calendar: calendar)
            let convertedAmount = CurrencyConverter.convertDecimalIfAvailable(
                amount: entry.amount,
                from: entry.currencyCode,
                to: currency,
                rateTable: rateTable
            )

            if payable.isRecurring {
                let monthlyBase = payable.billingCycle.monthlyEquivalent(for: entry.amount)
                if let convertedMonthly = CurrencyConverter.convertDecimalIfAvailable(
                    amount: monthlyBase,
                    from: entry.currencyCode,
                    to: currency,
                    rateTable: rateTable
                ) {
                    monthlyTotal += convertedMonthly
                }
            }

            if payable.isDueThisWeek(relativeTo: now, calendar: calendar) {
                dueThisWeekCount += 1
                if let convertedAmount {
                    dueThisWeekTotal += convertedAmount
                }
            }

            if calendar.startOfDay(for: payable.nextDueDate) < todayStart {
                overdueCount += 1
            }
        }

        let yearlyTotal = monthlyTotal * 12

        return SpendingSummarySnapshot(
            mainCurrency: currency,
            activeCount: active.count,
            monthlyTotal: monthlyTotal,
            yearlyTotal: yearlyTotal,
            dueThisWeekCount: dueThisWeekCount,
            dueThisWeekTotal: dueThisWeekTotal,
            overdueCount: overdueCount,
            formattedMonthlyTotal: monthlyTotal.formatted(.currency(code: currency)),
            formattedYearlyTotal: yearlyTotal.formatted(.currency(code: currency)),
            formattedDueThisWeekTotal: dueThisWeekTotal.formatted(.currency(code: currency))
        )
    }

    // MARK: - Live Mutations

    public func markPayableAsPaid(
        id: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> PayableIntentSnapshot {
        try requireEnabled()
        let context = try requireContext()
        let descriptor = FetchDescriptor<Payable>(predicate: #Predicate<Payable> { $0.id == id })
        guard let payable = (try? context.fetch(descriptor))?.first else {
            throw PayablesIntentError.payableNotFound
        }
        guard payable.isActive else {
            throw PayablesIntentError.payableAlreadyInactive(payable.title)
        }

        payable.markAsPaid(currentDate: now, calendar: calendar)
        try context.save()

        if performSideEffects {
            if NotificationManager.savedNotificationsEnabled() && payable.isActive {
                NotificationManager.shared.scheduleNotification(for: payable)
            } else {
                NotificationManager.shared.cancelNotification(for: payable)
            }
            syncAllSurfaces(modelContext: context)
        }

        return Self.makeSnapshot(from: payable, now: now, calendar: calendar)
    }

    public func addPayable(
        title: String,
        amount: Decimal,
        currencyCode: String? = nil,
        billingCycle: BillingCycle = .monthly,
        startDate: Date = Date(),
        isRecurring: Bool = true,
        notes: String = "",
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> PayableIntentSnapshot {
        try requireEnabled()
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else {
            throw PayablesIntentError.invalidTitle
        }
        guard amount > 0 else {
            throw PayablesIntentError.invalidAmount
        }

        let context = try requireContext()
        let rawCurrency = currencyCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let resolvedCurrency = (rawCurrency?.count == 3) ? rawCurrency! : mainCurrency

        // Opportunistic zero-network offline brand color match from bundled theSVG catalog
        var resolvedHex = "#007AFF"
        var resolvedBrandColorsCSV: String? = nil
        if let brand = TheSVGCatalogService.shared.findBestMatch(title: cleanedTitle),
           let hex = brand.normalizedHexColor {
            resolvedHex = hex
            resolvedBrandColorsCSV = hex
        }

        let payable = Payable(
            title: cleanedTitle,
            amount: amount,
            currencyCode: resolvedCurrency,
            billingCycle: billingCycle,
            startDate: startDate,
            isRecurring: isRecurring,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            brandColorsCSV: resolvedBrandColorsCSV,
            hexColor: resolvedHex,
            createdAt: now,
            updatedAt: now
        )
        payable.nextDueDate = isRecurring
            ? billingCycle.calculateNextDueDate(from: startDate, relativeTo: now, calendar: calendar)
            : startDate

        context.insert(payable)
        try context.save()

        if performSideEffects {
            if NotificationManager.savedNotificationsEnabled() {
                NotificationManager.shared.scheduleNotification(for: payable)
            }
            syncAllSurfaces(modelContext: context)
        }

        return Self.makeSnapshot(from: payable, now: now, calendar: calendar)
    }

    // MARK: - Navigation Handoff & Surface Sync

    public func requestOpen(_ link: WidgetDeepLink) {
        pendingDeepLink = link
    }

    public func consumePendingDeepLink() -> WidgetDeepLink? {
        let link = pendingDeepLink
        pendingDeepLink = nil
        return link
    }

    private func syncAllSurfaces(modelContext: ModelContext) {
        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        CalendarSyncManager.shared.scheduleSyncIfEnabled()
        AiSummaryNotificationService.shared.scheduleRefreshIfEnabled()
        PayableSpotlightIndexer.shared.scheduleReindexIfEnabled()
        PayablesShortcutsProvider.updateAppShortcutParameters()
    }

    // MARK: - Snapshot Builder

    static func makeSnapshot(
        from payable: Payable,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> PayableIntentSnapshot {
        let active = payable.activePriceEntry(on: now, calendar: calendar)
        let todayStart = calendar.startOfDay(for: now)
        let dueStart = calendar.startOfDay(for: payable.nextDueDate)
        let daysDelta = calendar.dateComponents([.day], from: todayStart, to: dueStart).day ?? 0
        let isOverdue = !payable.isPaused && !payable.isFinished && daysDelta < 0

        let relativeLabel: String
        if payable.isFinished {
            relativeLabel = "Completed"
        } else if payable.isPaused {
            relativeLabel = "Paused"
        } else if daysDelta < 0 {
            let absDays = abs(daysDelta)
            relativeLabel = absDays == 1 ? "1 day overdue" : "\(absDays) days overdue"
        } else if daysDelta == 0 {
            relativeLabel = "Today"
        } else if daysDelta == 1 {
            relativeLabel = "Tomorrow"
        } else if daysDelta < 7 {
            relativeLabel = "In \(daysDelta) days"
        } else {
            relativeLabel = payable.nextDueDate.formatted(date: .abbreviated, time: .omitted)
        }

        return PayableIntentSnapshot(
            id: payable.id,
            title: payable.title,
            planDetails: payable.planDetails,
            activeAmount: active.amount,
            activeCurrencyCode: active.currencyCode,
            formattedAmount: active.amount.formatted(.currency(code: active.currencyCode)),
            billingCycle: payable.billingCycle,
            nextDueDate: payable.nextDueDate,
            relativeDueDate: relativeLabel,
            isRecurring: payable.isRecurring,
            isPaused: payable.isPaused,
            isFinished: payable.isFinished,
            isOverdue: isOverdue,
            categoryName: payable.category?.name ?? "",
            paymentMethodName: payable.paymentMethod?.displayTitle ?? "",
            hexColor: payable.hexColor,
            iconName: payable.iconName
        )
    }
}
