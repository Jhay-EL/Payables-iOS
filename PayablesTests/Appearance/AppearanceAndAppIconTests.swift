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
        #expect(manager.numberFontDesign == .rounded)
        #expect(manager.listDensity == .comfortable)
        #expect(manager.defaultLaunchTab == .dashboard)
        #expect(!manager.isCustomized)

        manager.themeMode = .dark
        manager.selectPresetAccent(.violet)
        manager.useMeshBackdrop = true
        manager.gradientPreset = .aurora
        manager.surfaceStyle = .liquidGlass
        manager.badgeStyle = .tintedGlass
        manager.numberFontDesign = .monospaced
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
        #expect(reloaded.numberFontDesign == .monospaced)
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
        #expect(reloaded.numberFontDesign == .rounded)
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
}
