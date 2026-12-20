//
//  AppAppearanceManager.swift
//  Payables
//
//  Centralized Apple-native per-user appearance customization manager.
//  Persists theme mode, accent color, MeshGradient backdrop, surface & badge glass
//  styles, numeric typography design, list density, and default launch tab.
//

import SwiftUI
import Observation

// MARK: - Theme Mode

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var fullDisplayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light Mode"
        case .dark: return "Dark Mode"
        }
    }

    var subtitle: String {
        switch self {
        case .system: return "Match your device appearance"
        case .light: return "Always use a light appearance"
        case .dark: return "Always use a dark appearance"
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Accent Color Mode & Curated Swatches

enum AppAccentColorMode: String, CaseIterable, Identifiable {
    case systemDefault = "default"
    case preset = "preset"
    case custom = "custom"

    var id: String { rawValue }
}

enum AppAccentPreset: String, CaseIterable, Identifiable {
    case cobalt = "cobalt"
    case indigo = "indigo"
    case emerald = "emerald"
    case teal = "teal"
    case violet = "violet"
    case sunset = "sunset"
    case rose = "rose"
    case amber = "amber"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cobalt: return "Cobalt"
        case .indigo: return "Indigo"
        case .emerald: return "Emerald"
        case .teal: return "Teal"
        case .violet: return "Violet"
        case .sunset: return "Sunset"
        case .rose: return "Rose"
        case .amber: return "Amber"
        }
    }

    var hex: String {
        switch self {
        case .cobalt: return "#3B82F6"
        case .indigo: return "#5856D6"
        case .emerald: return "#10B981"
        case .teal: return "#06B6D4"
        case .violet: return "#7C3AED"
        case .sunset: return "#F97316"
        case .rose: return "#EC4899"
        case .amber: return "#F59E0B"
        }
    }

    var color: Color {
        Color(hex: hex)
    }

    /// Matching companion colors used by the Adaptive MeshGradient backdrop.
    var secondaryMeshHex: String {
        switch self {
        case .cobalt: return "#06B6D4"
        case .indigo: return "#8B5CF6"
        case .emerald: return "#14B8A6"
        case .teal: return "#38BDF8"
        case .violet: return "#C084FC"
        case .sunset: return "#FB7185"
        case .rose: return "#F472B6"
        case .amber: return "#F97316"
        }
    }

    var tertiaryMeshHex: String {
        switch self {
        case .cobalt: return "#6366F1"
        case .indigo: return "#3B82F6"
        case .emerald: return "#34D399"
        case .teal: return "#2DD4BF"
        case .violet: return "#818CF8"
        case .sunset: return "#FBBF24"
        case .rose: return "#A855F7"
        case .amber: return "#FACC15"
        }
    }
}

// MARK: - Ambient MeshGradient Backdrop Presets (Matching Android Payables)

enum AppGradientPreset: String, CaseIterable, Identifiable {
    case adaptive = "Adaptive"
    case ocean = "Ocean"
    case aurora = "Aurora"
    case sunset = "Sunset"
    case violet = "Violet"
    case rose = "Rose"

    var id: String { rawValue }

    var displayName: String { rawValue }

    var activeLabel: String { "\(rawValue) Mesh" }

