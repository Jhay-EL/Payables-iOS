//
//  PayableBrandBackdropView.swift
//  Payables
//
//  Adaptive brand-driven atmospheric gradient color bleed for PayableDetailView.
//  Calibrates HSB luminance, saturation, and companion brand hues across Dark & Light
//  modes so iOS 26 Liquid Glass chrome, action tiles, and hero typography glow cleanly
//  without muddiness, banding, or legibility loss—even for pure black, pure white,
//  or ultra-bright brand colors.
//

import SwiftUI
import Observation

/// Isolated observable holder for scroll offset so `PayableDetailView` can feed
/// parallax updates straight into `PayableBrandBackdropView` without invalidating
/// `PayableDetailView.body` or recomputing payment schedules at 120Hz.
@Observable
@MainActor
final class PayableDetailScrollState {
    var offset: CGFloat = 0
}

/// Snapshot of the currently viewed payable's brand palette for dual-pane full-bleed backdrops.
struct ActivePayableBackdrop: Equatable {
    let payableID: UUID
    let primaryColorHex: String
    let companionHexes: [String]
}

/// Shared coordinator owned by `LockedDualPaneView` so a payable viewed in the right detail
/// pane bleeds its brand backdrop seamlessly across the left main navigation panel too,
/// with fluid bloom-in on open and smooth dissolve-out on close.
@Observable
@MainActor
final class DualPaneBrandBackdropState {
    var activeBackdrop: ActivePayableBackdrop? = nil
    /// Keeps the last active brand palette mounted while the exit animation dissolves out.
    var displayedBackdrop: ActivePayableBackdrop? = nil
    /// Animated 0...1 progress controlling atmospheric bloom-in and dissolve-out.
    var bleedProgress: Double = 0
    var activeScrollState: PayableDetailScrollState? = nil
    var canvasFrame: CGRect = .zero
    var leftPaneWidth: CGFloat = 420
    var safeContainerWidth: CGFloat = 0

    private var clearDisplayedTask: Task<Void, Never>? = nil

    var totalWidth: CGFloat { canvasFrame.width }

    /// Horizontal center fraction (0...1 across `canvasFrame.width`) of the right detail pane's hero icon.
    var detailHeroCenterXFraction: CGFloat {
        guard canvasFrame.width > 0 else { return 0.72 }
        let effectiveSafeWidth = safeContainerWidth > leftPaneWidth ? safeContainerWidth : canvasFrame.width
        let detailContentWidth = max(effectiveSafeWidth - leftPaneWidth, 1)
        let centerX = leftPaneWidth + (detailContentWidth * 0.5)
        return min(max(centerX / canvasFrame.width, 0.2), 0.85)
    }

    func activate(
        payableID: UUID,
        primaryColorHex: String,
        companionHexes: [String],
        scrollState: PayableDetailScrollState
    ) {
        clearDisplayedTask?.cancel()
        clearDisplayedTask = nil

        let next = ActivePayableBackdrop(
            payableID: payableID,
            primaryColorHex: primaryColorHex,
            companionHexes: companionHexes
        )
        let wasHidden = (bleedProgress < 0.01)

        displayedBackdrop = next
        activeScrollState = scrollState

        if wasHidden {
            // Defer one tick when transitioning from 0 -> 1 so SwiftUI mounts the backdrop
            // at bleedProgress = 0 before blooming smoothly to 1.
            activeBackdrop = next
            Task { @MainActor [weak self] in
                guard let self, self.activeBackdrop?.payableID == payableID else { return }
                withAnimation(.smooth(duration: 0.50, extraBounce: 0.0)) {
                    self.bleedProgress = 1.0
                }
            }
        } else {
            withAnimation(.smooth(duration: 0.45, extraBounce: 0.0)) {
                activeBackdrop = next
                bleedProgress = 1.0
            }
        }
    }

    func deactivate(payableID: UUID) {
        guard activeBackdrop?.payableID == payableID else { return }

        clearDisplayedTask?.cancel()
        withAnimation(.smooth(duration: 0.52, extraBounce: 0.0)) {
            activeBackdrop = nil
            bleedProgress = 0.0
        }

        clearDisplayedTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled, let self, self.activeBackdrop == nil else { return }
            self.displayedBackdrop = nil
            self.activeScrollState = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var dualPaneBrandBackdrop: DualPaneBrandBackdropState? = nil
}

// MARK: - Perceptually Calibrated Brand Bleed Palette

struct PayableBrandBleedPalette {
    @MainActor private static var paletteCache: [String: PayableBrandBleedPalette] = [:]

