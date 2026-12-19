//
//  ContentView.swift
//  Payables
//
//  Created by Jhay EL on 06/07/2026.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance

    @State private var biometricAuthManager = BiometricAuthManager.shared
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage("autoLockTimeoutSeconds") private var autoLockTimeoutSeconds = 0
    @State private var backgroundedAt: Date? = nil

    @State private var selectedTab: TabItem = Self.initialTab()
    @State private var dashboardResetTrigger: Int = 0
    @State private var sidebarSelection: SidebarItem? = Self.initialSidebarItem()
    @State private var splitDestination: SplitDetailDestination = Self.initialSplitDestination()
    @State private var deepLinkedPayable: Payable? = nil
    @State private var pendingDeepLink: WidgetDeepLink? = nil
    @State private var sharedEmailScanTarget: EmailScanLaunchTarget? = nil
    @State private var pendingSharedTargetForDisclosure: EmailScanLaunchTarget? = nil
    @State private var showingSharedScanDisclosure = false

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
        case insights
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
        }
    }

    private func applyDeepLink(_ link: WidgetDeepLink) {
        switch link {
        case .allPayables:
            deepLinkedPayable = nil
            #if os(macOS)
            sidebarSelection = .allPayables
            #else
            if horizontalSizeClass == .regular {
                splitDestination = .payables(.all)
            } else {
                selectedTab = .payables
            }
            #endif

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

    // MARK: - Main Multiplatform App Content

    @ViewBuilder
    private var mainAppContent: some View {
        #if os(macOS)
        macOSLayout
        #else
        if horizontalSizeClass == .regular {
            padOSLayout
        } else {
            iOSCompactLayout
        }
        #endif
    }

    // MARK: - iPhone Compact Layout (TabView)

    private func navigateBackToDashboard() {
        dashboardResetTrigger += 1
        withAnimation {
            selectedTab = .dashboard
        }
    }

    @ViewBuilder
    private var iOSCompactLayout: some View {
        TabView(selection: $selectedTab) {
            DashboardView(resetNavigationTrigger: dashboardResetTrigger)
                .tabItem {
                    Label("Dashboard", systemImage: "square.grid.2x2.fill")
                }
                .tag(TabItem.dashboard)

            PayablesListView(filter: .all, onBack: navigateBackToDashboard)
                .tabItem {
                    Label("Payables", systemImage: "list.bullet.rectangle.portrait.fill")
                }
                .tag(TabItem.payables)

            InsightsView(onBack: navigateBackToDashboard)
                .tabItem {
                    Label("Insights", systemImage: "chart.pie.fill")
                }
                .tag(TabItem.insights)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(TabItem.settings)
        }
    }

    // MARK: - iPadOS & Foldable Unfolded Layout (Dual-Pane Dashboard + Payables)

    @ViewBuilder
    private var padOSLayout: some View {
        NavigationSplitView {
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
                }
            )
            .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 420)
        } detail: {
            switch splitDestination {
            case .payables(let filter):
                PayablesListView(filter: filter)
                    .id(filter.id)
            case .insights:
                InsightsView()
            case .aiAdvisor:
                AiAdvisorView()
            case .priceTracker:
                PriceIncreaseTrackerView()
            }
        }
    }

    // MARK: - macOS Layout (Desktop Multi-column)

    @ViewBuilder
    private var macOSLayout: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        } detail: {
            detailContentForSidebar
        }
    }

    // MARK: - Shared Sidebar & Detail

    @ViewBuilder
    private var sidebarContent: some View {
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
    }

    @ViewBuilder
    private var detailContentForSidebar: some View {
        switch sidebarSelection ?? .dashboard {
        case .dashboard:
            DashboardView()
        case .allPayables:
            PayablesListView()
        case .insights:
            InsightsView()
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
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
