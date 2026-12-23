//
//  WatchCloudSyncManager.swift
//  PayablesWatch
//
//  Direct SwiftData + Private CloudKit (`iCloud.jhay.el.Payables`) sync engine
//  on Apple Watch. Runs alongside WatchConnectivity so Apple Watch syncs
//  directly with iPhone, iPad, Mac, and Vision Pro over Wi-Fi / Cellular and
//  can apply Mark Paid / Pause / Finish mutations standalone.
//

import CloudKit
import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

@Observable
@MainActor
final class WatchCloudSyncManager {
    static let shared = WatchCloudSyncManager()
    static let containerIdentifier = "iCloud.jhay.el.Payables"

    enum CloudStatus: Equatable {
        case checking
        case synced
        case noAccount
        case restricted
        case temporarilyUnavailable
        case localOnly

        var isCloudAvailable: Bool {
            self == .synced
        }

        var shortLabel: String {
            switch self {
            case .checking: return "Checking iCloud…"
            case .synced: return "iCloud Active"
            case .noAccount: return "iCloud Signed Out"
            case .restricted: return "iCloud Restricted"
            case .temporarilyUnavailable: return "iCloud Unavailable"
            case .localOnly: return "Local Only"
            }
        }
    }

    private let logger = Logger(subsystem: "jhay.el.Payables.watchkitapp", category: "WatchCloudKit")

    let modelContainer: ModelContainer
    private(set) var isCloudKitContainerActive: Bool = false
    private(set) var status: CloudStatus = .checking
    private(set) var cloudRecords: [WatchPayableRecord] = []
    private(set) var lastCloudUpdateAt: Date?
    private(set) var isRefreshing: Bool = false

    var onRecordsChanged: (([WatchPayableRecord], Date) -> Void)?

    private var remoteChangeObserver: NSObjectProtocol?
    private var didSaveObserver: NSObjectProtocol?
    private var accountChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?

    private init() {
        let schema = Schema([
            Payable.self,
            Category.self,
            PaymentMethod.self,
        ])

        let cloudConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private(Self.containerIdentifier)
        )

        if let container = try? ModelContainer(for: schema, configurations: [cloudConfig]) {
            self.modelContainer = container
            self.isCloudKitContainerActive = true
            self.status = .checking
        } else {
            let localConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            do {
                self.modelContainer = try ModelContainer(for: schema, configurations: [localConfig])
            } catch {
                fatalError("Could not initialize Watch ModelContainer: \(error)")
            }
            self.isCloudKitContainerActive = false
            self.status = .localOnly
        }

        startObserving()
        reloadFromStore(notify: false)

