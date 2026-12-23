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
                LabeledContent("Current Language", value: Self.currentLanguageDisplayName)
                LabeledContent("Region Format", value: Locale.current.region?.identifier ?? "System")
            } header: {
                Text("App Language")
            } footer: {
                Text("Payables follows your Apple device language and region settings for dates, numbers, and currency formatting.")
            }
            .nativeAdaptiveRowBackground()

            Section {
                Button {
                    openLanguageSettings()
                } label: {
                    #if os(iOS)
                    Label("Open Settings", systemImage: "arrow.up.forward.app")
                    #else
                    Label("Open System Language Settings", systemImage: "arrow.up.forward.app")
                    #endif
                }
            } footer: {
                #if os(iOS)
                Text("Payables currently supports English only, so no per-app Language option appears in Settings. To change your device language or region format, go to Settings → General → Language & Region.")
                #else
                Text("You can configure per-app languages in System Settings → General → Language & Region.")
                #endif
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedFormStyle()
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
