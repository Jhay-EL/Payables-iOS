//
//  AppIntentsAndSpotlightTests.swift
//  PayablesTests
//
//  Unit tests for live-data Siri & Shortcuts App Intents, privacy gates,
//  multi-currency & price-history accuracy, mutations, CoreSpotlight indexing
//  fingerprints / amount redaction, and extended deep-link routing.
//

import CoreSpotlight
import Foundation
import SwiftData
import Testing
@testable import Payables

@Suite(.serialized)
@MainActor
struct AppIntentsAndSpotlightTests {

    private func makeTestCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func makeInMemoryStore(
        defaultCurrency: String = "USD",
        shortcutsEnabled: Bool? = true,
        biometricLockEnabled: Bool = false,
        rateTable: CachedExchangeRateTable? = nil
    ) throws -> (store: PayablesIntentDataStore, container: ModelContainer, defaults: UserDefaults, suiteName: String) {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])

        let suiteName = "AppIntentsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(defaultCurrency, forKey: PayablesIntentDataStore.defaultCurrencyKey)
        if let shortcutsEnabled {
            defaults.set(shortcutsEnabled, forKey: PayablesIntentDataStore.siriShortcutsEnabledKey)
        }
        defaults.set(biometricLockEnabled, forKey: PayablesIntentDataStore.biometricLockEnabledKey)

        let store = PayablesIntentDataStore(
            modelContainer: container,
            defaults: defaults,
            rateTableProvider: { rateTable },
            performSideEffects: false
        )
        return (store, container, defaults, suiteName)
    }

    @Test func siriShortcutsEnabledDefaultsTrueAndBlocksWhenTurnedOff() throws {
        // Unset key defaults to true (matching @AppStorage("siriShortcutsEnabled") = true)
        let (defaultStore, _, defaultDefaults, defaultSuite) = try makeInMemoryStore(shortcutsEnabled: nil)
        defer { defaultDefaults.removePersistentDomain(forName: defaultSuite) }
        #expect(defaultStore.isShortcutsEnabled == true)
        _ = try defaultStore.fetchPayables(timeframe: .thisWeek)

        // Explicitly disabled blocks all reads and writes with .shortcutsDisabled
        let (disabledStore, _, disabledDefaults, disabledSuite) = try makeInMemoryStore(shortcutsEnabled: false)
        defer { disabledDefaults.removePersistentDomain(forName: disabledSuite) }
        #expect(disabledStore.isShortcutsEnabled == false)

        #expect(throws: PayablesIntentError.shortcutsDisabled) {
            _ = try disabledStore.fetchPayables(timeframe: .thisWeek)
        }
        #expect(throws: PayablesIntentError.shortcutsDisabled) {
            _ = try disabledStore.computeSpendingSummary()
        }
        #expect(throws: PayablesIntentError.shortcutsDisabled) {
            _ = try disabledStore.addPayable(title: "Netflix", amount: 15.99)
        }
        let suggested = try disabledStore.fetchSuggestedActivePayables()
        #expect(suggested.isEmpty)
    }

    @Test func upcomingPayablesFiltersTimeframesRespectsPriceHistoryAndLiveFX() throws {
        let cal = makeTestCalendar()
        let now = makeDate(2026, 6, 10, calendar: cal)

        let rateTable = CachedExchangeRateTable(
            baseCurrency: "USD",
            rates: ["USD": 1.0, "EUR": 0.5], // 1 EUR = 2 USD for clean assertion math
            lastUpdatedAt: now,
            source: .frankfurter
        )

        let (store, container, defaults, suite) = try makeInMemoryStore(
            defaultCurrency: "USD",
            rateTable: rateTable
        )
        defer { defaults.removePersistentDomain(forName: suite) }

        let context = container.mainContext

        // 1. Overdue USD bill ($20)
        let overdue = Payable(
            title: "Water Bill",
            amount: 20,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: makeDate(2026, 1, 5, calendar: cal)
        )
        overdue.nextDueDate = makeDate(2026, 6, 8, calendar: cal)

        // 2. Due this week EUR bill with price history update (€10 -> €15 effective June 1 => $30 USD)
        let euroStreaming = Payable(
            title: "Euro Stream",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: makeDate(2026, 1, 12, calendar: cal)
        )
        euroStreaming.nextDueDate = makeDate(2026, 6, 12, calendar: cal)
        euroStreaming.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: makeDate(2026, 1, 12, calendar: cal), amount: 10, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: makeDate(2026, 6, 1, calendar: cal), amount: 15, currencyCode: "EUR")
        ]

        // 3. Due later this month ($50)
        let laterMonth = Payable(
            title: "Gym",
            amount: 50,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: makeDate(2026, 1, 25, calendar: cal)
        )
        laterMonth.nextDueDate = makeDate(2026, 6, 25, calendar: cal)

        // 4. Paused & finished items must be excluded from all active/upcoming timeframes
        let paused = Payable(title: "Paused Box", amount: 40, currencyCode: "USD", isPaused: true)
        paused.nextDueDate = makeDate(2026, 6, 11, calendar: cal)
        let finished = Payable(title: "Finished Loan", amount: 90, currencyCode: "USD", isFinished: true)
        finished.nextDueDate = makeDate(2026, 6, 11, calendar: cal)

        for item in [overdue, euroStreaming, laterMonth, paused, finished] {
            context.insert(item)
        }
        try context.save()

        let weekRes = try store.fetchPayables(timeframe: .thisWeek, now: now, calendar: cal)
        #expect(weekRes.items.map(\.title) == ["Euro Stream"])
        #expect(weekRes.items.first?.activeAmount == 15)
        #expect(weekRes.convertedTotal == 30)

        let monthRes = try store.fetchPayables(timeframe: .thisMonth, now: now, calendar: cal)
        #expect(monthRes.items.map(\.title) == ["Euro Stream", "Gym"])
        #expect(monthRes.convertedTotal == 80)

        let overdueRes = try store.fetchPayables(timeframe: .overdue, now: now, calendar: cal)
        #expect(overdueRes.items.map(\.title) == ["Water Bill"])
        #expect(overdueRes.items.first?.isOverdue == true)
        #expect(overdueRes.convertedTotal == 20)

        let allActiveRes = try store.fetchPayables(timeframe: .allActive, now: now, calendar: cal)
        #expect(allActiveRes.items.map(\.title) == ["Water Bill", "Euro Stream", "Gym"])
        #expect(allActiveRes.convertedTotal == 100)
    }

    @Test func spendingSummaryComputesMonthlyYearlyWeeklyAndOverdueTotals() throws {
        let cal = makeTestCalendar()
        let now = makeDate(2026, 6, 10, calendar: cal)
        let (store, container, defaults, suite) = try makeInMemoryStore(defaultCurrency: "USD")
        defer { defaults.removePersistentDomain(forName: suite) }

        let context = container.mainContext

        let monthly = Payable(title: "Spotify", amount: 12, currencyCode: "USD", billingCycle: .monthly)
        monthly.nextDueDate = makeDate(2026, 6, 12, calendar: cal)

        let yearly = Payable(title: "Cloud Backup", amount: 120, currencyCode: "USD", billingCycle: .yearly)
        yearly.nextDueDate = makeDate(2026, 12, 1, calendar: cal)

        let oneTime = Payable(title: "Dentist", amount: 80, currencyCode: "USD", isRecurring: false)
        oneTime.nextDueDate = makeDate(2026, 6, 8, calendar: cal) // overdue

        let paused = Payable(title: "Paused Service", amount: 99, currencyCode: "USD", isPaused: true)

        for item in [monthly, yearly, oneTime, paused] {
            context.insert(item)
        }
        try context.save()

        let summary = try store.computeSpendingSummary(now: now, calendar: cal)
        #expect(summary.activeCount == 3)
        #expect(summary.monthlyTotal == 22) // 12 + (120/12), excludes one-time & paused
        #expect(summary.yearlyTotal == 264)
        #expect(summary.dueThisWeekCount == 1)
        #expect(summary.dueThisWeekTotal == 12)
        #expect(summary.overdueCount == 1)
    }

    @Test func searchMarkAsPaidAndAddPayablePersistToSwiftData() throws {
        let cal = makeTestCalendar()
        let now = makeDate(2026, 6, 10, calendar: cal)
        let (store, container, defaults, suite) = try makeInMemoryStore(defaultCurrency: "USD")
        defer { defaults.removePersistentDomain(forName: suite) }

        // Validation guards
        #expect(throws: PayablesIntentError.invalidTitle) {
            _ = try store.addPayable(title: "   ", amount: 10, now: now, calendar: cal)
        }
        #expect(throws: PayablesIntentError.invalidAmount) {
            _ = try store.addPayable(title: "Netflix", amount: 0, now: now, calendar: cal)
        }

        // Add recurring payable via intent store
        let created = try store.addPayable(
            title: "Netflix",
            amount: Decimal(string: "15.99")!,
            currencyCode: nil, // defaults to mainCurrency ("USD")
            billingCycle: .monthly,
            startDate: makeDate(2026, 6, 15, calendar: cal),
            isRecurring: true,
            notes: "Added via Siri",
            now: now,
            calendar: cal
        )
        #expect(created.title == "Netflix")
        #expect(created.activeCurrencyCode == "USD")
        #expect(created.activeAmount == Decimal(string: "15.99")!)
        #expect(cal.isDate(created.nextDueDate, inSameDayAs: makeDate(2026, 6, 15, calendar: cal)))

        // Fuzzy search finds it
        let matches = try store.searchPayables(matching: "netf", now: now, calendar: cal)
        #expect(matches.map(\.id) == [created.id])

        // Mark recurring payable as paid advances nextDueDate by 1 month
        let paidRecurring = try store.markPayableAsPaid(id: created.id, now: now, calendar: cal)
        #expect(paidRecurring.isFinished == false)
        #expect(cal.isDate(paidRecurring.nextDueDate, inSameDayAs: makeDate(2026, 7, 15, calendar: cal)))

        // Add one-time payable & mark paid finishes it
        let oneTime = try store.addPayable(
            title: "Car Inspection",
            amount: 45,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: makeDate(2026, 6, 12, calendar: cal),
            isRecurring: false,
            now: now,
            calendar: cal
        )
        let paidOneTime = try store.markPayableAsPaid(id: oneTime.id, now: now, calendar: cal)
        #expect(paidOneTime.isFinished == true)

        // Marking already-finished payable throws .payableAlreadyInactive
        #expect(throws: PayablesIntentError.payableAlreadyInactive("Car Inspection")) {
            _ = try store.markPayableAsPaid(id: oneTime.id, now: now, calendar: cal)
        }

        // Verify persisted count directly in SwiftData
        let allPersisted = try container.mainContext.fetch(FetchDescriptor<Payable>())
        #expect(allPersisted.count == 2)
    }

    @Test func spotlightFingerprintDeduplicationAndBiometricAmountRedaction() throws {
        let cal = makeTestCalendar()
        let now = makeDate(2026, 6, 10, calendar: cal)
        let payable = Payable(
            title: "Spotify",
            amount: Decimal(string: "11.99")!,
            currencyCode: "USD",
            billingCycle: .monthly
        )
        payable.nextDueDate = makeDate(2026, 6, 14, calendar: cal)
        let snapshot = PayablesIntentDataStore.makeSnapshot(from: payable, now: now, calendar: cal)

        // Fingerprint stability & change detection
        let fp1 = PayableSpotlightIndexer.computeIndexFingerprint(
            snapshots: [snapshot],
            isShortcutsEnabled: true,
            redactAmounts: false
        )
        let fp2 = PayableSpotlightIndexer.computeIndexFingerprint(
            snapshots: [snapshot],
            isShortcutsEnabled: true,
            redactAmounts: false
        )
        let fpRedacted = PayableSpotlightIndexer.computeIndexFingerprint(
            snapshots: [snapshot],
            isShortcutsEnabled: true,
            redactAmounts: true
        )
        let fpDisabled = PayableSpotlightIndexer.computeIndexFingerprint(
            snapshots: [snapshot],
            isShortcutsEnabled: false,
            redactAmounts: false
        )
        #expect(fp1 == fp2)
        #expect(fp1 != fpRedacted)
        #expect(fpDisabled == "disabled")

        // Biometric lock ON -> monetary amount redacted from CoreSpotlight contentDescription
        let unredactedEntity = PayableEntity(snapshot: snapshot, redactAmountInSpotlight: false)
        let redactedEntity = PayableEntity(snapshot: snapshot, redactAmountInSpotlight: true)
        #expect(unredactedEntity.attributeSet.contentDescription?.contains(snapshot.formattedAmount) == true)
        #expect(redactedEntity.attributeSet.contentDescription?.contains(snapshot.formattedAmount) == false)
        #expect(redactedEntity.attributeSet.title == "Spotify")
    }

    @Test func extendedDeepLinkRoutesParseAndRoundTrip() {
        #expect(WidgetDeepLink.parse(WidgetDeepLink.thisWeek.url) == .thisWeek)
        #expect(WidgetDeepLink.parse(WidgetDeepLink.thisMonth.url) == .thisMonth)
        #expect(WidgetDeepLink.parse(WidgetDeepLink.addPayable.url) == .addPayable)

        let id = UUID()
        #expect(WidgetDeepLink.parse(WidgetDeepLink.payable(id: id).url) == .payable(id: id))
    }
}
