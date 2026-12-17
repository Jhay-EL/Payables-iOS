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

    private var notificationsSubtitle: String {
        guard notificationsEnabled else { return "Reminders off" }
        switch reminderDaysBefore {
        case 0: return "On due date"
        case 1: return "1 day before due date"
        case 7: return "1 week before due date"
        default: return "\(reminderDaysBefore) days before due date"
        }
    }

    private var securitySubtitle: String {
        biometricLockEnabled ? "\(biometricAuthManager.biometryName) lock enabled" : "App lock off"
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
                            subtitle: notificationsSubtitle
                        )
                    }

                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "paintbrush.fill",
                            tint: .purple,
                            title: "Appearance",
                            subtitle: selectedTheme.displayName
                        )
                    }

                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "lock.shield.fill",
                            tint: .blue,
                            title: "Security",
                            subtitle: securitySubtitle
                        )
                    }

                    NavigationLink {
                        CurrencySettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "dollarsign.circle.fill",
                            tint: .green,
                            title: "Currency",
                            subtitle: CurrencyOption.displayLabel(for: defaultCurrency)
                        )
                    }

                    NavigationLink {
                        LanguageSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "globe",
                            tint: .teal,
                            title: "Language",
                            subtitle: LanguageSettingsView.currentLanguageDisplayName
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
                            title: "Backup & Export",
                            subtitle: "iCloud sync, JSON & CSV export"
                        )
                    }

                    NavigationLink {
                        RestoreSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "arrow.counterclockwise.circle.fill",
                            tint: .indigo,
                            title: "Restore",
                            subtitle: "Import payables from a JSON backup"
                        )
                    }

                    NavigationLink {
                        CategoryManagerView()
                    } label: {
                        SettingsMenuRow(
                            icon: "folder.fill",
                            tint: .orange,
                            title: "Categories",
                            subtitle: "Organize bills and subscriptions"
                        )
                    }

                    NavigationLink {
                        PaymentMethodManagerView()
                    } label: {
                        SettingsMenuRow(
                            icon: "creditcard.fill",
                            tint: .mint,
                            title: "Payment Methods",
                            subtitle: "Manage cards, banks, and wallets"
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
                            subtitle: advisorService.activeEngineLabel
                        )
                    }

                    NavigationLink {
                        BrandfetchSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "photo.badge.magnifyingglass",
                            tint: .indigo,
                            title: "Brandfetch API",
                            subtitle: BrandfetchKeyStore.isConfigured ? "Custom brand logos enabled" : "Configure API key for brand logos"
                        )
                    }

                    NavigationLink {
                        IntegrationsSettingsView()
                    } label: {
                        SettingsMenuRow(
                            icon: "sparkles",
                            tint: .pink,
                            title: "Siri & Shortcuts",
                            subtitle: "App Intents & voice phrases"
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
                            title: "About Payables",
                            subtitle: "Version info, privacy & erase data"
                        )
                    }
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.inset)
            #endif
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
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(0.16))
                    .frame(width: 36, height: 36)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
