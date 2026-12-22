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
    @AppStorage(BrandGeneratorProvider.storageKey)
    private var brandGeneratorProviderRaw: String = BrandGeneratorProvider.theSVG.rawValue
    @AppStorage(CurrencyExchangeProvider.storageKey)
    private var currencyExchangeProviderRaw: String = CurrencyExchangeProvider.frankfurter.rawValue

    private var activeBrandGeneratorProvider: BrandGeneratorProvider {
        BrandGeneratorProvider(rawValue: brandGeneratorProviderRaw) ?? .theSVG
    }

    private var activeCurrencyExchangeProvider: CurrencyExchangeProvider {
        CurrencyExchangeProvider(rawValue: currencyExchangeProviderRaw) ?? .frankfurter
    }

    private var activeCurrencyExchangeTint: Color {
        switch activeCurrencyExchangeProvider {
        case .frankfurter: return .green
        case .freecurrency: return .teal
        }
    }

    private var isUsingAppleIntelligence: Bool {
        advisorService.activeEngineLabel == "Apple Intelligence"
    }

    private var engineStatusLabel: String {
        isUsingAppleIntelligence ? "Ready" : "Fallback"
    }

    private var engineSubtitle: String? {
        if isUsingAppleIntelligence {
            return nil
        }
        return advisorService.isAppleIntelligenceAvailable
            ? "Paused in Low Power Mode"
            : "Built-in local fallback"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(
                        systemName: isUsingAppleIntelligence ? "apple.intelligence" : "cpu.fill",
                        tint: isUsingAppleIntelligence ? .purple : .blue,
                        useAppAccent: !isUsingAppleIntelligence
                    )

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text(advisorService.activeEngineLabel)
                            .font(.body)
                            .foregroundStyle(.primary)
                        if let subtitle = engineSubtitle {
                            Text(subtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Text(engineStatusLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Engine")
            } footer: {
                Text("Uses on-device Apple Intelligence when supported, with local fallback.")
            }

            Section("Features") {
                NavigationLink {
                    AiAdvisorView(embedInNavigationStack: false)
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "sparkles", tint: .purple)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Savings Advisor")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Spending tips, overlaps & cut simulator")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .nativeAdaptiveRowBackground()

                NavigationLink {
                    EmailScannerSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "envelope.badge.shield.half.filled.fill", tint: .blue)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Email Scanner")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Scan connected inboxes, pasted text, or .eml")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .nativeAdaptiveRowBackground()

                NavigationLink {
                    PriceIncreaseTrackerView(embedInNavigationStack: false)
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "chart.line.uptrend.xyaxis", tint: .orange)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Price Increase Tracker")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Check public news for subscription price hikes")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .nativeAdaptiveRowBackground()
            }

            Section {
                NavigationLink {
                    BrandGeneratorSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: activeBrandGeneratorProvider.iconName,
                            tint: activeBrandGeneratorProvider == .theSVG ? .blue : .indigo
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Brand Logos")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text(activeBrandGeneratorProvider.subtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Text(activeBrandGeneratorProvider.displayName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .nativeAdaptiveRowBackground()

                NavigationLink {
                    CurrencyExchangeSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: activeCurrencyExchangeProvider.iconName,
                            tint: activeCurrencyExchangeTint
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Currency Exchange")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text(activeCurrencyExchangeProvider.subtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Text(activeCurrencyExchangeProvider.displayName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("External APIs")
            } footer: {
                Text("Separate from on-device AI. Used only for logos and exchange rates.")
            }

            Section {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "lock.shield.fill", tint: .green)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("On-Device Processing")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Prompts, emails, and financial records never leave your device.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Privacy")
            }

            Section("Cache") {
                Button(role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: "payables_ai_advisor_cached_report_v1")
                    showingCacheClearedAlert = true
                } label: {
                    Label("Clear Advisor Report", systemImage: "trash")
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("AI Engine")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Cache Cleared", isPresented: $showingCacheClearedAlert) {
            Button("OK") {}
        } message: {
            Text("A fresh report will be generated next time you open Savings Advisor.")
        }
    }
}
