//
//  SettingsView.swift
//  Payables
//
//  Categorized Settings hub mirroring the Android Payables architecture
//  (General, Data Management, AI & Integrations, Support & Info),
//  with each item opening its own dedicated native page.
//

import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum SettingsRoute: String, Hashable, Identifiable {
    case notifications
    case appearance
    case widgets
    case security
    case currency
    case language
    case backupRestore
    case categories
    case paymentMethods
    case aiEngine
    case emailScanner
    case integrations
    case appleWatch
    case about

    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(\.appAppearance) private var appearance
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var notificationManager = NotificationManager.shared
    @State private var biometricAuthManager = BiometricAuthManager.shared
    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var emailAccountStore = EmailAccountStore.shared
    #if os(iOS)
    @State private var watchSyncCoordinator = WatchSyncCoordinator.shared
    #endif

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false

    var externalNavigationPath: Binding<NavigationPath>? = nil
    var externalSelectedRoute: Binding<SettingsRoute>? = nil
    var preferSplitLayout: Bool = false
    var onDismiss: (() -> Void)? = nil
    @State private var internalNavigationPath = NavigationPath()
    @State private var internalSelectedRoute: SettingsRoute = .notifications

    private var activeNavigationPath: Binding<NavigationPath> {
        externalNavigationPath ?? $internalNavigationPath
    }

    private var activeSelectedRoute: Binding<SettingsRoute> {
        externalSelectedRoute ?? $internalSelectedRoute
    }

    #if os(macOS)
    @State private var selectedSettingsPane: SettingsRoute = .notifications
    #endif

    var body: some View {
        #if os(macOS)
        macOSSettingsLayout
            .onAppear {
                biometricAuthManager.updateBiometryType()
            }
        #else
        iOSSettingsLayout
        #endif
    }

    #if os(macOS)
    private var macOSSettingsLayout: some View {
        NavigationSplitView {
            List(selection: $selectedSettingsPane) {
                Section("General") {
                    macSettingsRow(.notifications, icon: "bell.fill", tint: .red, title: "Notifications", value: notificationsEnabled ? "On" : "Off")
                    macSettingsRow(.appearance, icon: "paintbrush.fill", tint: appearance.effectiveAccentColor, title: "Appearance", value: appearance.settingsSummaryLabel)
                    macSettingsRow(.widgets, icon: "rectangle.3.group.fill", tint: .indigo, title: "Widgets")
                    macSettingsRow(.security, icon: "lock.shield.fill", tint: .blue, title: "Security", value: biometricLockEnabled ? biometricAuthManager.biometryName : "Off")
                    macSettingsRow(.currency, icon: "dollarsign.circle.fill", tint: .green, title: "Currency", value: defaultCurrency)
                    macSettingsRow(.language, icon: "globe", tint: .teal, title: "Language", value: LanguageSettingsView.currentLanguageDisplayName)
                }

                Section("Data Management") {
                    macSettingsRow(.backupRestore, icon: "arrow.clockwise.icloud.fill", tint: .blue, title: "Backup & Restore")
                    macSettingsRow(.categories, icon: "folder.fill", tint: .orange, title: "Categories")
                    macSettingsRow(.paymentMethods, icon: "creditcard.fill", tint: .mint, title: "Payment Methods")
                }

                Section("AI & Integrations") {
                    macSettingsRow(.aiEngine, icon: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill", tint: .purple, title: "AI Engine", value: advisorService.isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device")
                    macSettingsRow(.emailScanner, icon: "envelope.badge.shield.half.filled.fill", tint: .blue, title: "AI Email Scanner", value: emailAccountStore.accounts.isEmpty ? "Off" : "\(emailAccountStore.enabledAccounts.count) Active")
                    macSettingsRow(.integrations, icon: "siri", tint: .pink, title: "Siri & Shortcuts")
                }

                Section("Support & Info") {
                    macSettingsRow(.about, icon: "info.circle.fill", tint: .gray, title: "About Payables")
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 256, max: 290)
        } detail: {
            NavigationStack {
                macOSSettingsDetailPane
                    .id(selectedSettingsPane)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(MacSettingsWindowConfigurator())
    }

    /// Ensures macOS `Settings` scene uses a unified full-size-content titlebar so the
    /// `NavigationSplitView` sidebar toggle aligns inline with the window traffic lights
    /// instead of dropping below the titlebar in `.preference` toolbar style.
    private struct MacSettingsWindowConfigurator: NSViewRepresentable {
        func makeNSView(context: Context) -> WindowObserverView {
            WindowObserverView()
        }

        func updateNSView(_ nsView: WindowObserverView, context: Context) {
            nsView.configureWindowIfNeeded()
        }

        final class WindowObserverView: NSView {
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                configureWindowIfNeeded()
                DispatchQueue.main.async { [weak self] in
                    self?.configureWindowIfNeeded()
                }
            }

            func configureWindowIfNeeded() {
                guard let window else { return }
                if !window.styleMask.contains(.fullSizeContentView) {
                    window.styleMask.insert(.fullSizeContentView)
                }
                if window.toolbarStyle != .unified {
                    window.toolbarStyle = .unified
                }
                window.titleVisibility = .visible
                window.titlebarSeparatorStyle = .automatic
            }
        }
    }

    private func macSettingsRow(
        _ pane: SettingsRoute,
        icon: String,
        tint: Color,
        title: String,
        value: String? = nil
    ) -> some View {
        let isSelected = selectedSettingsPane == pane
        let badgeShape = RoundedRectangle(
            cornerRadius: NativeMetrics.macSidebarIconCornerRadius,
            style: .continuous
        )

        return HStack(spacing: NativeMetrics.macSidebarIconToLabelSpacing) {
            NativeIconBadge(
                systemName: icon,
                tint: tint,
                size: NativeMetrics.macSidebarIconSize,
                cornerRadius: NativeMetrics.macSidebarIconCornerRadius,
                symbolSize: NativeMetrics.macSidebarIconSymbolSize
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

            Spacer(minLength: 4)

            if let value {
                Text(value)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .tag(pane)
    }

    @ViewBuilder
    private var macOSSettingsDetailPane: some View {
        destinationView(for: selectedSettingsPane)
    }
    #endif

    @ViewBuilder
    private func destinationView(for route: SettingsRoute) -> some View {
        switch route {
        case .notifications:
            NotificationSettingsView()
        case .appearance:
            AppearanceSettingsView()
        case .widgets:
            WidgetSettingsView()
        case .security:
            SecuritySettingsView()
        case .currency:
            CurrencySettingsView()
        case .language:
            LanguageSettingsView()
        case .backupRestore:
            BackupRestoreSettingsView()
        case .categories:
            CategoryManagerView()
        case .paymentMethods:
            PaymentMethodManagerView()
        case .aiEngine:
            AiEngineSettingsView()
        case .emailScanner:
            EmailScannerSettingsView()
        case .integrations:
            IntegrationsSettingsView()
        case .appleWatch:
            #if os(iOS)
            AppleWatchSettingsView()
            #else
            EmptyView()
            #endif
        case .about:
            AboutSettingsView()
        }
    }

    private var iOSSettingsLayout: some View {
        #if os(iOS)
        Group {
            if preferSplitLayout {
                iPadSheetSplitSettingsLayout
            } else if horizontalSizeClass == .regular {
                iOSSplitSettingsLayout
            } else {
                iOSCompactSettingsLayout
            }
        }
        #else
        iOSCompactSettingsLayout
        #endif
    }

    #if os(iOS)
    @ViewBuilder
    private var iPadSheetSplitSettingsLayout: some View {
        NavigationSplitView {
            settingsListContent(isSplitView: true, usePadSidebarStyle: true)
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Text("Settings")
                            .font(.title2.bold())
                            .foregroundStyle(.primary)
                            .fixedSize()
                            .padding(.leading, 6)
                    }
                    .sharedBackgroundVisibility(.hidden)

                    ToolbarItem(placement: .principal) {
                        Color.clear
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
                }
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 360)
        } detail: {
            NavigationStack {
                destinationView(for: activeSelectedRoute.wrappedValue)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if let onDismiss {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    onDismiss()
                                }
                            }
                        }
                    }
            }
            .id(activeSelectedRoute.wrappedValue)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            biometricAuthManager.updateBiometryType()
            watchSyncCoordinator.refreshSessionState()
        }
    }
    #endif

    #if os(iOS)
    @ViewBuilder
    private var iOSSplitSettingsLayout: some View {
        LockedDualPaneView {
            settingsListContent(isSplitView: true)
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.large)
        } detail: {
            NavigationStack {
                destinationView(for: activeSelectedRoute.wrappedValue)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if let onDismiss {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    onDismiss()
                                }
                            }
                        }
                    }
            }
            .id(activeSelectedRoute.wrappedValue)
        }
        .onAppear {
            biometricAuthManager.updateBiometryType()
            watchSyncCoordinator.refreshSessionState()
        }
    }
    #endif

    private var iOSCompactSettingsLayout: some View {
        NavigationStack(path: activeNavigationPath) {
            settingsListContent(isSplitView: false)
                .navigationTitle("Settings")
                .toolbar {
                    if let onDismiss {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                onDismiss()
                            }
                        }
                    }
                }
                .navigationDestination(for: SettingsRoute.self) { route in
                    destinationView(for: route)
                }
                .onAppear {
                    biometricAuthManager.updateBiometryType()
                    #if os(iOS)
                    watchSyncCoordinator.refreshSessionState()
                    #endif
                }
        }
    }

    private func settingsListContent(isSplitView: Bool, usePadSidebarStyle: Bool = false) -> some View {
        let list = List {
            #if os(iOS)
            if isSplitView && !usePadSidebarStyle {
                Section {
                    Text("Settings")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.primary)
                        .listRowInsets(EdgeInsets(top: 28, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listSectionMargins(.horizontal, 0)
            }
            #endif

            // MARK: - General
            Section("General") {
                settingsLink(
                    route: .notifications,
                    icon: "bell.fill",
                    tint: .red,
                    title: "Notifications",
                    value: notificationsEnabled ? "On" : "Off",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .appearance,
                    icon: "paintbrush.fill",
                    tint: appearance.effectiveAccentColor,
                    title: "Appearance",
                    value: appearance.settingsSummaryLabel,
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .widgets,
                    icon: "rectangle.3.group.fill",
                    tint: .indigo,
                    title: "Widgets",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .security,
                    icon: "lock.shield.fill",
                    tint: .blue,
                    title: "Security",
                    value: biometricLockEnabled ? biometricAuthManager.biometryName : "Off",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .currency,
                    icon: "dollarsign.circle.fill",
                    tint: .green,
                    title: "Currency",
                    value: defaultCurrency,
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .language,
                    icon: "globe",
                    tint: .teal,
                    title: "Language",
                    value: LanguageSettingsView.currentLanguageDisplayName,
                    isSplitView: isSplitView
                )
            }

            // MARK: - Data Management
            Section("Data Management") {
                settingsLink(
                    route: .backupRestore,
                    icon: "arrow.clockwise.icloud.fill",
                    tint: .blue,
                    title: "Backup & Restore",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .categories,
                    icon: "folder.fill",
                    tint: .orange,
                    title: "Categories",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .paymentMethods,
                    icon: "creditcard.fill",
                    tint: .mint,
                    title: "Payment Methods",
                    isSplitView: isSplitView
                )
            }

            // MARK: - AI & Integrations
            Section("AI & Integrations") {
                settingsLink(
                    route: .aiEngine,
                    icon: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill",
                    tint: .purple,
                    title: "AI Engine",
                    value: advisorService.isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .emailScanner,
                    icon: "envelope.badge.shield.half.filled.fill",
                    tint: .blue,
                    title: "AI Email Scanner",
                    value: emailAccountStore.accounts.isEmpty ? "Off" : "\(emailAccountStore.enabledAccounts.count) Active",
                    isSplitView: isSplitView
                )

                settingsLink(
                    route: .integrations,
                    icon: "siri",
                    tint: .pink,
                    title: "Siri & Shortcuts",
                    isSplitView: isSplitView
                )

                #if os(iOS)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    settingsLink(
                        route: .appleWatch,
                        icon: "applewatch",
                        tint: .cyan,
                        title: "Apple Watch",
                        value: watchSyncCoordinator.settingsRowValue,
                        isSplitView: isSplitView
                    )
                }
                #endif
            }

            // MARK: - Support & Info
            Section("Support & Info") {
                settingsLink(
                    route: .about,
                    icon: "info.circle.fill",
                    tint: .gray,
                    title: "About Payables",
                    isSplitView: isSplitView
                )
            }
        }

        return Group {
            #if os(iOS)
            if usePadSidebarStyle {
                list
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
            } else {
                list
                    .nativeGroupedListStyle()
            }
            #else
            list
                .nativeGroupedListStyle()
            #endif
        }
    }

    @ViewBuilder
    private func settingsLink(
        route: SettingsRoute,
        icon: String,
        tint: Color,
        title: String,
        value: String? = nil,
        isSplitView: Bool
    ) -> some View {
        let isSelected = isSplitView && activeSelectedRoute.wrappedValue == route

        if isSplitView {
            Button {
                activeSelectedRoute.wrappedValue = route
            } label: {
                HStack(spacing: 8) {
                    SettingsMenuRow(
                        icon: icon,
                        tint: tint,
                        title: title,
                        value: value
                    )

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .appRowDensity()
            .nativeAdaptiveRowBackground(
                highlight: isSelected ? appearance.effectiveAccentColor.opacity(0.16) : nil
            )
        } else {
            NavigationLink(value: route) {
                SettingsMenuRow(
                    icon: icon,
                    tint: tint,
                    title: title,
                    value: value
                )
            }
            .appRowDensity()
            .nativeAdaptiveRowBackground()
        }
    }
}

// MARK: - Reusable Settings Row

private struct SettingsMenuRow: View {
    let icon: String
    let tint: Color
    let title: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: icon, tint: tint)

            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            if let value {
                Text(value)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
