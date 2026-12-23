//
//  AppleWatchPreviewView.swift
//  Payables
//
//  Dimensionally accurate Apple Watch Series 10 / 11 / 12 (46mm) hardware
//  bezel and live OLED screen preview for AppleWatchSettingsView.
//
//  Canonical 1:1 watchOS 46mm geometry (326 ppi, @2x):
//    • Active OLED screen:  208 × 248 pt  (416 × 496 px, R = 44 pt)
//    • Front crystal glass: 230 × 272 pt  (11 pt H / 12 pt V black bezel, R = 55.5 pt)
//    • Metallic case shell: 242 × 287 pt  (39 × 46 mm ratio ≈ 0.843, R = 62 pt)
//    • Concentric continuous squircle corners across all three layers.
//

#if os(iOS)
import Foundation
import SwiftUI
import UIKit

// MARK: - Canonical 46mm Apple Watch Geometry

enum AppleWatchHardwareMetrics {
    // Active OLED Display (exact 46mm watchOS logical resolution: 416 × 496 px @2x)
    static let screenWidth: CGFloat = 208
    static let screenHeight: CGFloat = 248
    static let screenCornerRadius: CGFloat = 44

    // Black Front Crystal Glass Bezel (concentric around OLED)
    static let bezelHorizontal: CGFloat = 11
    static let bezelVertical: CGFloat = 12
    static let glassWidth: CGFloat = screenWidth + bezelHorizontal * 2      // 230
    static let glassHeight: CGFloat = screenHeight + bezelVertical * 2      // 272
    static let glassCornerRadius: CGFloat = 55.5

    // Outer Metallic Chassis Rim (concentric around crystal, matches 39mm × 46mm case ratio)
    static let rimHorizontal: CGFloat = 6
    static let rimVertical: CGFloat = 7.5
    static let caseWidth: CGFloat = glassWidth + rimHorizontal * 2          // 242
    static let caseHeight: CGFloat = glassHeight + rimVertical * 2          // 287
    static let caseCornerRadius: CGFloat = 62

    // Right-Edge Hardware Controls (positioned strictly along straight right edge)
    static let crownWidth: CGFloat = 10.5
    static let crownHeight: CGFloat = 48
    static let crownOffsetY: CGFloat = -46

    static let sideButtonWidth: CGFloat = 3.2
    static let sideButtonHeight: CGFloat = 56
    static let sideButtonOffsetY: CGFloat = 38

    // Top & Bottom Band Lug Stubs
    static let bandWidth: CGFloat = 134
    static let bandHeight: CGFloat = 15

    // Total canonical footprint
    static let totalWidth: CGFloat = caseWidth + crownWidth * 2             // optically centered
    static let totalHeight: CGFloat = caseHeight + bandHeight * 2           // 317
}

// MARK: - Preview Mode

enum WatchPreviewMode: String, CaseIterable, Identifiable {
    case app = "Watch App"
    case complication = "Smart Stack"

    var id: String { rawValue }
}

// MARK: - Reusable Canonical 46mm Hardware Shell

