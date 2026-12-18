//
//  NativeDesignSystem.swift
//  Payables
//
//  Shared Apple-native metrics, icon badges, hero cards, and list modifiers
//  aligned with iOS/iPadOS/macOS Human Interface Guidelines.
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

struct NativeIconBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = NativeMetrics.rowIconSize
    var cornerRadius: CGFloat = NativeMetrics.rowIconCornerRadius
    var symbolSize: CGFloat = NativeMetrics.rowIconSymbolSize

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(tint.gradient)

            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(tint.contrastingForegroundColor)
        }
        .frame(width: size, height: size)
    }
}

struct NativeHeroIconBadge: View {
    let systemName: String
    let tint: Color

    var body: some View {
        NativeIconBadge(
            systemName: systemName,
            tint: tint,
            size: NativeMetrics.heroIconSize,
            cornerRadius: NativeMetrics.heroIconCornerRadius,
            symbolSize: 28
        )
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NativeHeroIconBadge(systemName: iconName, tint: tint)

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

extension View {
    @ViewBuilder
    func nativeGroupedListStyle() -> some View {
        #if os(iOS)
        self.listStyle(.insetGrouped)
        #else
        self.listStyle(.inset)
        #endif
    }

    func nativeSeparatorAlignedToText() -> some View {
        self.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}
