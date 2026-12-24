//
//  WidgetSettingsView.swift
//  Payables
//

import SwiftUI
import SwiftData
import PhotosUI
import ImageIO

struct WidgetSettingsView: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.appAppearance) var appearance
    @Query(sort: \Payable.nextDueDate) var allPayables: [Payable]

    #if os(iOS)
    @Environment(\.hasVerticalSideBar) var hasVerticalSideBar
    #endif
    @AppStorage("defaultCurrency") var defaultCurrency = "USD"
    @AppStorage("widgetPreviewWallpaperPreset") var previewWallpaperPresetRaw = PreviewWallpaperPreset.system.rawValue
    @State var exchangeService = CurrencyExchangeService.shared

    @State var selectedSize: PayablesWidgetPreviewSize = .medium
    @State var config: WidgetAppearanceConfig = WidgetSharedStore.loadConfig()
    @State var previewBackgroundImage: WidgetPlatformImage? = WidgetSharedStore.loadSourceBackgroundImage()
    @State var selectedPhotoItem: PhotosPickerItem? = nil
    @State var customPreviewWallpaper: WidgetPlatformImage? = PreviewWallpaperStore.load()
    @State var selectedWallpaperItem: PhotosPickerItem? = nil
    @State var isWallpaperPickerPresented = false
    @State var customTintPickerColor: Color = WidgetColorHelper.color(fromHex: WidgetAppearanceConfig.defaultTintColorHex)
    @State var customTextPickerColor: Color = .white
    @State var isLoadingPhoto = false
    @State var photoLoadErrorMessage: String? = nil

    @State var pendingDebounceTask: Task<Void, Never>? = nil
    @State var needsBlurBake = false
    @State var needsConfigFlush = false

    let tintSwatches: [(name: String, hex: String)] = [
        ("Indigo", "#3B3F8C"),
        ("Blue", "#0A66C2"),
        ("Teal", "#0D7377"),
        ("Emerald", "#1D6B4F"),
        ("Plum", "#6B2D78"),
        ("Coral", "#B83B5E"),
        ("Amber", "#9A5B13"),
        ("Graphite", "#2C2C34")
    ]

    let textSwatches: [(name: String, hex: String)] = [
        ("White", "#FFFFFF"),
        ("Ink", "#17191F"),
        ("Sky", "#64D2FF"),
        ("Mint", "#63E6BE"),
        ("Gold", "#FFD60A")
    ]

    var liveSnapshot: WidgetSnapshot {
        let items = WidgetSyncCoordinator.makeWidgetItems(from: allPayables)
        return WidgetSnapshot(
            generatedAt: Date(),
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: exchangeService.ratesPerUSD,
            items: items
        )
    }

    var showsListOptions: Bool {
        selectedSize == .medium || selectedSize == .large
    }

    var showsAppearanceControls: Bool {
        selectedSize != .lockScreen
    }

    let sizeMorphAnimation = Animation.spring(response: 0.46, dampingFraction: 0.82, blendDuration: 0.12)


    init() {}

    var previewCardDimensions: (width: CGFloat, height: CGFloat, cornerRadius: CGFloat) {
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

    var previewStageHeight: CGFloat {
        switch selectedSize {
        case .small, .medium:
            return 216
        case .large:
            return 384
        case .lockScreen:
            return 168
        }
    }

    var activeWallpaperPreset: PreviewWallpaperPreset {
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

                    NativeSegmentedControl(
                        "Widget Size",
                        selection: Binding(
                            get: { selectedSize },
                            set: { newSize in
                                withAnimation(sizeMorphAnimation) {
                                    selectedSize = newSize
                                }
                            }
                        ),
                        items: {
                            #if os(macOS)
                            return [PayablesWidgetPreviewSize.small, .medium, .large]
                            #else
                            return PayablesWidgetPreviewSize.allCases
                            #endif
                        }(),
                        title: { $0.shortLabel },
                        placement: .standalone
                    )
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }

            #if os(macOS)
            if !WidgetSharedStore.isUsingSharedAppGroup {
                Section {
                    HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "exclamationmark.triangle.fill", tint: .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("App Group Signing Required for Desktop Widgets")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("Sign the macOS build with your Apple Developer team in Xcode so Desktop Widgets can read live payables.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .nativeAdaptiveRowBackground()
            }
            #endif

            // MARK: - Apple-Native Appearance Section
            if showsAppearanceControls {
                Section {
                    // Background Style Switcher: Adaptive | Tinted | Photo
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Background Style")
                            .font(.body)

                        NativeSegmentedControl(
                            "Background Style",
                            selection: Binding(
                                get: { config.backgroundStyle },
                                set: { newStyle in
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        config.backgroundStyle = newStyle
                                    }
                                    saveConfigImmediately()
                                }
                            ),
                            items: WidgetBackgroundStyle.allCases,
                            title: { $0.displayTitle }
                        )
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
                .nativeAdaptiveRowBackground()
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
                .nativeAdaptiveRowBackground()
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

                        NativeSegmentedControl(
                            "Payables to Display",
                            selection: Binding(
                                get: { config.payablesFilter },
                                set: { newFilter in
                                    config.payablesFilter = newFilter
                                    saveConfigImmediately()
                                }
                            ),
                            items: WidgetPayablesFilter.allCases,
                            title: { $0.displayTitle }
                        )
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

                    NativeSegmentedControl(
                        "Primary Summary",
                        selection: Binding(
                            get: { config.showTomorrow },
                            set: { newValue in
                                config.showTomorrow = newValue
                                saveConfigImmediately()
                            }
                        ),
                        options: [
                            NativeSegmentedOption(value: true, title: "Next Due"),
                            NativeSegmentedOption(value: false, title: "Period Total"),
                        ]
                    )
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
            .nativeAdaptiveRowBackground()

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
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Widgets")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                #if os(iOS)
                if hasVerticalSideBar {
                    Button {
                        resetToDefaults()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(!config.isCustomized)
                    .accessibilityLabel("Reset Widgets")
                } else {
                    Button("Reset") {
                        resetToDefaults()
                    }
                    .disabled(!config.isCustomized)
                }
                #else
                Button("Reset") {
                    resetToDefaults()
                }
                .disabled(!config.isCustomized)
                #endif
            }
            .preferVerticalBarAxis()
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
    var tintedStyleControls: some View {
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

        NativeSegmentedControl(
            "Tint Tone",
            selection: Binding(
                get: { config.tintTone },
                set: { newTone in
                    config.tintTone = newTone
                    saveConfigImmediately()
                }
            ),
            items: WidgetTintTone.allCases,
            title: { $0.displayTitle }
        )
        .padding(.vertical, 2)
    }

    // MARK: - Photo Controls

    @ViewBuilder
    var photoStyleControls: some View {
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
    var textColorControls: some View {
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

    var appearanceFooterText: String {
        switch config.backgroundStyle {
        case .adaptive:
            return "Adaptive automatically matches Light Mode, Dark Mode, and Apple's Clear & Tinted Liquid Glass Home Screen styles."
        case .tinted:
            return "Choose a Soft subtle wash or Vibrant full-color gradient. In iOS Clear or Tinted mode, Apple applies Liquid Glass automatically."
        case .photo:
            return "Use Blur and Dimming to keep amounts and due dates crisp over any photo."
        }
    }


    // MARK: - Swatch Controls

    func autoSwatchButton(isSelected: Bool, action: @escaping () -> Void) -> some View {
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

    func colorSwatchButton(hex: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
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

    func loadPreviewWallpaperPhoto(_ item: PhotosPickerItem) {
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

    func loadPickedPhoto(_ item: PhotosPickerItem) {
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

    func removeBackgroundPhoto() {
        WidgetSharedStore.removeBackgroundImage()
        previewBackgroundImage = nil
        config.hasBackgroundImage = false
        config.photoBlur = WidgetAppearanceConfig.defaultPhotoBlur
        config.photoDimming = WidgetAppearanceConfig.defaultPhotoDimming
        config.backgroundImageRevision += 1
        needsBlurBake = false
        saveConfigImmediately()
    }

    func saveConfigImmediately() {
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

    func scheduleDebouncedSave() {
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

    func flushPendingSaves() {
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

    func resetToDefaults() {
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

#Preview {
    NavigationStack {
        WidgetSettingsView()
    }
    .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
