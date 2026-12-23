//
//  WatchConnectivityManager.swift
//  PayablesWatch
//
//  Unified watchOS sync coordinator combining:
//  1. Direct SwiftData + Private CloudKit (`WatchCloudSyncManager`) for standalone
//     Wi-Fi / Cellular sync with iPhone, iPad, Mac, and Apple Vision Pro.
//  2. `WatchConnectivity` (`WCSession`) for instant Bluetooth companion sync,
//     cached live FX rates, default currency, accent color, and offline queued
//     mutations when iCloud is signed out.
//

import Foundation
import Observation
import OSLog
import WatchConnectivity
import WatchKit
import WidgetKit

@Observable
@MainActor
final class WatchConnectivityManager {
    static let shared = WatchConnectivityManager()

    private let logger = Logger(subsystem: "jhay.el.Payables.watchkitapp", category: "WatchConnectivity")

    private(set) var authoritativeSnapshot: WatchSnapshot?
    private(set) var effectiveSnapshot: WatchSnapshot?
    private(set) var pendingCommands: [WatchMutationCommand] = []
    private(set) var syncSource: WatchSummaryCalculator.SyncSource = .none
    private(set) var isReachable: Bool = false
    private(set) var isActivated: Bool = false
    private(set) var isSyncing: Bool = false
    private(set) var lastUpdatedAt: Date?
    private(set) var syncStatusMessage: String?
    private(set) var iconRevision: Int = 0

    var cloudStatus: WatchCloudSyncManager.CloudStatus {
        cloudSync.status
    }

    var hasData: Bool {
        effectiveSnapshot != nil
    }

    var pendingMutationCount: Int {
        pendingCommands.count
    }

    var preferences: WatchPreferences {
        effectiveSnapshot?.preferences ?? cachedPreferences
    }

    private let cloudSync = WatchCloudSyncManager.shared
    private let delegateBridge: WatchAppSessionDelegateBridge
    private var activeSyncRequestToken: UUID?
    private var cachedPreferences: WatchPreferences = WatchPreferencesStore.load()
    #if targetEnvironment(simulator)
    private var simulatorPushListener: WatchSimulatorWatchServer?
    #endif

