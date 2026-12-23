//
//  WatchDesignComponents.swift
//  PayablesWatch
//
//  Reusable watchOS UI primitives adhering to Payables UI rules:
//  solid high-contrast single-tone capsules, crisp circular icon badges,
//  and clean scannable bill rows.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Solid High-Contrast Capsule Pill

struct WatchSolidCapsule: View {
    let text: String
    var systemImage: String? = nil
    let fillColor: Color
    var foregroundColor: Color = .white

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(fillColor, in: Capsule())
    }
}

// MARK: - Brand / Category Icon Badge (Custom Brand Logo + SF Symbol Fallback)

struct WatchPayableIconBadge: View {
    let iconName: String
    let hexColor: String
    var customIconKey: String? = nil
    var needsLightBacking: Bool = false
    var showCustomIcon: Bool = true
    var iconRevision: Int = 0
    var size: CGFloat = 30

    private var fillColor: Color {
        WatchColorHelper.color(fromHex: hexColor)
    }

    private var foreground: Color {
        WatchColorHelper.contrastingForegroundColor(forHex: hexColor)
    }

    #if canImport(UIKit)
    private var resolvedCustomImage: UIImage? {
        _ = iconRevision
        guard showCustomIcon, let customIconKey, !customIconKey.isEmpty else { return nil }
        return WatchIconImageCache.shared.image(forKey: customIconKey)
    }
    #endif

    var body: some View {
        #if canImport(UIKit)
        if let customImage = resolvedCustomImage {
            let cornerRadius = size * 0.26
            ZStack {
                if needsLightBacking {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(white: 0.94))
                }
                Image(uiImage: customImage)
                    .resizable()
                    .scaledToFit()
                    .padding(needsLightBacking ? size * 0.12 : 0)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
        } else {
            symbolFallbackBadge
        }
        #else
        symbolFallbackBadge
        #endif
    }

    private var symbolFallbackBadge: some View {
        ZStack {
            Circle()
                .fill(fillColor)
            Image(systemName: iconName.isEmpty ? "creditcard.fill" : iconName)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Due Status Solid Capsule

struct WatchDueStatusPill: View {
    let record: WatchPayableRecord
    var today: Date = Date()

    private var daysUntil: Int {
        WatchSummaryCalculator.daysUntilDue(for: record, today: today)
    }

    private var isPaidCurrentCycle: Bool {
        WatchSummaryCalculator.isPaidForCurrentCycle(record, today: today)
    }

    private var label: String {
        if isPaidCurrentCycle { return "Paid" }
        return WatchSummaryCalculator.compactDueLabel(
            daysUntil: daysUntil,
            isPaused: record.isPaused,
            isFinished: record.isFinished
        )
    }

    private var fillColor: Color {
        if record.isFinished { return Color(white: 0.34) }
        if record.isPaused { return Color(white: 0.34) }
        if isPaidCurrentCycle { return .green }
        if daysUntil < 0 { return .red }
        if daysUntil == 0 { return .orange }
        if daysUntil <= 3 { return .blue }
        return Color(white: 0.28)
    }

    var body: some View {
        WatchSolidCapsule(
            text: label,
            systemImage: isPaidCurrentCycle ? "checkmark" : nil,
            fillColor: fillColor,
            foregroundColor: .white
        )
    }
}

// MARK: - Payable List Row

struct WatchPayableRow: View {
    let record: WatchPayableRecord
    let snapshot: WatchSnapshot
    var iconRevision: Int = 0
    var today: Date = Date()

    private var preferences: WatchPreferences {
        snapshot.preferences
    }

    private var hideAmounts: Bool {
        preferences.privacyMode.masksWatchApp
    }

    private var nativeAmount: String {
        if hideAmounts {
            return WatchSummaryCalculator.maskedAmountPlaceholder
        }
        return WatchSummaryCalculator.formattedNativeAmount(for: record, asOf: today)
    }

    private var convertedSubtitle: String? {
        guard !hideAmounts, preferences.showConvertedAmounts else { return nil }
        return WatchSummaryCalculator.convertedAmountString(
            for: record,
            targetCurrency: snapshot.defaultCurrency,
            ratesPerUSD: snapshot.liveRatesPerUSD,
            today: today
        )
    }

    var body: some View {
        HStack(spacing: 9) {
            WatchPayableIconBadge(
                iconName: record.iconName,
                hexColor: record.displayHexColor,
                customIconKey: record.customIconKey,
                needsLightBacking: record.iconNeedsLightBacking,
                showCustomIcon: preferences.showCustomIcons,
                iconRevision: iconRevision,
                size: 30
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(record.title)
                    .font(.system(.headline, design: .rounded))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(nativeAmount)
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    WatchDueStatusPill(record: record, today: today)
                }

                if let convertedSubtitle {
                    Text(convertedSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
