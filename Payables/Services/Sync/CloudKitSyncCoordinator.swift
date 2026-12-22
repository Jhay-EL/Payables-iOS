//
//  CloudKitSyncCoordinator.swift
//  Payables
//
//  Tracks actual runtime SwiftData + CloudKit sync status (Active vs Local-Only),
//  monitors iCloud account state safely without crashing on unsigned builds,
//  and responds to `NSPersistentStoreRemoteChange` notifications by deduplicating
//  synced defaults, hydrating/backfilling custom brand logos, and refreshing
//  local reminders, widgets, and calendar events.
//

import Foundation
import Observation
import OSLog
import SwiftData
import CoreData
import CloudKit

@Observable
@MainActor
final class CloudKitSyncCoordinator {
    static let shared = CloudKitSyncCoordinator()
    static let containerIdentifier = "iCloud.jhay.el.Payables"

    enum SyncStatus: Equatable {
        case checking
        case synced
        case noAccount
        case restricted
        case temporarilyUnavailable
        case localOnly(reason: String)

        var shortLabel: String {
            switch self {
            case .checking: return "Checking…"
            case .synced: return "Active"
            case .noAccount: return "Signed Out"
            case .restricted: return "Restricted"
            case .temporarilyUnavailable: return "Unavailable"
            case .localOnly: return "Local Only"
            }
        }

        var symbolName: String {
            switch self {
            case .checking, .synced: return "icloud.fill"
            case .noAccount, .restricted: return "icloud.slash.fill"
            case .temporarilyUnavailable: return "exclamationmark.icloud.fill"
            case .localOnly: return "internaldrive.fill"
            }
        }

        var detailMessage: String {
            switch self {
            case .checking:
                return "Verifying your iCloud account for cross-device sync across iPhone, iPad, and Mac."
            case .synced:
                return "Automatically backs up and restores your data across iPhone, iPad, and Mac via private CloudKit."
            case .noAccount:
                return "Sign in to your Apple Account in System Settings to sync payables across iPhone, iPad, and Mac."
            case .restricted:
                return "iCloud is restricted on this device. Your payables are safely stored locally."
            case .temporarilyUnavailable:
                #if targetEnvironment(simulator)
                return "iCloud is unavailable in Simulator. Apple Accounts with Advanced Data Protection require a physical device."
                #else
                return "Verify your Apple Account in Settings or check your internet connection. Changes stay saved locally."
                #endif
            case .localOnly(let reason):
                return "Running in local-only mode (\(reason)). Your data is stored safely on this device."
            }
        }
    }

    private let lastRemoteSyncKey = "cloudKitLastRemoteChangeTimestamp"

    private(set) var isCloudKitContainerActive: Bool = false
    private(set) var status: SyncStatus = .checking
    private(set) var lastRemoteChangeDate: Date? = nil
    private(set) var isRefreshingStatus: Bool = false

    private weak var observedContainer: ModelContainer?
    private var remoteChangeObserver: NSObjectProtocol?
    private var accountChangeObserver: NSObjectProtocol?
    private var remoteDebounceTask: Task<Void, Never>?

    private init() {
        let ts = UserDefaults.standard.double(forKey: lastRemoteSyncKey)
        if ts > 0 {
            lastRemoteChangeDate = Date(timeIntervalSince1970: ts)
        }
    }

    // MARK: - Container Mode Configuration