    private init() {
        self.delegateBridge = WatchAppSessionDelegateBridge()

        // Hydrate cached App Group snapshot & queued commands immediately for instant launch.
        self.authoritativeSnapshot = WatchSharedStore.loadSnapshot()
        if let loadedPrefs = self.authoritativeSnapshot?.preferences {
            self.cachedPreferences = loadedPrefs
        }
        self.pendingCommands = WatchSharedStore.loadPendingCommands()

        self.cloudSync.onRecordsChanged = { [weak self] _, _ in
            self?.rebuildMergedSnapshot(persistToWidgets: true)
        }

        rebuildMergedSnapshot(persistToWidgets: false)

        self.delegateBridge.onActivationComplete = { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleSessionActivated()
            }
        }
        self.delegateBridge.onReachabilityChanged = { [weak self] reachable in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isReachable = reachable
                if reachable {
                    self.syncStatusMessage = nil
                    self.flushPendingCommandsIfNeeded()
                    if self.authoritativeSnapshot == nil {
                        self.requestSyncFromPhone(userInitiated: false)
                    }
                }
            }
        }
        self.delegateBridge.onSnapshotDataReceived = { [weak self] data in
            Task { @MainActor [weak self] in
                self?.applyIncomingSnapshotData(data)
            }
        }
        self.delegateBridge.onIconFileReceived = { [weak self] key, data in
            Task { @MainActor [weak self] in
                self?.applyIncomingIconPayloads([key: data])
            }
        }

        #if targetEnvironment(simulator)
        ensureSimulatorPushListenerStarted()
        #endif

        activateSession()
    }

    // MARK: - Session Activation

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = delegateBridge
        session.activate()
    }

    private func handleSessionActivated() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        isActivated = (session.activationState == .activated)
        isReachable = session.isReachable
        logger.info("Watch WCSession activated=\(self.isActivated) reachable=\(self.isReachable)")

        if let contextData = session.receivedApplicationContext[WatchSyncConstants.snapshotPayloadKey] as? Data {
            applyIncomingSnapshotData(contextData)
        }

        if session.isReachable {
            syncStatusMessage = nil
            flushPendingCommandsIfNeeded()
            if authoritativeSnapshot == nil {
                requestSyncFromPhone(userInitiated: false)
            }
        }
    }

    func handleAppBecameActive() {
        Task {
            await cloudSync.refreshNow()
        }

        #if targetEnvironment(simulator)
        ensureSimulatorPushListenerStarted()
        requestSnapshotViaSimulatorBridge(userInitiated: false)
        #endif

        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }
        if session.activationState != .activated {
            session.activate()
            return
        }
        isActivated = true
        isReachable = session.isReachable
        if let contextData = session.receivedApplicationContext[WatchSyncConstants.snapshotPayloadKey] as? Data {
            applyIncomingSnapshotData(contextData)
        }
        if session.isReachable {
            flushPendingCommandsIfNeeded()
            requestSyncFromPhone(userInitiated: false)
        }
    }

    // MARK: - Dual-Channel Snapshot Merge

    private func rebuildMergedSnapshot(persistToWidgets: Bool) {
        let fallbackCurrency = Locale.current.currency?.identifier ?? "USD"
        let merged = WatchSummaryCalculator.mergeDualChannelSnapshot(
            watchConnectivitySnapshot: authoritativeSnapshot,
            cloudRecords: cloudSync.cloudRecords,
            cloudUpdatedAt: cloudSync.lastCloudUpdateAt,
            fallbackCurrency: fallbackCurrency,
            fallbackPreferences: cachedPreferences,
            pendingCommands: pendingCommands
        )

        effectiveSnapshot = merged.effectiveSnapshot
        pendingCommands = merged.remainingCommands
        syncSource = merged.source

        if let snapshot = merged.effectiveSnapshot {
            lastUpdatedAt = snapshot.generatedAt
            syncStatusMessage = nil
            WatchNotificationManager.shared.reconcileDeliveredNotifications(with: snapshot)
            if persistToWidgets {
                if snapshot.preferences.showCustomIcons && merged.source != .iCloud {
                    let activeKeys = Set(snapshot.payables.compactMap(\.customIconKey))
                    WatchSharedStore.pruneUnusedIcons(keepingKeys: activeKeys)
                }
                // Persist the pre-reconciliation base snapshot alongside pending commands so
                // widgets (`loadReconciledSnapshot`) and Watch relaunches never double-apply queued mutations.
                WatchSharedStore.saveSnapshot(merged.baseSnapshot ?? snapshot)
                WatchSharedStore.savePendingCommands(merged.remainingCommands)
                reloadWatchWidgets()
            }
        }
    }

    private func playHaptic(_ type: WKHapticType) {
        guard preferences.hapticsEnabled else { return }
        WKInterfaceDevice.current().play(type)
    }

    // MARK: - Sync & Snapshot Reconciliation

    func requestSyncFromPhone(userInitiated: Bool = true) {
        if userInitiated {
            playHaptic(.click)
        }

        // Always refresh direct iCloud / CloudKit store alongside WatchConnectivity
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.cloudSync.refreshNow()
            if userInitiated && self.hasData && self.syncSource == .iCloud {
                self.playHaptic(.success)
            }
        }

        guard WCSession.isSupported() else {
            if userInitiated && !hasData {
                syncStatusMessage = noDataGuidanceMessage()
            }
            return
        }

        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }

        if let contextData = session.receivedApplicationContext[WatchSyncConstants.snapshotPayloadKey] as? Data {
            applyIncomingSnapshotData(contextData)
        }

        guard session.activationState == .activated else {
            isActivated = false
            isSyncing = true
            syncStatusMessage = "Syncing…"
            session.activate()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.isSyncing else { return }
                self.isSyncing = false
                if !self.hasData {
                    self.syncStatusMessage = self.noDataGuidanceMessage()
                }
            }
            return
        }

        isActivated = true
        isReachable = session.isReachable

        if session.isReachable {
            isSyncing = true
            syncStatusMessage = nil
            let requestToken = UUID()
            activeSyncRequestToken = requestToken

            // Ensure the Refresh button never stays stuck on "Syncing…" if the remote reply stalls.
            Task { @MainActor [weak self] in
                #if targetEnvironment(simulator)
                try? await Task.sleep(for: .milliseconds(450))
                if let self, self.isSyncing, self.activeSyncRequestToken == requestToken {
                    self.requestSnapshotViaSimulatorBridge(userInitiated: userInitiated, requestToken: requestToken)
                }
                try? await Task.sleep(for: .seconds(3))
                #else
                try? await Task.sleep(for: .seconds(4))
                #endif
                guard let self, self.isSyncing, self.activeSyncRequestToken == requestToken else { return }
                self.isSyncing = false
                if !self.hasData {
                    self.syncStatusMessage = self.noDataGuidanceMessage()
                }
            }

            session.sendMessage(
                [WatchSyncConstants.requestSyncKey: true],
                replyHandler: { [weak self] reply in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if self.activeSyncRequestToken == requestToken {
                            self.isSyncing = false
                        }
                        if let data = reply[WatchSyncConstants.snapshotPayloadKey] as? Data {
                            self.applyIncomingSnapshotData(data)
                            if userInitiated {
                                self.playHaptic(.success)
                            }
                        } else if userInitiated && !self.hasData {
                            self.syncStatusMessage = self.noDataGuidanceMessage()
                        }
                    }
                },
                errorHandler: { [weak self, logger] error in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if self.activeSyncRequestToken == requestToken {
                            self.isSyncing = false
                        }
                        logger.info("Sync request sendMessage failed: \(error.localizedDescription, privacy: .public)")
                        let nsError = error as NSError
                        if nsError.domain == WCErrorDomain,
                           nsError.code == WCError.Code.companionAppNotInstalled.rawValue {
                            if userInitiated && !self.hasData {
                                self.syncStatusMessage = self.noDataGuidanceMessage(companionUnavailable: true)
                            }
                            return
                        }
                        session.transferUserInfo([
                            WatchSyncConstants.requestSyncKey: true,
                            "ts": Date().timeIntervalSince1970
                        ])
                        if userInitiated && !self.hasData {
                            self.syncStatusMessage = self.noDataGuidanceMessage()
                        }
                    }
                }
            )
        } else {
            isSyncing = true
            syncStatusMessage = "Syncing…"
            let requestToken = UUID()
            activeSyncRequestToken = requestToken
            session.transferUserInfo([
                WatchSyncConstants.requestSyncKey: true,
                "ts": Date().timeIntervalSince1970
            ])
            #if targetEnvironment(simulator)
            requestSnapshotViaSimulatorBridge(userInitiated: userInitiated, requestToken: requestToken)
            #endif
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard let self, self.activeSyncRequestToken == requestToken else { return }
                self.isSyncing = false
                if let contextData = session.receivedApplicationContext[WatchSyncConstants.snapshotPayloadKey] as? Data {
                    self.applyIncomingSnapshotData(contextData)
                } else if userInitiated && !self.hasData {
                    self.syncStatusMessage = self.noDataGuidanceMessage()
                }
            }
        }
    }

    private func noDataGuidanceMessage(companionUnavailable: Bool = false) -> String {
        switch cloudSync.status {
        case .synced:
            return "iCloud connected. Waiting for bills."
        case .noAccount:
            return companionUnavailable
                ? "Sign in to iCloud to sync bills."
                : "Sign in to iCloud or open iPhone app."
        case .restricted, .temporarilyUnavailable, .localOnly:
            return companionUnavailable
                ? "Sign in to iCloud to sync bills."
                : "Open Payables on iPhone."
        case .checking:
            return "Checking iCloud & iPhone…"
        }
    }

    private func applyIncomingSnapshotData(_ data: Data) {
        guard let decoded = WatchSharedStore.decodeSnapshot(from: data) else { return }
        cachedPreferences = decoded.preferences
        WatchPreferencesStore.save(decoded.preferences)
        authoritativeSnapshot = decoded
        rebuildMergedSnapshot(persistToWidgets: true)
    }

    private func applyIncomingIconPayloads(_ payloads: [String: Data]) {
        guard !payloads.isEmpty else { return }
        var savedAny = false
        for (key, data) in payloads {
            if WatchSharedStore.saveIconData(data, forKey: key, downsampleIfNeeded: false) {
                savedAny = true
            }
        }
        if savedAny {
            iconRevision &+= 1
            reloadWatchWidgets()
        }
    }

    // MARK: - Mutations (Direct CloudKit when active, else Optimistic WatchConnectivity)

    func performMutation(_ action: WatchMutationAction, for payableID: UUID) {
        let now = Date()
        WatchNotificationManager.shared.clearNotifications(
            for: payableID,
            includePending: action != .dismissNotification
        )

        // Prefer direct SwiftData + Private CloudKit mutation when the record is synced via iCloud.
        // CloudKit propagates automatically to iPhone (which reschedules notifications, Calendar, widgets),
        // iPad, Mac, and Vision Pro with zero risk of double-applying the action.
        if cloudSync.applyMutationIfAvailable(action, for: payableID, at: now) {
            if action != .dismissNotification {
                playHaptic(.success)
            }
            rebuildMergedSnapshot(persistToWidgets: true)
            return
        }

        // Otherwise apply optimistically and queue a WatchConnectivity command for iPhone.
        let command = WatchMutationCommand(
            id: UUID(),
            payableID: payableID,
            action: action,
            createdAt: now
        )

        pendingCommands.append(command)
        WatchSharedStore.savePendingCommands(pendingCommands)

        rebuildMergedSnapshot(persistToWidgets: true)
        if action != .dismissNotification {
            playHaptic(.success)
        }
        deliverCommand(command)
    }

    private func deliverCommand(_ command: WatchMutationCommand) {
        guard WCSession.isSupported(),
              let encoded = WatchSharedStore.encodeCommand(command) else {
            return
        }

        let session = WCSession.default
        let payload: [String: Any] = [WatchSyncConstants.commandPayloadKey: encoded]

        #if targetEnvironment(simulator)
        WatchSimulatorBridgeClient.send(WatchSimulatorEnvelope(commandData: encoded)) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let icons = response?.iconPayloads {
                    self.applyIncomingIconPayloads(icons)
                }
                if let snapshotData = response?.snapshotData {
                    self.applyIncomingSnapshotData(snapshotData)
                }
            }
        }
        #endif

        if session.activationState == .activated && session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: { [weak self] reply in
                    Task { @MainActor [weak self] in
                        if let data = reply[WatchSyncConstants.snapshotPayloadKey] as? Data {
                            self?.applyIncomingSnapshotData(data)
                        }
                    }
                },
                errorHandler: { [logger] error in
                    logger.debug("Live command sendMessage failed, queueing transferUserInfo: \(error.localizedDescription, privacy: .public)")
                    session.transferUserInfo(payload)
                }
            )
        } else if session.activationState == .activated {
            session.transferUserInfo(payload)
        }
    }

    private func flushPendingCommandsIfNeeded() {
        guard !pendingCommands.isEmpty else { return }
        for command in pendingCommands {
            deliverCommand(command)
        }
    }

    private func reloadWatchWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: WatchSyncConstants.watchWidgetKind)
    }

    #if targetEnvironment(simulator)
    private func ensureSimulatorPushListenerStarted() {
        guard simulatorPushListener == nil else { return }
        let server = WatchSimulatorWatchServer { [weak self] envelope, respond in
            Task { @MainActor [weak self] in
                guard let self else {
                    respond(WatchSimulatorEnvelope(pong: true))
                    return
                }
                if let icons = envelope.iconPayloads {
                    self.applyIncomingIconPayloads(icons)
                }
                if let data = envelope.snapshotData {
                    self.applyIncomingSnapshotData(data)
                }
                respond(WatchSimulatorEnvelope(pong: true))
            }
        }
        server.start()
        simulatorPushListener = server
    }

    private func requestSnapshotViaSimulatorBridge(
        userInitiated: Bool,
        requestToken: UUID? = nil
    ) {
        WatchSimulatorBridgeClient.send(WatchSimulatorEnvelope(requestSnapshot: true)) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let icons = response?.iconPayloads {
                    self.applyIncomingIconPayloads(icons)
                }
                if let data = response?.snapshotData {
                    if requestToken == nil || self.activeSyncRequestToken == requestToken {
                        self.isSyncing = false
                    }
                    self.applyIncomingSnapshotData(data)
                    if userInitiated {
                        self.playHaptic(.success)
                    }
                }
            }
        }
    }
    #endif
}

