//
//  ContentView.swift
//  Payables
//
//  Created by Jhay EL on 06/07/2026.
//

import SwiftUI
import SwiftData
import CoreSpotlight
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct ContentView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.hasVerticalSideBar) private var hasVerticalSideBar
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    @Environment(\.undoManager) private var undoManager
    #endif

    @State private var biometricAuthManager = BiometricAuthManager.shared
    @State private var notificationManager = NotificationManager.shared
    @State private var intentDataStore = PayablesIntentDataStore.shared
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage("autoLockTimeoutSeconds") private var autoLockTimeoutSeconds = 0
    @State private var backgroundedAt: Date? = nil

    @State private var selectedTab: TabItem = Self.initialTab()
    @State private var compactPayablesFilter: PayableFilter = .all
    @State private var dashboardNavigationPath = NavigationPath()
    @State private var payablesNavigationPath = NavigationPath()
    @State private var settingsNavigationPath = NavigationPath()
    @State private var selectedSettingsRoute: SettingsRoute = .notifications
    @State private var dashboardResetTrigger: Int = 0
    @State private var sidebarSelection: SidebarItem? = Self.initialSidebarItem()
    @State private var splitDestination: SplitDetailDestination = Self.initialSplitDestination()
    #if os(iOS)
    @State private var padColumnVisibility: NavigationSplitViewVisibility = .all
    @State private var padPreferredCompactColumn: NavigationSplitViewColumn = .detail
    @State private var showingPadSettingsSheet = false
    @State private var showingPadCategoryManagerSheet = false
    #endif
    @State private var deepLinkedPayable: Payable? = nil
    @State private var showingDeepLinkAddPayable = false
    @State private var showingDuoAddCategorySheet = false
    @State private var showingNotificationAiAdvisor = false
    @State private var pendingDeepLink: WidgetDeepLink? = nil
    @State private var sharedEmailScanTarget: EmailScanLaunchTarget? = nil
    @State private var pendingSharedTargetForDisclosure: EmailScanLaunchTarget? = nil
    @State private var showingSharedScanDisclosure = false
    #if os(macOS)
    @State private var showingGlobalNewPayableSheet = false
    @State private var newPayableInitialCategoryOverride: Category? = nil
    @State private var showingGlobalNewCategorySheet = false
    @State private var categoriesSectionExpanded = true
    @State private var macCommands = MacAppCommandCoordinator.shared
    @State private var macWindowRefreshTrigger: Int = 0
    @State private var macToggleInspectorTrigger: Int = 0
    @State private var macFocusSearchTrigger: Int = 0
    @Query(sort: \Payable.nextDueDate) private var macAllPayables: [Payable]
    @Query(sort: \Category.name) private var macCategories: [Category]
    @State private var priceTrackerService = PriceIncreaseTrackerService.shared
    #endif

    private static func initialTab() -> TabItem {
        switch AppAppearanceManager.shared.defaultLaunchTab {
        case .dashboard: return .dashboard
        case .payables: return .payables
        case .insights: return .insights
        }
    }

    private static func initialSidebarItem() -> SidebarItem {
        switch AppAppearanceManager.shared.defaultLaunchTab {
        case .dashboard: return .dashboard
        case .payables: return .allPayables
        case .insights: return .insights
        }
    }

    private static func initialSplitDestination() -> SplitDetailDestination {
        switch AppAppearanceManager.shared.defaultLaunchTab {
        case .dashboard, .payables: return .payables(.all)
        case .insights: return .insights
        }
    }

    enum SplitDetailDestination: Hashable {
        case payables(PayableFilter)
        case insights
        case aiAdvisor
        case priceTracker
    }

    enum TabItem: Hashable {
        case dashboard
        case payables
        case insights
        case settings
    }

    enum SidebarItem: Hashable {
        case dashboard
        case allPayables
        case thisWeek
        case thisMonth
        case insights
        case aiAdvisor
        case priceTracker
        case category(id: UUID)
        case paused
        case finished
        case categories
        case paymentMethods
        case settings
    }

    var body: some View {
        Group {
            if biometricLockEnabled && !biometricAuthManager.isUnlocked {
                privacyLockOverlay
            } else {
                mainAppContent
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
                if biometricLockEnabled {
                    if biometricAuthManager.consumeAutoLockSuppression() {
                        backgroundedAt = nil
                    } else {
                        backgroundedAt = Date()
                        if autoLockTimeoutSeconds == 0 {
                            biometricAuthManager.isUnlocked = false
                        }
                    }
                }
            } else if newPhase == .active {
                AppIconManager.shared.syncActiveIconFromSystem()
                WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
                CalendarSyncManager.shared.refreshAuthorizationStatus()
                AiSummaryNotificationService.shared.scheduleRefreshIfEnabled(delayMilliseconds: 300)
                if biometricLockEnabled {
                    if let bgDate = backgroundedAt,
                       autoLockTimeoutSeconds > 0,
                       Date().timeIntervalSince(bgDate) >= TimeInterval(autoLockTimeoutSeconds) {
                        biometricAuthManager.isUnlocked = false
                    }
                    backgroundedAt = nil

                    if !biometricAuthManager.isUnlocked {
                        Task {
                            _ = await biometricAuthManager.authenticate()
                        }
                    } else {
                        checkPendingSharedEmailsIfUnlocked()
                    }
                } else {
                    checkPendingSharedEmailsIfUnlocked()
                }
            }
        }
        .onAppear {
            checkPendingSharedEmailsIfUnlocked()
            consumePendingNotificationNavigationIfUnlocked()
            consumePendingIntentDeepLinkIfUnlocked()
        }
        .onChange(of: notificationManager.pendingNavigationTarget) { _, target in
            if target != nil {
                consumePendingNotificationNavigationIfUnlocked()
            }
        }
        .onChange(of: intentDataStore.pendingDeepLink) { _, link in
            if link != nil {
                consumePendingIntentDeepLinkIfUnlocked()
            }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                  let uuid = Self.extractPayableUUID(fromSpotlightIdentifier: identifier) else {
                return
            }
            let link = WidgetDeepLink.payable(id: uuid)
            if biometricLockEnabled && !biometricAuthManager.isUnlocked {
                pendingDeepLink = link
            } else {
                applyDeepLink(link)
            }
        }
        .onOpenURL { url in
            guard let link = WidgetDeepLink.parse(url) else { return }
            if biometricLockEnabled && !biometricAuthManager.isUnlocked {
                pendingDeepLink = link
            } else {
                applyDeepLink(link)
            }
        }
        .onChange(of: biometricAuthManager.isUnlocked) { _, unlocked in
            if unlocked {
                if let pending = pendingDeepLink {
                    pendingDeepLink = nil
                    applyDeepLink(pending)
                } else if intentDataStore.pendingDeepLink != nil {
                    consumePendingIntentDeepLinkIfUnlocked()
                } else if notificationManager.pendingNavigationTarget != nil {
                    consumePendingNotificationNavigationIfUnlocked()
                } else {
                    checkPendingSharedEmailsIfUnlocked()
                }
            }
        }
        .sheet(isPresented: $showingSharedScanDisclosure) {
            EmailScannerDisclosureSheet(
                mode: .importOrScan,
                onAllow: {
                    showingSharedScanDisclosure = false
                    if let target = pendingSharedTargetForDisclosure {
                        pendingSharedTargetForDisclosure = nil
                        sharedEmailScanTarget = target
                    }
                },
                onCancel: {
                    showingSharedScanDisclosure = false
                    pendingSharedTargetForDisclosure = nil
                }
            )
            .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 480, idealHeight: 540)
        }
        .sheet(item: $sharedEmailScanTarget) { target in
            NavigationStack {
                EmailScanReviewView(launchTarget: target)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") {
                                sharedEmailScanTarget = nil
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 620, idealWidth: 680, minHeight: 520, idealHeight: 600)
        }
        .sheet(item: $deepLinkedPayable) { payable in
            NavigationStack {
                PayableDetailView(payable: payable)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                deepLinkedPayable = nil
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 620, idealWidth: 720, minHeight: 520, idealHeight: 600)
        }
        .sheet(isPresented: $showingNotificationAiAdvisor) {
            NavigationStack {
                AiAdvisorView(embedInNavigationStack: false)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showingNotificationAiAdvisor = false
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 680, idealWidth: 780, minHeight: 560, idealHeight: 640)
        }
        .sheet(isPresented: $showingDeepLinkAddPayable) {
            #if os(macOS)
            AddEditPayableSheet()
                .macOSSheetFrame(minWidth: 560, idealWidth: 600, minHeight: 580, idealHeight: 680)
            #else
            NavigationStack {
                AddEditPayableSheet()
            }
            #endif
        }
        .sheet(isPresented: $showingDuoAddCategorySheet) {
            QuickAddCategorySheet()
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 420, idealHeight: 460)
        }
        #if os(macOS)
        .sheet(isPresented: $showingGlobalNewPayableSheet, onDismiss: {
            newPayableInitialCategoryOverride = nil
        }) {
            AddEditPayableSheet(initialCategory: newPayableInitialCategoryOverride ?? selectedCategoryForNewPayable)
                .macOSSheetFrame(minWidth: 560, idealWidth: 600, minHeight: 580, idealHeight: 680)
        }
        .sheet(isPresented: $showingGlobalNewCategorySheet) {
            QuickAddCategorySheet()
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 500, idealHeight: 540)
        }
        .focusedSceneValue(
            \.macWindowActions,
            MacWindowCommandActions(
                navigate: { item in
                    guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
                    if item == .settings {
                        openSettings()
                    } else {
                        sidebarSelection = item
                    }
                },
                newPayable: {
                    guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
                    newPayableInitialCategoryOverride = nil
                    showingGlobalNewPayableSheet = true
                },
                newCategory: {
                    guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
                    showingGlobalNewCategorySheet = true
                },
                refresh: {
                    guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
                    macWindowRefreshTrigger += 1
                    macCommands.requestRefresh()
                },
                toggleInspector: resolvedFilter(for: sidebarSelection ?? .dashboard) != nil ? {
                    macToggleInspectorTrigger += 1
                    macCommands.requestToggleInspector()
                } : nil,
                focusSearch: {
                    guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
                    if resolvedFilter(for: sidebarSelection ?? .dashboard) == nil {
                        sidebarSelection = .allPayables
                    }
                    macFocusSearchTrigger += 1
                    macCommands.requestFocusSearch()
                }
            )
        )
        .onAppear {
            modelContext.undoManager = undoManager
        }
        .onChange(of: undoManager) { _, newManager in
            modelContext.undoManager = newManager
        }
        .onChange(of: macCommands.pendingSidebarItem) { _, target in
            guard let target else { return }
            guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
            sidebarSelection = target
            macCommands.pendingSidebarItem = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            handleMacAppDeactivated()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            handleMacAppDeactivated()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            handleMacAppDeactivated(forceImmediateLock: true)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            handleMacAppDeactivated(forceImmediateLock: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            handleMacAppActivated()
        }
        .onChange(of: macCommands.newPayableTrigger) { _, _ in
            guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
            showingGlobalNewPayableSheet = true
        }
        .onChange(of: macCommands.newCategoryTrigger) { _, _ in
            guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
            showingGlobalNewCategorySheet = true
        }
        #endif
    }

    private func consumePendingNotificationNavigationIfUnlocked() {
        guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
        guard let target = notificationManager.consumeNavigationTarget() else { return }
        switch target {
        case .payable(let id):
            applyDeepLink(.payable(id: id))
        case .aiAdvisor:
            #if os(macOS)
            sidebarSelection = .aiAdvisor
            #elseif os(iOS)
            if isPadDevice || horizontalSizeClass == .regular {
                if hasVerticalSideBar {
                    selectedTab = .dashboard
                }
                splitDestination = .aiAdvisor
                padPreferredCompactColumn = .detail
            } else {
                showingNotificationAiAdvisor = true
            }
            #else
            showingNotificationAiAdvisor = true
            #endif
        }
    }

    private func consumePendingIntentDeepLinkIfUnlocked() {
        guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
        guard let link = intentDataStore.consumePendingDeepLink() else { return }
        applyDeepLink(link)
    }

    private static func extractPayableUUID(fromSpotlightIdentifier raw: String) -> UUID? {
        if let direct = UUID(uuidString: raw) {
            return direct
        }
        // AppIntents IndexedEntity Spotlight identifiers often append or embed the entity UUID
        if let lastSegment = raw.split(separator: "/").last,
           let parsed = UUID(uuidString: String(lastSegment)) {
            return parsed
        }
        if let lastDot = raw.split(separator: ".").last,
           let parsed = UUID(uuidString: String(lastDot)) {
            return parsed
        }
        return nil
    }

    private func applyDeepLink(_ link: WidgetDeepLink) {
        switch link {
        case .allPayables:
            deepLinkedPayable = nil
            #if os(macOS)
            sidebarSelection = .allPayables
            #else
            if isPadDevice || horizontalSizeClass == .regular {
                if hasVerticalSideBar {
                    selectedTab = .dashboard
                }
                splitDestination = .payables(.all)
                padPreferredCompactColumn = .detail
            } else {
                compactPayablesFilter = .all
                resetNavigationPathWithoutAnimation(&payablesNavigationPath)
                selectedTab = .payables
            }
            #endif

        case .thisWeek:
            deepLinkedPayable = nil
            #if os(macOS)
            sidebarSelection = .thisWeek
            #else
            if isPadDevice || horizontalSizeClass == .regular {
                if hasVerticalSideBar {
                    selectedTab = .dashboard
                }
                splitDestination = .payables(.thisWeek)
                padPreferredCompactColumn = .detail
            } else {
                compactPayablesFilter = .thisWeek
                resetNavigationPathWithoutAnimation(&payablesNavigationPath)
                selectedTab = .payables
            }
            #endif

        case .thisMonth:
            deepLinkedPayable = nil
            #if os(macOS)
            sidebarSelection = .thisMonth
            #else
            if isPadDevice || horizontalSizeClass == .regular {
                if hasVerticalSideBar {
                    selectedTab = .dashboard
                }
                splitDestination = .payables(.thisMonth)
                padPreferredCompactColumn = .detail
            } else {
                compactPayablesFilter = .thisMonth
                resetNavigationPathWithoutAnimation(&payablesNavigationPath)
                selectedTab = .payables
            }
            #endif

        case .addPayable:
            deepLinkedPayable = nil
            showingDeepLinkAddPayable = true

        case .payable(let id):
            let descriptor = FetchDescriptor<Payable>(
                predicate: #Predicate<Payable> { $0.id == id }
            )
            if let match = (try? modelContext.fetch(descriptor))?.first {
                deepLinkedPayable = match
            } else {
                applyDeepLink(.allPayables)
            }

        case .scanSharedEmail:
            consumeAndLaunchSharedEmailScan()
        }
    }

    private func checkPendingSharedEmailsIfUnlocked() {
        guard !biometricLockEnabled || biometricAuthManager.isUnlocked else { return }
        guard sharedEmailScanTarget == nil, !showingSharedScanDisclosure else { return }
        if SharedEmailHandoffStore.hasPendingItems() {
            consumeAndLaunchSharedEmailScan()
        }
    }

    private func consumeAndLaunchSharedEmailScan() {
        let payloads = SharedEmailHandoffStore.consumePending()
        guard !payloads.isEmpty else { return }

        let parsed = payloads.compactMap { payload in
            EmailPreFilter.parseRawEmailOrEML(
                payload.rawContent,
                sourceLabel: payload.sourceLabel,
                defaultDate: payload.sharedAt
            )
        }
        guard !parsed.isEmpty else { return }

        let label = payloads.count == 1 ? payloads[0].sourceLabel : "\(payloads.count) Shared Emails"
        let target = EmailScanLaunchTarget.importedMessages(parsed, label: label)

        if EmailAccountStore.shared.hasAcceptedDisclosure {
            sharedEmailScanTarget = target
        } else {
            pendingSharedTargetForDisclosure = target
            showingSharedScanDisclosure = true
        }
    }

    // MARK: - Privacy Lock Overlay

    private var privacyLockOverlay: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 72))
                .foregroundStyle(appearance.effectiveAccentColor.gradient)

            VStack(spacing: 8) {
                Text("Payables is Locked")
                    .font(.title.bold())

                Text("Authenticate to access your subscriptions and financial commitments.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button {
                Task {
                    _ = await biometricAuthManager.authenticate()
                }
            } label: {
                Label("Unlock with \(biometricAuthManager.biometryName)", systemImage: "lock.open.fill")
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppCanvasBackdropView())
        .onAppear {
            Task {
                _ = await biometricAuthManager.authenticate()
            }
        }
    }

    #if os(macOS)
    private func handleMacAppDeactivated(forceImmediateLock: Bool = false) {
        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        guard biometricLockEnabled else { return }
        guard !biometricAuthManager.isAuthenticating else { return }

        if biometricAuthManager.consumeAutoLockSuppression() {
            backgroundedAt = nil
            return
        }

        if backgroundedAt == nil {
            backgroundedAt = Date()
        }
        if forceImmediateLock || autoLockTimeoutSeconds == 0 {
            biometricAuthManager.isUnlocked = false
        }
    }

    private func handleMacAppActivated() {
        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        CalendarSyncManager.shared.refreshAuthorizationStatus()
        AiSummaryNotificationService.shared.scheduleRefreshIfEnabled(delayMilliseconds: 300)

        guard biometricLockEnabled else {
            checkPendingSharedEmailsIfUnlocked()
            return
        }
        guard !biometricAuthManager.isAuthenticating else { return }

        if let bgDate = backgroundedAt,
           autoLockTimeoutSeconds > 0,
           Date().timeIntervalSince(bgDate) >= TimeInterval(autoLockTimeoutSeconds) {
            biometricAuthManager.isUnlocked = false
        }
        backgroundedAt = nil

        if !biometricAuthManager.isUnlocked {
            Task {
                _ = await biometricAuthManager.authenticate()
            }
        } else {
            checkPendingSharedEmailsIfUnlocked()
        }
    }
    #endif

    // MARK: - Main Multiplatform App Content

    #if os(iOS)
    private var isPadDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
    #endif

    @ViewBuilder
    private var mainAppContent: some View {
        #if os(macOS)
        macOSLayout
        #else
        if hasVerticalSideBar {
            iPhoneDuoTabLayout
        } else if isPadDevice {
            padOSLayout
        } else {
            iOSCompactLayout
        }
        #endif
    }

    // MARK: - iPhone Compact Layout (TabView)

    private func resetNavigationPathWithoutAnimation(_ path: inout NavigationPath) {
        guard !path.isEmpty else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            path = NavigationPath()
        }
    }

    private func navigateBackToDashboard() {
        resetNavigationPathWithoutAnimation(&dashboardNavigationPath)
        dashboardResetTrigger += 1
        selectedTab = .dashboard
    }

    private func navigateToManageCategories() {
        selectedSettingsRoute = .categories
        #if os(iOS)
        if horizontalSizeClass != .regular {
            var newPath = NavigationPath()
            newPath.append(SettingsRoute.categories)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                settingsNavigationPath = newPath
            }
        }
        #else
        var newPath = NavigationPath()
        newPath.append(SettingsRoute.categories)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            settingsNavigationPath = newPath
        }
        #endif
        selectedTab = .settings
    }

    private var compactTabSelection: Binding<TabItem> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                let isReselecting = (newTab == selectedTab)
                switch newTab {
                case .dashboard:
                    if isReselecting {
                        if !dashboardNavigationPath.isEmpty {
                            dashboardNavigationPath = NavigationPath()
                        }
                    } else {
                        resetNavigationPathWithoutAnimation(&dashboardNavigationPath)
                    }
                    dashboardResetTrigger += 1

                case .payables:
                    if compactPayablesFilter != .all {
                        compactPayablesFilter = .all
                    }
                    if isReselecting && !payablesNavigationPath.isEmpty {
                        payablesNavigationPath = NavigationPath()
                    }

                case .insights:
                    break

                case .settings:
                    if isReselecting && !settingsNavigationPath.isEmpty {
                        settingsNavigationPath = NavigationPath()
                    }
                }

                if !isReselecting {
                    selectedTab = newTab
                }
            }
        )
    }

    @ViewBuilder
    private var iOSCompactLayout: some View {
        TabView(selection: compactTabSelection) {
            Tab("Dashboard", systemImage: "square.grid.2x2.fill", value: TabItem.dashboard) {
                DashboardView(
                    onManageCategories: navigateToManageCategories,
                    resetNavigationTrigger: dashboardResetTrigger,
                    navigationPath: $dashboardNavigationPath
                )
            }

            Tab("Payables", systemImage: "list.bullet.rectangle.portrait.fill", value: TabItem.payables) {
                PayablesListView(
                    filter: compactPayablesFilter,
                    onBack: navigateBackToDashboard,
                    externalNavigationPath: $payablesNavigationPath
                )
            }

            Tab("Insights", systemImage: "chart.pie.fill", value: TabItem.insights) {
                InsightsView(onBack: navigateBackToDashboard)
            }

            Tab("Settings", systemImage: "gearshape.fill", value: TabItem.settings) {
                SettingsView(
                    externalNavigationPath: $settingsNavigationPath,
                    externalSelectedRoute: $selectedSettingsRoute
                )
            }
        }
    }

    // MARK: - iPhone Duo Vertical Side Bar Layout (Folded & Unfolded)

    #if os(iOS)
    private var duoVerticalTabItems: [DuoVerticalTabBarItem<TabItem>] {
        [
            DuoVerticalTabBarItem(value: .dashboard, title: "Dashboard", systemImage: "square.grid.2x2.fill"),
            DuoVerticalTabBarItem(value: .payables, title: "Payables", systemImage: "list.bullet.rectangle.portrait.fill"),
            DuoVerticalTabBarItem(value: .insights, title: "Insights", systemImage: "chart.pie.fill"),
            DuoVerticalTabBarItem(value: .settings, title: "Settings", systemImage: "gearshape.fill")
        ]
    }

    @ViewBuilder
    private var iPhoneDuoTabLayout: some View {
        TabView(selection: compactTabSelection) {
            Tab("Dashboard", systemImage: "square.grid.2x2.fill", value: TabItem.dashboard) {
                Group {
                    if horizontalSizeClass == .regular {
                        duoDashboardSplitLayout
                    } else {
                        DashboardView(
                            onManageCategories: navigateToManageCategories,
                            resetNavigationTrigger: dashboardResetTrigger,
                            navigationPath: $dashboardNavigationPath
                        )
                    }
                }
                .toolbar(.hidden, for: .tabBar)
            }

            Tab("Payables", systemImage: "list.bullet.rectangle.portrait.fill", value: TabItem.payables) {
                PayablesListView(
                    filter: compactPayablesFilter,
                    externalNavigationPath: $payablesNavigationPath
                )
                .toolbar(.hidden, for: .tabBar)
            }

            Tab("Insights", systemImage: "chart.pie.fill", value: TabItem.insights) {
                InsightsView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
                .toolbar(.hidden, for: .tabBar)
            }

            Tab("Settings", systemImage: "gearshape.fill", value: TabItem.settings) {
                SettingsView(
                    externalNavigationPath: $settingsNavigationPath,
                    externalSelectedRoute: $selectedSettingsRoute
                )
                .toolbar(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.tabBarOnly)
        .configureVerticalSideBarNavigation()
        .overlay {
            DuoVerticalTabBar(
                items: duoVerticalTabItems,
                selection: selectedTab
            ) { newTab in
                compactTabSelection.wrappedValue = newTab
            }
        }
    }

    @ViewBuilder
    private var duoDashboardSplitLayout: some View {
        LockedDualPaneView {
            DashboardView(
                selectedFilter: {
                    if case .payables(let filter) = splitDestination { return filter }
                    return nil
                }(),
                onSelectFilter: { filter in
                    splitDestination = .payables(filter)
                },
                onOpenInsights: {
                    splitDestination = .insights
                },
                onOpenAiAdvisor: {
                    splitDestination = .aiAdvisor
                },
                onOpenPriceTracker: {
                    splitDestination = .priceTracker
                },
                onManageCategories: navigateToManageCategories,
                showAddToolbarButton: false
            )
        } detail: {
            switch splitDestination {
            case .payables(let filter):
                PayablesListView(
                    filter: filter,
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
                .id(filter.id)
            case .insights:
                InsightsView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            case .aiAdvisor:
                AiAdvisorView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            case .priceTracker:
                PriceIncreaseTrackerView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            }
        }
    }
    #endif

    // MARK: - iPadOS Layout (Option B: Reminders-Style NavigationSplitView)

    @ViewBuilder
    private var padOSLayout: some View {
        #if os(iOS)
        NavigationSplitView(
            columnVisibility: $padColumnVisibility,
            preferredCompactColumn: $padPreferredCompactColumn
        ) {
            DashboardView(
                selectedFilter: {
                    if case .payables(let filter) = splitDestination { return filter }
                    return nil
                }(),
                selectedFeatureRoute: {
                    switch splitDestination {
                    case .insights: return .insights
                    case .aiAdvisor: return .aiAdvisor
                    case .priceTracker: return .priceTracker
                    case .payables: return nil
                    }
                }(),
                onSelectFilter: { filter in
                    splitDestination = .payables(filter)
                    padPreferredCompactColumn = .detail
                },
                onOpenInsights: {
                    splitDestination = .insights
                    padPreferredCompactColumn = .detail
                },
                onOpenAiAdvisor: {
                    splitDestination = .aiAdvisor
                    padPreferredCompactColumn = .detail
                },
                onOpenPriceTracker: {
                    splitDestination = .priceTracker
                    padPreferredCompactColumn = .detail
                },
                onManageCategories: {
                    showingPadCategoryManagerSheet = true
                },
                showAddToolbarButton: false,
                isPadSidebar: true
            )
            .navigationSplitViewColumnWidth(min: 300, ideal: 350, max: 420)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingPadSettingsSheet = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                    .keyboardShortcut(",", modifiers: .command)
                }
            }
        } detail: {
            switch splitDestination {
            case .payables(let filter):
                PayablesListView(
                    filter: filter,
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
                .id(filter.id)
            case .insights:
                InsightsView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            case .aiAdvisor:
                AiAdvisorView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            case .priceTracker:
                PriceIncreaseTrackerView(
                    onAddPayable: { showingDeepLinkAddPayable = true },
                    onAddCategory: { showingDuoAddCategorySheet = true }
                )
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showingPadSettingsSheet) {
            let useSplit = horizontalSizeClass == .regular
            SettingsView(
                externalSelectedRoute: $selectedSettingsRoute,
                preferSplitLayout: useSplit,
                onDismiss: { showingPadSettingsSheet = false }
            )
            .environment(\.horizontalSizeClass, useSplit ? .regular : .compact)
            .frame(idealWidth: 980, idealHeight: 820)
            .presentationSizing(.fitted)
        }
        .sheet(isPresented: $showingPadCategoryManagerSheet) {
            NavigationStack {
                CategoryManagerView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                showingPadCategoryManagerSheet = false
                            }
                        }
                    }
            }
            .presentationSizing(.page)
        }
        #else
        EmptyView()
        #endif
    }

    // MARK: - macOS Layout (Desktop Multi-column)

    #if os(macOS)
    private var macActivePayables: [Payable] {
        macAllPayables.filter { $0.isActive }
    }

    private var macThisWeekCount: Int {
        macActivePayables.filter { $0.isDueThisWeek() }.count
    }

    private var macThisMonthCount: Int {
        macActivePayables.filter { $0.isDueThisMonth() }.count
    }

    private var macPausedCount: Int {
        macAllPayables.filter { $0.isPaused && !$0.isFinished }.count
    }

    private var macFinishedCount: Int {
        macAllPayables.filter { $0.isFinished }.count
    }

    private func macActiveCount(for category: Category) -> Int {
        macActivePayables.filter { $0.category?.id == category.id }.count
    }

    private var selectedCategoryForNewPayable: Category? {
        if case .category(let id) = sidebarSelection {
            return macCategories.first { $0.id == id }
        }
        return nil
    }

    private func sidebarItem(for filter: PayableFilter) -> SidebarItem {
        switch filter {
        case .all: return .allPayables
        case .thisWeek: return .thisWeek
        case .thisMonth: return .thisMonth
        case .paused: return .paused
        case .finished: return .finished
        case .category(let id, _): return .category(id: id)
        }
    }

    private func resolvedFilter(for item: SidebarItem) -> PayableFilter? {
        switch item {
        case .allPayables: return .all
        case .thisWeek: return .thisWeek
        case .thisMonth: return .thisMonth
        case .paused: return .paused
        case .finished: return .finished
        case .category(let id):
            let name = macCategories.first { $0.id == id }?.name ?? "Category"
            return .category(id: id, name: name)
        default:
            return nil
        }
    }
    #endif

    @ViewBuilder
    private var macOSLayout: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 220, ideal: 262, max: 310)
        } detail: {
            detailContentForSidebar
        }
    }

    // MARK: - Shared Sidebar & Detail

    #if os(macOS)
    private func macSidebarRow(
        _ item: SidebarItem,
        title: String,
        systemImage: String,
        tint: Color,
        count: Int? = nil,
        useAppAccent: Bool = false
    ) -> some View {
        let isSelected = sidebarSelection == item
        let badgeShape = RoundedRectangle(
            cornerRadius: NativeMetrics.macSidebarIconCornerRadius,
            style: .continuous
        )

        return HStack(spacing: NativeMetrics.macSidebarIconToLabelSpacing) {
            NativeIconBadge(
                systemName: systemImage,
                tint: tint,
                size: NativeMetrics.macSidebarIconSize,
                cornerRadius: NativeMetrics.macSidebarIconCornerRadius,
                symbolSize: NativeMetrics.macSidebarIconSymbolSize,
                useAppAccent: useAppAccent
            )
            .overlay {
                if appearance.badgeStyle == .gradient {
                    badgeShape
                        .strokeBorder(
                            Color.white.opacity(isSelected ? 0.34 : 0.14),
                            lineWidth: 0.5
                        )
                }
            }
            .shadow(
                color: appearance.badgeStyle == .gradient ? Color.black.opacity(0.14) : .clear,
                radius: 1,
                x: 0,
                y: 0.5
            )
            .accessibilityHidden(true)

            Text(title)
                .font(.body)
                .lineLimit(1)

            if let count, count > 0 {
                Spacer(minLength: 6)

                Text("\(count)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .tag(item)
    }
    #endif

    @ViewBuilder
    private var sidebarContent: some View {
        #if os(macOS)
        List(selection: $sidebarSelection) {
            Section("Overview") {
                macSidebarRow(
                    .dashboard,
                    title: "Dashboard",
                    systemImage: "square.grid.2x2.fill",
                    tint: appearance.effectiveAccentColor,
                    useAppAccent: true
                )

                macSidebarRow(
                    .allPayables,
                    title: "All Payables",
                    systemImage: "list.bullet.rectangle.portrait.fill",
                    tint: .blue,
                    count: macActivePayables.count
                )

                macSidebarRow(
                    .thisWeek,
                    title: "This Week",
                    systemImage: "calendar.badge.clock",
                    tint: .indigo,
                    count: macThisWeekCount
                )

                macSidebarRow(
                    .thisMonth,
                    title: "This Month",
                    systemImage: "calendar",
                    tint: .teal,
                    count: macThisMonthCount
                )
            }

            Section("Analytics & AI") {
                macSidebarRow(
                    .insights,
                    title: "Insights",
                    systemImage: "chart.pie.fill",
                    tint: .cyan
                )

                macSidebarRow(
                    .aiAdvisor,
                    title: "AI Savings Advisor",
                    systemImage: "sparkles",
                    tint: .purple
                )

                macSidebarRow(
                    .priceTracker,
                    title: "Price Tracker",
                    systemImage: "chart.line.uptrend.xyaxis",
                    tint: priceTrackerService.activeAlertCount > 0 ? .red : .teal,
                    count: priceTrackerService.activeAlertCount
                )
            }

            if !macCategories.isEmpty {
                Section("Categories", isExpanded: $categoriesSectionExpanded) {
                    ForEach(macCategories) { category in
                        macSidebarRow(
                            .category(id: category.id),
                            title: category.name,
                            systemImage: category.iconName,
                            tint: category.color,
                            count: macActiveCount(for: category)
                        )
                        .contextMenu {
                            Button {
                                newPayableInitialCategoryOverride = category
                                showingGlobalNewPayableSheet = true
                            } label: {
                                Label("New Payable in \(category.name)…", systemImage: "plus")
                            }

                            Button {
                                sidebarSelection = .categories
                            } label: {
                                Label("Manage Categories", systemImage: "folder")
                            }
                        }
                    }
                }
            }

            Section("Archive") {
                macSidebarRow(
                    .paused,
                    title: "Paused",
                    systemImage: "pause.fill",
                    tint: .orange,
                    count: macPausedCount
                )

                macSidebarRow(
                    .finished,
                    title: "Finished",
                    systemImage: "checkmark.seal.fill",
                    tint: .green,
                    count: macFinishedCount
                )
            }

            Section("Management") {
                macSidebarRow(
                    .categories,
                    title: "Manage Categories",
                    systemImage: "folder.fill",
                    tint: .orange
                )

                macSidebarRow(
                    .paymentMethods,
                    title: "Payment Methods",
                    systemImage: "creditcard.fill",
                    tint: .mint
                )
            }

            Section {
                Button {
                    openSettings()
                } label: {
                    macSidebarRow(
                        .settings,
                        title: "Settings…",
                        systemImage: "gearshape.fill",
                        tint: .gray
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.sidebar)
        #else
        List(selection: $sidebarSelection) {
            Section("Overview") {
                NavigationLink(value: SidebarItem.dashboard) {
                    Label("Dashboard", systemImage: "square.grid.2x2.fill")
                }
                NavigationLink(value: SidebarItem.allPayables) {
                    Label("All Payables", systemImage: "list.bullet.rectangle.portrait.fill")
                }
                NavigationLink(value: SidebarItem.insights) {
                    Label("Insights & Analytics", systemImage: "chart.pie.fill")
                }
            }

            Section("Management") {
                NavigationLink(value: SidebarItem.categories) {
                    Label("Categories", systemImage: "folder.fill")
                }
                NavigationLink(value: SidebarItem.paymentMethods) {
                    Label("Payment Methods", systemImage: "creditcard.fill")
                }
            }

            Section {
                NavigationLink(value: SidebarItem.settings) {
                    Label("Settings", systemImage: "gearshape.fill")
                }
            }
        }
        .listStyle(.sidebar)
        #endif
    }

    @ViewBuilder
    private var detailContentForSidebar: some View {
        #if os(macOS)
        let activeSelection = sidebarSelection ?? .dashboard
        switch activeSelection {
        case .dashboard:
            NavigationStack {
                DashboardView(
                    onSelectFilter: { filter in
                        sidebarSelection = sidebarItem(for: filter)
                    },
                    onOpenInsights: {
                        sidebarSelection = .insights
                    },
                    onOpenAiAdvisor: {
                        sidebarSelection = .aiAdvisor
                    },
                    onOpenPriceTracker: {
                        sidebarSelection = .priceTracker
                    },
                    onManageCategories: {
                        sidebarSelection = .categories
                    }
                )
            }
        case .allPayables, .thisWeek, .thisMonth, .paused, .finished, .category:
            let filter = resolvedFilter(for: activeSelection) ?? .all
            PayablesListView(filter: filter)
        case .insights:
            InsightsView()
        case .aiAdvisor:
            AiAdvisorView()
        case .priceTracker:
            PriceIncreaseTrackerView()
        case .categories:
            NavigationStack {
                CategoryManagerView()
            }
        case .paymentMethods:
            NavigationStack {
                PaymentMethodManagerView()
            }
        case .settings:
            NavigationStack {
                DashboardView(
                    onSelectFilter: { filter in
                        sidebarSelection = sidebarItem(for: filter)
                    },
                    onOpenInsights: {
                        sidebarSelection = .insights
                    },
                    onOpenAiAdvisor: {
                        sidebarSelection = .aiAdvisor
                    },
                    onOpenPriceTracker: {
                        sidebarSelection = .priceTracker
                    },
                    onManageCategories: {
                        sidebarSelection = .categories
                    }
                )
            }
        }
        #else
        switch sidebarSelection ?? .dashboard {
        case .dashboard:
            DashboardView()
        case .allPayables, .thisWeek, .thisMonth, .paused, .finished, .category:
            PayablesListView()
        case .insights:
            InsightsView()
        case .aiAdvisor:
            AiAdvisorView()
        case .priceTracker:
            PriceIncreaseTrackerView()
        case .categories:
            NavigationStack {
                CategoryManagerView()
            }
        case .paymentMethods:
            NavigationStack {
                PaymentMethodManagerView()
            }
        case .settings:
            SettingsView()
        }
        #endif
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
