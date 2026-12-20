//
//  WidgetLivePreviewCanvas.swift
//  Payables
//

import SwiftUI

extension WidgetSettingsView {
    // MARK: - Live Preview Canvas (Continuously Morphing Card Shell)

    @ViewBuilder
    var previewCanvas: some View {
        let snapshot = liveSnapshot
        let dims = previewCardDimensions
        let isLock = selectedSize == .lockScreen

        ZStack {
            // Smoothly morphing background surface (Home Screen vs Lock Screen glass)
            Group {
                if isLock {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .transition(.opacity)
                } else {
                    PayablesWidgetBackgroundView(
                        config: config,
                        backgroundImage: previewBackgroundImage,
                        applyLiveBlur: true
                    )
                    .transition(.opacity)
                }
            }

            // Inner layout with fluid blur + scale + opacity crossfade
            ZStack {
                switch selectedSize {
                case .small:
                    PayablesSmallWidgetView(
                        snapshot: snapshot,
                        config: config
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))

                case .medium:
                    PayablesMediumWidgetView(
                        snapshot: snapshot,
                        config: config,
                        enableDeepLinks: false
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))

                case .large:
                    PayablesLargeWidgetView(
                        snapshot: snapshot,
                        config: config,
                        enableDeepLinks: false
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))

                case .lockScreen:
                    PayablesCompactWidgetView(
                        snapshot: snapshot,
                        config: config,
                        isLockScreenStyle: true
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
        .frame(width: dims.width, height: dims.height)
        .clipShape(RoundedRectangle(cornerRadius: dims.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: dims.cornerRadius, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(isLock ? 0.24 : 0.16),
                    lineWidth: isLock ? 0.75 : 0.6
                )
        )
        .shadow(
            color: .black.opacity(isLock ? 0.14 : 0.18),
            radius: isLock ? 10 : 14,
            x: 0,
            y: isLock ? 4 : 6
        )
        .animation(sizeMorphAnimation, value: selectedSize)
        .animation(.easeInOut(duration: 0.25), value: config.backgroundStyle)
        .animation(.easeInOut(duration: 0.22), value: config.tintColorHex)
        .animation(.easeInOut(duration: 0.22), value: config.tintTone)
    }

    var previewWallpaperMenuButton: some View {
        Menu {
            Button {
                isWallpaperPickerPresented = true
            } label: {
                Label(
                    customPreviewWallpaper == nil ? "Use Your Wallpaper Photo…" : "Change Wallpaper Photo…",
                    systemImage: "photo.on.rectangle.angled"
                )
            }

            if customPreviewWallpaper != nil {
                Button(role: .destructive) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        PreviewWallpaperStore.remove()
                        customPreviewWallpaper = nil
                    }
                } label: {
                    Label("Remove Custom Wallpaper", systemImage: "trash")
                }
            }

            Divider()

            Section("Preview Backdrop") {
                ForEach(PreviewWallpaperPreset.allCases) { preset in
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if customPreviewWallpaper != nil {
                                PreviewWallpaperStore.remove()
                                customPreviewWallpaper = nil
                            }
                            previewWallpaperPresetRaw = preset.rawValue
                        }
                    } label: {
                        if customPreviewWallpaper == nil && activeWallpaperPreset == preset {
                            Label(preset.displayTitle, systemImage: "checkmark")
                        } else {
                            Text(preset.displayTitle)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.22), radius: 4, x: 0, y: 2)
        }
        .accessibilityLabel("Preview Wallpaper")
    }

    @ViewBuilder
    var previewWallpaperBackdrop: some View {
        ZStack {
            if let customWallpaper = customPreviewWallpaper {
                GeometryReader { proxy in
                    wallpaperSwiftUIImage(customWallpaper)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            } else {
                presetWallpaperView(for: activeWallpaperPreset)
            }
        }
    }

    @ViewBuilder
    func presetWallpaperView(for preset: PreviewWallpaperPreset) -> some View {
        switch preset {
        case .system:
            if colorScheme == .dark {
                // Realistic iPhone Pro dark wave wallpaper aesthetic
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.05, green: 0.05, blue: 0.11),
                            Color(red: 0.11, green: 0.10, blue: 0.22),
                            Color(red: 0.04, green: 0.04, blue: 0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.34, green: 0.36, blue: 0.68).opacity(0.55), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 340, height: 190)
                        .rotationEffect(.degrees(-22))
                        .blur(radius: 26)
                        .offset(x: -70, y: -55)

                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.44, green: 0.34, blue: 0.64).opacity(0.42), Color.clear],
                                startPoint: .bottomTrailing,
                                endPoint: .topLeading
                            )
                        )
                        .frame(width: 320, height: 180)
                        .rotationEffect(.degrees(18))
                        .blur(radius: 28)
                        .offset(x: 90, y: 65)
                }
            } else {
                // Airy iOS light wallpaper aesthetic
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.62, green: 0.78, blue: 0.98),
                            Color(red: 0.78, green: 0.74, blue: 0.96),
                            Color(red: 0.64, green: 0.86, blue: 0.95)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Circle()
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 240, height: 240)
                        .blur(radius: 36)
                        .offset(x: -95, y: -60)

                    Circle()
                        .fill(Color(red: 0.98, green: 0.72, blue: 0.84).opacity(0.42))
                        .frame(width: 220, height: 220)
                        .blur(radius: 34)
                        .offset(x: 100, y: 65)
                }
            }

        case .midnight:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.08, blue: 0.18),
                        Color(red: 0.08, green: 0.16, blue: 0.32),
                        Color(red: 0.02, green: 0.04, blue: 0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.blue.opacity(0.40))
                    .frame(width: 220, height: 220)
                    .blur(radius: 40)
                    .offset(x: 90, y: -40)
            }

        case .aurora:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.16, blue: 0.24),
                        Color(red: 0.12, green: 0.12, blue: 0.34),
                        Color(red: 0.05, green: 0.28, blue: 0.26)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.mint.opacity(0.38))
                    .frame(width: 220, height: 220)
                    .blur(radius: 40)
                    .offset(x: -85, y: 45)
                Circle()
                    .fill(Color.indigo.opacity(0.42))
                    .frame(width: 210, height: 210)
                    .blur(radius: 38)
                    .offset(x: 95, y: -45)
            }

        case .sunset:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.32, green: 0.12, blue: 0.36),
                        Color(red: 0.72, green: 0.26, blue: 0.34),
                        Color(red: 0.88, green: 0.54, blue: 0.26)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.orange.opacity(0.36))
                    .frame(width: 220, height: 220)
                    .blur(radius: 40)
                    .offset(x: 85, y: 55)
            }

        case .daylight:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.54, green: 0.78, blue: 0.99),
                        Color(red: 0.72, green: 0.86, blue: 1.00),
                        Color(red: 0.88, green: 0.93, blue: 0.99)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 240, height: 240)
                    .blur(radius: 36)
                    .offset(x: -70, y: -50)
            }
        }
    }

    func wallpaperSwiftUIImage(_ image: WidgetPlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #else
        Image(systemName: "photo")
        #endif
    }

}
