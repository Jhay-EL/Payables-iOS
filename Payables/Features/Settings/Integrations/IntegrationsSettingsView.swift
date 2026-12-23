//
//  IntegrationsSettingsView.swift
//  Payables
//
//  Dedicated Siri, Shortcuts & Spotlight App Intents settings page.
//

import AppIntents
import SwiftUI

struct IntegrationsSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    @AppStorage(PayablesIntentDataStore.siriShortcutsEnabledKey)
    private var siriShortcutsEnabled = true

    @AppStorage(PayablesIntentDataStore.biometricLockEnabledKey)
    private var biometricLockEnabled = false

    private struct VoiceCommandExample: Identifiable {
        var id: String { phrase }
        let title: String
        let phrase: String
        let icon: String
        let tint: Color
    }

    private let voiceExamples: [VoiceCommandExample] = [
        VoiceCommandExample(
            title: "Upcoming Bills",
            phrase: "“Check my Payables”",
            icon: "calendar.badge.clock",
            tint: .indigo
        ),
        VoiceCommandExample(
            title: "Filter by Timeframe",
            phrase: "“Show This Month bills in Payables”",
            icon: "calendar",
            tint: .blue
        ),
        VoiceCommandExample(
            title: "Spending Summary",
            phrase: "“How much do I spend in Payables”",
            icon: "chart.pie.fill",
            tint: .purple
        ),
        VoiceCommandExample(
            title: "Specific Subscription",
            phrase: "“When is Netflix due in Payables”",
            icon: "magnifyingglass",
            tint: .teal
        ),
        VoiceCommandExample(
            title: "Mark as Paid",
            phrase: "“Mark Netflix as paid in Payables”",
            icon: "checkmark.circle.fill",
            tint: .green
        ),
        VoiceCommandExample(
            title: "Add a Subscription",
            phrase: "“Add a subscription in Payables”",
            icon: "plus.circle.fill",
            tint: .orange
        )
    ]

    var body: some View {
        Form {
            // 1. Header & Master Toggle
            Section {
                NativeSectionHeroCard(
                    iconName: "siri",
                    tint: .pink,
                    title: "Siri, Shortcuts & Spotlight",
                    description: "Check upcoming bills, ask about spending, or mark payments done hands-free—without opening Payables."
                )

                Toggle(isOn: $siriShortcutsEnabled) {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: "sparkles",
                            tint: siriShortcutsEnabled ? appearance.effectiveAccentColor : .gray
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Enable App Shortcuts")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text(siriShortcutsEnabled ? "Live in Siri, Shortcuts & Spotlight" : "Off — Spotlight index cleared")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .onChange(of: siriShortcutsEnabled) { _, _ in
                    Task {
                        await PayableSpotlightIndexer.shared.reindexNow(force: true)
                    }
                    PayablesShortcutsProvider.updateAppShortcutParameters()
                }
            }
            .nativeAdaptiveRowBackground()

            // 2. Unified Apple Shortcuts & Siri Showcase Card (iOS)
            #if os(iOS)
            if siriShortcutsEnabled {
                Section {
                    shortcutsShowcaseCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    Text("Open Payables in the Apple Shortcuts app to customize voice phrases or build automations.")
                }
            }
            #endif

            // 3. Voice Phrase Examples
            Section {
                ForEach(voiceExamples) { example in
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: example.icon, tint: example.tint)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text(example.title)
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text(example.phrase)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
            } header: {
                Text("Try Saying")
            } footer: {
                Text("You can also search any active payable by name directly from Spotlight.")
            }
            .nativeAdaptiveRowBackground()

            // 4. Privacy & Lock Screen Protection
            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "lock.shield.fill", tint: .blue)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("On-Device & Lock-Screen Protected")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(
                            biometricLockEnabled
                                ? "App Intents run privately on-device and require unlock. Because App Lock is on, amounts are hidden from Spotlight previews and opening a result requires authentication."
                                : "App Intents run privately on-device and require unlock before reading financial totals. Marking bills paid or adding bills always requires local authentication."
                        )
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
        .navigationTitle("Siri & Shortcuts")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    // MARK: - Unified Apple Shortcuts Showcase Card

    #if os(iOS)
    private var shortcutsShowcaseCard: some View {
        let isDark = colorScheme == .dark
        let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            // Header: Shortcuts identity + live count pill
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.pink, Color.purple, Color.indigo],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                        .shadow(color: Color.purple.opacity(isDark ? 0.35 : 0.22), radius: 8, y: 3)

                    Image(systemName: "siri")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Shortcuts")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("5 voice shortcuts · 6 automation actions")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 6)

                Text("Active")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.green, in: Capsule())
            }

            // Frosted Siri voice prompt preview strip
            HStack(spacing: 10) {
                Image(systemName: "siri")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.pink, .purple, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("Say ")
                    .foregroundStyle(.secondary)
                + Text("“Check my Payables”")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isDark ? 0.08 : 0.06), lineWidth: 0.75)
            )

            // Native Apple ShortcutsLink pill framed cleanly on its own line
            HStack {
                Spacer(minLength: 0)
                ShortcutsLink()
                    .shortcutsLinkStyle(isDark ? .dark : .light)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background {
            cardShape
                .fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                .overlay(
                    cardShape.fill(
                        LinearGradient(
                            colors: [
                                Color.pink.opacity(isDark ? 0.14 : 0.08),
                                Color.indigo.opacity(isDark ? 0.16 : 0.08),
                                Color.blue.opacity(isDark ? 0.10 : 0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
        }
        .overlay(
            cardShape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.16 : 0.65),
                            Color.indigo.opacity(isDark ? 0.14 : 0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .clipShape(cardShape)
    }
    #endif
}
