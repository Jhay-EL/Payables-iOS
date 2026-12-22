//
//  WatchSyncAndSummaryTests.swift
//  PayablesTests
//
//  Unit tests verifying Apple Watch billing-cycle parity, price history & FX
//  conversion, optimistic mutation & reconciliation, idempotent iPhone command
//  application, App Group snapshot persistence, deep links, and Smart Stack scoring.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit
#endif
@testable import Payables

struct WatchSyncAndSummaryTests {

    @Test func watchBillingCycleMatchesPayableBillingCycle() {
        let cal = utcCalendar()
        let anchor = utcDate(2026, 1, 31)
        let amount = Decimal(string: "120.00")!

        for cycle in BillingCycle.allCases {
            let watchCycle = WatchBillingCycle(rawValue: cycle.rawValue)
            #expect(watchCycle != nil)
            if let watchCycle {
                #expect(watchCycle.advance(date: anchor, calendar: cal) == cycle.advance(date: anchor, calendar: cal))
                #expect(watchCycle.monthlyEquivalent(for: amount) == cycle.monthlyEquivalent(for: amount))
            }
        }
    }

    @Test func activePriceAndForeignCurrencyConversionRespectRatesAndHistory() {
        let cal = utcCalendar()
        let today = utcDate(2026, 6, 15)

        let record = WatchPayableRecord(
            id: UUID(),
            title: "Euro Service",
            amount: Decimal(string: "10.00")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 1, 1),
            nextDueDate: utcDate(2026, 6, 20),
            priceHistory: [
                WatchPriceHistoryEntry(effectiveDate: utcDate(2026, 1, 1), amount: Decimal(string: "10.00")!, currencyCode: "EUR"),
                WatchPriceHistoryEntry(effectiveDate: utcDate(2026, 6, 1), amount: Decimal(string: "12.00")!, currencyCode: "EUR"),
                WatchPriceHistoryEntry(effectiveDate: utcDate(2026, 8, 1), amount: Decimal(string: "15.00")!, currencyCode: "EUR")
            ]
        )

        let resolved = WatchSummaryCalculator.activePrice(for: record, asOf: today, calendar: cal)
        #expect(resolved.amount == Decimal(string: "12.00")!)
        #expect(resolved.currencyCode == "EUR")

        // Live rates: 1 USD = 0.80 EUR, 1 USD = 1.0 USD -> 12 EUR = 15 USD
        let converted = WatchSummaryCalculator.convertAmountIfAvailable(
            resolved.amount,
            from: "EUR",
            to: "USD",
            ratesPerUSD: ["USD": 1.0, "EUR": 0.80]
        )
        #expect(converted == Decimal(15))

