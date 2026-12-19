//
//  AiEngineSettingsView.swift
//  Payables
//
//  Dedicated AI Engine settings page for Apple Intelligence & on-device analysis.
//

import SwiftUI

struct AiEngineSettingsView: View {
    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var showingCacheClearedAlert = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(
                        systemName: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill",
                        tint: advisorService.isAppleIntelligenceAvailable ? .purple : .blue,
                        useAppAccent: !advisorService.isAppleIntelligenceAvailable
                    )

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text(advisorService.activeEngineLabel)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(advisorService.isAppleIntelligenceAvailable
                             ? "On-device FoundationModels ready offline"
                             : "Deterministic on-device analyzer active")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            } header: {
                Text("Active Inference Engine")
            } footer: {
                Text("Payables runs AI analysis and summaries 100% on-device using Apple Intelligence when supported, with an automatic deterministic on-device fallback so your financial records are never sent to cloud AI or developer servers.")
            }

            Section("Powered Features") {
                NavigationLink {
                    AiAdvisorView(embedInNavigationStack: false)
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "sparkles", tint: .purple)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("AI Savings Advisor")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Analyze spending, spot overlaps & simulate cuts")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }

                NavigationLink {
                    EmailScannerSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "envelope.badge.shield.half.filled.fill", tint: .blue)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("AI Email Scanner")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Scan iCloud Mail, Gmail (IMAP), custom IMAP, or .eml 100% on-device")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }

                NavigationLink {
                    PriceIncreaseTrackerView(embedInNavigationStack: false)
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "chart.line.uptrend.xyaxis", tint: .orange)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Price Increase Tracker")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Scan public news & verify subscription hikes")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
            }

            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "lock.shield.fill", tint: .green)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("100% On-Device & Private")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("All AI Advisor summaries, Q&A, and AI Email Scanner extraction run locally on your device via Apple Intelligence. No emails, prompts, notes, or financial records are sent to any developer server.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            } header: {
                Text("Privacy Disclosure")
            }

            Section("Cache") {
                Button(role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: "payables_ai_advisor_cached_report_v1")
                    showingCacheClearedAlert = true
                } label: {
                    Label("Clear Cached AI Report", systemImage: "trash")
                }
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("AI Engine")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("AI Cache Cleared", isPresented: $showingCacheClearedAlert) {
            Button("OK") {}
        } message: {
            Text("The cached AI Savings Advisor report has been cleared. A fresh report will be generated the next time you open AI Advisor.")
        }
    }
}
