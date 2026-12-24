//
//  NativeSurfaces.swift
//  Payables
//

import SwiftUI

// MARK: - Ambient MeshGradient Canvas Backdrop

struct AppCanvasBackdropView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance

    var overridePreset: AppGradientPreset? = nil
    var forceVisible: Bool = false
    var forSwatchPreview: Bool = false

    private var shouldShowMesh: Bool {
        guard !reduceTransparency else { return false }
        return forceVisible || appearance.useMeshBackdrop
    }

    var body: some View {
        let preset = overridePreset ?? appearance.gradientPreset
        ZStack {
            #if os(macOS)
            if shouldShowMesh {
                Color(nsColorOrUIColor: .systemGroupedBackground)
            } else {
                Color.clear
            }
            #else
            Color(nsColorOrUIColor: .systemGroupedBackground)
            #endif

            if shouldShowMesh {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: AppGradientPreset.meshPoints,
                    colors: preset.meshColors(
                        for: colorScheme,
                        accentColor: appearance.effectiveAccentColor,
                        forSwatchPreview: forSwatchPreview
                    ),
                    smoothsColors: true
                )
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.35), value: preset)
                .animation(.easeInOut(duration: 0.35), value: appearance.activeAccentLabel)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: shouldShowMesh)
    }
}

private struct AppCanvasBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dualPaneBrandBackdrop) private var dualPaneBrandBackdrop
    @Environment(\.appAppearance) private var appearance

    func body(content: Content) -> some View {
        #if os(macOS)
        let showMesh = !reduceTransparency && appearance.useMeshBackdrop && dualPaneBrandBackdrop == nil
        content
            .scrollContentBackground(showMesh ? .hidden : .automatic)
            .background {
                if showMesh {
                    AppCanvasBackdropView()
                }
            }
        #else
        content
            .scrollContentBackground(reduceTransparency ? .automatic : .hidden)
            #if os(iOS)
            .containerBackground(.clear, for: .navigation)
            #endif
            .background {
                if !reduceTransparency && dualPaneBrandBackdrop == nil {
                    AppCanvasBackdropView()
                }
            }
        #endif
    }
}

// MARK: - Adaptive Surface Card Modifier (Standard / Translucent / Liquid Glass)

struct NativeSurfaceCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dualPaneBrandBackdrop) private var dualPaneBrandBackdrop

    var cornerRadius: CGFloat = 18
    var interactive: Bool = false
    #if os(macOS)
    @State private var isHovered: Bool = false
    #endif

    private var hasAtmosphericBackdrop: Bool {
        appearance.useMeshBackdrop || dualPaneBrandBackdrop?.activeBackdrop != nil
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Group {
            if reduceTransparency || (appearance.surfaceStyle == .standard && !hasAtmosphericBackdrop) {
                content
                    .background(
                        shape.fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                    )
                    .overlay(
                        shape.strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08),
                            lineWidth: 0.6
                        )
                    )
            } else if appearance.surfaceStyle == .standard {
                // Subtle mesh-aware elevation so cards softly blend with active MeshGradient backdrops
                // while preserving high text contrast and remaining distinct from Translucent / Liquid Glass.
                content
                    .background(
                        shape.fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.075)
                                : Color.white.opacity(0.78)
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            colorScheme == .dark
                                ? Color.white.opacity(0.10)
                                : Color.black.opacity(0.08),
                            lineWidth: 0.6
                        )
                    )
            } else if appearance.surfaceStyle == .translucentGlass {
                content
                    .background(
                        ZStack {
                            shape.fill(.regularMaterial)
                            shape.fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.025)
                                    : Color.white.opacity(0.30)
                            )
                            .opacity(appearance.useMeshBackdrop ? 0 : 1)
                        }
                    )
                    .overlay(
                        shape.strokeBorder(
                            colorScheme == .dark
                                ? Color.white.opacity(0.14)
                                : Color.black.opacity(0.09),
                            lineWidth: 0.75
                        )
                    )
            } else {
                #if os(macOS)
                // macOS 26 Tahoe Liquid Glass HIG: keep large scrolling content cards on refined
                // frosted material + adaptive specular rim, reserving `.glassEffect` for floating chrome.
                let wash = appearance.effectiveAccentColor.adaptiveBrandWash(for: colorScheme)
                content
                    .background(
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(wash.opacity(colorScheme == .dark ? 0.12 : 0.07))
                        }
                    )
                    .overlay(
                        shape.strokeBorder(
                            colorScheme == .dark
                                ? Color.white.opacity(0.18)
                                : Color.black.opacity(0.09),
                            lineWidth: 0.75
                        )
                    )
                #elseif os(visionOS)
                let tintOverlay = appearance.effectiveAccentColor.opacity(colorScheme == .dark ? 0.16 : 0.09)
                content
                    .background(shape.fill(tintOverlay))
                    .glassBackgroundEffect(in: .rect(cornerRadius: cornerRadius))
                #else
                let tintOverlay = appearance.effectiveAccentColor.adaptiveBrandWash(for: colorScheme)
                    .opacity(colorScheme == .dark ? 0.16 : 0.09)
                let glass: Glass = .regular.tint(tintOverlay)
                content
                    .glassEffect(
                        interactive ? glass.interactive() : glass,
                        in: .rect(cornerRadius: cornerRadius)
                    )
                #endif
            }
        }
        #if os(macOS)
        .overlay {
            if interactive && isHovered {
                shape
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))
                    .overlay(
                        shape.strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.11),
                            lineWidth: 0.75
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering in
            guard interactive else { return }
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        #endif
    }
}

