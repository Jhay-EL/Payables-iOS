//
//  WidgetSyncCoordinator.swift
//  Payables
//
//  Keeps the shared App Group widget snapshot synchronized with SwiftData,
//  currency preferences, and cached FX rates, reloading WidgetKit timelines.
//

import Foundation
import SwiftData
import CoreData
import WidgetKit

@MainActor
final class WidgetSyncCoordinator {
    static let shared = WidgetSyncCoordinator()

    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var lastSyncedContentKey: Data?

    private struct SnapshotContentKey: Encodable {
        let defaultCurrency: String
        let liveRatesPerUSD: [String: Double]
        let items: [WidgetPayableItem]
    }

    private init() {}

    /// Starts observing `ModelContext.didSave` notifications for the given `ModelContainer`
    /// and performs an initial snapshot sync.
    func start(container: ModelContainer) {
        if observedContainer !== container {
            observedContainer = container
            if let existing = didSaveObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            if let existing = remoteChangeObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            didSaveObserver = NotificationCenter.default.addObserver(
                forName: ModelContext.didSave,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleSync()
                }
            }
            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleSync(delayMilliseconds: 450)
                }
            }
        }
        syncNow(modelContext: container.mainContext)
    }

    /// Coalesces bursts of saves (e.g. seeding or backup restore) into a single snapshot write and timeline reload.
    func scheduleSync(delayMilliseconds: UInt64 = 180) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delayMilliseconds)))
            guard !Task.isCancelled, let self, let container = self.observedContainer else { return }
            self.syncNow(modelContext: container.mainContext)
        }
    }

    /// Immediately exports active payables into the shared App Group snapshot and reloads WidgetKit timelines
    /// (skipping redundant disk writes and WidgetKit timeline reloads when snapshot content is unchanged).
    func syncNow(modelContext: ModelContext? = nil, force: Bool = false) {
        guard let context = modelContext ?? observedContainer?.mainContext else { return }

        let descriptor = FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)])
        let allPayables = (try? context.fetch(descriptor)) ?? []
        let activeItems = Self.makeWidgetItems(from: allPayables)

        let defaultCurrency = UserDefaults.standard.string(forKey: "defaultCurrency") ?? "USD"
        let liveRates = CurrencyExchangeService.shared.ratesPerUSD

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let contentKey = try? encoder.encode(SnapshotContentKey(
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates,
            items: activeItems
        ))
        if !force, let contentKey, contentKey == lastSyncedContentKey {
            return
        }

        let snapshot = WidgetSnapshot(
            generatedAt: Date(),
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates,
            items: activeItems
        )

        WidgetSharedStore.saveSnapshot(snapshot)
        lastSyncedContentKey = contentKey
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Reloads WidgetKit timelines after appearance/config changes without re-querying SwiftData.
    func reloadWidgetTimelines() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Converts live SwiftData `Payable` models into lightweight `WidgetPayableItem` records.
    static func makeWidgetItems(from payables: [Payable]) -> [WidgetPayableItem] {
        payables
            .filter { $0.isActive }
            .map { payable in
                let amountDouble = NSDecimalNumber(decimal: payable.amount).doubleValue
                let historyItems = payable.priceHistory.map { entry in
                    WidgetPriceHistoryItem(
                        effectiveDate: entry.effectiveDate,
                        amount: NSDecimalNumber(decimal: entry.amount).doubleValue,
                        currencyCode: entry.currencyCode
                    )
                }
                return WidgetPayableItem(
                    id: payable.id,
                    title: payable.title,
                    amount: amountDouble,
                    currencyCode: payable.currencyCode,
                    nextDueDate: payable.nextDueDate,
                    endDate: payable.endDate,
                    categoryHexColor: payable.category?.hexColor ?? payable.hexColor,
                    payableHexColor: payable.hexColor,
                    priceHistory: historyItems
                )
            }
    }
}
