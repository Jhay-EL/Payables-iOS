//
//  AppleWatchPairOnboardingView.swift
//  Payables
//
//  Apple-native onboarding gate displayed in Apple Watch Settings when no
//  Apple Watch is currently paired with this iPhone.
//

#if os(iOS)
import SwiftUI
import UIKit

struct AppleWatchPairOnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    let isChecking: Bool
    let onOpenWatchApp: () -> Void
    let onRecheck: () -> Void

    private struct FeatureHighlight: Identifiable {
        let id: String
        let icon: String
        let tint: Color
        let title: String
        let subtitle: String
    }

    private let highlights: [FeatureHighlight] = [
        FeatureHighlight(
            id: "actions",
            icon: "checkmark.circle.fill",
            tint: .green,
            title: "Quick Actions",
            subtitle: "Mark bills paid right from your wrist"
        ),
        FeatureHighlight(
            id: "stack",
            icon: "rectangle.stack.fill",
            tint: .indigo,
            title: "Smart Stack & Complications",
            subtitle: "Surface overdue and due-today bills automatically"
        ),
        FeatureHighlight(
            id: "privacy",
            icon: "lock.shield.fill",
            tint: .blue,
            title: "Wrist Privacy",
            subtitle: "Mask amounts on your watch face anytime"
        )
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                pairingWatchHero
                    .padding(.top, 12)

                VStack(spacing: 8) {
                    Text("Pair Your Apple Watch")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)

                    Text("Connect an Apple Watch in the Watch app to track upcoming bills, mark payments paid, and customize Smart Stack complications.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)

                // Compact feature highlights card adapting to Standard / Translucent / Liquid Glass
                VStack(spacing: 0) {
                    ForEach(Array(highlights.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(
                                systemName: item.icon,
                                tint: item.tint,
                                size: 32,
                                cornerRadius: 8,
                                symbolSize: 15
                            )

                            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(item.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)

                        if index < highlights.count - 1 {
                            Divider()
                                .padding(.leading, 60)
                        }
                    }
                }
                .nativeSurfaceCard(cornerRadius: 20)

                // Primary + Secondary Actions
                VStack(spacing: 12) {
                    Button(action: onOpenWatchApp) {
                        HStack(spacing: 8) {
                            Image(systemName: "applewatch")
                                .font(.body.weight(.semibold))
                            Text("Open Watch App")
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(appearance.effectiveAccentColor.contrastingForegroundColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(appearance.effectiveAccentColor, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(action: onRecheck) {
                        HStack(spacing: 6) {
                            if isChecking {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.footnote.weight(.semibold))
                            }
                            Text(isChecking ? "Checking…" : "Check Again")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isChecking)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .appCanvasBackground()
    }

    // MARK: - Canonical 46mm Pairing Watch Silhouette

    private var pairingWatchHero: some View {
        let accent = appearance.effectiveAccentColor

        return AppleWatchHardwareShell(scale: 0.72) {
            ZStack {
                Color.black

                // Subtle watchOS pairing ambient halo
                RadialGradient(
                    colors: [
                        accent.opacity(0.38),
                        accent.opacity(0.10),
                        .clear
                    ],
                    center: .center,
                    startRadius: 8,
                    endRadius: 92
                )

                VStack(spacing: 12) {
                    // Iconic concentric pairing rings
                    ZStack {
                        Circle()
                            .strokeBorder(accent.opacity(0.24), lineWidth: 2.5)
                            .frame(width: 96, height: 96)

                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    colors: [accent, accent.opacity(0.2), accent],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [3, 6])
                            )
                            .frame(width: 78, height: 78)

                        Circle()
                            .fill(accent)
                            .frame(width: 52, height: 52)
                            .overlay(
                                Image(systemName: "applewatch.radiowaves.left.and.right")
                                    .font(.system(size: 23, weight: .semibold))
                                    .foregroundStyle(accent.contrastingForegroundColor)
                            )
                    }

                    VStack(spacing: 3) {
                        Text("Payables")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Ready to Pair")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color(white: 0.58))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Unpaired - Dark") {
    NavigationStack {
        AppleWatchPairOnboardingView(
            isChecking: false,
            onOpenWatchApp: {},
            onRecheck: {}
        )
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.dark)
}

#Preview("Unpaired - Light") {
    NavigationStack {
        AppleWatchPairOnboardingView(
            isChecking: false,
            onOpenWatchApp: {},
            onRecheck: {}
        )
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.light)
}
#endif
