//
//  IntegrationsSettingsView.swift
//  Payables
//
//  Dedicated Siri, Shortcuts & App Intents settings page.
//

import SwiftUI

struct IntegrationsSettingsView: View {
    @AppStorage("siriShortcutsEnabled") private var siriShortcutsEnabled = true

    private let samplePhrases = [
        "\"Check my Payables\"",
        "\"Show upcoming bills in Payables\"",
        "\"What subscriptions are due in Payables\""
    ]

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $siriShortcutsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Siri & Spotlight Shortcuts")
                        Text("Allow Siri and Spotlight to open upcoming payables")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("App Intents")
            } footer: {
                Text("Payables registers native App Shortcuts so you can check upcoming bills hands-free with Siri or the Apple Shortcuts app.")
            }

            Section("Voice Phrase Examples") {
                ForEach(samplePhrases, id: \.self) { phrase in
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "waveform", tint: .indigo)

                        Text(phrase)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()
                    }
                }
            }

            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "hand.raised.fill", tint: .blue)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("On-Device Integration")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("App Intents run directly on your Apple device through Siri and Shortcuts without exposing your full database to external servers.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            } header: {
                Text("Privacy")
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Siri & Shortcuts")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