struct AppleWatchHardwareShell<ScreenContent: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    var scale: CGFloat = 0.88
    @ViewBuilder let screenContent: () -> ScreenContent

    var body: some View {
        let M = AppleWatchHardwareMetrics.self

        ZStack {
            // Subtle Top & Bottom Watch Band Lugs (fading softly into backdrop)
            VStack(spacing: 0) {
                bandStub(isTop: true)
                Spacer(minLength: 0)
                bandStub(isTop: false)
            }
            .frame(width: M.caseWidth, height: M.totalHeight)

            // Right-Side Hardware Controls (Digital Crown & Flush Side Button)
            rightSideControls
                .offset(x: M.caseWidth / 2 + M.crownWidth / 2)

            // Metallic Case Chassis + Curved Glass Bezel + 208×248 OLED Screen
            watchCaseAssembly
        }
        .frame(width: M.totalWidth, height: M.totalHeight)
        .scaleEffect(scale)
        .frame(
            width: M.totalWidth * scale,
            height: M.totalHeight * scale
        )
        .frame(maxWidth: .infinity)
    }

    // MARK: - Case & Bezel Assembly

    private var watchCaseAssembly: some View {
        let M = AppleWatchHardwareMetrics.self
        let isDark = colorScheme == .dark

        return ZStack {
            // 1. Anodized Metallic Case Shell (Titanium / Space Black Aluminum)
            RoundedRectangle(cornerRadius: M.caseCornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(white: isDark ? 0.42 : 0.34), location: 0.0),
                            .init(color: Color(white: isDark ? 0.28 : 0.22), location: 0.16),
                            .init(color: Color(white: isDark ? 0.20 : 0.14), location: 0.50),
                            .init(color: Color(white: isDark ? 0.29 : 0.22), location: 0.84),
                            .init(color: Color(white: isDark ? 0.17 : 0.11), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: M.caseCornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(isDark ? 0.42 : 0.48), location: 0.0),
                                    .init(color: Color.white.opacity(isDark ? 0.16 : 0.14), location: 0.32),
                                    .init(color: Color.black.opacity(0.35), location: 0.68),
                                    .init(color: Color.white.opacity(isDark ? 0.22 : 0.18), location: 1.0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.4
                        )
                )
                .shadow(color: .black.opacity(isDark ? 0.55 : 0.26), radius: 16, x: 0, y: 10)
                .shadow(color: .black.opacity(isDark ? 0.35 : 0.14), radius: 4, x: 0, y: 2)

            // 2. Curved Ion-X / Sapphire Crystal Front Glass (True Black Bezel Surround)
            RoundedRectangle(cornerRadius: M.glassCornerRadius, style: .continuous)
                .fill(Color.black)
                .frame(width: M.glassWidth, height: M.glassHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: M.glassCornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.24), location: 0.0),
                                    .init(color: Color.white.opacity(0.05), location: 0.28),
                                    .init(color: Color.white.opacity(0.02), location: 0.72),
                                    .init(color: Color.white.opacity(0.11), location: 1.0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                )

            // 3. Active OLED Display (Exact 208 × 248 pt watchOS 46mm Canvas)
            ZStack {
                Color.black
                screenContent()
            }
            .frame(width: M.screenWidth, height: M.screenHeight)
            .clipShape(RoundedRectangle(cornerRadius: M.screenCornerRadius, style: .continuous))

            // 4. Ultra-subtle curved crystal sheen along top edge
            RoundedRectangle(cornerRadius: M.glassCornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.055), location: 0.0),
                            .init(color: Color.white.opacity(0.015), location: 0.14),
                            .init(color: .clear, location: 0.28)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: M.glassWidth, height: M.glassHeight)
                .allowsHitTesting(false)
        }
        .frame(width: M.caseWidth, height: M.caseHeight)
    }

    // MARK: - Digital Crown & Side Button

    private var rightSideControls: some View {
        let M = AppleWatchHardwareMetrics.self
        let isDark = colorScheme == .dark

        return ZStack(alignment: .leading) {
            ZStack {
                UnevenRoundedRectangle(
                    topLeadingRadius: 1.5,
                    bottomLeadingRadius: 1.5,
                    bottomTrailingRadius: 4.5,
                    topTrailingRadius: 4.5,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(white: isDark ? 0.26 : 0.20), location: 0.0),
                            .init(color: Color(white: isDark ? 0.56 : 0.48), location: 0.22),
                            .init(color: Color(white: isDark ? 0.36 : 0.28), location: 0.55),
                            .init(color: Color(white: isDark ? 0.44 : 0.36), location: 0.80),
                            .init(color: Color(white: isDark ? 0.18 : 0.14), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                VStack(spacing: 4.2) {
                    ForEach(0..<8, id: \.self) { _ in
                        Rectangle()
                            .fill(Color.black.opacity(0.38))
                            .frame(height: 1.0)
                            .overlay(
                                Rectangle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(height: 0.6),
                                alignment: .bottom
                            )
                    }
                }
                .padding(.horizontal, 1.5)
                .padding(.vertical, 5)
            }
            .frame(width: M.crownWidth + 2, height: M.crownHeight)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 1.5,
                    bottomLeadingRadius: 1.5,
                    bottomTrailingRadius: 4.5,
                    topTrailingRadius: 4.5,
                    style: .continuous
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 1.5,
                    bottomLeadingRadius: 1.5,
                    bottomTrailingRadius: 4.5,
                    topTrailingRadius: 4.5,
                    style: .continuous
                )
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
            )
            .shadow(color: .black.opacity(0.28), radius: 2, x: 1, y: 1)
            .offset(x: -2, y: M.crownOffsetY)

            UnevenRoundedRectangle(
                topLeadingRadius: 0.5,
                bottomLeadingRadius: 0.5,
                bottomTrailingRadius: 2.5,
                topTrailingRadius: 2.5,
                style: .continuous
            )
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(white: isDark ? 0.28 : 0.22), location: 0.0),
                        .init(color: Color(white: isDark ? 0.46 : 0.38), location: 0.30),
                        .init(color: Color(white: isDark ? 0.30 : 0.23), location: 0.72),
                        .init(color: Color(white: isDark ? 0.20 : 0.15), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0.5,
                    bottomLeadingRadius: 0.5,
                    bottomTrailingRadius: 2.5,
                    topTrailingRadius: 2.5,
                    style: .continuous
                )
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
            )
            .frame(width: M.sideButtonWidth + 1.5, height: M.sideButtonHeight)
            .offset(x: -1.5, y: M.sideButtonOffsetY)
        }
        .frame(width: M.crownWidth, alignment: .leading)
    }

    // MARK: - Top & Bottom Band Attachment Stubs

    private func bandStub(isTop: Bool) -> some View {
        let M = AppleWatchHardwareMetrics.self
        let isDark = colorScheme == .dark

        return ZStack(alignment: isTop ? .bottom : .top) {
            UnevenRoundedRectangle(
                topLeadingRadius: isTop ? 8 : 3,
                bottomLeadingRadius: isTop ? 3 : 8,
                bottomTrailingRadius: isTop ? 3 : 8,
                topTrailingRadius: isTop ? 8 : 3,
                style: .continuous
            )
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(white: isDark ? 0.16 : 0.20), location: 0.0),
                        .init(color: Color(white: isDark ? 0.24 : 0.29), location: 0.50),
                        .init(color: Color(white: isDark ? 0.15 : 0.19), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: M.bandWidth, height: M.bandHeight + 6)
            .mask(
                LinearGradient(
                    colors: isTop ? [.clear, .black.opacity(0.65), .black] : [.black, .black.opacity(0.65), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: M.bandWidth - 6, height: 1.5)
                .offset(y: isTop ? -4 : 4)
        }
        .frame(width: M.bandWidth, height: M.bandHeight)
        .offset(y: isTop ? 4 : -4)
    }
}

