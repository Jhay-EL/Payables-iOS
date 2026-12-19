//
//  WidgetCardViews.swift
//  PayablesWidgetShared
//
//  Apple Design System SwiftUI views mirroring Android Payables' widget
//  layouts (4×2 Medium, 2×2 Small, 2×1 Lock Screen Rectangular, plus Apple
//  Large & Inline) shared directly between WidgetKit and WidgetSettingsView.
//

import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

// MARK: - Resolved Style Palette

public struct PayablesWidgetPalette {
    public let primaryText: Color
    public let secondaryText: Color
    public let tertiaryText: Color
    public let divider: Color
    public let usesCustomBackground: Bool

    public static func resolve(
        config: WidgetAppearanceConfig,
        colorScheme: ColorScheme,
        isFullColor: Bool
    ) -> PayablesWidgetPalette {
        if !isFullColor {
            return PayablesWidgetPalette(
                primaryText: .primary,
                secondaryText: .secondary,
                tertiaryText: .secondary,
                divider: Color.primary.opacity(0.18),
                usesCustomBackground: false
            )
        }

        let hasCustomBg: Bool
        let baseText: Color

        if let customTextHex = config.textColorHex {
            baseText = WidgetColorHelper.color(fromHex: customTextHex)
            hasCustomBg = config.backgroundStyle != .adaptive
        } else {
            switch config.backgroundStyle {
            case .adaptive:
                baseText = .primary
                hasCustomBg = false

            case .tinted:
                hasCustomBg = true
                if config.tintTone == .soft {
                    baseText = .primary
                } else {
                    baseText = WidgetColorHelper.relativeLuminance(ofHex: config.tintColorHex) > 0.45
                        ? Color(red: 0.09, green: 0.10, blue: 0.12)
                        : .white
                }

            case .photo:
                hasCustomBg = config.hasBackgroundImage
                baseText = config.hasBackgroundImage ? .white : .primary
            }
        }

        let secondaryAlpha: Double = (config.textColorHex != nil || hasCustomBg) ? 0.80 : 0.72
        let tertiaryAlpha: Double = (config.textColorHex != nil || hasCustomBg) ? 0.56 : 0.52
        let dividerAlpha: Double = colorScheme == .dark ? 0.18 : 0.14

        return PayablesWidgetPalette(
            primaryText: baseText,
            secondaryText: baseText.opacity(secondaryAlpha),
            tertiaryText: baseText.opacity(tertiaryAlpha),
            divider: baseText.opacity(dividerAlpha),
            usesCustomBackground: hasCustomBg
        )
    }
}

// MARK: - Adaptive Apple Widget Background

public struct PayablesWidgetBackgroundView: View {
    public let config: WidgetAppearanceConfig
    public var backgroundImage: WidgetPlatformImage?
    public var applyLiveBlur: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    #endif

    public init(
        config: WidgetAppearanceConfig,
        backgroundImage: WidgetPlatformImage? = nil,
        applyLiveBlur: Bool = false
    ) {
        self.config = config
        self.backgroundImage = backgroundImage
        self.applyLiveBlur = applyLiveBlur
    }

    private var isFullColor: Bool {
        #if canImport(WidgetKit)
        widgetRenderingMode == .fullColor
        #else
        true
        #endif
    }