// MARK: - Nonisolated WCSessionDelegate Bridge

private nonisolated final class WatchAppSessionDelegateBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onActivationComplete: (() -> Void)?
    var onReachabilityChanged: ((Bool) -> Void)?
    var onSnapshotDataReceived: ((Data) -> Void)?
    var onIconFileReceived: ((String, Data) -> Void)?

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        onActivationComplete?()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        onReachabilityChanged?(session.isReachable)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let data = applicationContext[WatchSyncConstants.snapshotPayloadKey] as? Data {
            onSnapshotDataReceived?(data)
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let data = userInfo[WatchSyncConstants.snapshotPayloadKey] as? Data {
            onSnapshotDataReceived?(data)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let data = message[WatchSyncConstants.snapshotPayloadKey] as? Data {
            onSnapshotDataReceived?(data)
        }
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let data = message[WatchSyncConstants.snapshotPayloadKey] as? Data {
            onSnapshotDataReceived?(data)
        }
        replyHandler([:])
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let key = file.metadata?[WatchSyncConstants.iconFileMetadataKey] as? String,
              let data = try? Data(contentsOf: file.fileURL),
              !data.isEmpty else {
            return
        }
        onIconFileReceived?(key, data)
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        // Retries are managed through pendingCommands reconciliation.
    }
}
