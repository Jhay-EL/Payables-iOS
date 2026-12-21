//
//  AppearanceAndAppIconTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct AppearanceAndAppIconTests {

    @Test @MainActor func appAppearanceManagerPersistenceAndReset() {
        let suiteName = "PayablesAppearanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = AppAppearanceManager(defaults: defaults)
        #expect(manager.themeMode == .system)
        #expect(manager.accentMode == .systemDefault)
        #expect(manager.useMeshBackdrop == false)
        #expect(manager.surfaceStyle == .standard)
        #expect(manager.badgeStyle == .gradient)
        #expect(manager.listDensity == .comfortable)
        #expect(manager.defaultLaunchTab == .dashboard)
        #expect(!manager.isCustomized)

        manager.themeMode = .dark
        manager.selectPresetAccent(.violet)
        manager.useMeshBackdrop = true
        manager.gradientPreset = .aurora
        manager.surfaceStyle = .liquidGlass
        manager.badgeStyle = .tintedGlass
        manager.listDensity = .compact
        manager.defaultLaunchTab = .insights

        #expect(manager.isCustomized)
        #expect(manager.settingsSummaryLabel == "Dark · Violet")

        // Verify persistence across new manager instance backed by the same UserDefaults suite
        let reloaded = AppAppearanceManager(defaults: defaults)
        #expect(reloaded.themeMode == .dark)
        #expect(reloaded.accentMode == .preset)
        #expect(reloaded.accentPreset == .violet)
        #expect(reloaded.useMeshBackdrop == true)
        #expect(reloaded.gradientPreset == .aurora)
        #expect(reloaded.surfaceStyle == .liquidGlass)
        #expect(reloaded.badgeStyle == .tintedGlass)
        #expect(reloaded.listDensity == .compact)
        #expect(reloaded.defaultLaunchTab == .insights)

        // Custom non-preset hex switches accentMode to .custom
        reloaded.selectCustomAccent(hex: "#123456")
        #expect(reloaded.accentMode == .custom)
        #expect(reloaded.activeAccentLabel == "#123456")

        // Selecting a hex that matches a curated preset maps cleanly to .preset
        reloaded.selectCustomAccent(hex: AppAccentPreset.emerald.hex)
        #expect(reloaded.accentMode == .preset)
        #expect(reloaded.accentPreset == .emerald)

        // Reset restores all defaults
        reloaded.resetToDefaults()
        #expect(!reloaded.isCustomized)
        #expect(reloaded.themeMode == .system)
        #expect(reloaded.accentMode == .systemDefault)
        #expect(reloaded.useMeshBackdrop == false)
        #expect(reloaded.surfaceStyle == .standard)
        #expect(reloaded.badgeStyle == .gradient)
        #expect(reloaded.listDensity == .comfortable)
        #expect(reloaded.defaultLaunchTab == .dashboard)
    }

    @Test func appGradientPresetMeshColorsProduceNineStops() {
        #expect(AppGradientPreset.meshPoints.count == 9)
        for preset in AppGradientPreset.allCases {
            let lightColors = preset.meshColors(for: .light, accentColor: .blue)
            let darkColors = preset.meshColors(for: .dark, accentColor: .purple)
            let darkSwatch = preset.meshColors(for: .dark, accentColor: .purple, forSwatchPreview: true)
            #expect(lightColors.count == 9)
            #expect(darkColors.count == 9)
            #expect(darkSwatch.count == 9)
        }
    }

    @Test func appIconCatalogIntegrityAndAccentPairing() {
        #expect(AppIconOption.allCases.count == 12)
        #expect(AppIconOption.default.alternateIconName == nil)

        let alternates = AppIconOption.allCases.compactMap(\.alternateIconName)
        #expect(alternates.count == 11)
        #expect(Set(alternates).count == 11)

        let previews = AppIconOption.allCases.map(\.previewAssetName)
        #expect(Set(previews).count == 12)

        #expect(AppIconOption.fromAlternateIconName(nil) == .default)
        #expect(AppIconOption.fromAlternateIconName("AppIconGlassDark") == .glassDark)
        #expect(AppIconOption.fromAlternateIconName("AppIconEmerald") == .emerald)
        #expect(AppIconOption.fromAlternateIconName("UnknownIcon") == .default)

        #expect(AppIconOption.recommendedIcon(for: .emerald, isDark: false) == .emerald)
        #expect(AppIconOption.recommendedIcon(for: .violet, isDark: true) == .violet)
        #expect(AppIconOption.recommendedIcon(for: .sunset, isDark: false) == .sunset)
        #expect(AppIconOption.recommendedIcon(for: .rose, isDark: true) == .productRedDark)
    }

    @Test func payableBrandBleedPaletteAdaptsAcrossBrandColorsAndSchemes() {
        let expectedStopCount = PayableBrandBleedPalette.meshWidth * PayableBrandBleedPalette.meshHeight
        #expect(expectedStopCount == 12)
        #expect(PayableBrandBleedPalette.meshPoints.count == expectedStopCount)

        // Multi-color brand (e.g. Glovo yellow + teal) selects distinct companion color
        let glovoDark = PayableBrandBleedPalette(
            primaryColor: Color(hex: "#FFC244"),
            companionHexes: ["#FFC244", "#00A082", "#FFFFFF"],
            colorScheme: .dark
        )
        #expect(glovoDark.meshColors.count == expectedStopCount)
        #expect(glovoDark.usesCompanionBrandColor)
        #expect(glovoDark.meshColors.allSatisfy { $0.srgbComponents.a >= 0.99 })
        #expect(glovoDark.meshColors[1].relativeLuminance > glovoDark.baseCanvas.relativeLuminance)

        // Single-color brand falls back cleanly to an analogous companion hue
        let netflixLight = PayableBrandBleedPalette(
            primaryColor: Color(hex: "#E50914"),
            companionHexes: ["#000000", "#FFFFFF"],
            colorScheme: .light
        )
        #expect(netflixLight.meshColors.count == expectedStopCount)
        #expect(!netflixLight.usesCompanionBrandColor)
        #expect(netflixLight.meshColors.allSatisfy { $0.srgbComponents.a >= 0.99 })

        // Pure black brand in Dark Mode still produces a subtle luminous top sheen instead of flat black
        let uberDark = PayableBrandBleedPalette(
            primaryColor: Color(hex: "#000000"),
            companionHexes: [],
            colorScheme: .dark
        )
        #expect(uberDark.meshColors.count == expectedStopCount)
        #expect(uberDark.meshColors[1].relativeLuminance > uberDark.baseCanvas.relativeLuminance)

        // Pure white brand in Light Mode produces a soft tinted top bleed distinguishable from base
        let whiteLight = PayableBrandBleedPalette(
            primaryColor: Color(hex: "#FFFFFF"),
            companionHexes: [],
            colorScheme: .light
        )
        #expect(whiteLight.meshColors.count == expectedStopCount)
        #expect(whiteLight.meshColors[1].relativeLuminance < whiteLight.baseCanvas.relativeLuminance)

        // Bright yellow foreground accent deepens in Light Mode for legibility
        let brightYellow = Color(hex: "#FFC244")
        let lightAccent = brightYellow.adaptiveBrandAccent(for: .light)
        #expect(lightAccent.relativeLuminance < brightYellow.relativeLuminance)
    }
}
