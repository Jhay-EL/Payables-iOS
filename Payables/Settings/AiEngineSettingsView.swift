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
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(advisorService.isAppleIntelligenceAvailable ? Color.purple.opacity(0.16) : Color.accentColor.opacity(0.16))
                            .frame(width: 40, height: 40)
                        Image(systemName: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu.fill")
                            .font(.title3)
                            .foregroundStyle(advisorService.isAppleIntelligenceAvailable ? .purple : Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(advisorService.activeEngineLabel)
                            .font(.headline)
                        Text(advisorService.isAppleIntelligenceAvailable
                             ? "On-device FoundationModels ready offline"
                             : "Deterministic on-device analyzer active")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Active Inference Engine")
            } footer: {
                Text("Payables runs AI analysis 100% on-device using Apple Intelligence when supported, with an automatic deterministic on-device fallback so no subscription data ever leaves your device.")
            }

            Section("Powered Features") {
                NavigationLink {
                    AiAdvisorView(embedInNavigationStack: false)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AI Savings Advisor")
                            Text("Analyze spending, spot overlaps & simulate cuts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.purple)
                    }
                }

                NavigationLink {
                    PriceIncreaseTrackerView(embedInNavigationStack: false)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Price Increase Tracker")
                            Text("Scan public news & verify subscription hikes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.title3)
                        .foregroundStyle(.green)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("100% On-Device & Private")
                            .font(.subheadline.weight(.semibold))
                        Text("All AI Advisor summaries and Q&A run locally on your device. No prompts, notes, or financial records are sent to any developer server.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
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
        .formStyle(.grouped)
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