    /// Standard 3×3 control points for Apple SwiftUI `MeshGradient`.
    static let meshPoints: [SIMD2<Float>] = [
        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
        [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
    ]

    /// Returns 9 calibrated sRGB colors for a 3×3 `MeshGradient` in either Light or Dark mode.
    /// Designed to remain atmospheric and legible behind grouped content and Liquid Glass surfaces.
    func meshColors(
        for colorScheme: ColorScheme,
        accentColor: Color,
        forSwatchPreview: Bool = false
    ) -> [Color] {
        let isDark = (colorScheme == .dark)
        let base: Color = isDark
            ? Color(red: 0.055, green: 0.062, blue: 0.088)
            : Color(red: 0.960, green: 0.966, blue: 0.985)

        let (topStart, upperEnd, bottomEnd): (Color, Color, Color)
        switch self {
        case .adaptive:
            if isDark {
                let boost = forSwatchPreview ? 2.1 : 1.0
                topStart = accentColor.opacity(min(0.55, 0.24 * boost))
                upperEnd = accentColor.opacity(min(0.42, 0.16 * boost))
                bottomEnd = accentColor.opacity(min(0.32, 0.11 * boost))
            } else {
                topStart = accentColor.opacity(forSwatchPreview ? 0.44 : 0.24)
                upperEnd = accentColor.opacity(forSwatchPreview ? 0.30 : 0.16)
                bottomEnd = accentColor.opacity(forSwatchPreview ? 0.22 : 0.10)
            }
        case .ocean:
            if isDark {
                let boost = forSwatchPreview ? 2.2 : 1.0
                topStart = Color(hex: "#38BDF8").opacity(min(0.58, 0.24 * boost))
                upperEnd = Color(hex: "#2DD4BF").opacity(min(0.44, 0.17 * boost))
                bottomEnd = Color(hex: "#3B82F6").opacity(min(0.34, 0.12 * boost))
            } else {
                topStart = Color(hex: "#7DD3FC").opacity(forSwatchPreview ? 0.62 : 0.34)
                upperEnd = Color(hex: "#67E8F9").opacity(forSwatchPreview ? 0.48 : 0.24)
                bottomEnd = Color(hex: "#93C5FD").opacity(forSwatchPreview ? 0.38 : 0.18)
            }
        case .aurora:
            if isDark {
                let boost = forSwatchPreview ? 2.2 : 1.0
                topStart = Color(hex: "#34D399").opacity(min(0.56, 0.23 * boost))
                upperEnd = Color(hex: "#818CF8").opacity(min(0.44, 0.17 * boost))
                bottomEnd = Color(hex: "#22D3EE").opacity(min(0.32, 0.11 * boost))
            } else {
                topStart = Color(hex: "#6EE7B7").opacity(forSwatchPreview ? 0.58 : 0.32)
                upperEnd = Color(hex: "#A5B4FC").opacity(forSwatchPreview ? 0.48 : 0.24)
                bottomEnd = Color(hex: "#5EEAD4").opacity(forSwatchPreview ? 0.36 : 0.18)
            }
        case .sunset:
            if isDark {
                let boost = forSwatchPreview ? 2.2 : 1.0
                topStart = Color(hex: "#FB923C").opacity(min(0.56, 0.24 * boost))
                upperEnd = Color(hex: "#F472B6").opacity(min(0.44, 0.17 * boost))
                bottomEnd = Color(hex: "#FBBF24").opacity(min(0.32, 0.11 * boost))
            } else {
                topStart = Color(hex: "#FDBA74").opacity(forSwatchPreview ? 0.62 : 0.34)
                upperEnd = Color(hex: "#FDA4AF").opacity(forSwatchPreview ? 0.48 : 0.24)
                bottomEnd = Color(hex: "#FDE047").opacity(forSwatchPreview ? 0.36 : 0.16)
            }
        case .violet:
            if isDark {
                let boost = forSwatchPreview ? 2.2 : 1.0
                topStart = Color(hex: "#A78BFA").opacity(min(0.58, 0.25 * boost))
                upperEnd = Color(hex: "#C084FC").opacity(min(0.44, 0.17 * boost))
                bottomEnd = Color(hex: "#818CF8").opacity(min(0.34, 0.12 * boost))
            } else {
                topStart = Color(hex: "#C4B5FD").opacity(forSwatchPreview ? 0.62 : 0.34)
                upperEnd = Color(hex: "#D8B4FE").opacity(forSwatchPreview ? 0.48 : 0.24)
                bottomEnd = Color(hex: "#A5B4FC").opacity(forSwatchPreview ? 0.38 : 0.18)
            }
        case .rose:
            if isDark {
                let boost = forSwatchPreview ? 2.2 : 1.0
                topStart = Color(hex: "#F472B6").opacity(min(0.56, 0.24 * boost))
                upperEnd = Color(hex: "#FB7185").opacity(min(0.44, 0.17 * boost))
                bottomEnd = Color(hex: "#C084FC").opacity(min(0.32, 0.11 * boost))
            } else {
                topStart = Color(hex: "#F9A8D4").opacity(forSwatchPreview ? 0.62 : 0.34)
                upperEnd = Color(hex: "#FDA4AF").opacity(forSwatchPreview ? 0.48 : 0.24)
                bottomEnd = Color(hex: "#D8B4FE").opacity(forSwatchPreview ? 0.36 : 0.18)
            }
        }

        // Blend glow accents over solid base so MeshGradient interpolates smoothly without dark alpha artifacts.
        let topLeft = Color.blendOver(base: base, foreground: topStart)
        let topMid = Color.blendOver(base: base, foreground: topStart.opacity(0.65))
        let topRight = Color.blendOver(base: base, foreground: upperEnd)
        let midLeft = Color.blendOver(base: base, foreground: topStart.opacity(0.35))
        let center = base
        let midRight = Color.blendOver(base: base, foreground: upperEnd.opacity(0.45))
        let botLeft = base
        let botMid = Color.blendOver(base: base, foreground: bottomEnd.opacity(0.55))
        let botRight = Color.blendOver(base: base, foreground: bottomEnd)

        return [
            topLeft, topMid, topRight,
            midLeft, center, midRight,
            botLeft, botMid, botRight,
        ]
    }
}

// MARK: - Surface & Glass Style (Apple-Optimized)

enum AppSurfaceStyle: String, CaseIterable, Identifiable {
    case standard = "standard"
    case translucentGlass = "translucent"
    case liquidGlass = "liquidGlass"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "Standard"
        case .translucentGlass: return "Translucent"
        case .liquidGlass: return "Liquid Glass"
        }
    }

    var description: String {
        switch self {
        case .standard:
            return "Crisp opaque Apple grouped surfaces with maximum readability."
        case .translucentGlass:
            return "Frosted Apple materials that softly blend with your Ambient Mesh backdrop."
        case .liquidGlass:
            return "iOS 26 specular Liquid Glass on hero cards and translucent grouped surfaces."
        }
    }
}

