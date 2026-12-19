//
//  NativeDesignSystem.swift
//  Payables
//
//  Shared Apple-native metrics, adaptive icon badges, hero cards, Ambient MeshGradient
//  backdrops, surface glass modifiers, and typography helpers aligned with iOS 26,
//  iPadOS 26, and macOS 26 Human Interface Guidelines.
//

import SwiftUI

enum NativeMetrics {
    static let rowIconSize: CGFloat = 29
    static let rowIconCornerRadius: CGFloat = 7
    static let rowIconSymbolSize: CGFloat = 15
    static let payableRowIconSize: CGFloat = 34
    static let payableRowIconCornerRadius: CGFloat = 8.5
    static let heroIconSize: CGFloat = 60
    static let heroIconCornerRadius: CGFloat = 14
    static let iconToLabelSpacing: CGFloat = 12
    static let labelVerticalSpacing: CGFloat = 2

    #if os(iOS)
    static let cardCornerRadius: CGFloat = 26
    #else
    static let cardCornerRadius: CGFloat = 16
    #endif
}

// MARK: - Adaptive Icon Badge

struct NativeIconBadge: View {
    @Environment(\.appAppearance) private var appearance

    let systemName: String
    let tint: Color
    var size: CGFloat = NativeMetrics.rowIconSize
    var cornerRadius: CGFloat = NativeMetrics.rowIconCornerRadius
    var symbolSize: CGFloat = NativeMetrics.rowIconSymbolSize
    var useAppAccent: Bool = false

    private var resolvedTint: Color {
        useAppAccent ? appearance.effectiveAccentColor : tint
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            switch appearance.badgeStyle {
            case .gradient:
                shape
                    .fill(resolvedTint.gradient)

                Image(systemName: systemName)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(resolvedTint.contrastingForegroundColor)

            case .tintedGlass:
                shape
                    .fill(resolvedTint.opacity(0.16))
                    .overlay(
                        shape
                            .strokeBorder(resolvedTint.opacity(0.32), lineWidth: 0.75)
                    )

                Image(systemName: systemName)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(resolvedTint)

            case .monochrome:
                let accent = appearance.effectiveAccentColor
                shape
                    .fill(accent.opacity(0.15))
                    .overlay(
                        shape
                            .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
                    )

                Image(systemName: systemName)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.2), value: appearance.badgeStyle)
    }
}

struct NativeHeroIconBadge: View {
    let systemName: String
    let tint: Color
    var useAppAccent: Bool = false

    var body: some View {
        NativeIconBadge(
            systemName: systemName,
            tint: tint,
            size: NativeMetrics.heroIconSize,
            cornerRadius: NativeMetrics.heroIconCornerRadius,
            symbolSize: 28,
            useAppAccent: useAppAccent
        )
    }
}

struct NativeTextBadge: View {
    @Environment(\.appAppearance) private var appearance

    let text: String
    let tint: Color
    var size: CGFloat = NativeMetrics.rowIconSize
    var cornerRadius: CGFloat = NativeMetrics.rowIconCornerRadius
    var useAppAccent: Bool = false

    private var resolvedTint: Color {
        useAppAccent ? appearance.effectiveAccentColor : tint
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            switch appearance.badgeStyle {
            case .gradient:
                shape
                    .fill(resolvedTint.gradient)

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(resolvedTint.contrastingForegroundColor)

            case .tintedGlass:
                shape
                    .fill(resolvedTint.opacity(0.16))
                    .overlay(
                        shape
                            .strokeBorder(resolvedTint.opacity(0.32), lineWidth: 0.75)
                    )

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(resolvedTint)

            case .monochrome:
                let accent = appearance.effectiveAccentColor
                shape
                    .fill(accent.opacity(0.15))
                    .overlay(
                        shape
                            .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
                    )

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.2), value: appearance.badgeStyle)
    }
}

struct NativePayableIconBadge: View {
    let iconName: String
    let customIconFileName: String?
    let tint: Color
    var size: CGFloat = NativeMetrics.payableRowIconSize
    var cornerRadius: CGFloat = NativeMetrics.payableRowIconCornerRadius

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(tint.gradient)

            PayableIconView(
                iconName: iconName,
                customIconFileName: customIconFileName,
                size: customIconFileName != nil ? size : size * 0.62,
                symbolFontSize: size * 0.48,
                foregroundColor: tint.contrastingForegroundColor,
                cornerRadius: cornerRadius
            )
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct NativeSectionHeroCard: View {
    let iconName: String
    let tint: Color
    let title: String
    let description: String
    var useAppAccent: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NativeHeroIconBadge(systemName: iconName, tint: tint, useAppAccent: useAppAccent)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(.primary)

                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Ambient MeshGradient Canvas Backdrop

struct AppCanvasBackdropView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance

    var overridePreset: AppGradientPreset? = nil
    var forceVisible: Bool = false
    var forSwatchPreview: Bool = false

    private var shouldShowMesh: Bool {
        guard !reduceTransparency else { return false }
        return forceVisible || appearance.useMeshBackdrop
    }

    var body: some View {
        let preset = overridePreset ?? appearance.gradientPreset
        if shouldShowMesh {
            MeshGradient(
                width: 3,
                height: 3,
                points: AppGradientPreset.meshPoints,
                colors: preset.meshColors(
                    for: colorScheme,
                    accentColor: appearance.effectiveAccentColor,
                    forSwatchPreview: forSwatchPreview
                ),
                smoothsColors: true
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.35), value: preset)
            .animation(.easeInOut(duration: 0.35), value: appearance.activeAccentLabel)
        } else {
            Color(nsColorOrUIColor: .systemGroupedBackground)
                .ignoresSafeArea()
        }
    }
}

