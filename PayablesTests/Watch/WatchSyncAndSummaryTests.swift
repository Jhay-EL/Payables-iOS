//
//  WatchSyncAndSummaryTests.swift
//  PayablesTests
//
//  Unit tests verifying Apple Watch billing-cycle parity, price history & FX
//  conversion, optimistic mutation & reconciliation, idempotent iPhone command
//  application, App Group snapshot persistence, deep links, and Smart Stack scoring.
//

import Foundation
import ImageIO
import SwiftData
import SwiftUI
import Testing
import UniformTypeIdentifiers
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

        // Generate a 256×256 PNG via cross-platform CoreGraphics + ImageIO and confirm downsampling to <= 96×96 PNG
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let cgContext = try #require(CGContext(
            data: nil,
            width: 256,
            height: 256,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))
        cgContext.setFillColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
        cgContext.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        let cgImage = try #require(cgContext.makeImage())
        let pngBuffer = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            pngBuffer,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        let largePNG = pngBuffer as Data

        let downsampled = WatchSharedStore.downsampleToWatchPNG(rawData: largePNG, maxPixelSize: 96)
        #expect(downsampled != nil)
        if let downsampled,
           let source = CGImageSourceCreateWithData(downsampled as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int {
            #expect(width <= 96)
            #expect(height <= 96)
        }

        #expect(WatchSharedStore.saveIconData(largePNG, forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.saveIconData(largePNG, forKey: "old_brand.png", directory: tempDir) == true)
        #expect(WatchSharedStore.hasIcon(forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.loadIconData(forKey: "netflix.png", directory: tempDir) != nil)

        WatchSharedStore.pruneUnusedIcons(keepingKeys: ["netflix.png"], directory: tempDir)
        #expect(WatchSharedStore.hasIcon(forKey: "netflix.png", directory: tempDir) == true)
        #expect(WatchSharedStore.hasIcon(forKey: "old_brand.png", directory: tempDir) == false)
    }

    @Test func watchPreferencesRoundTripLegacyDecodeAndStoreReset() throws {
        // 1. Custom preferences Codable round-trip through WatchSnapshot
        let customPrefs = WatchPreferences(
            summaryMetric: .thisWeekDue,
            upNextWindow: .thisWeek,
            upNextLimit: 3,
            showCustomIcons: false,
            showConvertedAmounts: false,
            privacyMode: .complicationsOnly,
            swipeToMarkPaidEnabled: false,
            confirmMarkPaid: false,
            showSecondaryActions: false,
            hapticsEnabled: false,
            complicationMode: .monthlyTotal,
            smartStackUrgentBoost: false,
            syncNotificationDismissals: false
        )
        let snapshot = WatchSnapshot(
            generatedAt: utcDate(2026, 12, 22),
            defaultCurrency: "EUR",
            preferences: customPrefs
        )
        let encoded = try #require(WatchSharedStore.encodeSnapshot(snapshot))
        let decoded = try #require(WatchSharedStore.decodeSnapshot(from: encoded))
        #expect(decoded.preferences == customPrefs)

        // 2. Legacy snapshot JSON without `preferences` key decodes cleanly to `.default`
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-22T00:00:00Z",
          "defaultCurrency": "USD",
          "liveRatesPerUSD": {},
          "payables": [],
          "acknowledgedCommandIDs": []
        }
        """.data(using: .utf8)!
        let legacyDecoded = try #require(WatchSharedStore.decodeSnapshot(from: legacyJSON))
        #expect(legacyDecoded.preferences == .default)

        // 3. WatchPreferencesStore save / load / reset on isolated suite
        let suiteName = "WatchPrefsTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(WatchPreferencesStore.load(defaults: defaults) == .default)
        WatchPreferencesStore.save(customPrefs, defaults: defaults)
        #expect(WatchPreferencesStore.load(defaults: defaults) == customPrefs)
        #expect(WatchPreferencesStore.reset(defaults: defaults) == .default)
        #expect(WatchPreferencesStore.load(defaults: defaults) == .default)
    }

    @Test func watchPreferencesFilterUpNextBoostRelevanceAndSurviveCloudKitMerge() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)

        let overdue = WatchPayableRecord(
            id: UUID(),
            title: "Overdue Bill",
            amount: Decimal(10),
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 11, 8),
            nextDueDate: utcDate(2026, 12, 8)
        )
        let thisWeek = WatchPayableRecord(
            id: UUID(),
            title: "Week Bill",
            amount: Decimal(15),
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 11, 13),
            nextDueDate: utcDate(2026, 12, 13)
        )
        let thisMonth = WatchPayableRecord(
            id: UUID(),
            title: "Month Bill",
            amount: Decimal(25),
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 11, 26),
            nextDueDate: utcDate(2026, 12, 26)
        )
        let nextMonth = WatchPayableRecord(
            id: UUID(),
            title: "Future Bill",
            amount: Decimal(40),
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 12, 15),
            nextDueDate: utcDate(2027, 1, 15)
        )
        let all = [overdue, thisWeek, thisMonth, nextMonth]

        // 1. Up Next windows & custom limit
        #expect(WatchSummaryCalculator.upNextItems(from: all, window: .thisWeek, today: today, calendar: cal, limit: 6).map(\.title) == ["Overdue Bill", "Week Bill"])
        #expect(WatchSummaryCalculator.upNextItems(from: all, window: .thisMonth, today: today, calendar: cal, limit: 6).map(\.title) == ["Overdue Bill", "Week Bill", "Month Bill"])
        #expect(WatchSummaryCalculator.upNextItems(from: all, window: .allActive, today: today, calendar: cal, limit: 6).map(\.title) == ["Overdue Bill", "Week Bill", "Month Bill", "Future Bill"])
        #expect(WatchSummaryCalculator.upNextItems(from: all, window: .allActive, today: today, calendar: cal, limit: 2).count == 2)

        // 2. Smart Stack urgent boost toggle & dueThisMonthTotal
        var unboostedPrefs = WatchPreferences.default
        unboostedPrefs.smartStackUrgentBoost = false
        let unboostedSnapshot = WatchSnapshot(
            generatedAt: today,
            defaultCurrency: "USD",
            payables: all,
            preferences: unboostedPrefs
        )
        let metrics = WatchSummaryCalculator.summarize(snapshot: unboostedSnapshot, today: today, calendar: cal)
        #expect(metrics.smartStackRelevanceScore == 10)
        #expect(metrics.dueThisMonthTotal == Decimal(40)) // Week Bill (15) + Month Bill (25)

        // 3. Dual-channel merge preserves WatchPreferences from iPhone & fallback on CloudKit-only
        var customPrefs = WatchPreferences.default
        customPrefs.privacyMode = .everywhere
        customPrefs.complicationMode = .weeklyTotal

        let standaloneCloud = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: nil,
            cloudRecords: [thisWeek],
            cloudUpdatedAt: today,
            fallbackCurrency: "USD",
            fallbackPreferences: customPrefs,
            pendingCommands: [],
            calendar: cal
        )
        #expect(standaloneCloud.effectiveSnapshot?.preferences == customPrefs)

        let wcSnapshot = WatchSnapshot(
            generatedAt: utcDate(2026, 12, 9),
            defaultCurrency: "USD",
            payables: [thisWeek],
            preferences: customPrefs
        )
        let dualMerged = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: wcSnapshot,
            cloudRecords: [thisWeek, thisMonth],
            cloudUpdatedAt: today,
            fallbackCurrency: "USD",
            pendingCommands: [],
            calendar: cal
        )
        #expect(dualMerged.effectiveSnapshot?.preferences == customPrefs)
        #expect(dualMerged.effectiveSnapshot?.payables.count == 2)
    }

    #if os(iOS)
    @Test @MainActor func appleWatchPreviewGeometryAndBezelConcentricity() {
        let M = AppleWatchHardwareMetrics.self

        // Exact Apple Watch 46mm logical OLED resolution (416 × 496 px @2x)
        #expect(M.screenWidth == 208)
        #expect(M.screenHeight == 248)
        #expect(M.glassWidth == M.screenWidth + M.bezelHorizontal * 2)
        #expect(M.glassHeight == M.screenHeight + M.bezelVertical * 2)
        #expect(M.caseWidth == M.glassWidth + M.rimHorizontal * 2)
        #expect(M.caseHeight == M.glassHeight + M.rimVertical * 2)

        // Concentric corner progression: screen < glass < case
        #expect(M.screenCornerRadius < M.glassCornerRadius)
        #expect(M.glassCornerRadius < M.caseCornerRadius)

        // Case aspect ratio stays faithful to real 46mm Apple Watch (39mm / 46mm ≈ 0.848)
        let caseAspect = M.caseWidth / M.caseHeight
        #expect(caseAspect > 0.83 && caseAspect < 0.86)

        // Digital Crown & Side Button fit strictly along the straight right edge
        let straightHalfHeight = (M.caseHeight / 2) - M.caseCornerRadius
        #expect(abs(M.crownOffsetY) + (M.crownHeight / 2) < straightHalfHeight)
        #expect(abs(M.sideButtonOffsetY) + (M.sideButtonHeight / 2) < straightHalfHeight)
        // Crown sits above Side Button without overlap
        #expect(M.crownOffsetY + (M.crownHeight / 2) < M.sideButtonOffsetY - (M.sideButtonHeight / 2))

        // Render both Watch App and Smart Stack modes to verify zero layout crashes
        let sample = WatchSnapshot.sample(referenceDate: utcDate(2026, 12, 22), currency: "USD")
        for mode in WatchPreviewMode.allCases {
            for scheme in [ColorScheme.dark, ColorScheme.light] {
                let preview = AppleWatchLivePreview(
                    snapshot: sample,
                    preferences: sample.preferences,
                    previewMode: mode,
                    allPayables: []
                )
                .padding(24)
                .background(scheme == .dark ? Color.black : Color(uiColor: .systemGroupedBackground))
                .environment(\.colorScheme, scheme)

                let renderer = ImageRenderer(content: preview)
                renderer.scale = 3.0
                let image = renderer.uiImage
                #expect(image != nil)
                if let dumpDir = ProcessInfo.processInfo.environment["WATCH_PREVIEW_DUMP_DIR"],
                   let data = image?.pngData() {
                    let schemeName = scheme == .dark ? "dark" : "light"
                    let modeName = mode == .app ? "app" : "smartstack"
                    let url = URL(fileURLWithPath: dumpDir).appendingPathComponent("watch_\(modeName)_\(schemeName).png")
                    try? data.write(to: url)
                }
            }
        }
    }

    @Test @MainActor func watchStatusSummaryHandlesCheckingPairedConnectedAndSyncedStates() {
        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: true,
            isPaired: false,
            isWatchAppInstalled: false,
            isReachable: false,
            hasSyncedBefore: false
        ) == "Checking…")

        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: false,
            isPaired: false,
            isWatchAppInstalled: false,
            isReachable: false,
            hasSyncedBefore: false
        ) == "Not Paired")

        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: false,
            isPaired: true,
            isWatchAppInstalled: false,
            isReachable: false,
            hasSyncedBefore: false
        ) == "Not Installed")

        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: false,
            isPaired: true,
            isWatchAppInstalled: true,
            isReachable: true,
            hasSyncedBefore: false
        ) == "Connected")

        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: false,
            isPaired: true,
            isWatchAppInstalled: true,
            isReachable: false,
            hasSyncedBefore: true
        ) == "Synced")

        #expect(WatchSyncCoordinator.resolveStatusSummary(
            isChecking: false,
            isPaired: true,
            isWatchAppInstalled: true,
            isReachable: false,
            hasSyncedBefore: false
        ) == "Paired")
    }

    @Test func offlinePendingCommandsAreNotDoubleAppliedOnReloadOrWidgetRead() throws {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)
        let billID = UUID()
        let pauseBillID = UUID()

        let base = WatchSnapshot(
            generatedAt: today,
            defaultCurrency: "USD",
            payables: [
                WatchPayableRecord(
                    id: billID,
                    title: "Netflix",
                    amount: Decimal(string: "15.99")!,
                    currencyCode: "USD",
                    billingCycle: .monthly,
                    startDate: utcDate(2026, 11, 10),
                    nextDueDate: today,
                    isRecurring: true
                ),
                WatchPayableRecord(
                    id: pauseBillID,
                    title: "Gym",
                    amount: Decimal(39),
                    currencyCode: "USD",
                    billingCycle: .monthly,
                    startDate: utcDate(2026, 11, 15),
                    nextDueDate: utcDate(2026, 12, 15),
                    isRecurring: true
                )
            ]
        )

        let pending = [
            WatchMutationCommand(id: UUID(), payableID: billID, action: .markAsPaid, createdAt: today),
            WatchMutationCommand(id: UUID(), payableID: pauseBillID, action: .togglePause, createdAt: today)
        ]

        let merged = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: base,
            cloudRecords: [],
            cloudUpdatedAt: nil,
            pendingCommands: pending,
            calendar: cal
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("watch-offline-replay-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Persist baseSnapshot (NOT effectiveSnapshot) alongside pending commands
        WatchSharedStore.saveSnapshot(try #require(merged.baseSnapshot), directory: tempDir)
        WatchSharedStore.savePendingCommands(merged.remainingCommands, directory: tempDir)

        // Simulate WidgetKit reading loadReconciledSnapshot() AND Watch app restarting while still offline
        let widgetSnapshot = try #require(WatchSharedStore.loadReconciledSnapshot(directory: tempDir, calendar: cal))
        let widgetNetflix = try #require(widgetSnapshot.payables.first { $0.id == billID })
        let widgetGym = try #require(widgetSnapshot.payables.first { $0.id == pauseBillID })

        // Netflix advanced ONCE (Dec 10 -> Jan 10, NOT Feb 10)
        #expect(cal.isDate(widgetNetflix.nextDueDate, inSameDayAs: utcDate(2027, 1, 10)))
        // Gym remains paused (NOT double-toggled back to active)
        #expect(widgetGym.isPaused == true)

        // Second simulated Watch app relaunch still reconciles identically
        let relaunchLoaded = WatchSharedStore.loadSnapshot(directory: tempDir)
        let relaunchPending = WatchSharedStore.loadPendingCommands(directory: tempDir)
        let relaunchMerged = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: relaunchLoaded,
            cloudRecords: [],
            cloudUpdatedAt: nil,
            pendingCommands: relaunchPending,
            calendar: cal
        )
        let relaunchGym = try #require(relaunchMerged.effectiveSnapshot?.payables.first { $0.id == pauseBillID })
        #expect(relaunchGym.isPaused == true)
    }

    @Test @MainActor func duplicateCrossDeviceMarkPaidAndPauseOnFinishedAreSafelyBlocked() throws {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)
        let billID = UUID()
        let finishedID = UUID()

        let base = WatchSnapshot(
            generatedAt: today,
            defaultCurrency: "USD",
            payables: [
                WatchPayableRecord(
                    id: billID,
                    title: "iCloud+",
                    amount: Decimal(string: "2.99")!,
                    currencyCode: "USD",
                    billingCycle: .monthly,
                    startDate: utcDate(2026, 11, 10),
                    nextDueDate: today,
                    isRecurring: true
                ),
                WatchPayableRecord(
                    id: finishedID,
                    title: "Old Plan",
                    amount: Decimal(10),
                    currencyCode: "USD",
                    billingCycle: .monthly,
                    startDate: utcDate(2026, 1, 1),
                    nextDueDate: utcDate(2026, 6, 1),
                    isFinished: true
                )
            ]
        )

        // Two distinct Mark Paid commands for the same billing cycle (e.g. rapid double-tap or offline cross-device)
        let cmd1 = WatchMutationCommand(id: UUID(), payableID: billID, action: .markAsPaid, createdAt: today)
        let cmd2 = WatchMutationCommand(id: UUID(), payableID: billID, action: .markAsPaid, createdAt: today)
        let pauseFinished = WatchMutationCommand(id: UUID(), payableID: finishedID, action: .togglePause, createdAt: today)

        let after1 = WatchSummaryCalculator.applyOptimisticCommand(cmd1, to: base, calendar: cal)
        let after2 = WatchSummaryCalculator.applyOptimisticCommand(cmd2, to: after1, calendar: cal)
        let afterPause = WatchSummaryCalculator.applyOptimisticCommand(pauseFinished, to: after2, calendar: cal)

        let icloud = try #require(afterPause.payables.first { $0.id == billID })
        let finished = try #require(afterPause.payables.first { $0.id == finishedID })
        // Only advanced ONE month (Jan 10, never Feb 10)
        #expect(cal.isDate(icloud.nextDueDate, inSameDayAs: utcDate(2027, 1, 10)))
        // Finished bill was NOT paused
        #expect(finished.isPaused == false)

        // Verify same protection on iPhone WatchSyncCoordinator + deleted-bill idempotency
        let schema = Schema([Payable.self, Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let payable = Payable(
            id: billID,
            title: "iCloud+",
            amount: Decimal(string: "2.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true
        )
        payable.nextDueDate = today
        context.insert(payable)
        try context.save()

        let coordinator = WatchSyncCoordinator.shared
        #expect(coordinator.applyCommandIfNeeded(cmd1, in: context, performSideEffects: false) == true)
        #expect(coordinator.applyCommandIfNeeded(cmd2, in: context, performSideEffects: false) == false)
        #expect(cal.isDate(payable.nextDueDate, inSameDayAs: utcDate(2027, 1, 10)))

        // Command targeting a bill already deleted on iPhone returns false without crashing
        let deletedCmd = WatchMutationCommand(id: UUID(), payableID: UUID(), action: .markAsPaid, createdAt: today)
        #expect(coordinator.applyCommandIfNeeded(deletedCmd, in: context, performSideEffects: false) == false)
    }

    @Test func dualChannelMergePreservesIconsLightBackingAndConcurrentEditsWithoutResurrectingDeletedBills() throws {
        let cal = utcCalendar()
        let t0 = utcDate(2026, 12, 10)
        let t1 = t0.addingTimeInterval(60)
        let t2 = t0.addingTimeInterval(120)

        let billAID = UUID()
        let billBID = UUID()
        let deletedBillID = UUID()

        // iPhone WatchConnectivity snapshot: Bill A edited at t2 (with custom dark logo needing light backing),
        // Bill B at t0, and deletedBillID removed on iPhone.
        let wcSnapshot = WatchSnapshot(
            generatedAt: t2,
            defaultCurrency: "USD",
            payables: [
                WatchPayableRecord(
                    id: billAID,
                    title: "Apple One (Edited)",
                    amount: Decimal(string: "19.95")!,
                    currencyCode: "USD",
                    nextDueDate: utcDate(2026, 12, 20),
                    customIconKey: "apple.png",
                    iconNeedsLightBacking: true,
                    updatedAt: t2
                ),
                WatchPayableRecord(
                    id: billBID,
                    title: "Spotify",
                    amount: Decimal(string: "10.99")!,
                    currencyCode: "USD",
                    nextDueDate: utcDate(2026, 12, 12),
                    customIconKey: "spotify.png",
                    iconNeedsLightBacking: false,
                    updatedAt: t0
                )
            ]
        )

        // CloudKit store on Watch: Bill A still old (t0), Bill B marked paid at t1 (missing customIconKey & backing),
        // and stale deletedBillID not yet purged from CloudKit.
        let cloudRecords = [
            WatchPayableRecord(
                id: billAID,
                title: "Apple One",
                amount: Decimal(string: "16.95")!,
                currencyCode: "USD",
                nextDueDate: utcDate(2026, 12, 20),
                customIconKey: nil,
                iconNeedsLightBacking: false,
                updatedAt: t0
            ),
            WatchPayableRecord(
                id: billBID,
                title: "Spotify",
                amount: Decimal(string: "10.99")!,
                currencyCode: "USD",
                nextDueDate: utcDate(2027, 1, 12),
                paidThroughDate: utcDate(2026, 12, 12),
                customIconKey: nil,
                iconNeedsLightBacking: false,
                updatedAt: t1
            ),
            WatchPayableRecord(
                id: deletedBillID,
                title: "Deleted Bill",
                amount: Decimal(5),
                currencyCode: "USD",
                nextDueDate: utcDate(2026, 12, 25),
                updatedAt: t0
            )
        ]

        let merged = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: wcSnapshot,
            cloudRecords: cloudRecords,
            cloudUpdatedAt: t1,
            pendingCommands: [],
            calendar: cal
        )

        let effective = try #require(merged.effectiveSnapshot)
        #expect(merged.source == .iCloudAndiPhone)
        // Deleted bill is NOT resurrected
        #expect(effective.payables.count == 2)
        #expect(effective.payables.contains { $0.id == deletedBillID } == false)

        let mergedA = try #require(effective.payables.first { $0.id == billAID })
        let mergedB = try #require(effective.payables.first { $0.id == billBID })

        // Bill A keeps iPhone's newer edit AND icon + light backing
        #expect(mergedA.title == "Apple One (Edited)")
        #expect(mergedA.customIconKey == "apple.png")
        #expect(mergedA.iconNeedsLightBacking == true)

        // Bill B keeps Watch CloudKit's newer Mark Paid state AND preserves iPhone's customIconKey
        #expect(cal.isDate(mergedB.nextDueDate, inSameDayAs: utcDate(2027, 1, 12)))
        #expect(mergedB.paidThroughDate != nil)
        #expect(mergedB.customIconKey == "spotify.png")

        // Also test when CloudKit is globally newer (t3 > t2): still preserves iconNeedsLightBacking from iPhone!
        let t3 = t0.addingTimeInterval(180)
        var newerCloudA = cloudRecords[0]
        newerCloudA.title = "Apple One (iPad Edit)"
        newerCloudA.updatedAt = t3
        let mergedNewerCK = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: wcSnapshot,
            cloudRecords: [newerCloudA, cloudRecords[1]],
            cloudUpdatedAt: t3,
            pendingCommands: [],
            calendar: cal
        )
        let mergedNewerA = try #require(mergedNewerCK.effectiveSnapshot?.payables.first { $0.id == billAID })
        #expect(mergedNewerA.title == "Apple One (iPad Edit)")
        #expect(mergedNewerA.customIconKey == "apple.png")
        #expect(mergedNewerA.iconNeedsLightBacking == true)
    }

    @Test @MainActor func pairAppleWatchOnboardingScreenRendersCleanlyInLightAndDarkMode() {
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let view = AppleWatchPairOnboardingView(
                isChecking: false,
                onOpenWatchApp: {},
                onRecheck: {}
            )
            .frame(width: 390, height: 760)
            .environment(\.colorScheme, scheme)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 3.0
            let image = renderer.uiImage
            #expect(image != nil)

            if let dumpDir = ProcessInfo.processInfo.environment["WATCH_PREVIEW_DUMP_DIR"],
               let data = image?.pngData() {
                let schemeName = scheme == .dark ? "dark" : "light"
                let url = URL(fileURLWithPath: dumpDir).appendingPathComponent("watch_pair_\(schemeName).png")
                try? data.write(to: url)
            }
        }
    }
    #endif
}