// MARK: - Icon Badge Style

enum AppIconBadgeStyle: String, CaseIterable, Identifiable {
    case gradient = "gradient"
    case tintedGlass = "tinted"
    case monochrome = "monochrome"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gradient: return "Gradient"
        case .tintedGlass: return "Tinted"
        case .monochrome: return "Mono"
        }
    }
}

// MARK: - Numeric Typography Design

enum AppNumberFontDesign: String, CaseIterable, Identifiable {
    case standard = "standard"
    case rounded = "rounded"
    case monospaced = "monospaced"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "Standard"
        case .rounded: return "Rounded"
        case .monospaced: return "Mono"
        }
    }

    var fontDesign: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .monospaced: return .monospaced
        }
    }
}

// MARK: - List Density

enum AppListDensity: String, CaseIterable, Identifiable {
    case comfortable = "comfortable"
    case compact = "compact"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .comfortable: return "Comfortable"
        case .compact: return "Compact"
        }
    }

    var minRowHeight: CGFloat {
        switch self {
        case .comfortable: return 44
        case .compact: return 36
        }
    }

    var rowVerticalPadding: CGFloat {
        switch self {
        case .comfortable: return 4
        case .compact: return 0
        }
    }
}

// MARK: - Default Launch Tab

enum AppLaunchTab: String, CaseIterable, Identifiable {
    case dashboard = "dashboard"
    case payables = "payables"
    case insights = "insights"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .payables: return "Payables"
        case .insights: return "Insights"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .payables: return "list.bullet.rectangle.portrait.fill"
        case .insights: return "chart.pie.fill"
        }
    }
}

// MARK: - Appearance Manager

@Observable
final class AppAppearanceManager {
    static let shared = AppAppearanceManager()

    private let defaults: UserDefaults

    private enum Keys {
        static let themeMode = "appThemeMode"
        static let accentMode = "appAccentColorMode"
        static let accentPreset = "appAccentPreset"
        static let customAccentHex = "appCustomAccentHex"
        static let useMeshBackdrop = "appUseMeshBackdrop"
        static let gradientPreset = "appGradientPreset"
        static let surfaceStyle = "appSurfaceStyle"
        static let badgeStyle = "appIconBadgeStyle"
        static let numberFontDesign = "appNumberFontDesign"
        static let listDensity = "appListDensity"
        static let defaultLaunchTab = "appDefaultLaunchTab"
    }

    static let defaultAccentHex = "#007AFF"