    @MainActor
    static func cached(
        key: String,
        primaryColor: Color,
        companionHexes: [String],
        colorScheme: ColorScheme
    ) -> PayableBrandBleedPalette {
        if let existing = paletteCache[key] {
            return existing
        }
        if paletteCache.count >= 48 {
            paletteCache.removeAll(keepingCapacity: true)
        }
        let built = PayableBrandBleedPalette(
            primaryColor: primaryColor,
            companionHexes: companionHexes,
            colorScheme: colorScheme
        )
        paletteCache[key] = built
        return built
    }
    let baseCanvas: Color
    let primaryGlow: Color
    let secondaryGlow: Color
    let heroAura: Color
    let heroShadow: Color
    let topCrownSheen: Color
    let meshColors: [Color]
    let reducedTransparencyTopTint: Color
    let usesCompanionBrandColor: Bool

    static let meshWidth = 3
    static let meshHeight = 4

    static let meshPoints: [SIMD2<Float>] = [
        [0.00, 0.00], [0.50, 0.00], [1.00, 0.00],
        [0.00, 0.26], [0.50, 0.24], [1.00, 0.27],
        [0.00, 0.56], [0.50, 0.54], [1.00, 0.56],
        [0.00, 1.00], [0.50, 1.00], [1.00, 1.00],
    ]

