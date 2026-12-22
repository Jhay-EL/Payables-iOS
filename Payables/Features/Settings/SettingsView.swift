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
    case about

    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(\.appAppearance) private var appearance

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
    @State private var internalNavigationPath = NavigationPath()

    private var activeNavigationPath: Binding<NavigationPath> {
        externalNavigationPath ?? $internalNavigationPath
    }

    #if os(macOS)
    @State private var selectedSettingsPane: SettingsRoute = .notifications
    #endif

    var body: some View {
        #if os(macOS)
        macOSSettingsLayout
            .onAppear {
                biometricAuthManager.updateBiometryType()
                #if os(iOS)
                watchSyncCoordinator.refreshSessionState()
                #endif
            }
        #else
        iOSSettingsLayout
        #endif
    }

    #if os(macOS)
    private var macOSSettingsLayout: some View {
        HStack(spacing: 0) {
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
            .scrollContentBackground(.hidden)
            .frame(width: 256)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.45))

            Divider()

            NavigationStack {
                macOSSettingsDetailPane
                    .id(selectedSettingsPane)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppCanvasBackdropView())
        .navigationTitle("Settings")
    }

    private func macSettingsRow(
        _ pane: SettingsRoute,
        icon: String,
        tint: Color,
        title: String,
        value: String? = nil
    ) -> some View {
        HStack(spacing: 10) {
            NativeIconBadge(
                systemName: icon,
                tint: tint,
                size: 24,
                cornerRadius: 6,
                symbolSize: 12
            )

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
        case .about:
            AboutSettingsView()
        }
    }

    private var iOSSettingsLayout: some View {
        NavigationStack(path: activeNavigationPath) {
            List {
                // MARK: - General
                Section("General") {
                    settingsLink(
                        route: .notifications,
                        icon: "bell.fill",
                        tint: .red,
                        title: "Notifications",
                        value: notificationsEnabled ? "On" : "Off"
                    )

                    settingsLink(
                        route: .appearance,
                        icon: "paintbrush.fill",
                        tint: appearance.effectiveAccentColor,
                        title: "Appearance",
                        value: appearance.settingsSummaryLabel
                    )

                    settingsLink(
                        route: .widgets,
                        icon: "rectangle.3.group.fill",
                        tint: .indigo,
                        title: "Widgets"
                    )

                    settingsLink(
                        route: .security,
                        icon: "lock.shield.fill",
                        tint: .blue,
                        title: "Security",
                        value: biometricLockEnabled ? biometricAuthManager.biometryName : "Off"
                    )

                    settingsLink(
                        route: .currency,
                        icon: "dollarsign.circle.fill",
                        tint: .green,
                        title: "Currency",
                        value: defaultCurrency
                    )

                    settingsLink(
                        route: .language,
                        icon: "globe",
                        tint: .teal,
                        title: "Language",
                        value: LanguageSettingsView.currentLanguageDisplayName
                    )
                }
                .nativeAdaptiveRowBackground()

                // MARK: - Data Management
                Section("Data Management") {
                    settingsLink(
                        route: .backupRestore,
                        icon: "arrow.clockwise.icloud.fill",
                        tint: .blue,
                        title: "Backup & Restore"
                    )

                    settingsLink(
                        route: .categories,
                        icon: "folder.fill",
                        tint: .orange,
                        title: "Categories"
                    )

                    settingsLink(
                        route: .paymentMethods,
                        icon: "creditcard.fill",
                        tint: .mint,
                        title: "Payment Methods"
                    )
                }
                .nativeAdaptiveRowBackground()

                // MARK: - AI & Integrations
                Section("AI & Integrations") {
                    settingsLink(
                        route: .aiEngine,
                        icon: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill",
                        tint: .purple,
                        title: "AI Engine",
                        value: advisorService.isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device"
                    )

                    settingsLink(
                        route: .emailScanner,
                        icon: "envelope.badge.shield.half.filled.fill",
                        tint: .blue,
                        title: "AI Email Scanner",
                        value: emailAccountStore.accounts.isEmpty ? "Off" : "\(emailAccountStore.enabledAccounts.count) Active"
                    )

                    settingsLink(
                        route: .integrations,
                        icon: "siri",
                        tint: .pink,
                        title: "Siri & Shortcuts"
                    )

                    #if os(iOS)
                    if watchSyncCoordinator.isPaired {
                        Button {
                            watchSyncCoordinator.syncNow(force: true)
                        } label: {
                            SettingsMenuRow(
                                icon: "applewatch",
                                tint: .cyan,
                                title: "Apple Watch",
                                value: watchSyncCoordinator.statusSummary
                            )
                        }
                        .tint(.primary)
                        .appRowDensity()
                    }
                    #endif
                }
                .nativeAdaptiveRowBackground()

                // MARK: - Support & Info
                Section("Support & Info") {
                    settingsLink(
                        route: .about,
                        icon: "info.circle.fill",
                        tint: .gray,
                        title: "About Payables"
                    )
                }
                .nativeAdaptiveRowBackground()
            }
            .nativeGroupedListStyle()
            .navigationTitle("Settings")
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

    private func settingsLink(
        route: SettingsRoute,
        icon: String,
        tint: Color,
        title: String,
        value: String? = nil
    ) -> some View {
        NavigationLink(value: route) {
            SettingsMenuRow(
                icon: icon,
                tint: tint,
                title: title,
                value: value
            )
        }
        .appRowDensity()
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

            if let value {
                Spacer(minLength: 8)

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
