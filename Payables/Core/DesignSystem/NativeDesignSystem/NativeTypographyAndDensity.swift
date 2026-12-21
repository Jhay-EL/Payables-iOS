//
//  NativeTypographyAndDensity.swift
//  Payables
//

import SwiftUI

// MARK: - Numeric Font & Density Modifiers

private struct AppAmountFontSizeModifier: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
    }
}

private struct AppAmountTextStyleModifier: ViewModifier {
    let textStyle: Font.TextStyle
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content
            .font(.system(textStyle, design: .rounded, weight: weight))
            .monospacedDigit()
    }
}

private struct AppRowDensityModifier: ViewModifier {
    @Environment(\.appAppearance) private var appearance
    let extraVerticalPadding: CGFloat

    func body(content: Content) -> some View {
        #if os(iOS)
        let baseVertical: CGFloat = appearance.listDensity == .compact
            ? NativeMetrics.listRowVerticalInsetCompact
            : NativeMetrics.listRowVerticalInsetComfortable
        let vInset: CGFloat = baseVertical + extraVerticalPadding
        content
            .listRowInsets(
                EdgeInsets(
                    top: vInset,
                    leading: NativeMetrics.listRowHorizontalInset,
                    bottom: vInset,
                    trailing: NativeMetrics.listRowHorizontalInset
                )
            )
        #else
        content
            .padding(.vertical, appearance.listDensity.rowVerticalPadding + extraVerticalPadding)
        #endif
    }
}

// MARK: - Typography, Density & Layout View Extensions

extension View {
    func appAmountFont(size: CGFloat, weight: Font.Weight = .bold) -> some View {
        modifier(AppAmountFontSizeModifier(size: size, weight: weight))
    }

    func appAmountFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .semibold) -> some View {
        modifier(AppAmountTextStyleModifier(textStyle: textStyle, weight: weight))
    }

    func appRowDensity(extraVerticalPadding: CGFloat = 0) -> some View {
        modifier(AppRowDensityModifier(extraVerticalPadding: extraVerticalPadding))
    }

    func nativeSeparatorAlignedToText() -> some View {
        self.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    @ViewBuilder
    func macOSSheetFrame(
        minWidth: CGFloat,
        idealWidth: CGFloat? = nil,
        minHeight: CGFloat,
        idealHeight: CGFloat? = nil
    ) -> some View {
        #if os(macOS)
        self.frame(
            minWidth: minWidth,
            idealWidth: idealWidth ?? minWidth,
            minHeight: minHeight,
            idealHeight: idealHeight ?? minHeight
        )
        #else
        self
        #endif
    }

    @ViewBuilder
    func macOSReadableWidth(_ maxWidth: CGFloat = 1180) -> some View {
        #if os(macOS)
        self
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        #else
        self
        #endif
    }
}