    init(
        primaryColor: Color,
        companionHexes: [String] = [],
        colorScheme: ColorScheme
    ) {
        let isDark = (colorScheme == .dark)
        #if os(macOS)
        // Match macOS native charcoal window canvas in Dark Mode (avoid OLED #000000)
        // and clean light window canvas in Light Mode, keyed deterministically to `colorScheme`.
        let base: Color = isDark
            ? Color(.sRGB, red: 0.118, green: 0.118, blue: 0.118, opacity: 1.0)
            : Color(.sRGB, red: 0.949, green: 0.949, blue: 0.969, opacity: 1.0)
        #else
        let base: Color = isDark
            ? Color(.sRGB, red: 0.0, green: 0.0, blue: 0.0, opacity: 1.0)
            : Color(.sRGB, red: 0.949, green: 0.949, blue: 0.969, opacity: 1.0)
        #endif
        self.baseCanvas = base

        let primaryHSB = primaryColor.hsbComponents
        let primaryLum = primaryColor.relativeLuminance
        let isAchromatic = primaryHSB.saturation < 0.08

        let resolvedPrimary: Color
        let resolvedSecondary: Color
        let usedCompanion: Bool

        if isAchromatic {
            // Near-black, pure white, or neutral gray brands receive a refined metallic/pearl sheen
            // so Liquid Glass controls still catch a luminous Apple Pro specular highlight.
            usedCompanion = false
            if primaryHSB.brightness < 0.18 {
                if isDark {
                    resolvedPrimary = Color(hue: 0.62, saturation: 0.14, brightness: 0.46)
                    resolvedSecondary = Color(hue: 0.57, saturation: 0.10, brightness: 0.34)
                } else {
                    resolvedPrimary = Color(hue: 0.62, saturation: 0.09, brightness: 0.56)
                    resolvedSecondary = Color(hue: 0.58, saturation: 0.06, brightness: 0.66)
                }
            } else if primaryHSB.brightness > 0.86 {
                if isDark {
                    resolvedPrimary = Color(hue: 0.60, saturation: 0.07, brightness: 0.72)
                    resolvedSecondary = Color(hue: 0.55, saturation: 0.09, brightness: 0.58)
                } else {
                    resolvedPrimary = Color(hue: 0.59, saturation: 0.12, brightness: 0.78)
                    resolvedSecondary = Color(hue: 0.64, saturation: 0.09, brightness: 0.84)
                }
            } else {
                resolvedPrimary = Color(hue: 0.61, saturation: 0.08, brightness: isDark ? 0.52 : 0.62)
                resolvedSecondary = Color(hue: 0.56, saturation: 0.07, brightness: isDark ? 0.42 : 0.72)
            }
        } else {
            // Calibrate chromatic primary color to avoid muddy darks or washed-out neons
            resolvedPrimary = Self.calibrateChromaticTone(
                hsb: primaryHSB,
                luminance: primaryLum,
                isDark: isDark
            )

            // Look for a distinct, vibrant companion color from Brandfetch / brand palette (e.g. Glovo teal)
            if let companionColor = Self.selectCompanionColor(
                from: companionHexes,
                primaryHSB: primaryHSB,
                primaryLum: primaryLum
            ) {
                let compHSB = companionColor.hsbComponents
                let compLum = companionColor.relativeLuminance
                resolvedSecondary = Self.calibrateChromaticTone(
                    hsb: compHSB,
                    luminance: compLum,
                    isDark: isDark
                )
                usedCompanion = true
            } else {
                // Synthesize a subtle analogous companion hue (+20°) for dimensional Apple depth
                let shiftedHue = (primaryHSB.hue + 0.055).truncatingRemainder(dividingBy: 1.0)
                let analogousHSB = (
                    hue: shiftedHue,
                    saturation: max(0.24, min(0.90, primaryHSB.saturation * 0.92)),
                    brightness: primaryHSB.brightness,
                    alpha: 1.0
                )
                resolvedSecondary = Self.calibrateChromaticTone(
                    hsb: analogousHSB,
                    luminance: primaryLum,
                    isDark: isDark
                )
                usedCompanion = false
            }
        }

        self.usesCompanionBrandColor = usedCompanion

        // Intensity calibrated by luminance so high-luminance yellows glow warmly without
        // crushing contrast, while saturated blues/purples/reds radiate rich depth.
        let primaryStrength: Double
        let secondaryStrength: Double
        let midStrength: Double
        let auraStrength: Double

        if isDark {
            if isAchromatic {
                primaryStrength = 0.34
                secondaryStrength = 0.24
                midStrength = 0.14
                auraStrength = 0.26
            } else if primaryLum > 0.55 {
                // Bright yellow/lime/cyan: rich golden/luminous ambient bleed, controlled to stay warm & crisp
                primaryStrength = 0.40
                secondaryStrength = usedCompanion ? 0.34 : 0.28
                midStrength = 0.16
                auraStrength = 0.34
            } else {
                // Vibrant or deep brand colors (Spotify green, Netflix red, Discord indigo, etc.)
                primaryStrength = 0.50
                secondaryStrength = usedCompanion ? 0.40 : 0.34
                midStrength = 0.21
                auraStrength = 0.40
            }
        } else {
            if isAchromatic {
                primaryStrength = 0.22
                secondaryStrength = 0.16
                midStrength = 0.09
                auraStrength = 0.18
            } else if primaryLum > 0.55 {
                primaryStrength = 0.34
                secondaryStrength = usedCompanion ? 0.26 : 0.24
                midStrength = 0.14
                auraStrength = 0.28
            } else {
                primaryStrength = 0.28
                secondaryStrength = usedCompanion ? 0.22 : 0.20
                midStrength = 0.11
                auraStrength = 0.22
            }
        }

        self.primaryGlow = resolvedPrimary.opacity(primaryStrength)
        self.secondaryGlow = resolvedSecondary.opacity(secondaryStrength)
        self.heroAura = resolvedPrimary.opacity(auraStrength)
        self.heroShadow = resolvedPrimary.opacity(isDark ? (isAchromatic ? 0.24 : 0.42) : (isAchromatic ? 0.14 : 0.28))
        self.topCrownSheen = isDark
            ? Color.white.opacity(isAchromatic ? 0.09 : 0.07)
            : Color.white.opacity(0.42)
        self.reducedTransparencyTopTint = resolvedPrimary.opacity(isDark ? 0.22 : 0.16)

        // Composite all 12 MeshGradient stops (3×4 full-viewport grid) over solid base canvas
        // so the gradient dissolves seamlessly across the entire screen with zero mid-screen cutoff.
        let topLeading = Color.composite(resolvedPrimary.opacity(primaryStrength), over: base)
        let topCenter = Color.composite(resolvedPrimary.opacity(min(0.62, primaryStrength * 1.12)), over: base)
        let topTrailing = Color.composite(resolvedSecondary.opacity(secondaryStrength), over: base)

        let upperLeading = Color.composite(resolvedPrimary.opacity(primaryStrength * 0.58), over: base)
        let upperCenter = Color.composite(resolvedPrimary.opacity(primaryStrength * 0.64), over: base)
        let upperTrailing = Color.composite(resolvedSecondary.opacity(secondaryStrength * 0.56), over: base)

        let lowerLeading = Color.composite(resolvedPrimary.opacity(midStrength * 0.52), over: base)
        let lowerCenter = Color.composite(resolvedPrimary.opacity(midStrength * 0.62), over: base)
        let lowerTrailing = Color.composite(resolvedSecondary.opacity(midStrength * 0.46), over: base)

        let bottomLeading = base
        let bottomCenter = base
        let bottomTrailing = base

        self.meshColors = [
            topLeading, topCenter, topTrailing,
            upperLeading, upperCenter, upperTrailing,
            lowerLeading, lowerCenter, lowerTrailing,
            bottomLeading, bottomCenter, bottomTrailing,
        ]
    }