private struct AppCanvasBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance

    private var isBackdropActive: Bool {
        appearance.useMeshBackdrop && !reduceTransparency
    }

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(isBackdropActive ? .hidden : .automatic)
            .background {
                if isBackdropActive {
                    AppCanvasBackdropView()
                }
            }
    }
}

// MARK: - Adaptive Surface Card Modifier (Standard / Translucent / Liquid Glass)

struct NativeSurfaceCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    var cornerRadius: CGFloat = 18
    var interactive: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency || appearance.surfaceStyle == .standard {
            content
                .background(
                    shape.fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                )
                .overlay(
                    shape.strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                        lineWidth: 0.6
                    )
                )
        } else if appearance.surfaceStyle == .translucentGlass {
            content
                .background(
                    ZStack {
                        shape.fill(.regularMaterial)
                        if !appearance.useMeshBackdrop {
                            shape.fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.025)
                                    : Color.white.opacity(0.30)
                            )
                        }
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.14 : 0.55),
                        lineWidth: 0.75
                    )
                )
        } else {
            let tintOverlay = appearance.effectiveAccentColor.opacity(colorScheme == .dark ? 0.16 : 0.09)
            #if os(visionOS)
            content
                .background(shape.fill(tintOverlay))
                .glassBackgroundEffect(in: .rect(cornerRadius: cornerRadius))
            #else
            let glass: Glass = .regular.tint(tintOverlay)
            content
                .glassEffect(
                    interactive ? glass.interactive() : glass,
                    in: .rect(cornerRadius: cornerRadius)
                )
            #endif
        }
    }
}

/// Unified, vertically-uniform list row background so grouped sections render as a single
/// cohesive Apple surface with zero per-row banding across Standard, Translucent, and Liquid Glass.
private struct AdaptiveListRowSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    let customHighlight: Color?

    var body: some View {
        if let customHighlight {
            Rectangle().fill(customHighlight)
        } else if reduceTransparency || appearance.surfaceStyle == .standard {
            Rectangle().fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        } else if appearance.surfaceStyle == .translucentGlass {
            // Smooth, uniform frosted Apple material across the entire grouped section
            ZStack {
                Rectangle().fill(.regularMaterial)
                if !appearance.useMeshBackdrop {
                    Rectangle().fill(
                        colorScheme == .dark
                            ? Color.white.opacity(0.025)
                            : Color.white.opacity(0.30)
                    )
                }
            }
        } else {
            // Liquid Glass: seamless crystalline ultra-thin material with a whisper-soft uniform
            // accent refraction and zero vertical gradient so consecutive rows merge cleanly
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(
                    appearance.effectiveAccentColor.opacity(colorScheme == .dark ? 0.07 : 0.045)
                )
                Rectangle().fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.03)
                        : Color.white.opacity(0.48)
                )
            }
        }
    }
}

/// Applies seamless Standard / Translucent / Liquid Glass backgrounds and refined hairline
/// separators to grouped List / Form sections (respecting Reduce Transparency).
struct NativeAdaptiveRowBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    var customHighlight: Color? = nil

    private var separatorTint: Color? {
        guard !reduceTransparency, appearance.surfaceStyle != .standard else { return nil }
        return colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.08)
    }

    func body(content: Content) -> some View {
        content
            .listRowBackground(AdaptiveListRowSurface(customHighlight: customHighlight))
            .listRowSeparatorTint(separatorTint)
    }
}

// MARK: - Numeric Font & Density Modifiers

private struct AppAmountFontSizeModifier: ViewModifier {
    @Environment(\.appAppearance) private var appearance
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight, design: appearance.numberFontDesign.fontDesign))
            .monospacedDigit()
    }
}

private struct AppAmountTextStyleModifier: ViewModifier {
    @Environment(\.appAppearance) private var appearance
    let textStyle: Font.TextStyle
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content
            .font(.system(textStyle, design: appearance.numberFontDesign.fontDesign, weight: weight))
            .monospacedDigit()
    }
}

private struct AppRowDensityModifier: ViewModifier {
    @Environment(\.appAppearance) private var appearance

    func body(content: Content) -> some View {
        #if os(iOS)
        let vInset: CGFloat = appearance.listDensity == .compact ? 6 : 11
        content
            .listRowInsets(EdgeInsets(top: vInset, leading: 16, bottom: vInset, trailing: 16))
        #else
        content
            .padding(.vertical, appearance.listDensity.rowVerticalPadding)
        #endif
    }
}

// MARK: - View Extensions

extension View {
    @ViewBuilder
    func nativeGroupedListStyle() -> some View {
        #if os(iOS)
        self
            .listStyle(.insetGrouped)
            .appCanvasBackground()
        #else
        self
            .listStyle(.inset)
            .appCanvasBackground()
        #endif
    }

    func nativeGroupedFormStyle() -> some View {
        self
            .formStyle(.grouped)
            .appCanvasBackground()
    }

    func appCanvasBackground() -> some View {
        modifier(AppCanvasBackgroundModifier())
    }

    func nativeSurfaceCard(cornerRadius: CGFloat = 18, interactive: Bool = false) -> some View {
        modifier(NativeSurfaceCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func nativeAdaptiveRowBackground(highlight: Color? = nil) -> some View {
        modifier(NativeAdaptiveRowBackgroundModifier(customHighlight: highlight))
    }

    func appAmountFont(size: CGFloat, weight: Font.Weight = .bold) -> some View {
        modifier(AppAmountFontSizeModifier(size: size, weight: weight))
    }

    func appAmountFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .semibold) -> some View {
        modifier(AppAmountTextStyleModifier(textStyle: textStyle, weight: weight))
    }

    func appRowDensity() -> some View {
        modifier(AppRowDensityModifier())
    }

    func nativeSeparatorAlignedToText() -> some View {
        self.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}
