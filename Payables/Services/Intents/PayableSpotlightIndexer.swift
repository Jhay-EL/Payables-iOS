//
//  PayableSpotlightIndexer.swift
//  Payables
//
//  Battery-friendly CoreSpotlight indexer for active payables using AppIntents'
//  `IndexedEntity` API. Debounces SwiftData/CloudKit bursts, skips unchanged
//  snapshots via a deterministic fingerprint, purges Spotlight when Siri & Shortcuts
//  are disabled, and redacts amounts when Face ID App Lock is active.
//

import AppIntents
import CoreData
import CoreSpotlight
import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class PayableSpotlightIndexer {
    static let shared = PayableSpotlightIndexer()

    private static let lastFingerprintKey = "payables_spotlight_last_fingerprint_v1"

    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var isIndexing = false
    private var needsFollowUpIndex = false

    private init() {}

    // MARK: - Lifecycle & Observation

    func startObserving(container: ModelContainer) {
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
                    self?.scheduleReindexIfEnabled()
                }
            }

            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleReindexIfEnabled(delayMilliseconds: 1000)
                }
            }
        }
        scheduleReindexIfEnabled(delayMilliseconds: 500)
    }

    func scheduleReindexIfEnabled(delayMilliseconds: Int = 800) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self else { return }
            await self.reindexNow()
        }
    }

    // MARK: - Fingerprinting & Entity Projection (Unit-Testable)

    static func computeIndexFingerprint(
        snapshots: [PayableIntentSnapshot],
        isShortcutsEnabled: Bool,
        redactAmounts: Bool
    ) -> String {
        guard isShortcutsEnabled else {
            return "disabled"
        }
        let header = "enabled|redact:\(redactAmounts ? 1 : 0)|count:\(snapshots.count)"
        let items = snapshots
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { s in
                let amtPart = redactAmounts ? "redacted" : "\(s.activeAmount)\(s.activeCurrencyCode)"
                return "\(s.id.uuidString)|\(s.title)|\(amtPart)|\(s.billingCycle.rawValue)|\(Int(s.nextDueDate.timeIntervalSince1970))|\(s.categoryName)"
            }
            .joined(separator: ";")
        return "\(header)#\(items)"
    }

    static func buildSpotlightEntities(
        from snapshots: [PayableIntentSnapshot],
        redactAmounts: Bool
    ) -> [PayableEntity] {
        snapshots.map {
            PayableEntity(snapshot: $0, redactAmountInSpotlight: redactAmounts)
        }
    }

    // MARK: - Indexing Execution

    func reindexNow(modelContext: ModelContext? = nil, force: Bool = false) async {
        if isIndexing {
            needsFollowUpIndex = true
            return
        }
        isIndexing = true
        defer {
            isIndexing = false
            if needsFollowUpIndex {
                needsFollowUpIndex = false
                scheduleReindexIfEnabled(delayMilliseconds: 600)
            }
        }

        let isEnabled = PayablesIntentDataStore.isSiriShortcutsEnabled()
        let redactAmounts = PayablesIntentDataStore.isBiometricLockEnabled()

        var activeSnapshots: [PayableIntentSnapshot] = []
        if isEnabled, let context = modelContext ?? observedContainer?.mainContext {
            let descriptor = FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)])
            let allPayables = (try? context.fetch(descriptor)) ?? []
            let now = Date()
            let cal = Calendar.current
            activeSnapshots = allPayables
                .filter { $0.isActive }
                .map { PayablesIntentDataStore.makeSnapshot(from: $0, now: now, calendar: cal) }
        }

        let fingerprint = Self.computeIndexFingerprint(
            snapshots: activeSnapshots,
            isShortcutsEnabled: isEnabled,
            redactAmounts: redactAmounts
        )

        if !force, UserDefaults.standard.string(forKey: Self.lastFingerprintKey) == fingerprint {
            return
        }

        let index = CSSearchableIndex.default()
        do {
            // Clear stale/deleted/paused entries before indexing the active set
            try await index.deleteAppEntities(ofType: PayableEntity.self)
            if isEnabled && !activeSnapshots.isEmpty {
                let entities = Self.buildSpotlightEntities(
                    from: activeSnapshots,
                    redactAmounts: redactAmounts
                )
                try await index.indexAppEntities(entities)
            }
            UserDefaults.standard.set(fingerprint, forKey: Self.lastFingerprintKey)
        } catch {
            // CoreSpotlight indexing may be unavailable in restricted/simulator environments; ignore cleanly.
        }
    }
}