    // MARK: - Calibration Helpers

    private static func calibrateChromaticTone(
        hsb: (hue: Double, saturation: Double, brightness: Double, alpha: Double),
        luminance: Double,
        isDark: Bool
    ) -> Color {
        if isDark {
            // Lift very dark saturated colors (e.g. deep navy, maroon) so they glow on OLED black,
            // and gently temper extreme saturation on yellow-greens to avoid muddy dark blending.
            let calibratedBrightness = max(0.54, min(0.92, hsb.brightness < 0.48 ? 0.62 : hsb.brightness))
            let calibratedSaturation: Double
            if luminance > 0.58 {
                calibratedSaturation = min(0.92, max(0.52, hsb.saturation))
            } else {
                calibratedSaturation = min(0.94, max(0.42, hsb.saturation))
            }
            return Color(
                hue: hsb.hue,
                saturation: calibratedSaturation,
                brightness: calibratedBrightness
            )
        } else {
            // Airy, crisp light-mode tint: prevent dark colors from turning gray on #F2F2F7
            let calibratedBrightness = max(0.66, min(0.96, hsb.brightness < 0.55 ? 0.74 : hsb.brightness))
            let calibratedSaturation = min(0.84, max(0.36, hsb.saturation * 0.88))
            return Color(
                hue: hsb.hue,
                saturation: calibratedSaturation,
                brightness: calibratedBrightness
            )
        }
    }

    private static func selectCompanionColor(
        from hexes: [String],
        primaryHSB: (hue: Double, saturation: Double, brightness: Double, alpha: Double),
        primaryLum: Double
    ) -> Color? {
        for rawHex in hexes {
            let trimmed = rawHex.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let candidate = Color(hex: trimmed)
            let hsb = candidate.hsbComponents
            let lum = candidate.relativeLuminance

            // Skip near-white, near-black, or desaturated neutrals
            guard hsb.saturation >= 0.16 else { continue }
            guard lum > 0.035 && lum < 0.90 else { continue }

            // Measure circular hue distance (0...0.5)
            let rawDelta = abs(hsb.hue - primaryHSB.hue)
            let hueDistance = min(rawDelta, 1.0 - rawDelta)
            let lumDelta = abs(lum - primaryLum)

            if hueDistance >= 0.06 || lumDelta >= 0.24 {
                return candidate
            }
        }
        return nil
    }
}

// MARK: - Adaptive Brand Gradient Color Bleed Backdrop

struct PayableBrandBackdropView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let primaryColor: Color
    var companionHexes: [String] = []
    var scrollOffset: CGFloat = 0
    var scrollState: PayableDetailScrollState? = nil
    var heroCenterXFraction: CGFloat = 0.5
    var ignoresSafeAreaEdges: Bool = true
    /// When false, skips the opaque base canvas so the brand glow can dissolve smoothly
    /// over an underlying backdrop (e.g. AppCanvasBackdropView / MeshGradient).
    var includesBaseCanvas: Bool = true

    private var animationKey: String {
        "\(primaryColor.toHex())-\(companionHexes.joined(separator: ","))-\(colorScheme == .dark ? "d" : "l")"
    }

