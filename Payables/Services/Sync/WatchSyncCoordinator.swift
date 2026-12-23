//
//  WatchSyncCoordinator.swift
//  Payables
//
//  iPhone-side WatchConnectivity bridge keeping Apple Watch synchronized with
//  Payables' SwiftData store, FX rates, and accent color, and executing queued
//  Watch mutations (Mark Paid, Pause/Resume, Finish/Reopen) idempotently with
//  full notification, widget, calendar, and AI summary side effects.
//

#if os(iOS)
import CoreData
import Foundation
import Observation
import OSLog
import SwiftData
import WatchConnectivity

@Observable
@MainActor
final class WatchSyncCoordinator {
    static let shared = WatchSyncCoordinator()

    private let logger = Logger(subsystem: "jhay.el.Payables", category: "WatchSync")
    private let processedCommandIDsDefaultsKey = "watchSyncProcessedCommandIDsV1"
    private let lastSyncedAtDefaultsKey = "watchSyncLastSyncedAtV1"
    #if targetEnvironment(simulator)
    private let simulatorWatchLastSeenDefaultsKey = "watchSyncSimulatorPeerLastSeenV1"
    #endif

    // MARK: - Observable State (for Apple Watch Settings & Sync Status)

    private(set) var isSupported: Bool = WCSession.isSupported()
    private(set) var activationState: WCSessionActivationState = .notActivated
    private(set) var hasCompletedInitialStateCheck: Bool = false
    private(set) var isPaired: Bool = false
    private(set) var isWatchAppInstalled: Bool = false
    private(set) var isReachable: Bool = false
    private(set) var lastSyncedAt: Date? = nil
    private(set) var isSyncing: Bool = false
    private(set) var preferences: WatchPreferences = WatchPreferencesStore.load()
    private(set) var syncedPayablesCount: Int = 0
    private(set) var syncedIconsCount: Int = 0

    /// True briefly on startup while `WCSession.activate()` (and simulator peer probe) are resolving.
    var isCheckingStatus: Bool {
        isSupported && !isPaired && activationState == .notActivated && !hasCompletedInitialStateCheck
    }

    var statusSummary: String {
        Self.resolveStatusSummary(
            isChecking: isCheckingStatus,
            isPaired: isPaired,
            isWatchAppInstalled: isWatchAppInstalled,
            isReachable: isReachable,
            hasSyncedBefore: lastSyncedAt != nil
        )
    }

    static func resolveStatusSummary(
        isChecking: Bool,
        isPaired: Bool,
        isWatchAppInstalled: Bool,
        isReachable: Bool,
        hasSyncedBefore: Bool
    ) -> String {
        if isChecking { return "Checking…" }
        if !isPaired { return "Not Paired" }
        if !isWatchAppInstalled { return "Not Installed" }
        if isReachable { return "Connected" }
        if hasSyncedBefore { return "Synced" }
        return "Paired"
    }

    var settingsRowValue: String {
        statusSummary
    }

    // MARK: - Internal State

    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var initialCheckTimeoutTask: Task<Void, Never>?
    private var isActivationInFlight: Bool = false
    private var pendingForcedSync: Bool = false
    private var lastSyncedContentKey: Data?
    private var processedCommandIDs: [UUID] = []
    private var transferredIconKeys: Set<String> = []
    private let delegateBridge: WatchSessionDelegateBridge
    #if targetEnvironment(simulator)
    private var simulatorBridgeServer: WatchSimulatorBridgeServer?
    private var simulatorBridgeReachable: Bool = false
    private var simulatorWatchLastSeenAt: Date? = nil
    private var isSimulatorProbeInFlight: Bool = false
    private var isSimulatorPushInFlight: Bool = false
    private var simulatorBridgeGeneration: UInt64 = 0
    #endif

    private struct SnapshotContentKey: Encodable {
        let defaultCurrency: String
        let liveRatesPerUSD: [String: Double]
        let accentColorHex: String?
        let payables: [WatchPayableRecord]
        let acknowledgedCommandIDs: [UUID]
        let preferences: WatchPreferences
    }

