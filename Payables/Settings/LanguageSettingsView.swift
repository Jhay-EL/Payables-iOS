//
//  LanguageSettingsView.swift
//  Payables
//
//  Dedicated Language settings page.
//

import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct LanguageSettingsView: View {
    static var currentLanguageDisplayName: String {
        let locale = Locale.current
        if let code = locale.language.languageCode?.identifier,
           let name = locale.localizedString(forLanguageCode: code) {
            return name.localizedCapitalized
        }
        return "System Default"
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Current Language")
                    Spacer()
                    Text(Self.currentLanguageDisplayName)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Region Format")
                    Spacer()
                    Text(Locale.current.region?.identifier ?? "System")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("App Language")
            } footer: {
                Text("Payables follows your Apple device language and region settings for dates, numbers, and currency formatting.")
            }

            Section {
                Button {
                    openLanguageSettings()
                } label: {
                    Label("Open System Language Settings", systemImage: "arrow.up.forward.app")
                }
            } footer: {
                #if os(iOS)
                Text("You can choose a preferred language specifically for Payables in the iOS Settings app.")
                #else
                Text("You can configure per-app languages in System Settings → General → Language & Region.")
                #endif
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Language")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func openLanguageSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