// MARK: - Hardware Frame + Live OLED Preview

struct AppleWatchLivePreview: View {
    let snapshot: WatchSnapshot
    let preferences: WatchPreferences
    let previewMode: WatchPreviewMode
    let allPayables: [Payable]
    var scale: CGFloat = 0.88

    private var now: Date { Date() }

    private var metrics: WatchOverviewMetrics {
        WatchSummaryCalculator.summarize(snapshot: snapshot, today: now)
    }

    private var upNext: [WatchPayableRecord] {
        WatchSummaryCalculator.upNextItems(
            from: snapshot.payables,
            window: preferences.upNextWindow,
            today: now,
            limit: preferences.upNextLimit
        )
    }

    var body: some View {
        AppleWatchHardwareShell(scale: scale) {
            Group {
                if previewMode == .app {
                    watchAppScreen
                } else {
                    smartStackScreen
                }
            }
            .transition(.opacity)
        }
        .animation(.snappy(duration: 0.25), value: preferences)
        .animation(.snappy(duration: 0.25), value: previewMode)
    }

    // MARK: - Watch App Screen (Exact Parity with WatchDashboardView on 46mm watchOS)

    private var watchAppScreen: some View {
        let accentHex = snapshot.accentColorHex ?? "#007AFF"
        let accentFill = WatchColorHelper.color(fromHex: accentHex)
        let accentFg = WatchColorHelper.contrastingForegroundColor(forHex: accentHex)
        let hideAmounts = preferences.privacyMode.masksWatchApp

        let heroValue: String = {
            if hideAmounts { return WatchSummaryCalculator.maskedAmountPlaceholder }
            switch preferences.summaryMetric {
            case .monthlyTotal: return metrics.formattedMonthlyTotal
            case .thisWeekDue: return metrics.formattedDueThisWeekTotal
            case .thisMonthDue: return metrics.formattedDueThisMonthTotal
            }
        }()

        return ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                // watchOS Top Status Clock + Large Navigation Title
                ZStack(alignment: .topLeading) {
                    HStack {
                        Spacer()
                        Text(now, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .padding(.top, 10)
                    .padding(.trailing, 16)

                    Text("Payables")
                        .font(.system(size: 24.5, weight: .regular))
                        .foregroundStyle(Color(white: 0.56))
                        .lineLimit(1)
                        .padding(.top, 24)
                        .padding(.leading, 14)
                }
                .padding(.bottom, 5)

                // 1. Summary Hero Platter (edge-to-edge watchOS List card)
                VStack(alignment: .leading, spacing: 5) {
                    Text(preferences.summaryMetric.watchHeroTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(white: 0.58))
                        .textCase(.uppercase)

                    Text(heroValue)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    HStack(spacing: 5) {
                        previewSolidCapsule(
                            text: "\(metrics.activeCount) active",
                            fill: accentFill,
                            foreground: accentFg
                        )

                        if metrics.overdueCount > 0 {
                            previewSolidCapsule(
                                text: "\(metrics.overdueCount) late",
                                systemImage: "exclamationmark.triangle.fill",
                                fill: .red,
                                foreground: .white
                            )
                        } else if metrics.dueThisWeekCount > 0 {
                            previewSolidCapsule(
                                text: "\(metrics.dueThisWeekCount) this wk",
                                fill: .orange,
                                foreground: .white
                            )
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 4)

                // 2. Up Next Section Header (Title Case crisp white matching watchOS List)
                HStack(alignment: .firstTextBaseline) {
                    Text("Up Next")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(upNext.count)/\(preferences.upNextLimit)")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(white: 0.45))
                }
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .padding(.bottom, 5)

                // 3. Up Next Row Platter (exact WatchPayableRow layout)
                if let first = upNext.first {
                    watchPayableRowPreview(record: first, hideAmounts: hideAmounts)
                        .padding(.horizontal, 4)
                } else {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.green)
                        Text("All caught up")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.green)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(.horizontal, 4)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func watchPayableRowPreview(record: WatchPayableRecord, hideAmounts: Bool) -> some View {
        let days = WatchSummaryCalculator.daysUntilDue(for: record, today: now)
        let isPaid = WatchSummaryCalculator.isPaidForCurrentCycle(record, today: now)
        let dueLabel = isPaid
            ? "Paid"
            : WatchSummaryCalculator.compactDueLabel(
                daysUntil: days,
                isPaused: record.isPaused,
                isFinished: record.isFinished
            )
        let dueFill: Color = {
            if record.isFinished || record.isPaused { return Color(white: 0.34) }
            if isPaid { return .green }
            if days < 0 { return .red }
            if days == 0 { return .orange }
            if days <= 3 { return .blue }
            return Color(white: 0.28)
        }()
        let amountText = hideAmounts
            ? WatchSummaryCalculator.maskedAmountPlaceholder
            : WatchSummaryCalculator.formattedNativeAmount(for: record, asOf: now)
        let converted = (preferences.showConvertedAmounts && !hideAmounts)
            ? WatchSummaryCalculator.convertedAmountString(
                for: record,
                targetCurrency: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD,
                today: now
            )
            : nil

        return HStack(spacing: 9) {
            previewIconBadge(for: record, size: 29)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(amountText)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(white: 0.56))
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)

                    previewSolidCapsule(
                        text: dueLabel,
                        systemImage: isPaid ? "checkmark" : nil,
                        fill: dueFill,
                        foreground: .white
                    )
                }

                if let converted {
                    Text(converted)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Color(white: 0.48))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Smart Stack & Complication Screen (Exact Parity with PayablesWatchWidget)

    private var smartStackScreen: some View {
        let hideAmounts = preferences.privacyMode.masksComplications

        return ZStack(alignment: .top) {
            // Authentic watchOS Smart Stack ambient top backdrop
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.08, green: 0.15, blue: 0.28).opacity(0.72), location: 0.0),
                    .init(color: Color(red: 0.04, green: 0.08, blue: 0.16).opacity(0.32), location: 0.42),
                    .init(color: .black, location: 0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                // watchOS Smart Stack Date + Large Digital Clock Header
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(now, format: .dateTime.weekday(.abbreviated))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .textCase(.uppercase)
                            .foregroundStyle(.cyan)
                        Text(now, format: .dateTime.day())
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    Text(now, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                        .font(.system(size: 31, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 17)
                .padding(.top, 12)
                .padding(.bottom, 2)

                // Primary Rectangular Smart Stack Widget Card
                rectangularSmartStackCard(hideAmounts: hideAmounts)
                    .padding(.horizontal, 5)

                // Secondary Stacked Smart Stack Card: Circular Complication + Priority
                secondarySmartStackCard
                    .padding(.horizontal, 11)

                // Peeking third Smart Stack platter fading naturally into bottom curve
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.10), Color(white: 0.04).opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.08), .clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.5
                            )
                    )
                    .frame(height: 36)
                    .padding(.horizontal, 19)

                Spacer(minLength: 0)
            }
        }
    }

    private func rectangularSmartStackCard(hideAmounts: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            switch preferences.complicationMode {
            case .nextDue:
                if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                    HStack(spacing: 5) {
                        rectangularLeadingBadge(for: next)
                        Text(next.title)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        previewSolidCapsule(
                            text: WatchSummaryCalculator.compactDueLabel(daysUntil: days),
                            fill: days < 0 ? .red : (days == 0 ? .orange : (days <= 3 ? .blue : Color(white: 0.30))),
                            foreground: .white
                        )
                    }

                    Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.nextDueFormattedAmount)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(complicationFooterLine(hideAmounts: hideAmounts))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(metrics.overdueCount > 1 ? .red : .white.opacity(0.65))
                        .lineLimit(1)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.green)
                        Text("Payables")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    Text("All caught up")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("No upcoming bills")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                }

            case .weeklyTotal:
                HStack(spacing: 5) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("This Week")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    previewSolidCapsule(
                        text: "\(metrics.dueThisWeekCount)",
                        fill: .orange,
                        foreground: .white
                    )
                }

                Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.formattedDueThisWeekTotal)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(metrics.nextDueItem.map { "Next: \($0.title)" } ?? "No upcoming bills")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)

            case .monthlyTotal:
                HStack(spacing: 5) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text("Monthly")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    previewSolidCapsule(
                        text: "\(metrics.activeCount)",
                        fill: .blue,
                        foreground: .white
                    )
                }

                Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.formattedMonthlyTotal)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(
                    hideAmounts
                        ? "\(metrics.dueThisWeekCount) due this week"
                        : "\(metrics.dueThisWeekCount) this wk · \(metrics.formattedDueThisWeekTotal)"
                )
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.155), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.6)
        )
    }

    private var secondarySmartStackCard: some View {
        HStack(spacing: 10) {
            circularComplicationPreview

            VStack(alignment: .leading, spacing: 4) {
                Text("Smart Stack")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.58))

                previewSolidCapsule(
                    text: preferences.smartStackUrgentBoost ? "Urgent Boost" : "Standard Order",
                    systemImage: preferences.smartStackUrgentBoost ? "sparkles" : "clock",
                    fill: preferences.smartStackUrgentBoost ? .indigo : Color(white: 0.28),
                    foreground: .white
                )
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var circularComplicationPreview: some View {
        let config: (progress: Double, value: String, footer: String?, symbol: String?, tint: Color) = {
            switch preferences.complicationMode {
            case .nextDue:
                if let days = metrics.nextDueDaysUntil, metrics.nextDueItem != nil {
                    let token = WatchSummaryCalculator.circularDueToken(daysUntil: days)
                    let progress = min(max(Double(7 - max(days, 0)) / 7.0, 0.14), 1.0)
                    let tint: Color = days < 0 ? .red : (days == 0 ? .orange : .blue)
                    return (progress, token, nil, days < 0 ? "exclamationmark" : "creditcard.fill", tint)
                }
                return (1.0, "0", nil, "checkmark", .green)
            case .weeklyTotal:
                let progress = metrics.activeCount > 0
                    ? min(max(Double(metrics.dueThisWeekCount) / Double(metrics.activeCount), 0.14), 1.0)
                    : 0.0
                return (progress, "\(metrics.dueThisWeekCount)", "WK", nil, metrics.dueThisWeekCount > 0 ? .orange : .green)
            case .monthlyTotal:
                let progress = metrics.activeCount > 0
                    ? min(max(Double(metrics.dueThisMonthCount) / Double(metrics.activeCount), 0.14), 1.0)
                    : 0.0
                return (progress, "\(metrics.activeCount)", "MO", nil, .blue)
            }
        }()

        return ZStack {
            Circle()
                .trim(from: 0.14, to: 0.86)
                .stroke(config.tint.opacity(0.28), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                .rotationEffect(.degrees(90))

            Circle()
                .trim(from: 0.14, to: 0.14 + (0.72 * config.progress))
                .stroke(config.tint, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                .rotationEffect(.degrees(90))

            Text(config.value)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.7)
                .offset(y: -2)

            VStack {
                Spacer()
                if let footer = config.footer {
                    Text(footer)
                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                        .foregroundStyle(config.tint)
                } else if let symbol = config.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(config.tint)
                }
            }
            .padding(.bottom, 1)
        }
        .frame(width: 36, height: 36)
    }

    // MARK: - Shared Screen Helpers

    private func complicationFooterLine(hideAmounts: Bool) -> String {
        if metrics.overdueCount > 1 {
            return "\(metrics.overdueCount) overdue"
        }
        if metrics.dueThisWeekCount > 0 {
            return hideAmounts
                ? "\(metrics.dueThisWeekCount) due this week"
                : "\(metrics.dueThisWeekCount) this wk · \(metrics.formattedDueThisWeekTotal)"
        }
        return hideAmounts
            ? "\(metrics.activeCount) active bills"
            : "\(metrics.activeCount) active · \(metrics.formattedMonthlyTotal)/mo"
    }

    @ViewBuilder
    private func rectangularLeadingBadge(for record: WatchPayableRecord) -> some View {
        if preferences.showCustomIcons, let image = previewCustomImage(for: record) {
            ZStack {
                if record.iconNeedsLightBacking {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(Color(white: 0.94))
                }
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(record.iconNeedsLightBacking ? 1.5 : 0)
            }
            .frame(width: 15, height: 15)
            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        } else {
            Circle()
                .fill(WatchColorHelper.color(fromHex: record.displayHexColor))
                .frame(width: 8, height: 8)
        }
    }

    @ViewBuilder
    private func previewIconBadge(for record: WatchPayableRecord, size: CGFloat) -> some View {
        if preferences.showCustomIcons, let image = previewCustomImage(for: record) {
            let cornerRadius = size * 0.26
            ZStack {
                if record.iconNeedsLightBacking {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(white: 0.94))
                }
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(record.iconNeedsLightBacking ? size * 0.12 : 0)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            ZStack {
                Circle()
                    .fill(WatchColorHelper.color(fromHex: record.displayHexColor))
                Image(systemName: record.iconName.isEmpty ? "creditcard.fill" : record.iconName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(WatchColorHelper.contrastingForegroundColor(forHex: record.displayHexColor))
            }
            .frame(width: size, height: size)
        }
    }

    private func previewCustomImage(for record: WatchPayableRecord) -> UIImage? {
        guard let payable = allPayables.first(where: { $0.id == record.id }) else { return nil }
        guard let data = CustomIconsStore.shared.loadPNGData(fileName: payable.customIconFileName)
                ?? payable.customIconData else {
            return nil
        }
        return UIImage(data: data)
    }

    private func previewSolidCapsule(
        text: String,
        systemImage: String? = nil,
        fill: Color,
        foreground: Color
    ) -> some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 8.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background(fill, in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
    }
}
#endif
