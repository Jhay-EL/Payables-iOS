//
//  AppearanceSettingsView.swift
//  Payables
//
//  Apple-native per-user Appearance & Custom App Icon customization screen for
//  iOS 26, iPadOS 26, and macOS 26:
//  - Visual Light / Dark / System selector
//  - 12 native Liquid Glass App Icons (8 Android parity + 4 Accent Match)
//  - App Accent Color (Default + 8 swatches + native ColorPicker)
//  - Ambient MeshGradient Backdrop (6 presets)
//  - Surface & Liquid Glass Style + Icon Badge Style
//  - Numeric Typography Design, List Density & Default Launch Tab
//  - Dashboard section visibility toggles & Reset to Defaults
//

import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var appearance = AppAppearanceManager.shared
    @State private var iconManager = AppIconManager.shared

    @AppStorage("dashboardHideUpcoming") private var hideUpcomingPayments = false
    @AppStorage("dashboardHideCategories") private var hideCategories = false
    @AppStorage("dashboardHideInsights") private var hideInsights = false
    @AppStorage("dashboardHidePausedFinished") private var hidePausedFinished = false

    @State private var showingResetConfirmation = false
    @State private var selectionHapticTrigger = 0

    private var effectiveColorScheme: ColorScheme {
        appearance.themeMode.colorScheme ?? systemColorScheme
    }

    private var recommendedAccentIcon: AppIconOption? {
        guard appearance.accentMode == .preset else { return nil }
        let suggestion = AppIconOption.recommendedIcon(
            for: appearance.accentPreset,
            isDark: effectiveColorScheme == .dark
        )
        return suggestion != iconManager.activeIcon ? suggestion : nil
    }

    private var canReset: Bool {
        appearance.isCustomized ||
        iconManager.activeIcon != .default ||
        hideUpcomingPayments ||
        hideCategories ||
        hideInsights ||
        hidePausedFinished
    }

    var body: some View {
        Form {
            // MARK: - 1. Theme (Visual Display Selector)
            Section {
                themeVisualSelector
                    .padding(.vertical, 4)
                    .nativeAdaptiveRowBackground()
            } header: {
                Text("Theme")
            } footer: {
                Text("Choose how Payables looks across iOS, iPadOS, and macOS.")
            }

            // MARK: - 2. Accent Color
            Section {
                accentColorControls
                    .padding(.vertical, 4)
                    .nativeAdaptiveRowBackground()

                ColorPicker(
                    selection: Binding(
                        get: { appearance.effectiveAccentColor },
                        set: { newColor in
                            appearance.selectCustomAccent(hex: newColor.toHex())
                        }
                    ),
                    supportsOpacity: false
                ) {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: "eyedropper.halffull",
                            tint: appearance.effectiveAccentColor
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Custom Color")
                                .font(.body)
                            Text(
                                appearance.accentMode == .custom
                                    ? "Active · \(appearance.customAccentHex.uppercased())"
                                    : "Pick any color or enter a hex code"
                            )
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                        }
                    }
                }
                .nativeAdaptiveRowBackground()
            } header: {
                HStack {
                    Text("Accent Color")
                    Spacer()
                    if appearance.accentMode != .systemDefault {
                        Button("Default") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                appearance.accentMode = .systemDefault
                                selectionHapticTrigger += 1
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                    } else {
                        Text(appearance.activeAccentLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
            } footer: {
                Text("Personalizes tints, tab highlights, badges, filter pills, and Spending Insights charts across the entire app.")
            }

            // MARK: - 3. Background (Ambient MeshGradient)
            Section {
                Toggle(isOn: Binding(
                    get: { appearance.useMeshBackdrop },
                    set: { newValue in
                        withAnimation(.smooth(duration: 0.32)) {
                            appearance.useMeshBackdrop = newValue
                        }
                        selectionHapticTrigger += 1
                    }
                )) {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: "sparkles.rectangle.stack.fill",
                            tint: appearance.effectiveAccentColor
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ambient Mesh Backdrop")
                                .font(.body)
                            Text(appearance.useMeshBackdrop ? appearance.gradientPreset.activeLabel : "System grouped background")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .contentTransition(.opacity)
                        }
                    }
                }
                .nativeAdaptiveRowBackground()

                if appearance.useMeshBackdrop {
                    meshPresetGrid
                        .padding(.vertical, 6)
                        .clipped()
                        .transition(.opacity)
                        .nativeAdaptiveRowBackground()
                }
            } header: {
                Text("Background")
            } footer: {
                if reduceTransparency {
                    Text("Reduce Transparency is enabled in System Settings, so Payables keeps opaque surfaces for accessibility.")
                } else {
                    Text("Adds a subtle Apple MeshGradient atmosphere behind lists and cards. Adaptive automatically harmonizes with your Accent Color.")
                }
            }

            // MARK: - 4. Surfaces & Glass
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Surface Style")
                        .font(.body)

                    Picker(
                        "Surface Style",
                        selection: Binding(
                            get: { appearance.surfaceStyle },
                            set: { newStyle in
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    appearance.surfaceStyle = newStyle
                                }
                                selectionHapticTrigger += 1
                            }
                        )
                    ) {
                        ForEach(AppSurfaceStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
                .nativeAdaptiveRowBackground()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Icon Badges")
                            .font(.body)

                        Spacer()

                        HStack(spacing: 6) {
                            NativeIconBadge(
                                systemName: "bell.fill",
                                tint: .red,
                                size: 22,
                                cornerRadius: 5.5,
                                symbolSize: 11
                            )
                            NativeIconBadge(
                                systemName: "dollarsign.circle.fill",
                                tint: .green,
                                size: 22,
                                cornerRadius: 5.5,
                                symbolSize: 11
                            )
                            NativeIconBadge(
                                systemName: "folder.fill",
                                tint: .orange,
                                size: 22,
                                cornerRadius: 5.5,
                                symbolSize: 11
                            )
                        }
                        .accessibilityHidden(true)
                    }

                    Picker(
                        "Icon Badges",
                        selection: Binding(
                            get: { appearance.badgeStyle },
                            set: { newStyle in
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    appearance.badgeStyle = newStyle
                                }
                                selectionHapticTrigger += 1
                            }
                        )
                    ) {
                        ForEach(AppIconBadgeStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Surfaces & Glass")
            } footer: {
                Text(appearance.surfaceStyle.description)
            }

            // MARK: - 5. Typography & Layout
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Number Style")
                            .font(.body)
                        Spacer()
                        Text("$149.99")
                            .appAmountFont(.subheadline, weight: .semibold)
                            .foregroundStyle(appearance.effectiveAccentColor)
                            .contentTransition(.numericText())
                    }

                    Picker(
                        "Number Style",
                        selection: Binding(
                            get: { appearance.numberFontDesign },
                            set: { newDesign in
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    appearance.numberFontDesign = newDesign
                                }
                                selectionHapticTrigger += 1
                            }
                        )
                    ) {
                        ForEach(AppNumberFontDesign.allCases) { design in
                            Text(design.displayName).tag(design)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
                .nativeAdaptiveRowBackground()

                VStack(alignment: .leading, spacing: 10) {
                    Text("List Density")
                        .font(.body)

                    Picker(
                        "List Density",
                        selection: Binding(
                            get: { appearance.listDensity },
                            set: { newDensity in
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    appearance.listDensity = newDensity
                                }
                                selectionHapticTrigger += 1
                            }
                        )
                    ) {
                        ForEach(AppListDensity.allCases) { density in
                            Text(density.displayName).tag(density)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
                .nativeAdaptiveRowBackground()

                Picker(
                    selection: Binding(
                        get: { appearance.defaultLaunchTab },
                        set: { newTab in
                            appearance.defaultLaunchTab = newTab
                            selectionHapticTrigger += 1
                        }
                    )
                ) {
                    ForEach(AppLaunchTab.allCases) { tab in
                        Label(tab.displayName, systemImage: tab.systemImage).tag(tab)
                    }
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: appearance.defaultLaunchTab.systemImage,
                            tint: appearance.effectiveAccentColor
                        )
                        Text("Start Tab")
                    }
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Typography & Layout")
            } footer: {
                Text("Tailor currency numerals, row spacing, and which screen opens first when launching Payables.")
            }

            // MARK: - 6. Customize Dashboard
            Section {
                Toggle("Show Upcoming Payments", isOn: Binding(
                    get: { !hideUpcomingPayments },
                    set: { hideUpcomingPayments = !$0 }
                ))
                .nativeAdaptiveRowBackground()

                Toggle("Show Categories", isOn: Binding(
                    get: { !hideCategories },
                    set: { hideCategories = !$0 }
                ))
                .nativeAdaptiveRowBackground()

                Toggle("Show Insights", isOn: Binding(
                    get: { !hideInsights },
                    set: { hideInsights = !$0 }
                ))
                .nativeAdaptiveRowBackground()

                Toggle("Show Paused & Finished", isOn: Binding(
                    get: { !hidePausedFinished },
                    set: { hidePausedFinished = !$0 }
                ))
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Customize Dashboard")
            } footer: {
                Text("Choose which sections appear on your Payables dashboard.")
            }

            // MARK: - 7. App Icon (12 Native Liquid Glass Icons)
            Section {
                appIconPickerContent
                    .nativeAdaptiveRowBackground()
            } header: {
                HStack {
                    Text("App Icon")
                    Spacer()
                    Text(iconManager.activeIcon.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .textCase(nil)
                }
            } footer: {
                #if os(iOS)
                Text("All 12 icons are crafted with iOS 26 Liquid Glass and automatically adapt to Clear, Tinted, and Dark Home Screen styles.")
                #else
                Text("Your chosen icon updates the Payables Dock icon while running and restores automatically on launch.")
                #endif
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Appearance")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.selection, trigger: selectionHapticTrigger)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Reset") {
                    showingResetConfirmation = true
                }
                .disabled(!canReset)
            }
        }
        .onAppear {
            iconManager.syncActiveIconFromSystem()
        }
        .confirmationDialog(
            "Reset Appearance to Defaults?",
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset All Appearance", role: .destructive) {
                resetAllAppearance()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This restores the Default app icon, System theme, Payables Blue accent, standard surfaces, typography, and dashboard panels.")
        }
        .alert(
            "Could Not Change App Icon",
            isPresented: Binding(
                get: { iconManager.lastErrorMessage != nil },
                set: { if !$0 { iconManager.lastErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                iconManager.lastErrorMessage = nil
            }
        } message: {
            Text(iconManager.lastErrorMessage ?? "Please try selecting another icon.")
        }
    }

    // MARK: - Visual Theme Selector (iOS Settings Display Style)

    private var themeVisualSelector: some View {
        HStack(spacing: 12) {
            ForEach(AppThemeMode.allCases) { mode in
                let isSelected = appearance.themeMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appearance.themeMode = mode
                    }
                    selectionHapticTrigger += 1
                } label: {
                    VStack(spacing: 8) {
                        themeMiniDevicePreview(for: mode)
                            .frame(height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? appearance.effectiveAccentColor : Color.primary.opacity(0.14),
                                        lineWidth: isSelected ? 2.5 : 0.8
                                    )
                            )

                        Text(mode.displayName)
                            .font(.footnote.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? appearance.effectiveAccentColor : .primary)

                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.subheadline)
                            .foregroundStyle(isSelected ? appearance.effectiveAccentColor : Color.secondary.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func themeMiniDevicePreview(for mode: AppThemeMode) -> some View {
        switch mode {
        case .light:
            themeMiniCardSurface(isDark: false)
        case .dark:
            themeMiniCardSurface(isDark: true)
        case .system:
            HStack(spacing: 0) {
                themeMiniCardSurface(isDark: false)
                themeMiniCardSurface(isDark: true)
            }
        }
    }

    private func themeMiniCardSurface(isDark: Bool) -> some View {
        ZStack {
            Rectangle()
                .fill(isDark ? Color(red: 0.08, green: 0.09, blue: 0.12) : Color(red: 0.94, green: 0.95, blue: 0.97))

            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isDark ? Color(white: 0.19) : Color.white)
                    .frame(height: 16)
                    .overlay(alignment: .leading) {
                        Circle()
                            .fill(appearance.effectiveAccentColor)
                            .frame(width: 7, height: 7)
                            .padding(.leading, 5)
                    }

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isDark ? Color(white: 0.16) : Color.white.opacity(0.9))
                    .frame(height: 12)
            }
            .padding(8)
        }
    }

    // MARK: - 12 Native Liquid Glass App Icon Picker

    private var appIconPickerContent: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

        return VStack(alignment: .leading, spacing: 14) {
            if let suggestion = recommendedAccentIcon {
                HStack(spacing: 10) {
                    Image(suggestion.previewAssetName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Pair with \(appearance.accentPreset.displayName)")
                            .font(.subheadline.weight(.semibold))
                        Text("Switch icon to \(suggestion.displayName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Apply") {
                        selectionHapticTrigger += 1
                        Task {
                            await iconManager.applyIcon(suggestion)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(appearance.effectiveAccentColor.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(AppIconOption.allCases) { option in
                    let isSelected = iconManager.activeIcon == option
                    Button {
                        guard option != iconManager.activeIcon else { return }
                        selectionHapticTrigger += 1
                        Task {
                            await iconManager.applyIcon(option)
                        }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottomTrailing) {
                                Image(option.previewAssetName)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? appearance.effectiveAccentColor : Color.primary.opacity(0.12),
                                                lineWidth: isSelected ? 2.5 : 0.8
                                            )
                                    )
                                    .shadow(
                                        color: isSelected ? appearance.effectiveAccentColor.opacity(0.28) : .black.opacity(0.08),
                                        radius: isSelected ? 6 : 3,
                                        y: 2
                                    )

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(appearance.effectiveAccentColor)
                                        .background(
                                            Circle()
                                                .fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                                                .padding(1)
                                        )
                                        .offset(x: 4, y: 4)
                                }
                            }

                            Text(option.displayName)
                                .font(.caption2.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? appearance.effectiveAccentColor : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(iconManager.isApplying)
                    .accessibilityLabel("\(option.displayName) App Icon")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Accent Color Controls

    private var accentColorControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 11) {
                    // Default Payables Blue swatch
                    accentSwatchButton(
                        color: Color(hex: AppAppearanceManager.defaultAccentHex),
                        label: "Default",
                        isSelected: appearance.accentMode == .systemDefault
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            appearance.accentMode = .systemDefault
                        }
                        selectionHapticTrigger += 1
                    }

                    ForEach(AppAccentPreset.allCases) { preset in
                        accentSwatchButton(
                            color: preset.color,
                            label: preset.displayName,
                            isSelected: appearance.accentMode == .preset && appearance.accentPreset == preset
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                appearance.selectPresetAccent(preset)
                            }
                            selectionHapticTrigger += 1
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func accentSwatchButton(
        color: Color,
        label: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(color.gradient)
                        .frame(width: 30, height: 30)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.6)
                        )

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(color.contrastingForegroundColor)

                        Circle()
                            .strokeBorder(color, lineWidth: 2.2)
                            .frame(width: 36, height: 36)
                    }
                }
                .frame(width: 36, height: 36)

                Text(label)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? color : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) Accent Color")
    }

    // MARK: - Ambient MeshGradient Preset Grid (6 Presets)

    private var meshPresetGrid: some View {
        let presets = AppGradientPreset.allCases
        let rows: [[AppGradientPreset]] = stride(from: 0, to: presets.count, by: 3).map {
            Array(presets[$0..<min($0 + 3, presets.count)])
        }

        return VStack(spacing: 12) {
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 10) {
                    ForEach(rows[rowIndex]) { preset in
                        meshPresetTile(preset)
                    }
                }
            }
        }
    }

    private func meshPresetTile(_ preset: AppGradientPreset) -> some View {
        let isSelected = appearance.gradientPreset == preset
        let colors = preset.meshColors(
            for: effectiveColorScheme,
            accentColor: appearance.effectiveAccentColor,
            forSwatchPreview: true
        )

        return Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                appearance.gradientPreset = preset
            }
            selectionHapticTrigger += 1
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    // Lightweight layered radial glow matching the 3×3 MeshGradient stops
                    // so the section expands/collapses at 120fps without Metal shader stalls.
                    ZStack {
                        colors[4]
                        RadialGradient(
                            colors: [colors[0], colors[0].opacity(0)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 68
                        )
                        RadialGradient(
                            colors: [colors[2], colors[2].opacity(0)],
                            center: .topTrailing,
                            startRadius: 2,
                            endRadius: 64
                        )
                        RadialGradient(
                            colors: [colors[8], colors[8].opacity(0)],
                            center: .bottomTrailing,
                            startRadius: 2,
                            endRadius: 64
                        )
                    }
                    .frame(height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? appearance.effectiveAccentColor : Color.primary.opacity(0.14),
                                lineWidth: isSelected ? 2.2 : 0.8
                            )
                    )

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(appearance.effectiveAccentColor)
                            .background(Circle().fill(Color.white).padding(1.5))
                            .padding(5)
                    }
                }

                Text(preset.displayName)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? appearance.effectiveAccentColor : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Reset Helper

    private func resetAllAppearance() {
        withAnimation(.easeInOut(duration: 0.25)) {
            appearance.resetToDefaults()
            hideUpcomingPayments = false
            hideCategories = false
            hideInsights = false
            hidePausedFinished = false
        }
        selectionHapticTrigger += 1
        if iconManager.activeIcon != .default {
            Task {
                await iconManager.applyIcon(.default)
            }
        }
    }
}

#Preview {
    NavigationStack {
        AppearanceSettingsView()
    }
}
