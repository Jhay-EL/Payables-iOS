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

    /// Extracts normalized sRGB RGBA components (`0...1`) across UIKit and AppKit.
    var srgbComponents: (r: Double, g: Double, b: Double, a: Double) {
        #if canImport(UIKit)
        let native = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard native.getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return (0, 0, 0, 1)
        }
        return (Double(r), Double(g), Double(b), Double(a))
        #elseif canImport(AppKit)
        let native = NSColor(self)
        guard let rgbColor = native.usingColorSpace(.sRGB) else {
            return (0, 0, 0, 1)
        }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgbColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #else
        return (0, 0, 0, 1)
        #endif
    }

    /// Extracts normalized HSB components (`0...1`) in sRGB across UIKit and AppKit.
    var hsbComponents: (hue: Double, saturation: Double, brightness: Double, alpha: Double) {
        #if canImport(UIKit)
        let native = UIColor(self)
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if native.getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
            return (Double(h), Double(s), Double(b), Double(a))
        }
        #elseif canImport(AppKit)
        let native = NSColor(self)
        if let rgbColor = native.usingColorSpace(.sRGB) {
            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            rgbColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (Double(h), Double(s), Double(b), Double(a))
        }
        #endif
        let rgb = srgbComponents
        let maxC = max(rgb.r, rgb.g, rgb.b)
        let minC = min(rgb.r, rgb.g, rgb.b)
        let delta = maxC - minC
        let brightness = maxC
        let saturation = maxC > 0 ? delta / maxC : 0
        var hue: Double = 0
        if delta > 0.0001 {
            if maxC == rgb.r {
                hue = ((rgb.g - rgb.b) / delta).truncatingRemainder(dividingBy: 6) / 6
            } else if maxC == rgb.g {
                hue = ((rgb.b - rgb.r) / delta + 2) / 6
            } else {
                hue = ((rgb.r - rgb.g) / delta + 4) / 6
            }
            if hue < 0 { hue += 1 }
        }
        return (hue, saturation, brightness, rgb.a)
    }

    /// Composites a semi-transparent foreground color over an opaque base color in sRGB
    /// so `MeshGradient` stops remain opaque and free of dark premultiplied-alpha fringes.
    static func composite(_ foreground: Color, over base: Color) -> Color {
        let b = base.srgbComponents
        let f = foreground.srgbComponents
        let a = max(0.0, min(1.0, f.a))
        return Color(
            .sRGB,
            red: f.r * a + b.r * (1.0 - a),
            green: f.g * a + b.g * (1.0 - a),
            blue: f.b * a + b.b * (1.0 - a),
            opacity: 1.0
        )
    }

    /// Returns a legible version of this brand color for foreground accents, pills, and indicators
    /// in the active color scheme (prevents pure black vanishing in Dark Mode or pale/white colors in Light Mode).
    func adaptiveBrandAccent(for colorScheme: ColorScheme) -> Color {
        let lum = relativeLuminance
        let hsb = hsbComponents
        if colorScheme == .dark {
            if lum < 0.045 {
                if hsb.saturation >= 0.18 {
                    return Color(
                        hue: hsb.hue,
                        saturation: min(hsb.saturation, 0.78),
                        brightness: 0.72
                    )
                }
                return Color(white: 0.74)
            }
            return self
        } else {
            if lum > 0.86 && hsb.saturation < 0.18 {
                return Color(white: 0.34)
            }
            // High-luminance chromatic colors (e.g. bright yellow, lime, cyan) need deeper
            // tone in Light Mode so status badges and toolbar buttons stay crisp and legible.
            if lum > 0.52 && hsb.saturation >= 0.18 {
                return Color(
                    hue: hsb.hue,
                    saturation: min(1.0, hsb.saturation * 1.08),
                    brightness: max(0.46, hsb.brightness * 0.64)
                )
            }
            return self
        }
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
