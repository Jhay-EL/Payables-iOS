//
//  NativeTypographyAndDensity.swift
//  Payables
//

import SwiftUI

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

// MARK: - Typography, Density & Layout View Extensions

extension View {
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
