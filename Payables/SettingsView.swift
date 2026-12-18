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
    @State private var notificationManager = NotificationManager.shared
    @State private var biometricAuthManager = BiometricAuthManager.shared
    @State private var advisorService = AiSavingsAdvisorService.shared

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage("appThemeMode") private var appThemeModeRaw = AppThemeMode.system.rawValue

    private var selectedTheme: AppThemeMode {
        AppThemeMode(rawValue: appThemeModeRaw) ?? .system
    }

    var body: some View {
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
                            tint: .purple,
                            title: "Appearance",
                            value: selectedTheme.displayName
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
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
