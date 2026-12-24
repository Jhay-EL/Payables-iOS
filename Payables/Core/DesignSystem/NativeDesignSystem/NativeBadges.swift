//
//  NativeBadges.swift
//  Payables
//

import SwiftUI

// MARK: - Adaptive Icon Badge

struct NativeIconBadge: View {
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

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
        let adaptiveTint = resolvedTint.adaptiveBrandAccent(for: colorScheme)

        ZStack {
            switch appearance.badgeStyle {
            case .gradient:
                shape
                    .fill(resolvedTint.gradient)

                NativeSymbolImage(name: systemName, size: symbolSize, weight: .semibold)
                    .foregroundStyle(resolvedTint.contrastingForegroundColor)

            case .tintedGlass:
                shape
                    .fill(adaptiveTint.opacity(0.16))
                    .overlay(
                        shape
                            .strokeBorder(adaptiveTint.opacity(0.32), lineWidth: 0.75)
                    )

                NativeSymbolImage(name: systemName, size: symbolSize, weight: .semibold)
                    .foregroundStyle(adaptiveTint)

            case .monochrome:
                shape
                    .fill(Color.primary.opacity(0.09))

                NativeSymbolImage(name: systemName, size: symbolSize, weight: .semibold)
                    .foregroundStyle(.primary.opacity(0.88))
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
    @Environment(\.colorScheme) private var colorScheme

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
        let adaptiveTint = resolvedTint.adaptiveBrandAccent(for: colorScheme)

        ZStack {
            switch appearance.badgeStyle {
            case .gradient:
                shape
                    .fill(resolvedTint.gradient)

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 2)
                    .foregroundStyle(resolvedTint.contrastingForegroundColor)

            case .tintedGlass:
                shape
                    .fill(adaptiveTint.opacity(0.16))
                    .overlay(
                        shape
                            .strokeBorder(adaptiveTint.opacity(0.32), lineWidth: 0.75)
                    )

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 2)
                    .foregroundStyle(adaptiveTint)

            case .monochrome:
                shape
                    .fill(Color.primary.opacity(0.09))

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 2)
                    .foregroundStyle(.primary.opacity(0.88))
            }
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.2), value: appearance.badgeStyle)
    }
}

struct NativePayableIconBadge: View {
    enum Presentation {
        case row
        case hero
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    let iconName: String
    let customIconFileName: String?
    var customIconData: Data? = nil
    let tint: Color
    var size: CGFloat = NativeMetrics.payableRowIconSize
    var cornerRadius: CGFloat = NativeMetrics.payableRowIconCornerRadius
    var presentation: Presentation = .row

    private var resolvedImage: PlatformImage? {
        if let cached = CustomIconsStore.shared.loadImage(fileName: customIconFileName) {
            return cached
        }
        return CustomIconsStore.shared.loadImage(fromData: customIconData)
    }

    var body: some View {
        if let image = resolvedImage {
            let metrics = CustomIconsStore.shared.visualMetrics(
                for: customIconFileName,
                fallbackData: customIconData,
                fallbackImage: image
            )
            customImageBadge(image: image, metrics: metrics)
        } else {
            symbolBadge
        }
    }

    @ViewBuilder
    private func customImageBadge(image: PlatformImage, metrics: CustomIconVisualMetrics) -> some View {
        if metrics.hasTransparentEdges {
            // Transparent brand logos float containerless without clipped corners,
            // only adding a subtle adaptive backing plate if monochrome dark/light ink would vanish.
            let needsLightPlate = (colorScheme == .dark && metrics.needsLightBackingInDarkMode)
            let needsDarkPlate = (colorScheme == .light && metrics.needsDarkBackingInLightMode)
            let needsContrastPlate = needsLightPlate || needsDarkPlate
            let plateColor: Color = needsLightPlate ? Color.white.opacity(0.92) : Color(hex: "#1C212C")

            if presentation == .hero {
                let targetMaxWidth = metrics.isWideWordmark ? size * 2.2 : size * 1.35
                let plateShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

                if needsContrastPlate {
                    platformImage(image)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.18)
                        .frame(minWidth: size, maxWidth: targetMaxWidth, minHeight: size, maxHeight: size)
                        .background(plateShape.fill(plateColor))
                        .overlay(
                            plateShape.strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.08),
                                lineWidth: 0.75
                            )
                        )
                        .shadow(color: tint.opacity(0.24), radius: 14, y: 5)
                } else {
                    platformImage(image)
                        .resizable()
                        .scaledToFit()
                        .frame(minWidth: size * 0.75, maxWidth: targetMaxWidth, maxHeight: size)
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.12),
                            radius: 8,
                            y: 3
                        )
                }
            } else {
                // Row / compact presentation: preserve consistent width for crisp text alignment
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                if needsContrastPlate {
                    ZStack {
                        shape.fill(plateColor)
                        platformImage(image)
                            .resizable()
                            .scaledToFit()
                            .padding(size * 0.15)
                    }
                    .frame(width: size, height: size)
                    .overlay(
                        shape.strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.08),
                            lineWidth: 0.5
                        )
                    )
                } else {
                    platformImage(image)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.06)
                        .frame(width: size, height: size)
                }
            }
        } else {
            // Opaque full-bleed app icon: clean continuous squircle with crisp separation hairline
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            platformImage(image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.10),
                        lineWidth: 0.6
                    )
                )
        }
    }

    private var symbolBadge: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let adaptiveAccent = tint.adaptiveBrandAccent(for: colorScheme)

        return ZStack {
            switch appearance.badgeStyle {
            case .gradient:
                shape.fill(tint.gradient)
                Image(systemName: iconName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(tint.contrastingForegroundColor)

            case .tintedGlass:
                shape
                    .fill(adaptiveAccent.opacity(colorScheme == .dark ? 0.22 : 0.15))
                    .overlay(
                        shape.strokeBorder(adaptiveAccent.opacity(0.36), lineWidth: 0.75)
                    )
                Image(systemName: iconName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(adaptiveAccent)

            case .monochrome:
                shape.fill(Color.primary.opacity(0.09))
                Image(systemName: iconName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.88))
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if appearance.badgeStyle == .gradient {
                shape.strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.08),
                    lineWidth: 0.5
                )
            }
        }
    }

    private func platformImage(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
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

