//
//  WidgetSettingsView.swift
//  Payables
//
//  Apple-native Widget Customization screen tailored specifically for
//  iOS, iPadOS, and macOS WidgetKit capabilities:
//  - Live multi-size preview (Medium 4×2, Small 2×2, Large 4×4, Lock Screen 2×1)
//  - Background Style: Adaptive (Light/Dark + Liquid Glass), Tinted (Soft/Vibrant),
//    and Photo (PhotosPicker + Blur + Dimming)
//  - Auto / Custom Text Color
//  - Content options for Medium & Large widgets
//

import SwiftUI
import SwiftData
import PhotosUI
import ImageIO

struct WidgetSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance
    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("widgetPreviewWallpaperPreset") private var previewWallpaperPresetRaw = PreviewWallpaperPreset.system.rawValue
    @State private var exchangeService = CurrencyExchangeService.shared

    @State private var selectedSize: PayablesWidgetPreviewSize = .medium
    @State private var config: WidgetAppearanceConfig = WidgetSharedStore.loadConfig()
    @State private var previewBackgroundImage: WidgetPlatformImage? = WidgetSharedStore.loadSourceBackgroundImage()
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var customPreviewWallpaper: WidgetPlatformImage? = PreviewWallpaperStore.load()
    @State private var selectedWallpaperItem: PhotosPickerItem? = nil
    @State private var isWallpaperPickerPresented = false
    @State private var customTintPickerColor: Color = WidgetColorHelper.color(fromHex: WidgetAppearanceConfig.defaultTintColorHex)
    @State private var customTextPickerColor: Color = .white
    @State private var isLoadingPhoto = false
    @State private var photoLoadErrorMessage: String? = nil

    @State private var pendingDebounceTask: Task<Void, Never>? = nil
    @State private var needsBlurBake = false
    @State private var needsConfigFlush = false

    private let tintSwatches: [(name: String, hex: String)] = [
        ("Indigo", "#3B3F8C"),
        ("Blue", "#0A66C2"),
        ("Teal", "#0D7377"),
        ("Emerald", "#1D6B4F"),
        ("Plum", "#6B2D78"),
        ("Coral", "#B83B5E"),
        ("Amber", "#9A5B13"),
        ("Graphite", "#2C2C34")
    ]

    private let textSwatches: [(name: String, hex: String)] = [
        ("White", "#FFFFFF"),
        ("Ink", "#17191F"),
        ("Sky", "#64D2FF"),
        ("Mint", "#63E6BE"),
        ("Gold", "#FFD60A")
    ]

    private var liveSnapshot: WidgetSnapshot {
        let items = WidgetSyncCoordinator.makeWidgetItems(from: allPayables)
        return WidgetSnapshot(
            generatedAt: Date(),
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: exchangeService.ratesPerUSD,
            items: items
        )
    }

    private var showsListOptions: Bool {
        selectedSize == .medium || selectedSize == .large
    }

    private var showsAppearanceControls: Bool {
        selectedSize != .lockScreen
    }

    private let sizeMorphAnimation = Animation.spring(response: 0.46, dampingFraction: 0.82, blendDuration: 0.12)

    private var previewCardDimensions: (width: CGFloat, height: CGFloat, cornerRadius: CGFloat) {
        switch selectedSize {
        case .small:
            return (158, 158, 24)
        case .medium:
            return (328, 156, 24)
        case .large:
            return (328, 328, 26)
        case .lockScreen:
            return (176, 78, 18)
        }
    }

    private var previewStageHeight: CGFloat {
        switch selectedSize {
        case .small, .medium:
            return 216
        case .large:
            return 384
        case .lockScreen:
            return 168
        }
    }

    private var activeWallpaperPreset: PreviewWallpaperPreset {
        PreviewWallpaperPreset(rawValue: previewWallpaperPresetRaw) ?? .system
    }

    var body: some View {
        Form {
            // MARK: - Live Preview Stage
            Section {
                VStack(spacing: 16) {
                    ZStack {
                        previewWallpaperBackdrop

                        VStack(spacing: selectedSize == .lockScreen ? 10 : 7) {
                            if selectedSize == .lockScreen {
                                Text(Date.now, format: .dateTime.hour().minute())
                                    .font(.system(size: 36, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.92))
                                    .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 2)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            previewCanvas

                            if selectedSize != .lockScreen {
                                Text("Payables")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.55), radius: 2.5, x: 0, y: 1)
                                    .transition(.opacity)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: previewStageHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        previewWallpaperMenuButton
                            .padding(10)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
                    .animation(sizeMorphAnimation, value: selectedSize)

                    Picker(
                        "Widget Size",
                        selection: Binding(
                            get: { selectedSize },
                            set: { newSize in
                                withAnimation(sizeMorphAnimation) {
                                    selectedSize = newSize
                                }
                            }
                        )
                    ) {
                        ForEach(PayablesWidgetPreviewSize.allCases) { size in
                            Text(size.shortLabel).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(.selection, trigger: selectedSize)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }

            // MARK: - Apple-Native Appearance Section
            if showsAppearanceControls {
                Section {
                    // Background Style Switcher: Adaptive | Tinted | Photo
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Background Style")
                            .font(.body)

                        Picker(
                            "Background Style",
                            selection: Binding(
                                get: { config.backgroundStyle },
                                set: { newStyle in
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        config.backgroundStyle = newStyle
                                    }
                                    saveConfigImmediately()
                                }
                            )
                        ) {
                            ForEach(WidgetBackgroundStyle.allCases) { style in
                                Text(style.displayTitle).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)

                    // Style-specific controls
                    if config.backgroundStyle == .tinted {
                        tintedStyleControls
                    } else if config.backgroundStyle == .photo {
                        photoStyleControls
                    }

                    // Text Color (Auto + Swatches + ColorPicker)
                    textColorControls
                } header: {
                    Text("Appearance")
                } footer: {
                    Text(appearanceFooterText)
                }
            } else {
                Section {
                    HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "lock.iphone", tint: .blue)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("System Lock Screen Style")
                                .font(.subheadline.weight(.semibold))
                            Text("Lock Screen and StandBy widgets automatically use Apple's vibrant translucent glass appearance to match your wallpaper.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Appearance")
                }
            }

            // MARK: - Content Options (Medium & Large Widgets)
            Section {
                if showsListOptions {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Payables to Display")
                                .font(.body)
                            Text("Choose which upcoming payables appear on the widget")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        Picker(
                            "Payables to Display",
                            selection: Binding(
                                get: { config.payablesFilter },
                                set: { newFilter in
                                    config.payablesFilter = newFilter
                                    saveConfigImmediately()
                                }
                            )
                        ) {
                            ForEach(WidgetPayablesFilter.allCases) { filter in
                                Text(filter.displayTitle).tag(filter)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)
                }

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Primary Summary")
                            .font(.body)
                        Text(config.showTomorrow ? "Displays your next due bill amount" : "Displays the combined total for the selected period")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Picker(
                        "Primary Summary",
                        selection: Binding(
                            get: { config.showTomorrow },
                            set: { newValue in
                                config.showTomorrow = newValue
                                saveConfigImmediately()
                            }
                        )
                    ) {
                        Text("Next Due").tag(true)
                        Text("Period Total").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)

                Toggle(
                    isOn: Binding(
                        get: { config.showUpcoming },
                        set: { newValue in
                            config.showUpcoming = newValue
                            saveConfigImmediately()
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show Upcoming List")
                        Text("Display upcoming payables with category dots")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(
                    isOn: Binding(
                        get: { config.showCount },
                        set: { newValue in
                            config.showCount = newValue
                            saveConfigImmediately()
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show Payables Count")
                        Text("Show active count on the summary side")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Content")
            } footer: {
                Text("Content options apply to the Medium (4×2) and Large (4×4) widgets. Small and Lock Screen widgets always highlight your next due bill.")
            }

            // MARK: - Adding & Glass Tips for Apple Devices
            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "plus.app.fill", tint: .indigo)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Add to Home Screen or Lock Screen")
                            .font(.subheadline.weight(.semibold))
                        #if os(iOS)
                        Text("Touch and hold an empty area on your Home Screen, tap Edit → Add Widget, and choose Payables. For translucent glass widgets, switch your Home Screen style to Clear or Tinted under Edit → Customize.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        #else
                        Text("Click the date and time in the menu bar or right-click your desktop, choose Edit Widgets, then search for Payables.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        #endif
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("Adding Widgets")
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Widgets")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Reset") {
                    resetToDefaults()
                }
                .disabled(!config.isCustomized)
            }
        }
        .onAppear {
            customTintPickerColor = WidgetColorHelper.color(fromHex: config.tintColorHex)
            if let textHex = config.textColorHex {
                customTextPickerColor = WidgetColorHelper.color(fromHex: textHex)
            }
            Task {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            loadPickedPhoto(newItem)
        }
        .photosPicker(
            isPresented: $isWallpaperPickerPresented,
            selection: $selectedWallpaperItem,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: selectedWallpaperItem) { _, newItem in
            guard let newItem else { return }
            loadPreviewWallpaperPhoto(newItem)
        }
        .onDisappear {
            flushPendingSaves()
        }
        .alert(
            "Unable to Load Image",
            isPresented: Binding(
                get: { photoLoadErrorMessage != nil },
                set: { if !$0 { photoLoadErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { photoLoadErrorMessage = nil }
        } message: {
            Text(photoLoadErrorMessage ?? "Please try selecting another photo.")
        }
    }

    // MARK: - Tinted Controls

    @ViewBuilder
    private var tintedStyleControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tint Color")
                    .font(.body)
                Spacer()
                if let match = tintSwatches.first(where: { $0.hex.uppercased() == config.tintColorHex.uppercased() }) {
                    Text(match.name)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Custom")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(tintSwatches, id: \.hex) { swatch in
                        colorSwatchButton(
                            hex: swatch.hex,
                            isSelected: config.tintColorHex.uppercased() == swatch.hex.uppercased()
                        ) {
                            config.tintColorHex = swatch.hex
                            customTintPickerColor = WidgetColorHelper.color(fromHex: swatch.hex)
                            saveConfigImmediately()
                        }
                    }

                    ColorPicker("", selection: $customTintPickerColor, supportsOpacity: false)
                        .labelsHidden()
                        .onChange(of: customTintPickerColor) { _, newColor in
                            let hex = WidgetColorHelper.hexString(from: newColor)
                            if config.tintColorHex.uppercased() != hex.uppercased() {
                                config.tintColorHex = hex
                                scheduleDebouncedSave()
                            }
                        }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.vertical, 2)

        Picker(
            "Tint Tone",
            selection: Binding(
                get: { config.tintTone },
                set: { newTone in
                    config.tintTone = newTone
                    saveConfigImmediately()
                }
            )
        ) {
            ForEach(WidgetTintTone.allCases) { tone in
                Text(tone.displayTitle).tag(tone)
            }
        }
        .pickerStyle(.segmented)
        .padding(.vertical, 2)
    }

    // MARK: - Photo Controls

    @ViewBuilder
    private var photoStyleControls: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "photo.fill", tint: .blue)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text("Background Photo")
                    .font(.body)
                Text(config.hasBackgroundImage ? "Photo applied to Home Screen widgets" : "Choose a photo from your library")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if isLoadingPhoto {
                ProgressView()
                    .controlSize(.small)
            } else {
                PhotosPicker(
                    selection: $selectedPhotoItem,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Text(config.hasBackgroundImage ? "Change" : "Choose")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }

        if config.hasBackgroundImage {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Photo Blur")
                        .font(.body)
                    Spacer()
                    Text("\(Int(config.photoBlur.rounded())) pt")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { config.photoBlur },
                        set: { newValue in
                            config.photoBlur = newValue
                            needsBlurBake = true
                            scheduleDebouncedSave()
                        }
                    ),
                    in: 0...25,
                    step: 1,
                    onEditingChanged: { editing in
                        if !editing {
                            saveConfigImmediately()
                        }
                    }
                )
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Photo Dimming")
                        .font(.body)
                    Spacer()
                    Text("\(Int((config.photoDimming * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { config.photoDimming },
                        set: { newValue in
                            config.photoDimming = newValue
                            scheduleDebouncedSave()
                        }
                    ),
                    in: 0...0.80,
                    onEditingChanged: { editing in
                        if !editing {
                            saveConfigImmediately()
                        }
                    }
                )
            }
            .padding(.vertical, 2)

            Button(role: .destructive) {
                removeBackgroundPhoto()
            } label: {
                Label("Remove Photo", systemImage: "trash")
            }
        }
    }

    // MARK: - Text Color Controls

    @ViewBuilder
    private var textColorControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Text Color")
                    .font(.body)
                Spacer()
                if config.textColorHex != nil {
                    Button("Auto") {
                        config.textColorHex = nil
                        saveConfigImmediately()
                    }
                    .font(.footnote.weight(.medium))
                } else {
                    Text("Auto")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    autoSwatchButton(isSelected: config.textColorHex == nil) {
                        config.textColorHex = nil
                        saveConfigImmediately()
                    }

                    ForEach(textSwatches, id: \.hex) { swatch in
                        colorSwatchButton(
                            hex: swatch.hex,
                            isSelected: config.textColorHex?.uppercased() == swatch.hex.uppercased()
                        ) {
                            config.textColorHex = swatch.hex
                            customTextPickerColor = WidgetColorHelper.color(fromHex: swatch.hex)
                            saveConfigImmediately()
                        }
                    }

                    ColorPicker("", selection: $customTextPickerColor, supportsOpacity: false)
                        .labelsHidden()
                        .onChange(of: customTextPickerColor) { _, newColor in
                            let hex = WidgetColorHelper.hexString(from: newColor)
                            if config.textColorHex?.uppercased() != hex.uppercased() {
                                config.textColorHex = hex
                                scheduleDebouncedSave()
                            }
                        }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.vertical, 2)
    }

    private var appearanceFooterText: String {
        switch config.backgroundStyle {
        case .adaptive:
            return "Adaptive automatically matches Light Mode, Dark Mode, and Apple's Clear & Tinted Liquid Glass Home Screen styles."
        case .tinted:
            return "Choose a Soft subtle wash or Vibrant full-color gradient. In iOS Clear or Tinted mode, Apple applies Liquid Glass automatically."
        case .photo:
            return "Use Blur and Dimming to keep amounts and due dates crisp over any photo."
        }
    }

    // MARK: - Live Preview Canvas (Continuously Morphing Card Shell)

    @ViewBuilder
    private var previewCanvas: some View {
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

    private var previewWallpaperMenuButton: some View {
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
    private var previewWallpaperBackdrop: some View {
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
    private func presetWallpaperView(for preset: PreviewWallpaperPreset) -> some View {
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

    private func wallpaperSwiftUIImage(_ image: WidgetPlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #else
        Image(systemName: "photo")
        #endif
    }

    // MARK: - Swatch Controls

    private func autoSwatchButton(isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white, Color(white: 0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 30, height: 30)

                if isSelected {
                    Circle()
                        .strokeBorder(appearance.effectiveAccentColor, lineWidth: 2.5)
                        .frame(width: 36, height: 36)
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Auto")
    }

    private func colorSwatchButton(hex: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(WidgetColorHelper.color(fromHex: hex))
                    .frame(width: 30, height: 30)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                    )

                if isSelected {
                    Circle()
                        .strokeBorder(appearance.effectiveAccentColor, lineWidth: 2.5)
                        .frame(width: 36, height: 36)
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Persistence & Photo Handling

    private func loadPreviewWallpaperPhoto(_ item: PhotosPickerItem) {
        Task {
            do {
                if let rawData = try await item.loadTransferable(type: Data.self) {
                    let savedImage = await Task.detached(priority: .userInitiated) {
                        PreviewWallpaperStore.save(rawData: rawData)
                    }.value
                    await MainActor.run {
                        selectedWallpaperItem = nil
                        if let savedImage {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                customPreviewWallpaper = savedImage
                            }
                        } else {
                            photoLoadErrorMessage = "Unable to process the selected wallpaper image."
                        }
                    }
                } else {
                    await MainActor.run {
                        selectedWallpaperItem = nil
                        photoLoadErrorMessage = "Unable to load selected wallpaper."
                    }
                }
            } catch {
                await MainActor.run {
                    selectedWallpaperItem = nil
                    photoLoadErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem) {
        isLoadingPhoto = true
        let currentBlur = config.photoBlur
        Task {
            do {
                if let rawData = try await item.loadTransferable(type: Data.self) {
                    let saved = await Task.detached(priority: .userInitiated) {
                        WidgetSharedStore.saveBackgroundImage(rawData: rawData, blurRadius: currentBlur)
                    }.value

                    await MainActor.run {
                        isLoadingPhoto = false
                        selectedPhotoItem = nil
                        if saved {
                            previewBackgroundImage = WidgetSharedStore.loadSourceBackgroundImage()
                            config.backgroundStyle = .photo
                            config.hasBackgroundImage = true
                            config.backgroundImageRevision += 1
                            saveConfigImmediately()
                        } else {
                            photoLoadErrorMessage = "The selected image could not be processed."
                        }
                    }
                } else {
                    await MainActor.run {
                        isLoadingPhoto = false
                        selectedPhotoItem = nil
                        photoLoadErrorMessage = "Unable to load selected image."
                    }
                }
            } catch {
                await MainActor.run {
                    isLoadingPhoto = false
                    selectedPhotoItem = nil
                    photoLoadErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func removeBackgroundPhoto() {
        WidgetSharedStore.removeBackgroundImage()
        previewBackgroundImage = nil
        config.hasBackgroundImage = false
        config.photoBlur = WidgetAppearanceConfig.defaultPhotoBlur
        config.photoDimming = WidgetAppearanceConfig.defaultPhotoDimming
        config.backgroundImageRevision += 1
        needsBlurBake = false
        saveConfigImmediately()
    }

    private func saveConfigImmediately() {
        pendingDebounceTask?.cancel()
        needsConfigFlush = false
        let currentConfig = config
        if needsBlurBake && currentConfig.hasBackgroundImage {
            needsBlurBake = false
            WidgetSharedStore.renderBlurredBackground(blurRadius: currentConfig.photoBlur)
        }
        WidgetSharedStore.saveConfig(currentConfig)
        WidgetSyncCoordinator.shared.reloadWidgetTimelines()
    }

    private func scheduleDebouncedSave() {
        needsConfigFlush = true
        pendingDebounceTask?.cancel()
        let snapshotConfig = config
        let shouldBakeBlur = needsBlurBake && snapshotConfig.hasBackgroundImage

        pendingDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            if shouldBakeBlur {
                await Task.detached(priority: .userInitiated) {
                    WidgetSharedStore.renderBlurredBackground(blurRadius: snapshotConfig.photoBlur)
                }.value
            }
            await MainActor.run {
                needsBlurBake = false
                needsConfigFlush = false
                WidgetSharedStore.saveConfig(snapshotConfig)
                WidgetSyncCoordinator.shared.reloadWidgetTimelines()
            }
        }
    }

    private func flushPendingSaves() {
        pendingDebounceTask?.cancel()
        guard needsConfigFlush || needsBlurBake else { return }
        let snapshotConfig = config
        if needsBlurBake && snapshotConfig.hasBackgroundImage {
            WidgetSharedStore.renderBlurredBackground(blurRadius: snapshotConfig.photoBlur)
        }
        needsBlurBake = false
        needsConfigFlush = false
        WidgetSharedStore.saveConfig(snapshotConfig)
        WidgetSyncCoordinator.shared.reloadWidgetTimelines()
    }

    private func resetToDefaults() {
        pendingDebounceTask?.cancel()
        needsBlurBake = false
        needsConfigFlush = false
        WidgetSharedStore.removeBackgroundImage()
        previewBackgroundImage = nil
        config = .default
        customTintPickerColor = WidgetColorHelper.color(fromHex: WidgetAppearanceConfig.defaultTintColorHex)
        WidgetSharedStore.saveConfig(config)
        WidgetSyncCoordinator.shared.reloadWidgetTimelines()
    }
}

// MARK: - Preview Wallpaper Presets & Local Storage

private enum PreviewWallpaperPreset: String, CaseIterable, Identifiable {
    case system = "system"
    case midnight = "midnight"
    case aurora = "aurora"
    case sunset = "sunset"
    case daylight = "daylight"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .system: return "Apple Default"
        case .midnight: return "Midnight"
        case .aurora: return "Aurora"
        case .sunset: return "Sunset"
        case .daylight: return "Daylight"
        }
    }
}

private enum PreviewWallpaperStore {
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("PayablesPreview", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("device_preview_wallpaper.jpg")
    }

    static func load() -> WidgetPlatformImage? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return WidgetPlatformImage(data: data)
    }

    static func save(rawData: Data) -> WidgetPlatformImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }

        #if canImport(UIKit)
        let image = UIImage(cgImage: cgImage)
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        #elseif canImport(AppKit)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]),
              let image = NSImage(data: jpeg) else { return nil }
        #endif

        try? jpeg.write(to: fileURL, options: .atomic)
        return image
    }

    static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

#Preview {
    NavigationStack {
        WidgetSettingsView()
    }
    .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