        if isCloudKitContainerActive {
            Task {
                await refreshAccountStatus()
            }
        }
    }

    // MARK: - Observation

    private func startObserving() {
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleReload(delayMilliseconds: 350)
            }
        }

        didSaveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleReload(delayMilliseconds: 150)
            }
        }

        if isCloudKitContainerActive {
            accountChangeObserver = NotificationCenter.default.addObserver(
                forName: .CKAccountChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshAccountStatus()
                    self?.reloadFromStore(notify: true)
                }
            }
        }
    }

    private func scheduleReload(delayMilliseconds: Int) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self else { return }
            self.reloadFromStore(notify: true)
        }
    }

    // MARK: - Refresh & Account Check

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if isCloudKitContainerActive {
            await refreshAccountStatus()
        }
        reloadFromStore(notify: true)
    }

    func refreshAccountStatus() async {
        guard isCloudKitContainerActive else {
            status = .localOnly
            return
        }
        do {
            let accountStatus = try await CKContainer(identifier: Self.containerIdentifier).accountStatus()
            switch accountStatus {
            case .available:
                status = .synced
            case .noAccount:
                status = .noAccount
            case .restricted:
                status = .restricted
            case .temporarilyUnavailable, .couldNotDetermine:
                status = .temporarilyUnavailable
            @unknown default:
                status = .temporarilyUnavailable
            }
            logger.info("Watch CloudKit accountStatus=\(self.status.shortLabel, privacy: .public)")
        } catch {
            status = .temporarilyUnavailable
            logger.info("Watch CloudKit accountStatus check failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Store Read

    func reloadFromStore(notify: Bool) {
        let context = modelContainer.mainContext
        let descriptor = FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)])
        let fetched = (try? context.fetch(descriptor)) ?? []
        let mapped = Self.makeWatchRecords(from: fetched)

        cloudRecords = mapped
        let now = Date()
        if !mapped.isEmpty {
            lastCloudUpdateAt = mapped.map(\.updatedAt).max() ?? now
        }

        if notify {
            onRecordsChanged?(mapped, now)
        }
    }

    // MARK: - Direct Standalone CloudKit Mutation

    /// Applies a mutation directly to the CloudKit-backed SwiftData store when the record exists locally
    /// and CloudKit is active. CloudKit then propagates the change to iPhone, iPad, Mac, and Vision Pro
    /// (where iPhone's `CloudKitSyncCoordinator` automatically reschedules notifications, Calendar, and widgets).
    /// Returns `true` if handled directly via CloudKit, `false` if caller should fall back to WatchConnectivity.
    func applyMutationIfAvailable(
        _ action: WatchMutationAction,
        for payableID: UUID,
        at date: Date = Date()
    ) -> Bool {
        guard isCloudKitContainerActive && status.isCloudAvailable else {
            return false
        }

        let context = modelContainer.mainContext
        let targetID = payableID
        let descriptor = FetchDescriptor<Payable>(
            predicate: #Predicate<Payable> { $0.id == targetID }
        )
        guard let payable = (try? context.fetch(descriptor))?.first else {
            return false
        }

        switch action {
        case .markAsPaid:
            guard payable.isActive else { return true }
            let snapshotRecord = Self.makeWatchRecords(from: [payable]).first
            if let snapshotRecord,
               WatchSummaryCalculator.isPaidForCurrentCycle(snapshotRecord, today: date) {
                return true
            }
            payable.markAsPaid(currentDate: date)
        case .togglePause:
            guard !payable.isFinished else { return true }
            payable.togglePause(currentDate: date)
        case .toggleFinished:
            payable.toggleFinished(currentDate: date)
        case .dismissNotification:
            payable.markNotificationDismissed(at: date)
        }

        do {
            try context.save()
            reloadFromStore(notify: true)
            logger.info("Applied direct CloudKit mutation \(action.rawValue, privacy: .public) for \(payableID.uuidString, privacy: .public)")
            return true
        } catch {
            logger.error("Failed to save direct CloudKit mutation: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - Mapping Helper

    static func makeWatchRecords(from payables: [Payable]) -> [WatchPayableRecord] {
        payables.map { payable in
            let cycle = WatchBillingCycle(rawValue: payable.billingCycleRaw) ?? .monthly
            let history = payable.priceHistory.map { entry in
                WatchPriceHistoryEntry(
                    effectiveDate: entry.effectiveDate,
                    amount: entry.amount,
                    currencyCode: entry.currencyCode
                )
            }
            let trimmedNotes = payable.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let boundedNotes = trimmedNotes.count > 160 ? String(trimmedNotes.prefix(160)) : trimmedNotes

            let customIconKey: String?
            if let rawIconData = payable.customIconData, !rawIconData.isEmpty {
                let rawName = (payable.customIconFileName?.isEmpty == false)
                    ? payable.customIconFileName!
                    : "\(payable.id.uuidString).png"
                let safeKey = WatchSharedStore.sanitizedIconKey(rawName)
                if !WatchSharedStore.hasIcon(forKey: safeKey) {
                    WatchSharedStore.saveIconData(rawIconData, forKey: safeKey, downsampleIfNeeded: true)
                }
                customIconKey = safeKey
            } else if let fileName = payable.customIconFileName, !fileName.isEmpty {
                let safeKey = WatchSharedStore.sanitizedIconKey(fileName)
                customIconKey = WatchSharedStore.hasIcon(forKey: safeKey) ? safeKey : nil
            } else {
                customIconKey = nil
            }

            return WatchPayableRecord(
                id: payable.id,
                title: payable.title,
                planDetails: payable.planDetails,
                amount: payable.amount,
                currencyCode: payable.currencyCode,
                billingCycle: cycle,
                startDate: payable.startDate,
                nextDueDate: payable.nextDueDate,
                endDate: payable.endDate,
                paidThroughDate: payable.paidThroughDate,
                isRecurring: payable.isRecurring,
                isPaused: payable.isPaused,
                isFinished: payable.isFinished,
                iconName: payable.iconName,
                customIconKey: customIconKey,
                hexColor: payable.hexColor,
                categoryName: payable.category?.name,
                categoryIconName: payable.category?.iconName,
                categoryHexColor: payable.category?.hexColor,
                paymentMethodName: payable.paymentMethod?.displayTitle,
                notes: boundedNotes,
                priceHistory: history,
                notificationDismissedAt: payable.notificationDismissedAt,
                updatedAt: payable.updatedAt
            )
        }
    }
}