    var themeMode: AppThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Keys.themeMode) }
    }

    var accentMode: AppAccentColorMode {
        didSet { defaults.set(accentMode.rawValue, forKey: Keys.accentMode) }
    }

    var accentPreset: AppAccentPreset {
        didSet { defaults.set(accentPreset.rawValue, forKey: Keys.accentPreset) }
    }

    var customAccentHex: String {
        didSet { defaults.set(customAccentHex, forKey: Keys.customAccentHex) }
    }

    var useMeshBackdrop: Bool {
        didSet { defaults.set(useMeshBackdrop, forKey: Keys.useMeshBackdrop) }
    }

    var gradientPreset: AppGradientPreset {
        didSet { defaults.set(gradientPreset.rawValue, forKey: Keys.gradientPreset) }
    }

    var surfaceStyle: AppSurfaceStyle {
        didSet { defaults.set(surfaceStyle.rawValue, forKey: Keys.surfaceStyle) }
    }

    var badgeStyle: AppIconBadgeStyle {
        didSet { defaults.set(badgeStyle.rawValue, forKey: Keys.badgeStyle) }
    }

    var numberFontDesign: AppNumberFontDesign {
        didSet { defaults.set(numberFontDesign.rawValue, forKey: Keys.numberFontDesign) }
    }

    var listDensity: AppListDensity {
        didSet { defaults.set(listDensity.rawValue, forKey: Keys.listDensity) }
    }

    var defaultLaunchTab: AppLaunchTab {
        didSet { defaults.set(defaultLaunchTab.rawValue, forKey: Keys.defaultLaunchTab) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.themeMode = AppThemeMode(rawValue: defaults.string(forKey: Keys.themeMode) ?? "") ?? .system
        self.accentMode = AppAccentColorMode(rawValue: defaults.string(forKey: Keys.accentMode) ?? "") ?? .systemDefault
        self.accentPreset = AppAccentPreset(rawValue: defaults.string(forKey: Keys.accentPreset) ?? "") ?? .cobalt
        self.customAccentHex = defaults.string(forKey: Keys.customAccentHex) ?? AppAccentPreset.cobalt.hex
        self.useMeshBackdrop = defaults.bool(forKey: Keys.useMeshBackdrop)
        self.gradientPreset = AppGradientPreset(rawValue: defaults.string(forKey: Keys.gradientPreset) ?? "") ?? .adaptive
        self.surfaceStyle = AppSurfaceStyle(rawValue: defaults.string(forKey: Keys.surfaceStyle) ?? "") ?? .standard
        self.badgeStyle = AppIconBadgeStyle(rawValue: defaults.string(forKey: Keys.badgeStyle) ?? "") ?? .gradient
        self.numberFontDesign = AppNumberFontDesign(rawValue: defaults.string(forKey: Keys.numberFontDesign) ?? "") ?? .rounded
        self.listDensity = AppListDensity(rawValue: defaults.string(forKey: Keys.listDensity) ?? "") ?? .comfortable
        self.defaultLaunchTab = AppLaunchTab(rawValue: defaults.string(forKey: Keys.defaultLaunchTab) ?? "") ?? .dashboard
    }

    // MARK: - Derived Properties

    /// The resolved app-wide accent color.
    var effectiveAccentColor: Color {
        switch accentMode {
        case .systemDefault:
            return Color(hex: Self.defaultAccentHex)
        case .preset:
            return accentPreset.color
        case .custom:
            return Color(hex: customAccentHex)
        }
    }

    /// Human-readable label of the active accent color.
    var activeAccentLabel: String {
        switch accentMode {
        case .systemDefault:
            return "Default Blue"
        case .preset:
            return accentPreset.displayName
        case .custom:
            return customAccentHex.uppercased()
        }
    }

    /// Compact summary shown in SettingsView's Appearance row.
    var settingsSummaryLabel: String {
        switch accentMode {
        case .systemDefault:
            return themeMode.displayName
        case .preset:
            return "\(themeMode.displayName) · \(accentPreset.displayName)"
        case .custom:
            return "\(themeMode.displayName) · Custom"
        }
    }

    /// Returns true if any appearance customization differs from Apple defaults.
    var isCustomized: Bool {
        themeMode != .system ||
        accentMode != .systemDefault ||
        useMeshBackdrop != false ||
        gradientPreset != .adaptive ||
        surfaceStyle != .standard ||
        badgeStyle != .gradient ||
        numberFontDesign != .rounded ||
        listDensity != .comfortable ||
        defaultLaunchTab != .dashboard
    }

    func selectPresetAccent(_ preset: AppAccentPreset) {
        accentPreset = preset
        accentMode = .preset
    }

    func selectCustomAccent(hex: String) {
        let normalized = hex.uppercased()
        customAccentHex = normalized
        if let match = AppAccentPreset.allCases.first(where: { $0.hex.uppercased() == normalized }) {
            accentPreset = match
            accentMode = .preset
        } else {
            accentMode = .custom
        }
    }

    func resetToDefaults() {
        themeMode = .system
        accentMode = .systemDefault
        accentPreset = .cobalt
        customAccentHex = AppAccentPreset.cobalt.hex
        useMeshBackdrop = false
        gradientPreset = .adaptive
        surfaceStyle = .standard
        badgeStyle = .gradient
        numberFontDesign = .rounded
        listDensity = .comfortable
        defaultLaunchTab = .dashboard
    }
}

// MARK: - SwiftUI Environment Key

extension EnvironmentValues {
    @Entry var appAppearance: AppAppearanceManager = AppAppearanceManager.shared
}

// MARK: - Color Alpha Compositing Helper for MeshGradient

private extension Color {
    /// Composites `foreground` over opaque `base` in sRGB so `MeshGradient` receives opaque stops.
    static func blendOver(base: Color, foreground: Color) -> Color {
        let b = base.rgbaComponents
        let f = foreground.rgbaComponents
        let a = max(0.0, min(1.0, f.a))
        return Color(
            .sRGB,
            red: f.r * a + b.r * (1.0 - a),
            green: f.g * a + b.g * (1.0 - a),
            blue: f.b * a + b.b * (1.0 - a),
            opacity: 1.0
        )
    }

    var rgbaComponents: (r: Double, g: Double, b: Double, a: Double) {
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
        guard let srgb = native.usingColorSpace(.sRGB) else {
            return (0, 0, 0, 1)
        }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #else
        return (0, 0, 0, 1)
        #endif
    }
}
