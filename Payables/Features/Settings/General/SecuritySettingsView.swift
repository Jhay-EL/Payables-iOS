//
//  SecuritySettingsView.swift
//  Payables
//
//  Dedicated Security & Privacy settings page.
//

import SwiftUI

struct SecuritySettingsView: View {
    @State private var biometricAuthManager = BiometricAuthManager.shared
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage("autoLockTimeoutSeconds") private var autoLockTimeoutSeconds = 0
    @State private var isVerifyingLock = false

    private var lockToggleBinding: Binding<Bool> {
        Binding(
            get: { biometricLockEnabled },
            set: { newValue in
                if newValue {
                    // Verify authentication BEFORE enabling app lock so tapping Cancel
                    // leaves the lock disabled instead of locking the user out.
                    guard !isVerifyingLock else { return }
                    isVerifyingLock = true
                    Task {
                        let success = await biometricAuthManager.authenticate(
                            reason: "Verify your identity to enable app lock for Payables."
                        )
                        isVerifyingLock = false
                        if success {
                            biometricLockEnabled = true
                        }
                    }
                } else {
                    biometricLockEnabled = false
                }
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: lockToggleBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Require \(biometricAuthManager.biometryName)")
                        Text(isVerifyingLock ? "Verifying identity..." : "Authenticate to open Payables")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(isVerifyingLock)
            } header: {
                Text("App Lock")
            } footer: {
                #if os(macOS)
                if biometricAuthManager.biometryName == "Mac Password" {
                    Text("Protect your subscriptions, bills, and financial commitments using your Mac login password.")
                } else {
                    Text("Protect your subscriptions, bills, and financial commitments using \(biometricAuthManager.biometryName) or your Mac login password.")
                }
                #else
                Text("Protect your subscriptions, bills, and financial commitments using \(biometricAuthManager.biometryName) or your device passcode.")
                #endif
            }
            .nativeAdaptiveRowBackground()

            if biometricLockEnabled {
                Section {
                    Picker("Auto-Lock Timing", selection: $autoLockTimeoutSeconds) {
                        Text("Immediately").tag(0)
                        Text("After 30 seconds").tag(30)
                        Text("After 1 minute").tag(60)
                        Text("After 5 minutes").tag(300)
                    }
                } header: {
                    Text("Auto-Lock")
                } footer: {
                    Text("Controls how soon Payables locks after you leave the app.")
                }
                .nativeAdaptiveRowBackground()
            }

            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "checkmark.shield.fill", tint: .green)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Local-First & Private")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Your data is stored locally in SwiftData and synced privately through your personal iCloud account. Payables has no developer backend servers or tracking.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            } header: {
                Text("Privacy")
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Security")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            biometricAuthManager.updateBiometryType()
        }
        .onChange(of: biometricLockEnabled) { _, _ in
            PayableSpotlightIndexer.shared.scheduleReindexIfEnabled(delayMilliseconds: 100)
        }
    }
}