        // Unknown currency returns nil (never mixes raw foreign currency into main total)
        let unknown = WatchSummaryCalculator.convertAmountIfAvailable(
            Decimal(100),
            from: "ZZZ",
            to: "USD",
            ratesPerUSD: ["USD": 1.0]
        )
        #expect(unknown == nil)
    }

    @Test func optimisticMarkAsPaidAndReconciliation() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)
        let recurringID = UUID()
        let oneTimeID = UUID()

        let baseSnapshot = WatchSnapshot(
            generatedAt: today,
            defaultCurrency: "USD",
            payables: [
                WatchPayableRecord(
                    id: recurringID,
                    title: "Netflix",
                    amount: Decimal(string: "15.99")!,
                    currencyCode: "USD",
                    billingCycle: .monthly,
                    startDate: utcDate(2026, 11, 10),
                    nextDueDate: utcDate(2026, 12, 10),
                    isRecurring: true
                ),
                WatchPayableRecord(
                    id: oneTimeID,
                    title: "Annual License",
                    amount: Decimal(string: "49.00")!,
                    currencyCode: "USD",
                    billingCycle: .yearly,
                    startDate: utcDate(2026, 12, 10),
                    nextDueDate: utcDate(2026, 12, 10),
                    isRecurring: false
                )
            ]
        )

        let cmd1 = WatchMutationCommand(id: UUID(), payableID: recurringID, action: .markAsPaid, createdAt: today)
        let cmd2 = WatchMutationCommand(id: UUID(), payableID: oneTimeID, action: .markAsPaid, createdAt: today)

        // Before iPhone acknowledges either command, reconcile replays both on top of stale snapshot
        let unacked = WatchSummaryCalculator.reconcile(
            authoritativeSnapshot: baseSnapshot,
            pendingCommands: [cmd1, cmd2],
            calendar: cal
        )
        #expect(unacked.remainingCommands.count == 2)

        let updatedRecurring = unacked.effectiveSnapshot.payables.first { $0.id == recurringID }
        #expect(updatedRecurring?.nextDueDate == utcDate(2027, 1, 10))
        #expect(updatedRecurring?.paidThroughDate == utcDate(2026, 12, 10))
        #expect(updatedRecurring?.isFinished == false)

        let updatedOneTime = unacked.effectiveSnapshot.payables.first { $0.id == oneTimeID }
        #expect(updatedOneTime?.isFinished == true)

        // Once iPhone acknowledges cmd1 & pushes updated recurring date, cmd1 is pruned while cmd2 stays queued
        var partialAuth = baseSnapshot
        partialAuth.acknowledgedCommandIDs = [cmd1.id]
        partialAuth.payables[0].nextDueDate = utcDate(2027, 1, 10)
        partialAuth.payables[0].paidThroughDate = utcDate(2026, 12, 10)

        let partial = WatchSummaryCalculator.reconcile(
            authoritativeSnapshot: partialAuth,
            pendingCommands: [cmd1, cmd2],
            calendar: cal
        )
        #expect(partial.remainingCommands.map(\.id) == [cmd2.id])
        #expect(partial.effectiveSnapshot.payables.first { $0.id == recurringID }?.nextDueDate == utcDate(2027, 1, 10))
        #expect(partial.effectiveSnapshot.payables.first { $0.id == oneTimeID }?.isFinished == true)
    }

    @Test func smartStackRelevanceScoringPrioritizesUrgentBills() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)

        func snapshotWithDueDay(_ date: Date) -> WatchSnapshot {
            WatchSnapshot(
                generatedAt: today,
                defaultCurrency: "USD",
                payables: [
                    WatchPayableRecord(
                        id: UUID(),
                        title: "Bill",
                        amount: Decimal(20),
                        currencyCode: "USD",
                        billingCycle: .monthly,
                        startDate: date,
                        nextDueDate: date
                    )
                ]
            )
        }

        let overdueScore = WatchSummaryCalculator.summarize(snapshot: snapshotWithDueDay(utcDate(2026, 12, 9)), today: today, calendar: cal).smartStackRelevanceScore
        let todayScore = WatchSummaryCalculator.summarize(snapshot: snapshotWithDueDay(utcDate(2026, 12, 10)), today: today, calendar: cal).smartStackRelevanceScore
        let tomorrowScore = WatchSummaryCalculator.summarize(snapshot: snapshotWithDueDay(utcDate(2026, 12, 11)), today: today, calendar: cal).smartStackRelevanceScore
        let weekScore = WatchSummaryCalculator.summarize(snapshot: snapshotWithDueDay(utcDate(2026, 12, 14)), today: today, calendar: cal).smartStackRelevanceScore
        let laterScore = WatchSummaryCalculator.summarize(snapshot: snapshotWithDueDay(utcDate(2027, 1, 15)), today: today, calendar: cal).smartStackRelevanceScore

        #expect(overdueScore == 100)
        #expect(todayScore == 85)
        #expect(tomorrowScore == 70)
        #expect(weekScore == 45)
        #expect(laterScore == 10)
        #expect(overdueScore > todayScore && todayScore > tomorrowScore && tomorrowScore > weekScore && weekScore > laterScore)
    }

    @Test func watchSharedStoreRoundTripAndDeepLinkParsing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PayablesWatchStoreTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = utcDate(2026, 12, 10)
        let sample = WatchSnapshot.sample(referenceDate: now, currency: "USD")
        WatchSharedStore.saveSnapshot(sample, directory: tempDir)

        let loaded = WatchSharedStore.loadSnapshot(directory: tempDir)
        #expect(loaded?.defaultCurrency == "USD")
        #expect(loaded?.payables.count == sample.payables.count)

        let firstID = sample.payables[0].id
        let cmd = WatchMutationCommand(id: UUID(), payableID: firstID, action: .markAsPaid, createdAt: now)
        WatchSharedStore.savePendingCommands([cmd], directory: tempDir)
        #expect(WatchSharedStore.loadPendingCommands(directory: tempDir).map(\.id) == [cmd.id])

        let reconciled = WatchSharedStore.loadReconciledSnapshot(directory: tempDir, calendar: utcCalendar())
        let advanced = reconciled?.payables.first { $0.id == firstID }
        #expect(advanced?.nextDueDate != sample.payables[0].nextDueDate)

        // Deep link round trips
        #expect(WatchDeepLink.parse(WatchDeepLink.dashboard.url) == .dashboard)
        #expect(WatchDeepLink.parse(WatchDeepLink.scope(.thisWeek).url) == .scope(.thisWeek))
        #expect(WatchDeepLink.parse(WatchDeepLink.payable(id: firstID).url) == .payable(id: firstID))
        #expect(WatchDeepLink.parse(URL(string: "https://example.com")!) == nil)
    }

    #if os(iOS)
    @Test @MainActor func coordinatorAppliesWatchCommandIdempotently() throws {
        let schema = Schema([Payable.self, Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let dueDate = utcDate(2026, 12, 15)
        let payable = Payable(
            title: "Spotify",
            amount: Decimal(string: "10.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: dueDate
        )
        payable.nextDueDate = dueDate
        context.insert(payable)
        try context.save()

        let command = WatchMutationCommand(
            id: UUID(),
            payableID: payable.id,
            action: .markAsPaid,
            createdAt: dueDate
        )

        let firstApplied = WatchSyncCoordinator.shared.applyCommandIfNeeded(
            command,
            in: context,
            performSideEffects: false
        )
        #expect(firstApplied == true)
        let advancedDueDate = payable.nextDueDate
        #expect(advancedDueDate > dueDate)

        // Replaying the exact same command ID must be a no-op (prevents double-advancing due date)
        let secondApplied = WatchSyncCoordinator.shared.applyCommandIfNeeded(
            command,
            in: context,
            performSideEffects: false
        )
        #expect(secondApplied == false)
        #expect(payable.nextDueDate == advancedDueDate)
    }
    #endif

    @Test func dualChannelMergeSupportsStandaloneCloudKitAndPreservesPhonePreferences() {
        let cal = utcCalendar()
        let olderDate = utcDate(2026, 12, 10)
        let newerDate = utcDate(2026, 12, 12)
        let billID = UUID()

        let cloudOnlyRecord = WatchPayableRecord(
            id: billID,
            title: "Glovo",
            amount: Decimal(string: "5.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: olderDate,
            nextDueDate: utcDate(2026, 12, 25),
            updatedAt: newerDate
        )

        // 1. Standalone CloudKit (no WatchConnectivity snapshot) infers dominant EUR currency
        let standalone = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: nil,
            cloudRecords: [cloudOnlyRecord],
            cloudUpdatedAt: newerDate,
            fallbackCurrency: "USD",
            pendingCommands: [],
            calendar: cal
        )
        #expect(standalone.source == .iCloud)
        #expect(standalone.effectiveSnapshot?.defaultCurrency == "EUR")
        #expect(standalone.effectiveSnapshot?.payables.count == 1)

        // 2. Both channels present: newer CloudKit record wins while iPhone FX rates & accent color are preserved
        let stalePhoneRecord = WatchPayableRecord(
            id: billID,
            title: "Glovo Old",
            amount: Decimal(string: "4.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: olderDate,
            nextDueDate: utcDate(2026, 12, 25),
            updatedAt: olderDate
        )
        let wcSnapshot = WatchSnapshot(
            generatedAt: olderDate,
            defaultCurrency: "EUR",
            liveRatesPerUSD: ["USD": 1.0, "EUR": 0.92],
            accentColorHex: "#FF9500",
            payables: [stalePhoneRecord]
        )

        let dual = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: wcSnapshot,
            cloudRecords: [cloudOnlyRecord],
            cloudUpdatedAt: newerDate,
            fallbackCurrency: "USD",
            pendingCommands: [],
            calendar: cal
        )
        #expect(dual.source == .iCloudAndiPhone)
        #expect(dual.effectiveSnapshot?.accentColorHex == "#FF9500")
        #expect(dual.effectiveSnapshot?.liveRatesPerUSD["EUR"] == 0.92)
        #expect(dual.effectiveSnapshot?.payables.first?.title == "Glovo")
        #expect(dual.effectiveSnapshot?.payables.first?.amount == Decimal(string: "5.99")!)
    }

    @Test func deliveredNotificationCleanupClearsOnPaidDismissedInactiveAndPreservesFutureCycles() {
        let cal = utcCalendar()
        let advanceDelivered = utcDate(2026, 12, 21)
        let dueDelivered = utcDate(2026, 12, 22)
        let dismissedAt = dueDelivered.addingTimeInterval(5 * 60)
        let snoozeDelivered = dueDelivered.addingTimeInterval(65 * 60)
        let paidThrough = utcDate(2026, 12, 22)
        let nextMonthDelivered = utcDate(2027, 1, 21)

        // 1. Active unpaid bill with no dismiss -> keep delivered notification
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: dueDelivered,
            isActive: true,
            paidThroughDate: nil,
            notificationDismissedAt: nil,
            calendar: cal
        ) == false)

        // 2. Paid on Watch -> clears BOTH Dec 21 advance & Dec 22 due-date banners, keeps Jan 21 reminder
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: advanceDelivered,
            isActive: true,
            paidThroughDate: paidThrough,
            notificationDismissedAt: nil,
            calendar: cal
        ) == true)
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: dueDelivered,
            isActive: true,
            paidThroughDate: paidThrough,
            notificationDismissedAt: nil,
            calendar: cal
        ) == true)
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: nextMonthDelivered,
            isActive: true,
            paidThroughDate: paidThrough,
            notificationDismissedAt: nil,
            calendar: cal
        ) == false)

        // 3. Dismissed on Watch at 09:05 -> clears 09:00 banner, keeps 10:05 snooze
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: dueDelivered,
            isActive: true,
            paidThroughDate: nil,
            notificationDismissedAt: dismissedAt,
            calendar: cal
        ) == true)
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: snoozeDelivered,
            isActive: true,
            paidThroughDate: nil,
            notificationDismissedAt: dismissedAt,
            calendar: cal
        ) == false)

        // 4. Paused or finished bill -> always clears
        #expect(WatchSummaryCalculator.shouldClearDeliveredNotification(
            deliveredDate: nextMonthDelivered,
            isActive: false,
            paidThroughDate: nil,
            notificationDismissedAt: nil,
            calendar: cal
        ) == true)
    }

    #if os(iOS)
    @Test @MainActor func dismissNotificationCommandSyncsTimestampIdempotently() throws {
        let schema = Schema([Payable.self, Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let dueDate = utcDate(2026, 12, 22)
        let dismissTime = dueDate.addingTimeInterval(3600)
        let payable = Payable(
            title: "Netflix",
            amount: Decimal(string: "15.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: dueDate
        )
        payable.nextDueDate = dueDate
        context.insert(payable)
        try context.save()

        let dismissCommand = WatchMutationCommand(
            id: UUID(),
            payableID: payable.id,
            action: .dismissNotification,
            createdAt: dismissTime
        )

        let applied = WatchSyncCoordinator.shared.applyCommandIfNeeded(
            dismissCommand,
            in: context,
            performSideEffects: false
        )
        #expect(applied == true)
        #expect(payable.notificationDismissedAt == dismissTime)
        #expect(payable.nextDueDate == dueDate) // Dismissing does not mark paid

        // Replaying the same command ID is a no-op
        let replayed = WatchSyncCoordinator.shared.applyCommandIfNeeded(
            dismissCommand,
            in: context,
            performSideEffects: false
        )
        #expect(replayed == false)
    }
    #endif

    @Test func upNextOrderingMatchesExactDueTimestampAndPaidCurrentCycleHidesMarkPaid() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 22)
        let dec28 = utcDate(2026, 12, 28)

        let netflix = WatchPayableRecord(
            id: UUID(),
            title: "Netflix",
            amount: Decimal(string: "13.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: dec28,
            nextDueDate: dec28
        )
        let google = WatchPayableRecord(
            id: UUID(),
            title: "Google",
            amount: Decimal(string: "1.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: dec28,
            nextDueDate: dec28
        )

        // Same due timestamp preserves iPhone's order (Netflix before Google, not re-sorted alphabetically)
        let ordered = WatchSummaryCalculator.upNextItems(from: [netflix, google], today: today, calendar: cal)
        #expect(ordered.map(\.title) == ["Netflix", "Google"])

        // Unpaid bill can be marked paid
        var glovo = WatchPayableRecord(
            id: UUID(),
            title: "Glovo",
            amount: Decimal(string: "5.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 12, 25),
            nextDueDate: utcDate(2026, 12, 25)
        )
        #expect(WatchSummaryCalculator.isPaidForCurrentCycle(glovo, today: today, calendar: cal) == false)

        // Immediately after marking paid on Dec 22 (paidThrough Dec 25, nextDue Jan 25) -> already paid!
        glovo.paidThroughDate = utcDate(2026, 12, 25)
        glovo.nextDueDate = utcDate(2027, 1, 25)
        #expect(WatchSummaryCalculator.isPaidForCurrentCycle(glovo, today: today, calendar: cal) == true)
        #expect(WatchSummaryCalculator.isPaidForCurrentCycle(glovo, today: utcDate(2026, 12, 28), calendar: cal) == true)

        // Once January's cycle enters the 7-day upcoming window (Jan 18) -> Mark Paid reappears!
        #expect(WatchSummaryCalculator.isPaidForCurrentCycle(glovo, today: utcDate(2027, 1, 18), calendar: cal) == false)
    }

    @Test func customIconDownsampleCacheAndPruningWorkCleanly() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PayablesWatchIconTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Key sanitization strips directory traversal and enforces .png extension
        #expect(WatchSharedStore.sanitizedIconKey("../evil/netflix logo") == "netflix_logo.png")
        #expect(WatchSharedStore.sanitizedIconKey("spotify.png") == "spotify.png")

        // Generate a 256×256 PNG and confirm downsampling to <= 96×96 PNG + cache round-trip + pruning
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
        let largePNG = renderer.pngData { ctx in
            UIColor.systemRed.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        }

        let downsampled = WatchSharedStore.downsampleToWatchPNG(rawData: largePNG, maxPixelSize: 96)
        #expect(downsampled != nil)
        if let downsampled, let uiImage = UIImage(data: downsampled) {
            #expect(Int(uiImage.size.width * uiImage.scale) <= 96)
            #expect(Int(uiImage.size.height * uiImage.scale) <= 96)
        }

        #expect(WatchSharedStore.saveIconData(largePNG, forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.saveIconData(largePNG, forKey: "old_brand.png", directory: tempDir) == true)
        #expect(WatchSharedStore.hasIcon(forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.loadIconData(forKey: "netflix.png", directory: tempDir) != nil)

        WatchSharedStore.pruneUnusedIcons(keepingKeys: ["netflix.png"], directory: tempDir)
        #expect(WatchSharedStore.hasIcon(forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.hasIcon(forKey: "old_brand.png", directory: tempDir) == false)
    }
}
