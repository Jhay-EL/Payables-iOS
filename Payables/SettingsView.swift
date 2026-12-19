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

struct SettingsView: View {
    @Environment(\.appAppearance) private var appearance

    @State private var notificationManager = NotificationManager.shared
    @State private var biometricAuthManager = BiometricAuthManager.shared
    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var emailAccountStore = EmailAccountStore.shared

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false

    #if os(macOS)
    @State private var selectedSettingsPane: SettingsPane = .notifications

    private enum SettingsPane: String, Hashable, Identifiable {
        case notifications
        case appearance
        case widgets
        case security
        case currency
        case language
        case backup
        case restore
        case categories
        case paymentMethods
        case aiEngine
        case emailScanner
        case brandfetch
        case integrations
        case about

        var id: String { rawValue }
    }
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
                    macSettingsRow(.backup, icon: "icloud.and.arrow.up.fill", tint: .blue, title: "Backup & Export")
                    macSettingsRow(.restore, icon: "arrow.counterclockwise.circle.fill", tint: .indigo, title: "Restore")
                    macSettingsRow(.categories, icon: "folder.fill", tint: .orange, title: "Categories")
                    macSettingsRow(.paymentMethods, icon: "creditcard.fill", tint: .mint, title: "Payment Methods")
                }

                Section("AI & Integrations") {
                    macSettingsRow(.aiEngine, icon: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill", tint: .purple, title: "AI Engine", value: advisorService.isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device")
                    macSettingsRow(.emailScanner, icon: "envelope.badge.shield.half.filled.fill", tint: .blue, title: "AI Email Scanner", value: emailAccountStore.accounts.isEmpty ? "Off" : "\(emailAccountStore.enabledAccounts.count) Active")
                    macSettingsRow(.brandfetch, icon: "photo.badge.magnifyingglass", tint: .indigo, title: "Brandfetch API", value: BrandfetchKeyStore.isConfigured ? "Active" : "Off")
                    macSettingsRow(.integrations, icon: "sparkles", tint: .pink, title: "Siri & Shortcuts")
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
        _ pane: SettingsPane,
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
        switch selectedSettingsPane {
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
        case .backup:
            BackupSettingsView()
        case .restore:
            RestoreSettingsView()
        case .categories:
            CategoryManagerView()
        case .paymentMethods:
            PaymentMethodManagerView()
        case .aiEngine:
            AiEngineSettingsView()
        case .emailScanner:
            EmailScannerSettingsView()
        case .brandfetch:
            BrandfetchSettingsView()
        case .integrations:
            IntegrationsSettingsView()
        case .about:
            AboutSettingsView()
        }
    }
    #endif

    private var iOSSettingsLayout: some View {
        NavigationStack {
            List {
                // MARK: - General
                Section("General") {
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "bell.fill",
                            tint: .red,
                            title: "Notifications",
                            value: notificationsEnabled ? "On" : "Off"
                        )
                    }

                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "paintbrush.fill",
                            tint: appearance.effectiveAccentColor,
                            title: "Appearance",
                            value: appearance.settingsSummaryLabel
                        )
                    }

                    NavigationLink {
                        WidgetSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "rectangle.3.group.fill",
                            tint: .indigo,
                            title: "Widgets"
                        )
                    }

                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "lock.shield.fill",
                            tint: .blue,
                            title: "Security",
                            value: biometricLockEnabled ? biometricAuthManager.biometryName : "Off"
                        )
                    }

                    NavigationLink {
                        CurrencySettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "dollarsign.circle.fill",
                            tint: .green,
                            title: "Currency",
                            value: defaultCurrency
                        )
                    }

                    NavigationLink {
                        LanguageSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "globe",
                            tint: .teal,
                            title: "Language",
                            value: LanguageSettingsView.currentLanguageDisplayName
                        )
                    }
                }
                .nativeAdaptiveRowBackground()

                // MARK: - Data Management
                Section("Data Management") {
                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "icloud.and.arrow.up.fill",
                            tint: .blue,
                            title: "Backup & Export"
                        )
                    }

                    NavigationLink {
                        RestoreSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "arrow.counterclockwise.circle.fill",
                            tint: .indigo,
                            title: "Restore"
                        )
                    }

                    NavigationLink {
                        CategoryManagerView()
                    } label: {
                        SettingsMenuRow(
                            icon: "folder.fill",
                            tint: .orange,
                            title: "Categories"
                        )
                    }

                    NavigationLink {
                        PaymentMethodManagerView()
                    } label: {
                        SettingsMenuRow(
                            icon: "creditcard.fill",
                            tint: .mint,
                            title: "Payment Methods"
                        )
                    }
                }
                .nativeAdaptiveRowBackground()

                // MARK: - AI & Integrations
                Section("AI & Integrations") {
                    NavigationLink {
                        AiEngineSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill",
                            tint: .purple,
                            title: "AI Engine",
                            value: advisorService.isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device"
                        )
                    }

                    NavigationLink {
                        EmailScannerSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "envelope.badge.shield.half.filled.fill",
                            tint: .blue,
                            title: "AI Email Scanner",
                            value: emailAccountStore.accounts.isEmpty ? "Off" : "\(emailAccountStore.enabledAccounts.count) Active"
                        )
                    }

                    NavigationLink {
                        BrandfetchSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "photo.badge.magnifyingglass",
                            tint: .indigo,
                            title: "Brandfetch API",
                            value: BrandfetchKeyStore.isConfigured ? "Active" : "Off"
                        )
                    }

                    NavigationLink {
                        IntegrationsSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "sparkles",
                            tint: .pink,
                            title: "Siri & Shortcuts"
                        )
                    }
                }
                .nativeAdaptiveRowBackground()

                // MARK: - Support & Info
                Section("Support & Info") {
                    NavigationLink {
                        AboutSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "info.circle.fill",
                            tint: .gray,
                            title: "About Payables"
                        )
                    }
                }
                .nativeAdaptiveRowBackground()
            }
            .nativeGroupedListStyle()
            .navigationTitle("Settings")
            .onAppear {
                biometricAuthManager.updateBiometryType()
            }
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
                .nativeSeparatorAlignedToText()

            if let value {
                Spacer(minLength: 8)

                Text(value)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .appRowDensity()
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