    private init() {
        self.delegateBridge = WatchSessionDelegateBridge()
        let savedIDs = (UserDefaults.standard.stringArray(forKey: processedCommandIDsDefaultsKey) ?? [])
            .compactMap(UUID.init(uuidString:))
        self.processedCommandIDs = Array(savedIDs.suffix(WatchSyncConstants.maxAcknowledgedCommandIDs))
        let ts = UserDefaults.standard.double(forKey: lastSyncedAtDefaultsKey)
        if ts > 0 {
            self.lastSyncedAt = Date(timeIntervalSince1970: ts)
        }
        #if targetEnvironment(simulator)
        let simSeenTS = UserDefaults.standard.double(forKey: simulatorWatchLastSeenDefaultsKey)
        if simSeenTS > 0 {
            self.simulatorWatchLastSeenAt = Date(timeIntervalSince1970: simSeenTS)
        }
        #endif
        self.delegateBridge.onActivationComplete = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isActivationInFlight = false
                self.activationState = state
                self.hasCompletedInitialStateCheck = true
                self.refreshSessionState()
                if state == .activated {
                    self.scheduleSync(delayMilliseconds: 150, force: true)
                }
            }
        }
        self.delegateBridge.onStateChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshSessionState()
                self?.scheduleSync(delayMilliseconds: 150, force: true)
            }
        }
        self.delegateBridge.onDeactivated = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isActivationInFlight = false
                self.activationState = .notActivated
                self.activateSessionIfNeeded()
            }
        }
        self.delegateBridge.onCommandReceived = { [weak self] commandData, reply in
            Task { @MainActor [weak self] in
                let responsePayload = self?.handleIncomingCommandData(commandData)
                reply?(responsePayload ?? [:])
            }
        }
        self.delegateBridge.onSyncRequested = { [weak self] reply in
            Task { @MainActor [weak self] in
                let responsePayload = self?.handleSyncRequest(hasReplyHandler: reply != nil)
                reply?(responsePayload ?? [:])
            }
        }
    }

    // MARK: - Lifecycle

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

        #if targetEnvironment(simulator)
        ensureSimulatorBridgeStarted()
        probeSimulatorWatchPeer()
        #endif

        guard WCSession.isSupported() else {
            isSupported = false
            hasCompletedInitialStateCheck = true
            return
        }
        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }
        if session.activationState != .activated {
            activateSessionIfNeeded()
            refreshSessionState()
        } else {
            activationState = .activated
            hasCompletedInitialStateCheck = true
            refreshSessionState()
            syncNow(modelContext: container.mainContext)
        }
    }

    private func activateSessionIfNeeded() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }
        guard session.activationState != .activated, !isActivationInFlight else { return }
        isActivationInFlight = true
        session.activate()

        // Ensure UI never remains stuck in "Checking…" if WCSession activation stalls (e.g. simulator wcd).
        if initialCheckTimeoutTask == nil && !hasCompletedInitialStateCheck {
            initialCheckTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1_500))
                guard let self else { return }
                self.hasCompletedInitialStateCheck = true
                self.refreshSessionState()
            }
        }
    }

    func refreshSessionState(probePeer: Bool = false) {
        guard WCSession.isSupported() else {
            isSupported = false
            activationState = .notActivated
            hasCompletedInitialStateCheck = true
            isPaired = false
            isWatchAppInstalled = false
            isReachable = false
            return
        }
        let session = WCSession.default
        isSupported = true
        activationState = session.activationState

        if session.activationState == .activated {
            hasCompletedInitialStateCheck = true
            let wcPaired = session.isPaired
            let wcInstalled = session.isWatchAppInstalled
            let wcReachable = session.isReachable
            #if targetEnvironment(simulator)
            // When WCSession activates cleanly on Simulator, only augment with the bridge if a live peer is actively reachable.
            isPaired = wcPaired || simulatorBridgeReachable
            isWatchAppInstalled = wcInstalled || simulatorBridgeReachable
            isReachable = wcReachable || simulatorBridgeReachable
            #else
            isPaired = wcPaired
            isWatchAppInstalled = wcInstalled
            isReachable = wcReachable
            #endif
        } else {
            #if targetEnvironment(simulator)
            let bridgeKnown = simulatorBridgeReachable || simulatorWatchLastSeenAt != nil || lastSyncedAt != nil
            if bridgeKnown {
                hasCompletedInitialStateCheck = true
                isPaired = true
                isWatchAppInstalled = true
                isReachable = simulatorBridgeReachable
            } else {
                isPaired = false
                isWatchAppInstalled = false
                isReachable = false
            }
            if probePeer {
                probeSimulatorWatchPeer()
            }
            #endif
        }
    }

    /// Explicit user-initiated pairing recheck (e.g. "Check Again" button on Pair Apple Watch screen).
    func recheckPairingStatus() {
        guard WCSession.isSupported() else {
            refreshSessionState(probePeer: false)
            return
        }
        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }
        if session.activationState != .activated {
            activateSessionIfNeeded()
        }
        #if targetEnvironment(simulator)
        ensureSimulatorBridgeStarted()
        probeSimulatorWatchPeer(force: true)
        #endif
        refreshSessionState(probePeer: false)
    }

    func handleAppBecameActive() {
        #if targetEnvironment(simulator)
        ensureSimulatorBridgeStarted()
        #endif

        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== delegateBridge {
            session.delegate = delegateBridge
        }
        if session.activationState != .activated {
            activateSessionIfNeeded()
            refreshSessionState(probePeer: true)
        } else {
            refreshSessionState(probePeer: true)
            syncNow(force: true)
        }
    }

    #if targetEnvironment(simulator)
    private func ensureSimulatorBridgeStarted() {
        guard simulatorBridgeServer == nil else { return }
        let server = WatchSimulatorBridgeServer { [weak self] request, respond in
            Task { @MainActor [weak self] in
                guard let self else {
                    respond(WatchSimulatorEnvelope())
                    return
                }
                self.recordSimulatorWatchPeerSeen(reachable: true)
                let replyPayload: [String: Any]
                if let commandData = request.commandData {
                    replyPayload = self.handleIncomingCommandData(commandData)
                } else {
                    replyPayload = self.buildSyncReplyPayload()
                }
                let icons = self.collectCurrentIconPayloads()
                respond(WatchSimulatorEnvelope(
                    snapshotData: replyPayload[WatchSyncConstants.snapshotPayloadKey] as? Data,
                    iconPayloads: icons.isEmpty ? nil : icons,
                    pong: true
                ))
            }
        }
        server.start()
        simulatorBridgeServer = server
    }

    private func recordSimulatorWatchPeerSeen(reachable: Bool) {
        let now = Date()
        simulatorBridgeGeneration &+= 1
        simulatorWatchLastSeenAt = now
        simulatorBridgeReachable = reachable
        hasCompletedInitialStateCheck = true
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: simulatorWatchLastSeenDefaultsKey)
        refreshSessionState(probePeer: false)
    }

    private func probeSimulatorWatchPeer(force: Bool = false) {
        guard !isSimulatorProbeInFlight, !isSimulatorPushInFlight else { return }
        if !force, simulatorBridgeReachable, let lastSeen = simulatorWatchLastSeenAt, Date().timeIntervalSince(lastSeen) < 2.0 {
            return
        }
        isSimulatorProbeInFlight = true
        let generation = simulatorBridgeGeneration

        WatchSimulatorPhoneClient.send(WatchSimulatorEnvelope(ping: true), timeoutSeconds: 1.5) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSimulatorProbeInFlight = false
                if response?.pong == true {
                    self.recordSimulatorWatchPeerSeen(reachable: true)
                } else if generation == self.simulatorBridgeGeneration, !self.isSimulatorPushInFlight {
                    self.simulatorBridgeReachable = false
                    self.refreshSessionState(probePeer: false)
                }
            }
        }
    }

    private func pushSnapshotViaSimulatorBridge(
        encodedData: Data,
        context: ModelContext,
        contentKey: Data?,
        manageSyncingIndicator: Bool = false
    ) {
        guard !isSimulatorPushInFlight else {
            pendingForcedSync = true
            return
        }

        let icons: [String: Data]?
        if preferences.showCustomIcons {
            let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
            let collected = Self.collectDownsampledIcons(from: payables)
            icons = collected.isEmpty ? nil : collected
        } else {
            icons = nil
        }

        isSimulatorPushInFlight = true
        simulatorBridgeGeneration &+= 1
        let generation = simulatorBridgeGeneration
        if manageSyncingIndicator {
            isSyncing = true
        }

        WatchSimulatorPhoneClient.send(
            WatchSimulatorEnvelope(snapshotData: encodedData, iconPayloads: icons),
            timeoutSeconds: 4.0
        ) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSimulatorPushInFlight = false
                if manageSyncingIndicator {
                    self.isSyncing = false
                }
                if response?.pong == true {
                    self.lastSyncedContentKey = contentKey
                    self.recordSyncedNow()
                    self.recordSimulatorWatchPeerSeen(reachable: true)
                } else if generation == self.simulatorBridgeGeneration {
                    // Verify with a lightweight ping rather than dropping Connected on a single busy payload timeout.
                    self.probeSimulatorWatchPeer(force: true)
                }

                if self.pendingForcedSync {
                    self.pendingForcedSync = false
                    self.syncNow(force: true)
                }
            }
        }
    }
    #endif

    func updatePreferences(_ newPreferences: WatchPreferences, modelContext: ModelContext? = nil) {
        guard newPreferences != preferences else { return }
        let iconsReenabled = !preferences.showCustomIcons && newPreferences.showCustomIcons
        preferences = newPreferences
        WatchPreferencesStore.save(newPreferences)
        if iconsReenabled {
            transferredIconKeys.removeAll()
        }
        syncNow(modelContext: modelContext, force: true)
    }

    func resetPreferences(modelContext: ModelContext? = nil) {
        let defaults = WatchPreferencesStore.reset()
        preferences = defaults
        transferredIconKeys.removeAll()
        syncNow(modelContext: modelContext, force: true)
    }

    // MARK: - Outbound Sync (iPhone -> Watch)

    func scheduleSync(delayMilliseconds: Int = 200, force: Bool = false) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self, let container = self.observedContainer else { return }
            self.syncNow(modelContext: container.mainContext, force: force)
        }
    }

    func syncNow(modelContext: ModelContext? = nil, force: Bool = false) {
        if isSyncing {
            if force {
                pendingForcedSync = true
            }
            return
        }

        #if targetEnvironment(simulator)
        ensureSimulatorBridgeStarted()
        #endif

        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        let wcActivated = (session.activationState == .activated)
        if !wcActivated {
            activateSessionIfNeeded()
        }

        refreshSessionState(probePeer: false)

        guard let context = modelContext ?? observedContainer?.mainContext else { return }
        let snapshot = buildSnapshot(from: context)

        let keyEncoder = JSONEncoder()
        keyEncoder.outputFormatting = .sortedKeys
        let contentKey = try? keyEncoder.encode(SnapshotContentKey(
            defaultCurrency: snapshot.defaultCurrency,
            liveRatesPerUSD: snapshot.liveRatesPerUSD,
            accentColorHex: snapshot.accentColorHex,
            payables: snapshot.payables,
            acknowledgedCommandIDs: snapshot.acknowledgedCommandIDs,
            preferences: snapshot.preferences
        ))

        if !force, let contentKey, contentKey == lastSyncedContentKey {
            return
        }

        guard let encodedData = Self.encodeBoundedSnapshot(snapshot) else { return }

        #if targetEnvironment(simulator)
        pushSnapshotViaSimulatorBridge(
            encodedData: encodedData,
            context: context,
            contentKey: contentKey,
            manageSyncingIndicator: !wcActivated
        )
        #endif

        guard wcActivated, session.isPaired else { return }

        let payload: [String: Any] = [WatchSyncConstants.snapshotPayloadKey: encodedData]

        isSyncing = true
        defer { isSyncing = false }

        do {
            try session.updateApplicationContext(payload)
            lastSyncedContentKey = contentKey
            recordSyncedNow()
        } catch {
            logger.error("Failed to update Watch applicationContext: \(error.localizedDescription, privacy: .public)")
        }

        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [logger] error in
                logger.debug("Live Watch sendMessage skipped/failed: \(error.localizedDescription, privacy: .public)")
            }
        } else if force && session.isWatchAppInstalled {
            session.transferUserInfo(payload)
        }

        if session.isWatchAppInstalled && preferences.showCustomIcons {
            transferCustomIconsIfNeeded(from: context, session: session, force: force)
        }
    }

    private func handleSyncRequest(hasReplyHandler: Bool) -> [String: Any] {
        let payload = buildSyncReplyPayload()
        guard !payload.isEmpty else { return [:] }

        if WCSession.isSupported() {
            let session = WCSession.default
            if session.activationState == .activated, session.isPaired {
                try? session.updateApplicationContext(payload)
                lastSyncedContentKey = nil
                if !hasReplyHandler {
                    if session.isReachable {
                        session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
                    } else if session.isWatchAppInstalled {
                        session.transferUserInfo(payload)
                    }
                }
            }
        }
        return payload
    }

    private func buildSyncReplyPayload() -> [String: Any] {
        guard let context = observedContainer?.mainContext else { return [:] }
        let snapshot = buildSnapshot(from: context)
        guard let encodedData = Self.encodeBoundedSnapshot(snapshot) else { return [:] }
        recordSyncedNow()
        return [WatchSyncConstants.snapshotPayloadKey: encodedData]
    }

    private func recordSyncedNow() {
        let now = Date()
        lastSyncedAt = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastSyncedAtDefaultsKey)
    }

    // MARK: - Inbound Commands (Watch -> iPhone)

    private func handleIncomingCommandData(_ data: Data) -> [String: Any] {
        guard let command = WatchSharedStore.decodeCommand(from: data) else {
            return buildSyncReplyPayload()
        }
        guard let context = observedContainer?.mainContext else {
            return [:]
        }

        let applied = applyCommandIfNeeded(command, in: context, performSideEffects: true)
        if applied {
            logger.info("Applied Watch mutation \(command.action.rawValue, privacy: .public) for \(command.payableID.uuidString, privacy: .public)")
        }

        let updatedSnapshot = buildSnapshot(from: context)
        guard let encodedData = Self.encodeBoundedSnapshot(updatedSnapshot) else {
            return [:]
        }

        let payload: [String: Any] = [WatchSyncConstants.snapshotPayloadKey: encodedData]
        if WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isPaired {
            try? WCSession.default.updateApplicationContext(payload)
            lastSyncedContentKey = nil // Force next comparison baseline to stay fresh
            recordSyncedNow()
        }
        return payload
    }

    /// Executes a `WatchMutationCommand` against SwiftData with strict command-ID idempotency.
    /// Returns `true` if a mutation was newly applied, `false` if duplicate or target missing.
    @discardableResult
    func applyCommandIfNeeded(
        _ command: WatchMutationCommand,
        in context: ModelContext,
        performSideEffects: Bool = true
    ) -> Bool {
        if processedCommandIDs.contains(command.id) {
            return false
        }

        let targetID = command.payableID
        let descriptor = FetchDescriptor<Payable>(
            predicate: #Predicate<Payable> { $0.id == targetID }
        )

        var didMutate = false
        if let payable = (try? context.fetch(descriptor))?.first {
            switch command.action {
            case .markAsPaid:
                if payable.isActive {
                    let currentRecord = Self.makeWatchRecords(from: [payable]).first
                    let alreadyPaid = currentRecord.map {
                        WatchSummaryCalculator.isPaidForCurrentCycle($0, today: command.createdAt)
                    } ?? false
                    if !alreadyPaid {
                        payable.markAsPaid(currentDate: command.createdAt)
                        didMutate = true
                    }
                }
            case .togglePause:
                if !payable.isFinished {
                    payable.togglePause(currentDate: command.createdAt)
                    didMutate = true
                }
            case .toggleFinished:
                payable.toggleFinished(currentDate: command.createdAt)
                didMutate = true
            case .dismissNotification:
                if preferences.syncNotificationDismissals {
                    payable.markNotificationDismissed(at: command.createdAt)
                    didMutate = true
                }
            }

            if didMutate {
                try? context.save()
                if performSideEffects {
                    NotificationManager.shared.clearDeliveredNotifications(for: payable.id)
                    if command.action != .dismissNotification {
                        if NotificationManager.savedNotificationsEnabled() && payable.isActive {
                            NotificationManager.shared.scheduleNotification(for: payable)
                        } else {
                            NotificationManager.shared.cancelNotification(for: payable)
                        }
                        WidgetSyncCoordinator.shared.syncNow(modelContext: context)
                        CalendarSyncManager.shared.scheduleSyncIfEnabled()
                        AiSummaryNotificationService.shared.scheduleRefreshIfEnabled()
                    }
                }
            }
        }

        recordProcessedCommandID(command.id)
        return didMutate
    }

    private func recordProcessedCommandID(_ id: UUID) {
        if !processedCommandIDs.contains(id) {
            processedCommandIDs.append(id)
            if processedCommandIDs.count > WatchSyncConstants.maxAcknowledgedCommandIDs {
                processedCommandIDs.removeFirst(processedCommandIDs.count - WatchSyncConstants.maxAcknowledgedCommandIDs)
            }
            UserDefaults.standard.set(
                processedCommandIDs.map(\.uuidString),
                forKey: processedCommandIDsDefaultsKey
            )
        }
    }

    // MARK: - Snapshot Mapping & Size Guard

    func buildSnapshot(from context: ModelContext) -> WatchSnapshot {
        let descriptor = FetchDescriptor<Payable>(sortBy: [SortDescriptor(\.nextDueDate)])
        let payables = (try? context.fetch(descriptor)) ?? []
        let defaultCurrency = UserDefaults.standard.string(forKey: "defaultCurrency") ?? "USD"
        let liveRates = CurrencyExchangeService.shared.ratesPerUSD
        let accentHex = AppAppearanceManager.shared.effectiveAccentColor.toHex()
        let records = Self.makeWatchRecords(from: payables)
        syncedPayablesCount = records.count
        syncedIconsCount = preferences.showCustomIcons
            ? Set(records.compactMap(\.customIconKey)).count
            : 0

        return WatchSnapshot(
            schemaVersion: 1,
            generatedAt: Date(),
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates,
            accentColorHex: accentHex,
            payables: records,
            acknowledgedCommandIDs: processedCommandIDs,
            preferences: preferences
        )
    }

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

            let rawIconData = CustomIconsStore.shared.loadPNGData(fileName: payable.customIconFileName) ?? payable.customIconData
            let customIconKey: String?
            let iconNeedsLightBacking: Bool
            if let rawIconData, !rawIconData.isEmpty {
                let rawName = (payable.customIconFileName?.isEmpty == false)
                    ? payable.customIconFileName!
                    : "\(payable.id.uuidString).png"
                customIconKey = WatchSharedStore.sanitizedIconKey(rawName)
                iconNeedsLightBacking = CustomIconsStore.shared.visualMetrics(
                    for: payable.customIconFileName,
                    fallbackData: rawIconData
                ).needsLightBackingInDarkMode
            } else {
                customIconKey = nil
                iconNeedsLightBacking = false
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
                iconNeedsLightBacking: iconNeedsLightBacking,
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

    /// Encodes a `WatchSnapshot` while ensuring payload stays safely within WatchConnectivity's 65 KB limit.
    static func encodeBoundedSnapshot(_ snapshot: WatchSnapshot) -> Data? {
        if let data = WatchSharedStore.encodeSnapshot(snapshot),
           data.count <= WatchSyncConstants.maxApplicationContextBytes {
            return data
        }

        // Trim optional notes first if a very large library exceeds the context limit
        var trimmed = snapshot
        trimmed.payables = snapshot.payables.map { item in
            var copy = item
            copy.notes = ""
            return copy
        }
        if let data = WatchSharedStore.encodeSnapshot(trimmed),
           data.count <= WatchSyncConstants.maxApplicationContextBytes {
            return data
        }

        // Finally prioritize active payables + most recent inactive items
        let active = trimmed.payables.filter { $0.isActive }
        let inactive = trimmed.payables.filter { !$0.isActive }.prefix(20)
        trimmed.payables = active + inactive
        return WatchSharedStore.encodeSnapshot(trimmed)
    }

    // MARK: - Custom Icon Downsampling & Out-of-Band Transfer

    private func collectCurrentIconPayloads() -> [String: Data] {
        guard preferences.showCustomIcons else { return [:] }
        guard let context = observedContainer?.mainContext else { return [:] }
        let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        return Self.collectDownsampledIcons(from: payables)
    }

    static func collectDownsampledIcons(from payables: [Payable]) -> [String: Data] {
        var result: [String: Data] = [:]
        for payable in payables {
            guard let rawData = CustomIconsStore.shared.loadPNGData(fileName: payable.customIconFileName)
                    ?? payable.customIconData,
                  !rawData.isEmpty else {
                continue
            }
            let rawName = (payable.customIconFileName?.isEmpty == false)
                ? payable.customIconFileName!
                : "\(payable.id.uuidString).png"
            let key = WatchSharedStore.sanitizedIconKey(rawName)
            guard result[key] == nil else { continue }
            if let downsampled = WatchSharedStore.downsampleToWatchPNG(rawData: rawData, maxPixelSize: 96) {
                result[key] = downsampled
            }
        }
        return result
    }

    private func transferCustomIconsIfNeeded(
        from context: ModelContext,
        session: WCSession,
        force: Bool
    ) {
        if force {
            transferredIconKeys.removeAll()
        }
        let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        let icons = Self.collectDownsampledIcons(from: payables)
        guard !icons.isEmpty else { return }

        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let transferDir = cachesDir.appendingPathComponent("WatchIconTransfers", isDirectory: true)
        if !FileManager.default.fileExists(atPath: transferDir.path) {
            try? FileManager.default.createDirectory(at: transferDir, withIntermediateDirectories: true)
        }

        for (key, data) in icons where !transferredIconKeys.contains(key) {
            let tempURL = transferDir.appendingPathComponent(key)
            do {
                try data.write(to: tempURL, options: .atomic)
                session.transferFile(tempURL, metadata: [WatchSyncConstants.iconFileMetadataKey: key])
                transferredIconKeys.insert(key)
            } catch {
                logger.debug("Failed to stage Watch icon \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

// MARK: - Nonisolated WCSessionDelegate Bridge

private nonisolated final class WatchSessionDelegateBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onActivationComplete: ((WCSessionActivationState) -> Void)?
    var onStateChange: (() -> Void)?
    var onDeactivated: (() -> Void)?
    var onCommandReceived: ((Data, (([String: Any]) -> Void)?) -> Void)?
    var onSyncRequested: (((([String: Any]) -> Void)?) -> Void)?

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        onActivationComplete?(activationState)
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        onDeactivated?()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        onStateChange?()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        onStateChange?()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handlePayload(message, replyHandler: nil)
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        handlePayload(message, replyHandler: replyHandler)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handlePayload(userInfo, replyHandler: nil)
    }

    private func handlePayload(
        _ payload: [String: Any],
        replyHandler: (([String: Any]) -> Void)?
    ) {
        if let commandData = payload[WatchSyncConstants.commandPayloadKey] as? Data {
            onCommandReceived?(commandData, replyHandler)
        } else if payload[WatchSyncConstants.requestSyncKey] != nil {
            onSyncRequested?(replyHandler)
        } else {
            replyHandler?([:])
        }
    }
}
#endif
