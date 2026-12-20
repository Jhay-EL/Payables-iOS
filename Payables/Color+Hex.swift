//
//  Color+Hex.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI

extension Color {
    init(hex: String) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 122, 255) // Default system blue
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    func toHex() -> String {
        #if canImport(UIKit)
        typealias NativeColor = UIColor
        #elseif canImport(AppKit)
        typealias NativeColor = NSColor
        #endif

        let native = NativeColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        #if canImport(UIKit)
        guard native.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "#007AFF"
        }
        #elseif canImport(AppKit)
        guard let rgbColor = native.usingColorSpace(.sRGB) else {
            return "#007AFF"
        }
        rgbColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif

        return String(format: "#%02lX%02lX%02lX",
                      lroundf(Float(red * 255)),
                      lroundf(Float(green * 255)),
                      lroundf(Float(blue * 255)))
    }

    /// Computes relative WCAG luminance (0 = black, 1 = white) for accessible foreground contrast.
    var relativeLuminance: Double {
        #if canImport(UIKit)
        typealias NativeColor = UIColor
        #elseif canImport(AppKit)
        typealias NativeColor = NSColor
        #endif

        let native = NativeColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0

        #if canImport(UIKit)
        guard native.getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0.5 }
        #elseif canImport(AppKit)
        guard let rgbColor = native.usingColorSpace(.sRGB) else { return 0.5 }
        rgbColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif

        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }

        return 0.2126 * linearize(Double(r)) + 0.7152 * linearize(Double(g)) + 0.0722 * linearize(Double(b))
    }

    /// High-contrast primary foreground color (white on dark/saturated backgrounds, dark ink on light backgrounds).
    var contrastingForegroundColor: Color {
        relativeLuminance > 0.42 ? Color(red: 0.09, green: 0.10, blue: 0.12) : .white
    }

    /// Secondary foreground color with comfortable legibility on top of this color.
    var secondaryContrastingForegroundColor: Color {
        contrastingForegroundColor.opacity(relativeLuminance > 0.42 ? 0.72 : 0.82)
    }

    /// Returns a legible version of this brand color for foreground accents, pills, and indicators
    /// in the active color scheme (prevents pure black vanishing in Dark Mode or pure white in Light Mode).
    func adaptiveBrandAccent(for colorScheme: ColorScheme) -> Color {
        let lum = relativeLuminance
        if colorScheme == .dark && lum < 0.045 {
            return Color(white: 0.74)
        }
        if colorScheme == .light && lum > 0.86 {
            return Color(white: 0.34)
        }
        return self
    }

    /// Returns a brand color suitable for soft ambient glows and row washes in the active color scheme.
    func adaptiveBrandWash(for colorScheme: ColorScheme) -> Color {
        let lum = relativeLuminance
        if colorScheme == .dark && lum < 0.03 {
            return Color(white: 0.55)
        }
        if colorScheme == .light && lum > 0.90 {
            return Color(white: 0.45)
        }
        return self
    }

    // MARK: - Multiplatform Grouped Backgrounds

    enum ColorType {
        case systemGroupedBackground
        case secondarySystemGroupedBackground

        #if canImport(UIKit)
        var uiColor: UIColor {
            switch self {
            case .systemGroupedBackground: return .systemGroupedBackground
            case .secondarySystemGroupedBackground: return .secondarySystemGroupedBackground
            }
        }
        #elseif canImport(AppKit)
        var nsColor: NSColor {
            switch self {
            case .systemGroupedBackground: return .windowBackgroundColor
            case .secondarySystemGroupedBackground: return .controlBackgroundColor
            }
        }
        #endif
    }

    init(nsColorOrUIColor: ColorType) {
        #if canImport(UIKit)
        self.init(uiColor: nsColorOrUIColor.uiColor)
        #elseif canImport(AppKit)
        self.init(nsColor: nsColorOrUIColor.nsColor)
        #endif
    }
}
