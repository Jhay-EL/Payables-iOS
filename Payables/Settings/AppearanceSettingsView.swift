//
//  AppearanceSettingsView.swift
//  Payables
//
//  Dedicated Appearance settings page (Light, Dark, System theme).
//

import SwiftUI

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light Mode"
        case .dark: return "Dark Mode"
        }
    }

    var subtitle: String {
        switch self {
        case .system: return "Match your device appearance"
        case .light: return "Always use a light appearance"
        case .dark: return "Always use a dark appearance"
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("appThemeMode") private var appThemeModeRaw = AppThemeMode.system.rawValue

    private var selectedTheme: AppThemeMode {
        AppThemeMode(rawValue: appThemeModeRaw) ?? .system
    }

    var body: some View {
        Form {
            Section {
                ForEach(AppThemeMode.allCases) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            appThemeModeRaw = mode.rawValue
                        }
                    } label: {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(
                                systemName: mode.systemImage,
                                tint: selectedTheme == mode ? .accentColor : .gray
                            )

                            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                Text(mode.displayName)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(mode.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .nativeSeparatorAlignedToText()

                            Spacer()

                            if selectedTheme == mode {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Theme")
            } footer: {
                Text("Choose how Payables looks across iOS, iPadOS, and macOS.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
