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

// MARK: - Generated Brand Preview Card (Apple Intelligence)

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