/// Unified, vertically-uniform list row background so grouped sections render as a single
/// cohesive Apple surface with zero per-row banding across Standard, Translucent, and Liquid Glass.
private struct AdaptiveListRowSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dualPaneBrandBackdrop) private var dualPaneBrandBackdrop

    let customHighlight: Color?
    let accentOverride: Color?

    private var hasAtmosphericBackdrop: Bool {
        appearance.useMeshBackdrop || dualPaneBrandBackdrop?.activeBackdrop != nil
    }

    var body: some View {
        surfaceContent
            #if os(iOS)
            // Bleed 1pt vertically inside the cell clip bounds to prevent 1-pixel subpixel seams
            // between consecutive dynamic-height List cells on Retina displays.
            .padding(.vertical, -1)
            #endif
            .animation(.smooth(duration: 0.45), value: hasAtmosphericBackdrop)
    }

    @ViewBuilder
    private var surfaceContent: some View {
        if let customHighlight {
            Rectangle().fill(customHighlight)
        } else if reduceTransparency || (appearance.surfaceStyle == .standard && !hasAtmosphericBackdrop) {
            Rectangle().fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        } else if appearance.surfaceStyle == .standard {
            Rectangle().fill(
                colorScheme == .dark
                    ? Color.white.opacity(0.075)
                    : Color.white.opacity(0.78)
            )
        } else if appearance.surfaceStyle == .translucentGlass {
            // Smooth, uniform frosted Apple material across the entire grouped section
            ZStack {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.025)
                        : Color.white.opacity(0.30)
                )
                .opacity(hasAtmosphericBackdrop || accentOverride != nil ? 0 : 1)
            }
        } else {
            // Liquid Glass: seamless crystalline ultra-thin material with a whisper-soft uniform
            // accent refraction and zero vertical gradient so consecutive rows merge cleanly
            let resolvedAccent = accentOverride ?? appearance.effectiveAccentColor
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(
                    resolvedAccent.opacity(colorScheme == .dark ? 0.07 : 0.045)
                )
                Rectangle().fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.03)
                        : Color.white.opacity(0.48)
                )
            }
        }
    }
}

/// Applies seamless Standard / Translucent / Liquid Glass backgrounds and refined hairline
/// separators to grouped List / Form sections (respecting Reduce Transparency).
struct NativeAdaptiveRowBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dualPaneBrandBackdrop) private var dualPaneBrandBackdrop

    var customHighlight: Color? = nil
    var accentOverride: Color? = nil

    private var usesTranslucentOrMeshSurface: Bool {
        !reduceTransparency && (
            appearance.surfaceStyle != .standard ||
            appearance.useMeshBackdrop ||
            dualPaneBrandBackdrop?.activeBackdrop != nil
        )
    }

    private var usesCustomSurface: Bool {
        customHighlight != nil || usesTranslucentOrMeshSurface
    }

    private var separatorTint: Color? {
        guard usesTranslucentOrMeshSurface else { return nil }
        return colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.08)
    }

    func body(content: Content) -> some View {
        content
            // Let UIKit render native pixel-snapped grouped cell backgrounds in Standard mode
            // to eliminate 1px subpixel dark seams between adjacent rows.
            .listRowBackground(
                usesCustomSurface
                    ? AdaptiveListRowSurface(customHighlight: customHighlight, accentOverride: accentOverride)
                    : nil
            )
            .listRowSeparatorTint(separatorTint)
    }
}


// MARK: - Surface View Extensions

extension View {
    @ViewBuilder
    func nativeGroupedListStyle() -> some View {
        #if os(iOS)
        self
            .listStyle(.insetGrouped)
            .appCanvasBackground()
        #else
        self
            .listStyle(.inset)
            .appCanvasBackground()
        #endif
    }

    func nativeGroupedFormStyle() -> some View {
        self
            .formStyle(.grouped)
            .appCanvasBackground()
    }

    func appCanvasBackground() -> some View {
        modifier(AppCanvasBackgroundModifier())
    }

    func nativeSurfaceCard(cornerRadius: CGFloat = 18, interactive: Bool = false) -> some View {
        modifier(NativeSurfaceCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func nativeAdaptiveRowBackground(highlight: Color? = nil, accentOverride: Color? = nil) -> some View {
        modifier(NativeAdaptiveRowBackgroundModifier(customHighlight: highlight, accentOverride: accentOverride))
    }

    /// Standard secondary bordered button that keeps neutral primary ink on macOS
    /// even when a custom accent `.tint(...)` is applied at the window root.
    @ViewBuilder
    func nativeSecondaryButton() -> some View {
        #if os(macOS)
        self
            .buttonStyle(.bordered)
            .tint(.primary)
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}