    func configure(cloudKitActive: Bool, fallbackReason: String? = nil) {
        isCloudKitContainerActive = cloudKitActive
        if cloudKitActive {
            status = .checking
        } else {
            let reason = (fallbackReason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? fallbackReason!
                : "iCloud unavailable"
            status = .localOnly(reason: reason)
        }
    }

    // MARK: - Observation & Startup

    func startObserving(container: ModelContainer) {
        if observedContainer !== container {
            observedContainer = container

            if let existing = remoteChangeObserver {
                NotificationCenter.default.removeObserver(existing)
                remoteChangeObserver = nil
            }
            if let existing = accountChangeObserver {
                NotificationCenter.default.removeObserver(existing)
                accountChangeObserver = nil
            }

            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRemoteChangeHandling()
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
                    }
                }
            }
        }

        // Backfill & hydrate custom icon PNGs on startup so existing payables sync logos to CloudKit
        syncCustomIconsWithDisk(in: container.mainContext)

        if isCloudKitContainerActive {
            Task {
                await refreshAccountStatus()
            }
        }
    }

    // MARK: - iCloud Account Status Check

    func refreshAccountStatus() async {
        guard isCloudKitContainerActive else { return }
        guard !isRefreshingStatus else { return }
        isRefreshingStatus = true
        defer { isRefreshingStatus = false }

        do {
            let accountStatus = try await CKContainer(identifier: Self.containerIdentifier).accountStatus()
            switch accountStatus {
            case .available:
                status = .synced
            case .noAccount:
                status = .noAccount
            case .restricted:
                status = .restricted
            case .temporarilyUnavailable:
                AppLogger.sync.notice("CloudKit accountStatus returned temporarilyUnavailable (often Advanced Data Protection on Simulator or pending iCloud account verification).")
                status = .temporarilyUnavailable
            case .couldNotDetermine:
                AppLogger.sync.notice("CloudKit accountStatus returned couldNotDetermine.")
                status = .temporarilyUnavailable
            @unknown default:
                status = .temporarilyUnavailable
            }
        } catch {
            AppLogger.sync.error("CloudKit accountStatus check failed: \(error.localizedDescription, privacy: .public)")
            status = .temporarilyUnavailable
        }
    }

    // MARK: - Remote Change Handling

    private func scheduleRemoteChangeHandling(delayMilliseconds: Int = 600) {
        remoteDebounceTask?.cancel()
        remoteDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self, let container = self.observedContainer else { return }
            self.handleRemoteChanges(in: container.mainContext)
        }
    }

    /// Processes incoming CloudKit mirror imports: deduplicates defaults, hydrates brand logos,
    /// and refreshes local reminders, widgets, calendar events, and AI summary schedules.
    func handleRemoteChanges(in modelContext: ModelContext) {
        let now = Date()
        lastRemoteChangeDate = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastRemoteSyncKey)

        // 1. Deterministically merge any duplicate categories/payment methods/payables created on separate devices
        BackupManager.deduplicateCategories(in: modelContext)
        BackupManager.deduplicatePaymentMethods(in: modelContext)
        BackupManager.deduplicatePayables(in: modelContext)

        // 2. Hydrate synced brand logo assets to local disk (and backfill any missing blobs)
        syncCustomIconsWithDisk(in: modelContext)

        // 3. Refresh local side-effects that depend on SwiftData contents
        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        #if os(iOS)
        WatchSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150, force: true)
        #endif
        CalendarSyncManager.shared.scheduleSyncIfEnabled()
        AiSummaryNotificationService.shared.scheduleRefreshIfEnabled()

        if let payables = try? modelContext.fetch(FetchDescriptor<Payable>()) {
            if NotificationManager.savedNotificationsEnabled() {
                NotificationManager.shared.rescheduleAll(payables: payables)
            } else {
                NotificationManager.shared.reconcileDeliveredNotifications(with: payables)
            }
        }
    }

    // MARK: - Custom Brand Icon Sync (CloudKit CKAsset <-> Local Cache)

    /// Ensures every Payable with a custom icon has both:
    /// - PNG bytes stored in `customIconData` (so CloudKit syncs it as a CKAsset across devices)
    /// - A cached PNG file in local `CustomIconsStore` (so synced payables render logos immediately)
    @discardableResult
    func syncCustomIconsWithDisk(in modelContext: ModelContext) -> (backfilledCount: Int, hydratedCount: Int) {
        let payables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        var backfilledCount = 0
        var hydratedCount = 0

        for payable in payables {
            guard let fileName = payable.customIconFileName, !fileName.isEmpty else { continue }

            if let cloudData = payable.customIconData, !cloudData.isEmpty {
                let localURL = CustomIconsStore.shared.fileURL(for: fileName)
                if !FileManager.default.fileExists(atPath: localURL.path) {
                    if let savedName = CustomIconsStore.shared.ensureIconCachedOnDisk(
                        data: cloudData,
                        fileName: fileName,
                        brandName: payable.title,
                        brandColorHexes: payable.brandColorHexes
                    ) {
                        if savedName != fileName {
                            payable.customIconFileName = savedName
                        }
                        hydratedCount += 1
                    }
                }
            } else if let localData = CustomIconsStore.shared.loadPNGData(fileName: fileName) {
                payable.customIconData = localData
                backfilledCount += 1
            }
        }

        if backfilledCount > 0 || hydratedCount > 0 {
            try? modelContext.save()
        }

        return (backfilledCount, hydratedCount)
    }
}
