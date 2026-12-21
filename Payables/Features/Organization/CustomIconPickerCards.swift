//
//  CustomIconPickerCards.swift
//  Payables
//

import SwiftUI

struct FlattenedLogoVariation: Identifiable {
    let id: String
    let brandName: String
    let domain: String
    let logoType: String
    let logoTheme: String
    let logoFormat: String
    let logoURLString: String
    let brandColorHexes: [String]
}


// MARK: - Logo Variation Card

struct LogoVariationCardView: View {
    let variation: FlattenedLogoVariation
    let isDownloading: Bool
    let colorScheme: ColorScheme
    let onTap: () -> Void

    private var previewBackdropColor: Color {
        let isDark = colorScheme == .dark
        let theme = variation.logoTheme.lowercased()
        if isDark && theme == "light" {
            return Color(hex: "#EAEFF8")
        } else if !isDark && theme == "dark" {
            return Color(hex: "#1C212C")
        } else {
            return Color.secondary.opacity(0.12)
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(previewBackdropColor)

                    if let url = URL(string: variation.logoURLString) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(14)
                            case .failure:
                                Image(systemName: "photo")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            case .empty:
                                ProgressView()
                                    .controlSize(.small)
                            @unknown default:
                                EmptyView()
                            }
                        }
                    }

                    if isDownloading {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.ultraThinMaterial)
                        ProgressView()
                    }
                }
                .frame(height: 112)
                .frame(maxWidth: .infinity)

                Text(variation.brandName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(variation.logoType.capitalized) • \(variation.logoTheme.capitalized)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(variation.logoFormat.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(10)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .desktopHoverCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - theSVG Offline Catalog Card

struct TheSVGVariantItem: Identifiable, Hashable {
    let brand: TheSVGBrand
    let variant: String
    let isBrandSummaryCard: Bool

    var id: String { "\(brand.slug)/\(variant)\(isBrandSummaryCard ? "_summary" : "")" }

    var variantDisplayName: String {
        switch variant.lowercased() {
        case "default": return "Default"
        case "color": return "Color"
        case "dark": return "Dark"
        case "light": return "Light"
        case "mono": return "Mono"
        case "wordmark": return "Wordmark"
        case "wordmarklight": return "Wordmark Light"
        case "wordmarkdark": return "Wordmark Dark"
        default: return variant.capitalized
        }
    }
}

struct TheSVGVariantCardView: View {
    let item: TheSVGVariantItem
    let isSaving: Bool
    let colorScheme: ColorScheme
    let onTap: () -> Void

    @State private var renderedImage: PlatformImage? = nil
    @State private var renderedMetrics: CustomIconVisualMetrics? = nil

    private var cacheKey: String {
        "thesvg_\(item.brand.slug)_\(item.variant)"
    }

    private var renderCurrentColorHex: String? {
        let lower = item.variant.lowercased()
        if lower == "mono" {
            return colorScheme == .dark ? "#FFFFFF" : "#111111"
        }
        return nil
    }

    private var previewBackdropColor: Color {
        let lower = item.variant.lowercased()
        let isDark = colorScheme == .dark
        if isDark && (lower == "light" || lower == "wordmarklight") {
            return Color(hex: "#EAEFF8")
        }
        if !isDark && (lower == "dark" || lower == "wordmarkdark") {
            return Color(hex: "#1C212C")
        }
        if let metrics = renderedMetrics {
            if isDark && metrics.needsLightBackingInDarkMode {
                return Color(hex: "#EAEFF8")
            }
            if !isDark && metrics.needsDarkBackingInLightMode {
                return Color(hex: "#1C212C")
            }
        }
        return Color.secondary.opacity(0.12)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(previewBackdropColor)

                    if let image = renderedImage {
                        #if canImport(UIKit)
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(14)
                        #elseif canImport(AppKit)
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(14)
                        #endif
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }

                    if isSaving {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.ultraThinMaterial)
                        ProgressView()
                    }
                }
                .frame(height: 112)
                .frame(maxWidth: .infinity)

                HStack(spacing: 6) {
                    if let hex = item.brand.normalizedHexColor {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 9, height: 9)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
                            )
                    }
                    Text(item.brand.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    if item.isBrandSummaryCard && item.brand.variants.count > 1 {
                        Text("\(item.brand.variants.count) variants")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(item.variantDisplayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text("SVG")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(10)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .desktopHoverCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
        .task(id: "\(cacheKey)_\(colorScheme == .dark ? "d" : "l")") {
            let colorHex = renderCurrentColorHex
            if let cached = SVGRasterizer.shared.cachedImage(
                cacheKey: cacheKey,
                pixelSize: 128,
                currentColorHex: colorHex
            ) {
                renderedImage = cached
                if renderedMetrics == nil {
                    renderedMetrics = CustomIconsStore.analyzeImage(cached)
                }
                return
            }
            let slug = item.brand.slug
            let variant = item.variant
            guard let svg = await Task.detached(priority: .userInitiated, operation: {
                TheSVGCatalogService.shared.loadSVGString(slug: slug, variant: variant)
            }).value else {
                return
            }
            guard !Task.isCancelled else { return }
            let image = await SVGRasterizer.shared.renderImage(
                svgString: svg,
                cacheKey: cacheKey,
                pixelSize: 128,
                currentColorHex: colorHex
            )
            if !Task.isCancelled {
                renderedImage = image
                renderedMetrics = image.map { CustomIconsStore.analyzeImage($0) }
            }
        }
    }
}

// MARK: - Generated Brand Preview Card (Legacy)

struct GeneratedBrandPreviewCard: View {
    let preview: GeneratedBrandIconPreview
    let brandName: String
    let onTap: () -> Void

    private var previewImage: PlatformImage? {
        PlatformImage(data: preview.imageData)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.1))

                    if let image = previewImage {
                        #if canImport(UIKit)
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(12)
                        #elseif canImport(AppKit)
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(12)
                        #endif
                    }
                }
                .frame(height: 112)
                .frame(maxWidth: .infinity)

                Text(brandName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(preview.style.rawValue)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("AI")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(10)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .desktopHoverCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}