    public var body: some View {
        ZStack {
            if !isFullColor {
                // Native iOS Liquid Glass / Tinted / Clear rendering mode
                Color.clear
            } else {
                switch config.backgroundStyle {
                case .adaptive:
                    adaptiveDefaultSurface

                case .tinted:
                    tintedSurface

                case .photo:
                    if config.hasBackgroundImage, let platformImage = backgroundImage {
                        GeometryReader { proxy in
                            platformSwiftUIImage(platformImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                                .blur(radius: applyLiveBlur ? config.photoBlur : 0, opaque: true)
                        }

                        Color.black
                            .opacity(min(max(config.photoDimming, 0.0), 0.80))
                    } else {
                        adaptiveDefaultSurface
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tintedSurface: some View {
        let accent = WidgetColorHelper.color(fromHex: config.tintColorHex)
        switch config.tintTone {
        case .soft:
            ZStack {
                adaptiveDefaultSurface
                LinearGradient(
                    colors: [
                        accent.opacity(colorScheme == .dark ? 0.34 : 0.22),
                        accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

        case .vibrant:
            ZStack {
                Rectangle()
                    .fill(accent.gradient)
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.10),
                        Color.black.opacity(0.16)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    @ViewBuilder
    private var adaptiveDefaultSurface: some View {
        let topColor = colorScheme == .dark
            ? Color(red: 0.13, green: 0.13, blue: 0.15)
            : Color(red: 0.99, green: 0.99, blue: 1.00)
        let bottomColor = colorScheme == .dark
            ? Color(red: 0.09, green: 0.09, blue: 0.11)
            : Color(red: 0.95, green: 0.96, blue: 0.98)

        LinearGradient(
            colors: [topColor, bottomColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func platformSwiftUIImage(_ image: WidgetPlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #else
        Image(systemName: "photo")
        #endif
    }
}

// MARK: - 1. Medium Widget (4×2 — Exact Android Split Layout)

public struct PayablesMediumWidgetView: View {
    public let snapshot: WidgetSnapshot
    public let config: WidgetAppearanceConfig
    public var referenceDate: Date = Date()
    public var enableDeepLinks: Bool = true

    @Environment(\.colorScheme) private var colorScheme
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    #endif

    public init(
        snapshot: WidgetSnapshot,
        config: WidgetAppearanceConfig,
        referenceDate: Date = Date(),
        enableDeepLinks: Bool = true
    ) {
        self.snapshot = snapshot
        self.config = config
        self.referenceDate = referenceDate
        self.enableDeepLinks = enableDeepLinks
    }

    private var isFullColor: Bool {
        #if canImport(WidgetKit)
        widgetRenderingMode == .fullColor
        #else
        true
        #endif
    }

    private var palette: PayablesWidgetPalette {
        PayablesWidgetPalette.resolve(config: config, colorScheme: colorScheme, isFullColor: isFullColor)
    }

    private var summary: WidgetMediumSummary {
        WidgetSummaryCalculator.buildMediumSummary(
            snapshot: snapshot,
            config: config,
            today: referenceDate
        )
    }

    public var body: some View {
        let currentSummary = summary
        let currentPalette = palette

        GeometryReader { geometry in
            let gutter: CGFloat = config.showUpcoming ? 12 : 0
            let leftRatio: CGFloat = config.showUpcoming ? (1.0 / 2.4) : 1.0
            let leftWidth = max(0, (geometry.size.width - gutter) * leftRatio)

            HStack(alignment: .top, spacing: gutter) {
                // Left Column: Primary Amount + Label at Top, Count + Label at Bottom
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(currentSummary.formattedAmount)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(currentPalette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.58)
                            .widgetAccentableIfAvailable()

                        Text(currentSummary.primaryLabel)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(currentPalette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(currentSummary.count)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(currentPalette.primaryText)
                            .lineLimit(1)
                            .widgetAccentableIfAvailable()

                        Text(currentSummary.countLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(currentPalette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .opacity(config.showCount ? 1 : 0)
                    .accessibilityHidden(!config.showCount)
                }
                .frame(width: leftWidth, height: geometry.size.height, alignment: .leading)

                // Right Column: Upcoming Payables List with Category Dots & Hairline Dividers
                if config.showUpcoming {
                    upcomingListColumn(items: currentSummary.upcomingItems, palette: currentPalette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private func upcomingListColumn(items: [WidgetItemWithDueInfo], palette: PayablesWidgetPalette) -> some View {
        let visibleItems = Array(items.prefix(4))

        if visibleItems.isEmpty {
            Text("No upcoming payables")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 2)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, entry in
                    upcomingRow(entry: entry, palette: palette)

                    if index < visibleItems.count - 1 {
                        Rectangle()
                            .fill(palette.divider)
                            .frame(height: 0.5)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func upcomingRow(entry: WidgetItemWithDueInfo, palette: PayablesWidgetPalette) -> some View {
        let rowContent = HStack(alignment: .center, spacing: 8) {
            Circle()
                .fill(WidgetColorHelper.color(fromHex: entry.item.dotHexColor))
                .frame(width: 8, height: 8)
                .widgetAccentableIfAvailable()

            Text(entry.item.title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(WidgetSummaryCalculator.formatDueText(daysUntil: entry.daysUntil))
                .font(.system(size: 12.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.tertiaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 6)

        if enableDeepLinks {
            Link(destination: WidgetDeepLink.payable(id: entry.item.id).url) {
                rowContent
            }
        } else {
            rowContent
        }
    }
}

// MARK: - 2. Small Widget (2×2 — Exact Android Corner-Anchored Layout)

public struct PayablesSmallWidgetView: View {
    public let snapshot: WidgetSnapshot
    public let config: WidgetAppearanceConfig
    public var referenceDate: Date = Date()

    @Environment(\.colorScheme) private var colorScheme
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    #endif

    public init(
        snapshot: WidgetSnapshot,
        config: WidgetAppearanceConfig,
        referenceDate: Date = Date()
    ) {
        self.snapshot = snapshot
        self.config = config
        self.referenceDate = referenceDate
    }

    private var isFullColor: Bool {
        #if canImport(WidgetKit)
        widgetRenderingMode == .fullColor
        #else
        true
        #endif
    }

    private var palette: PayablesWidgetPalette {
        PayablesWidgetPalette.resolve(config: config, colorScheme: colorScheme, isFullColor: isFullColor)
    }

    private var summary: WidgetNextDueSummary {
        WidgetSummaryCalculator.buildNextDueSummary(snapshot: snapshot, today: referenceDate)
    }

    public var body: some View {
        let currentSummary = summary
        let currentPalette = palette

        VStack(alignment: .leading, spacing: 0) {
            // Top-Trailing: Next Due Amount
            HStack {
                Spacer(minLength: 0)
                Text(currentSummary.formattedAmount)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(currentPalette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .widgetAccentableIfAvailable()
            }

            Spacer(minLength: 8)

            // Bottom-Leading: Payable Title + Capitalized Relative Due Date
            VStack(alignment: .leading, spacing: 2) {
                if let item = currentSummary.item, let daysUntil = currentSummary.daysUntil {
                    Text(item.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(currentPalette.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(WidgetSummaryCalculator.formatDueText(daysUntil: daysUntil, capitalizeUnit: true))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(currentPalette.secondaryText)
                        .lineLimit(1)
                } else {
                    Text("No Payables")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(currentPalette.primaryText)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }
}

// MARK: - 3. Large Widget (4×4 — Apple Home Screen Expansion of 4×2 Design)

public struct PayablesLargeWidgetView: View {
    public let snapshot: WidgetSnapshot
    public let config: WidgetAppearanceConfig
    public var referenceDate: Date = Date()
    public var enableDeepLinks: Bool = true

    @Environment(\.colorScheme) private var colorScheme
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    #endif

    public init(
        snapshot: WidgetSnapshot,
        config: WidgetAppearanceConfig,
        referenceDate: Date = Date(),
        enableDeepLinks: Bool = true
    ) {
        self.snapshot = snapshot
        self.config = config
        self.referenceDate = referenceDate
        self.enableDeepLinks = enableDeepLinks
    }

    private var isFullColor: Bool {
        #if canImport(WidgetKit)
        widgetRenderingMode == .fullColor
        #else
        true
        #endif
    }

    private var palette: PayablesWidgetPalette {
        PayablesWidgetPalette.resolve(config: config, colorScheme: colorScheme, isFullColor: isFullColor)
    }

    private var summary: WidgetMediumSummary {
        WidgetSummaryCalculator.buildMediumSummary(
            snapshot: snapshot,
            config: config,
            today: referenceDate
        )
    }

    public var body: some View {
        let currentSummary = summary
        let currentPalette = palette
        let visibleItems = Array(currentSummary.upcomingItems.prefix(7))

        VStack(alignment: .leading, spacing: 12) {
            // Top Summary Header (Amount + Label Leading, Active Count + Label Trailing)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentSummary.formattedAmount)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(currentPalette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .widgetAccentableIfAvailable()

                    Text(currentSummary.primaryLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(currentPalette.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if config.showCount {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(currentSummary.count)")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(currentPalette.primaryText)
                            .lineLimit(1)
                            .widgetAccentableIfAvailable()

                        Text(currentSummary.countLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(currentPalette.secondaryText)
                            .lineLimit(1)
                    }
                }
            }

            if config.showUpcoming {
                Rectangle()
                    .fill(currentPalette.divider)
                    .frame(height: 0.5)

                if visibleItems.isEmpty {
                    Text("No upcoming payables")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(currentPalette.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, entry in
                            largeRow(entry: entry, palette: currentPalette)

                            if index < visibleItems.count - 1 {
                                Rectangle()
                                    .fill(currentPalette.divider)
                                    .frame(height: 0.5)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
    }

    @ViewBuilder
    private func largeRow(entry: WidgetItemWithDueInfo, palette: PayablesWidgetPalette) -> some View {
        let rowContent = HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(WidgetColorHelper.color(fromHex: entry.item.dotHexColor))
                .frame(width: 8, height: 8)
                .widgetAccentableIfAvailable()

            Text(entry.item.title)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(entry.formattedAmount)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Text(WidgetSummaryCalculator.formatDueText(daysUntil: entry.daysUntil))
                .font(.system(size: 12.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.tertiaryText)
                .lineLimit(1)
                .frame(minWidth: 54, alignment: .trailing)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 7.5)

        if enableDeepLinks {
            Link(destination: WidgetDeepLink.payable(id: entry.item.id).url) {
                rowContent
            }
        } else {
            rowContent
        }
    }
}

// MARK: - 4. Compact / Lock Screen Rectangular Widget (2×1 — Exact Android Centered Layout)

public struct PayablesCompactWidgetView: View {
    public let snapshot: WidgetSnapshot
    public let config: WidgetAppearanceConfig
    public var referenceDate: Date = Date()
    public var isLockScreenStyle: Bool = true

    @Environment(\.colorScheme) private var colorScheme
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    #endif

    public init(
        snapshot: WidgetSnapshot,
        config: WidgetAppearanceConfig,
        referenceDate: Date = Date(),
        isLockScreenStyle: Bool = true
    ) {
        self.snapshot = snapshot
        self.config = config
        self.referenceDate = referenceDate
        self.isLockScreenStyle = isLockScreenStyle
    }

    private var isFullColor: Bool {
        #if canImport(WidgetKit)
        widgetRenderingMode == .fullColor
        #else
        true
        #endif
    }

    private var palette: PayablesWidgetPalette {
        if isLockScreenStyle {
            return PayablesWidgetPalette(
                primaryText: .primary,
                secondaryText: .secondary,
                tertiaryText: .secondary,
                divider: Color.primary.opacity(0.18),
                usesCustomBackground: false
            )
        }
        return PayablesWidgetPalette.resolve(config: config, colorScheme: colorScheme, isFullColor: isFullColor)
    }

    private var summary: WidgetNextDueSummary {
        WidgetSummaryCalculator.buildNextDueSummary(snapshot: snapshot, today: referenceDate)
    }

    public var body: some View {
        let currentSummary = summary
        let currentPalette = palette
        let label: String = {
            if let _ = currentSummary.item, let daysUntil = currentSummary.daysUntil {
                return WidgetSummaryCalculator.formatDueText(daysUntil: daysUntil, withDuePrefix: true)
            }
            return "No Payables"
        }()

        VStack(alignment: .center, spacing: isLockScreenStyle ? 2 : 5) {
            Text(label)
                .font(.system(size: isLockScreenStyle ? 13 : 14, weight: .medium))
                .foregroundStyle(currentPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Text(currentSummary.formattedAmount)
                .font(.system(size: isLockScreenStyle ? 22 : 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(currentPalette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .widgetAccentableIfAvailable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, isLockScreenStyle ? 6 : 12)
        .padding(.vertical, isLockScreenStyle ? 4 : 10)
    }
}

// MARK: - 5. Lock Screen Inline Accessory (Bonus Apple-Native 1-Line Header)

public struct PayablesInlineWidgetView: View {
    public let snapshot: WidgetSnapshot
    public var referenceDate: Date = Date()

    public init(snapshot: WidgetSnapshot, referenceDate: Date = Date()) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        let summary = WidgetSummaryCalculator.buildNextDueSummary(snapshot: snapshot, today: referenceDate)
        if let item = summary.item, let days = summary.daysUntil {
            let due = WidgetSummaryCalculator.formatDueText(daysUntil: days)
            Label("\(item.title) • \(due) • \(summary.formattedAmount)", systemImage: "creditcard.fill")
        } else {
            Label("No Payables", systemImage: "creditcard.fill")
        }
    }
}

// MARK: - WidgetKit Accentable Helper

private extension View {
    @ViewBuilder
    func widgetAccentableIfAvailable() -> some View {
        #if canImport(WidgetKit)
        self.widgetAccentable()
        #else
        self
        #endif
    }
}
