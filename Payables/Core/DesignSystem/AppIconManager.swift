//
//  AppIconManager.swift
//  Payables
//
//  Manages all 12 native iOS 26 Liquid Glass App Icon Composer bundles
//  (8 Android Payables parity icons + 4 Apple accent-matched icons).
//  Uses `UIApplication.shared.setAlternateIconName` on iOS/iPadOS and
//  persisted `NSApplication.shared.applicationIconImage` on macOS.
//

import SwiftUI
import Observation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum AppIconCategory: String, CaseIterable, Identifiable {
    case classic = "Classic"
    case editions = "Editions"
    case accentMatch = "Accent Match"

    var id: String { rawValue }
}

enum AppIconOption: String, CaseIterable, Identifiable {
    case `default` = "Default"
    case dark = "Dark"
    case glass = "Glass"
    case glassDark = "GlassDark"
    case pride = "Pride"
    case prideDark = "PrideDark"
    case productRed = "ProductRed"
    case productRedDark = "ProductRedDark"
    case emerald = "Emerald"
    case violet = "Violet"
    case sunset = "Sunset"
    case mono = "Mono"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .default: return "Default"
        case .dark: return "Dark"
        case .glass: return "Glass"
        case .glassDark: return "Glass Dark"
        case .pride: return "Pride"
        case .prideDark: return "Pride Dark"
        case .productRed: return "Red"
        case .productRedDark: return "Red Dark"
        case .emerald: return "Emerald"
        case .violet: return "Violet"
        case .sunset: return "Sunset"
        case .mono: return "Mono"
        }
    }

    var category: AppIconCategory {
        switch self {
        case .default, .dark, .glass, .glassDark:
            return .classic
        case .pride, .prideDark, .productRed, .productRedDark:
            return .editions
        case .emerald, .violet, .sunset, .mono:
            return .accentMatch
        }
    }

    /// Name passed to `UIApplication.shared.setAlternateIconName(_:)`.
    /// `nil` restores the primary `AppIcon.icon` bundle.
    var alternateIconName: String? {
        switch self {
        case .default: return nil
        case .dark: return "AppIconDark"
        case .glass: return "AppIconGlass"
        case .glassDark: return "AppIconGlassDark"
        case .pride: return "AppIconPride"
        case .prideDark: return "AppIconPrideDark"
        case .productRed: return "AppIconProductRed"
        case .productRedDark: return "AppIconProductRedDark"
        case .emerald: return "AppIconEmerald"
        case .violet: return "AppIconViolet"
        case .sunset: return "AppIconSunset"
        case .mono: return "AppIconMono"
        }
    }

    /// Preview thumbnail asset name in `Assets.xcassets/AppIconPreviews`.
    var previewAssetName: String {
        switch self {
        case .default: return "AppIconPreviewDefault"
        case .dark: return "AppIconPreviewDark"
        case .glass: return "AppIconPreviewGlass"
        case .glassDark: return "AppIconPreviewGlassDark"
        case .pride: return "AppIconPreviewPride"
        case .prideDark: return "AppIconPreviewPrideDark"
        case .productRed: return "AppIconPreviewProductRed"
        case .productRedDark: return "AppIconPreviewProductRedDark"
        case .emerald: return "AppIconPreviewEmerald"
        case .violet: return "AppIconPreviewViolet"
        case .sunset: return "AppIconPreviewSunset"
        case .mono: return "AppIconPreviewMono"
        }
    }

    /// Resolves an `AppIconOption` from an iOS `alternateIconName` string (`nil` -> `.default`).
    static func fromAlternateIconName(_ name: String?) -> AppIconOption {
        guard let name else { return .default }
        return allCases.first(where: { $0.alternateIconName == name }) ?? .default
    }

    /// Suggests a visually harmonized app icon for a chosen accent preset and color scheme.
    static func recommendedIcon(for preset: AppAccentPreset, isDark: Bool) -> AppIconOption {
        switch preset {
        case .cobalt, .teal:
            return isDark ? .dark : .default
        case .indigo, .violet:
            return .violet
        case .emerald:
            return .emerald
        case .sunset, .amber:
            return .sunset
        case .rose:
            return isDark ? .productRedDark : .productRed
        }
    }
}

@Observable
@MainActor
final class AppIconManager {
    static let shared = AppIconManager()

    private static let persistedIconKey = "selectedAppIconRaw"

    private(set) var activeIcon: AppIconOption = .default
    private(set) var isApplying: Bool = false
    var lastErrorMessage: String? = nil

    var supportsAlternateIcons: Bool {
        #if os(iOS)
        return UIApplication.shared.supportsAlternateIcons
        #elseif os(macOS)
        return true
        #else
        return false
        #endif
    }

    init() {
        syncActiveIconFromSystem()
    }

    func syncActiveIconFromSystem() {
        #if os(iOS)
        let currentName = UIApplication.shared.alternateIconName
        activeIcon = AppIconOption.fromAlternateIconName(currentName)
        #elseif os(macOS)
        let stored = UserDefaults.standard.string(forKey: Self.persistedIconKey)
        activeIcon = AppIconOption(rawValue: stored ?? "") ?? .default
        #endif
    }

    /// Restores the user's selected Dock icon on macOS app launch.
    func restoreMacIconIfNeeded() {
        #if os(macOS)
        syncActiveIconFromSystem()
        if activeIcon != .default {
            _ = applyMacDockIcon(activeIcon)
        }
        #endif
    }

    func applyIcon(_ option: AppIconOption) async {
        guard option != activeIcon else { return }
        lastErrorMessage = nil

        #if os(iOS)
        guard UIApplication.shared.supportsAlternateIcons else {
            lastErrorMessage = "Alternate app icons are not supported on this device."
            return
        }

        isApplying = true
        defer { isApplying = false }

        do {
            try await UIApplication.shared.setAlternateIconName(option.alternateIconName)
            activeIcon = option
            UserDefaults.standard.set(option.rawValue, forKey: Self.persistedIconKey)
        } catch {
            lastErrorMessage = error.localizedDescription
            syncActiveIconFromSystem()
        }
        #elseif os(macOS)
        if applyMacDockIcon(option) {
            activeIcon = option
            UserDefaults.standard.set(option.rawValue, forKey: Self.persistedIconKey)
        } else {
            lastErrorMessage = "Unable to load alternate icon artwork for \(option.displayName)."
        }
        #endif
    }

    #if os(macOS)
    @discardableResult
    private func applyMacDockIcon(_ option: AppIconOption) -> Bool {
        if option == .default {
            NSApplication.shared.applicationIconImage = nil
            return true
        }

        // Prefer full-resolution compiled alternate icon from Assets.car / bundle when available
        if let alternateName = option.alternateIconName,
           let compiled = NSImage(named: alternateName) {
            NSApplication.shared.applicationIconImage = compiled
            return true
        }

        guard let baseImage = NSImage(named: option.previewAssetName) else {
            return false
        }
        NSApplication.shared.applicationIconImage = roundedMacAppIcon(from: baseImage)
        return true
    }

    private func roundedMacAppIcon(from image: NSImage) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        let inset: CGFloat = 48
        let drawRect = NSRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
        let cornerRadius = drawRect.width * 0.225

        return NSImage(size: size, flipped: false) { _ in
            NSGraphicsContext.current?.imageInterpolation = .high

            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -8)
            shadow.shadowBlurRadius = 14
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)

            let path = NSBezierPath(roundedRect: drawRect, xRadius: cornerRadius, yRadius: cornerRadius)

            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()

            return true
        }
    }
    #endif
}