    var body: some View {
        let key = animationKey
        let palette = PayableBrandBleedPalette.cached(
            key: key,
            primaryColor: primaryColor,
            companionHexes: companionHexes,
            colorScheme: colorScheme
        )

        // Smooth scroll-linked responsiveness:
        // - Scrolling down softly lifts and attenuates the top aura (like Apple Music / Contacts)
        // - Pulling down gently blooms the hero glow behind the brand icon
        let effectiveScrollOffset = scrollState?.offset ?? scrollOffset
        let clampedPositiveScroll = max(0, min(effectiveScrollOffset, 240))
        let scrollProgress = clampedPositiveScroll / 240.0
        let pullDownExpansion = max(0, min(-effectiveScrollOffset, 90)) / 90.0
        let scrollOpacityFactor = 1.0 - (scrollProgress * 0.42)
        let verticalParallax = -clampedPositiveScroll * 0.26

        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let heroCenterY = min(max(height * 0.21, 155), 220) + (pullDownExpansion * 18) + verticalParallax
            let auraRadius = max(width * 0.92, 340) + (pullDownExpansion * 36)

            ZStack(alignment: .top) {
                if includesBaseCanvas {
                    Color(nsColorOrUIColor: .systemGroupedBackground)
                }

                if reduceTransparency {
                    // Accessible non-translucent conservative top brand wash across full viewport
                    LinearGradient(
                        stops: [
                            .init(color: palette.reducedTransparencyTopTint, location: 0.0),
                            .init(color: palette.reducedTransparencyTopTint.opacity(0.45), location: 0.22),
                            .init(color: palette.reducedTransparencyTopTint.opacity(0.12), location: 0.44),
                            .init(color: .clear, location: 0.66),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                } else {
                    #if !os(macOS)
                    // Layer 1: Full-viewport 3×4 MeshGradient color bleed (no mid-screen frame border)
                    MeshGradient(
                        width: PayableBrandBleedPalette.meshWidth,
                        height: PayableBrandBleedPalette.meshHeight,
                        points: PayableBrandBleedPalette.meshPoints,
                        colors: palette.meshColors,
                        smoothsColors: true
                    )
                    .frame(width: width, height: height + 120)
                    .opacity(scrollOpacityFactor)
                    .offset(y: verticalParallax * 0.35)
                    #else
                    if includesBaseCanvas {
                        MeshGradient(
                            width: PayableBrandBleedPalette.meshWidth,
                            height: PayableBrandBleedPalette.meshHeight,
                            points: PayableBrandBleedPalette.meshPoints,
                            colors: palette.meshColors,
                            smoothsColors: true
                        )
                        .frame(width: width, height: height + 120)
                        .opacity(scrollOpacityFactor * 0.65)
                        .offset(y: verticalParallax * 0.35)
                    }
                    #endif

                    // Layer 2: Unclipped full-viewport RadialGradient aura centered behind the hero icon
                    RadialGradient(
                        stops: [
                            .init(color: palette.heroAura, location: 0.0),
                            .init(color: palette.heroAura.opacity(0.66), location: 0.24),
                            .init(color: palette.heroAura.opacity(0.32), location: 0.48),
                            .init(color: palette.heroAura.opacity(0.11), location: 0.70),
                            .init(color: palette.heroAura.opacity(0.025), location: 0.86),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: UnitPoint(x: heroCenterXFraction, y: heroCenterY / height),
                        startRadius: 8,
                        endRadius: auraRadius
                    )
                    .frame(width: width, height: height)
                    .opacity(scrollOpacityFactor)

                    // Layer 3: Full-viewport delicate top crown sheen for Liquid Glass navigation chrome
                    RadialGradient(
                        stops: [
                            .init(color: palette.topCrownSheen, location: 0.0),
                            .init(color: palette.topCrownSheen.opacity(0.35), location: 0.45),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: UnitPoint(x: heroCenterXFraction, y: 0.0),
                        startRadius: 10,
                        endRadius: width * 0.72
                    )
                    .frame(width: width, height: height)
                    .opacity(scrollOpacityFactor)
                }
            }
            .frame(width: width, height: height, alignment: .top)
            .clipped()
        }
        .ignoresSafeArea(ignoresSafeAreaEdges ? .all : [])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.45), value: animationKey)
    }
}
