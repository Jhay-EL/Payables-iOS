//
//  CustomIconsPickerView.swift
//  Payables
//
//  Unified Custom Brand Icons picker:
//  - Primary: Bundled offline theSVG Brand Catalog (8,153+ brands, zero API key, instant search)
//  - Secondary: Brandfetch Brand API fallback for niche/regional brands
//  - My Icons: Saved icons + Photos library import + multi-select management
//

import SwiftUI
import SwiftData
import PhotosUI

private enum CustomIconsPickerTab: String, CaseIterable, Identifiable {
    case brandCatalog = "Brand Logos"
    case myIcons = "My Icons"

    var id: String { rawValue }
}

struct CustomIconsPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage(BrandGeneratorProvider.storageKey)
    private var generatorProviderRaw: String = BrandGeneratorProvider.theSVG.rawValue

    var initialQuery: String = ""
    let onSelect: (_ fileName: String, _ brandColorHexes: [String]) -> Void

    @State private var activeTab: CustomIconsPickerTab = .brandCatalog

    // Shared Search State
    @State private var searchQuery: String
    @State private var showingSettings: Bool = false
    @State private var errorMessage: String? = nil

    // Primary: Offline theSVG Catalog State
    @State private var catalogMatches: [TheSVGBrand] = []
    @State private var catalogSearchTask: Task<Void, Never>? = nil
    @State private var focusedBrandForVariants: TheSVGBrand? = nil
    @State private var savingVariantID: String? = nil

    // Secondary: Brandfetch State
    @State private var brandfetchResults: [BrandSearchResult] = []
    @State private var isSearchingBrandfetch: Bool = false
    @State private var downloadingBrandfetchURL: String? = nil
    @State private var hasConfiguredApiKey: Bool = BrandfetchKeyStore.isConfigured

    // Saved / Imported Icons State
    @State private var savedIcons: [SavedCustomIcon]
    @State private var isSelectionMode: Bool = false
    @State private var selectedFileNames: Set<String> = []
    @State private var showingDeleteConfirm: Bool = false
    @State private var iconPendingDelete: SavedCustomIcon? = nil
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto: Bool = false

    private var activeProvider: BrandGeneratorProvider {
        BrandGeneratorProvider(rawValue: generatorProviderRaw) ?? .theSVG
    }

    init(
        initialQuery: String = "",
        onSelect: @escaping (_ fileName: String, _ brandColorHexes: [String]) -> Void
    ) {
        let trimmedInitial = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        self.initialQuery = trimmedInitial
        self.onSelect = onSelect
        self._searchQuery = State(initialValue: trimmedInitial)
        self._savedIcons = State(initialValue: CustomIconsStore.shared.listIcons())
        self._catalogMatches = State(initialValue: [])
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 144, maximum: 200), spacing: 12)
    ]

    private let savedGridColumns = [
        GridItem(.adaptive(minimum: 96, maximum: 130), spacing: 12)
    ]

    /// Builds the displayed offline theSVG grid items:
    /// - If a specific brand is drilled into OR the query narrows to <= 3 brands, shows all variants directly.
    /// - Otherwise shows one crisp summary card per brand.
    private var displayedSVGItems: [TheSVGVariantItem] {
        if let focused = focusedBrandForVariants {
            return focused.variants.map {
                TheSVGVariantItem(brand: focused, variant: $0, isBrandSummaryCard: false)
            }
        }

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && catalogMatches.count <= 3 {
            return catalogMatches.flatMap { brand in
                brand.variants.map { variant in
                    TheSVGVariantItem(brand: brand, variant: variant, isBrandSummaryCard: false)
                }
            }
        }

        return catalogMatches.map { brand in
            TheSVGVariantItem(
                brand: brand,
                variant: brand.primaryVariant,
                isBrandSummaryCard: true
            )
        }
    }

    private var flattenedBrandfetchVariations: [FlattenedLogoVariation] {
        var items: [FlattenedLogoVariation] = []
        for (brandIdx, brand) in brandfetchResults.enumerated() {
            let colorHexes = brand.colors.map(\.hex)
            for (logoIdx, logo) in brand.logos.enumerated() {
                for (fmtIdx, format) in logo.formats.enumerated() {
                    items.append(
                        FlattenedLogoVariation(
                            id: "\(brandIdx)_\(logoIdx)_\(fmtIdx)_\(format.src)",
                            brandName: brand.name,
                            domain: brand.domain,
                            logoType: logo.type,
                            logoTheme: logo.theme,
                            logoFormat: format.format,
                            logoURLString: format.src,
                            brandColorHexes: colorHexes
                        )
                    )
                }
            }
        }
        return items
    }

    var body: some View {
        Group {
            #if os(macOS)
            macOSPickerBody
            #else
            iOSPickerBody
            #endif
        }
        .sheet(isPresented: $showingSettings, onDismiss: {
            hasConfiguredApiKey = BrandfetchKeyStore.isConfigured
            refreshOfflineCatalogSearch()

            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if activeProvider == .brandfetch && hasConfiguredApiKey {
                if errorMessage?.contains("API key") == true {
                    errorMessage = nil
                }
                if !trimmed.isEmpty && brandfetchResults.isEmpty {
                    Task { await performBrandfetchSearch() }
                }
            } else if activeProvider == .theSVG {
                errorMessage = nil
            }
        }) {
            NavigationStack {
                BrandGeneratorSettingsView(isPresentedInSheet: true)
            }
            .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 460, idealHeight: 560)
        }
        .confirmationDialog(
            "Delete Selected Icons",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete \(selectedFileNames.count) \(selectedFileNames.count == 1 ? "Icon" : "Icons")", role: .destructive) {
                deleteIconsFromStoreAndDatabase(fileNames: selectedFileNames)
                selectedFileNames.removeAll()
                isSelectionMode = false
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the selected custom icons from your library and clears them from any payables using them.")
        }
        .confirmationDialog(
            "Delete Icon",
            isPresented: Binding(
                get: { iconPendingDelete != nil },
                set: { if !$0 { iconPendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: iconPendingDelete
        ) { icon in
            Button("Delete \"\(icon.brandName)\"", role: .destructive) {
                deleteIconsFromStoreAndDatabase(fileNames: [icon.fileName])
                iconPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                iconPendingDelete = nil
            }
        } message: { icon in
            Text("This permanently removes \"\(icon.brandName)\" from your library and clears it from any payables using it.")
        }
        .onAppear {
            hasConfiguredApiKey = BrandfetchKeyStore.isConfigured
            if activeProvider == .theSVG {
                if catalogMatches.isEmpty {
                    scheduleOfflineCatalogSearch(debounced: false)
                }
            } else if activeProvider == .brandfetch,
                      hasConfiguredApiKey,
                      !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      brandfetchResults.isEmpty {
                Task { await performBrandfetchSearch() }
            }
        }
        .onDisappear {
            catalogSearchTask?.cancel()
            catalogSearchTask = nil
            SVGRasterizer.shared.releaseIdleRenderers()
        }
        .onChange(of: searchQuery) { _, _ in
            if activeProvider == .theSVG {
                focusedBrandForVariants = nil
                scheduleOfflineCatalogSearch(debounced: true)
            }
        }
        .onChange(of: generatorProviderRaw) { _, _ in
            errorMessage = nil
            focusedBrandForVariants = nil
            if activeProvider == .theSVG {
                scheduleOfflineCatalogSearch(debounced: false)
            } else {
                let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && brandfetchResults.isEmpty && hasConfiguredApiKey {
                    Task { await performBrandfetchSearch() }
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #endif
    }

    #if os(macOS)
    private var macOSPickerBody: some View {
        VStack(spacing: 0) {
            // Native macOS Sheet Header with centered segmented control & trailing action
            ZStack {
                HStack(spacing: 12) {
                    Text("Custom Icons")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Spacer()

                    if activeTab == .brandCatalog {
                        Button {
                            showingSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .controlSize(.regular)
                        .help("Brand Logo Settings")
                        .accessibilityLabel("Brand Logo Settings")
                    } else if !savedIcons.isEmpty {
                        if isSelectionMode {
                            HStack(spacing: 8) {
                                Button(role: .destructive) {
                                    showingDeleteConfirm = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)
                                .disabled(selectedFileNames.isEmpty)
                                .help("Delete Selected Icons")

                                Button("Done") {
                                    isSelectionMode = false
                                    selectedFileNames.removeAll()
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        } else {
                            Button("Select") {
                                isSelectionMode = true
                            }
                            .buttonStyle(.bordered)
                            .tint(.primary)
                        }
                    }
                }

                Picker("Icon Source", selection: $activeTab) {
                    ForEach(CustomIconsPickerTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .onChange(of: activeTab) { _, newTab in
                if newTab != .myIcons {
                    isSelectionMode = false
                    selectedFileNames.removeAll()
                }
            }

            Divider()

            // Active Tab Content
            Group {
                if activeTab == .brandCatalog {
                    brandCatalogContent
                        .padding(.top, 12)
                } else {
                    myIconsContent
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            Divider()

            // Native macOS Sheet Footer
            HStack {
                Spacer()

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
    }
    #endif

    private var iOSPickerBody: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Mode Switcher
                NativeSegmentedControl(
                    "Icon Source",
                    selection: Binding(
                        get: { activeTab },
                        set: { newTab in
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                activeTab = newTab
                            }
                        }
                    ),
                    items: CustomIconsPickerTab.allCases,
                    title: { $0.rawValue },
                    placement: .standalone
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .onChange(of: activeTab) { _, newTab in
                    if newTab != .myIcons {
                        isSelectionMode = false
                        selectedFileNames.removeAll()
                    }
                }

                // Active Tab Content
                ZStack {
                    if activeTab == .brandCatalog {
                        brandCatalogContent
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .leading)),
                                removal: .opacity.combined(with: .move(edge: .leading))
                            ))
                    } else {
                        myIconsContent
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .trailing)),
                                removal: .opacity.combined(with: .move(edge: .trailing))
                            ))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: activeTab)
            }
            .background(Color(nsColorOrUIColor: .systemGroupedBackground))
            .navigationTitle("Custom Icons")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }

                ToolbarItem(placement: .primaryAction) {
                    if activeTab == .brandCatalog {
                        Button {
                            showingSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Brand Logo Settings")
                    } else if !savedIcons.isEmpty {
                        if isSelectionMode {
                            HStack(spacing: 12) {
                                Button(role: .destructive) {
                                    showingDeleteConfirm = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .disabled(selectedFileNames.isEmpty)

                                Button("Done") {
                                    isSelectionMode = false
                                    selectedFileNames.removeAll()
                                }
                            }
                        } else {
                            Button("Select") {
                                isSelectionMode = true
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Brand Catalog / Brandfetch Tab

    private var brandCatalogContent: some View {
        VStack(spacing: 0) {
            // Generic Search Input Bar
            LiquidGlassSearchBar(
                text: $searchQuery,
                prompt: "Search",
                actionTitle: activeProvider == .brandfetch ? "Search" : nil,
                actionDisabled: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || isSearchingBrandfetch
                    || downloadingBrandfetchURL != nil,
                onClear: {
                    focusedBrandForVariants = nil
                    brandfetchResults = []
                    errorMessage = nil
                    refreshOfflineCatalogSearch()
                },
                onSubmit: {
                    if activeProvider == .brandfetch {
                        Task { await performBrandfetchSearch() }
                    } else {
                        refreshOfflineCatalogSearch()
                    }
                }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            if activeProvider == .theSVG {
                theSVGOfflineCatalogBody
            } else {
                brandfetchSecondaryBody
            }
        }
    }

    // MARK: - Primary: Offline theSVG Catalog Body

    private var theSVGOfflineCatalogBody: some View {
        VStack(spacing: 0) {
            if let errorMessage {
                errorBanner(errorMessage)
            }

            if !displayedSVGItems.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Header row (Back pill when viewing a brand's variants, or Popular / Matches header)
                        HStack(spacing: 8) {
                            if let focused = focusedBrandForVariants {
                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        focusedBrandForVariants = nil
                                    }
                                } label: {
                                    let accent = appearance.effectiveAccentColor
                                    HStack(spacing: 4) {
                                        Image(systemName: "chevron.left")
                                            .font(.caption.weight(.semibold))
                                        Text("All Results")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(accent.contrastingForegroundColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(accent, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Text(focused.title)
                                    .font(.headline)
                                    .lineLimit(1)
                            } else {
                                let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                                Text(trimmed.isEmpty ? "Popular Brands" : "Matches")
                                    .font(.headline)
                            }

                            Spacer()

                            Text("\(displayedSVGItems.count) \(displayedSVGItems.count == 1 ? "logo" : "logos")")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.gray, in: Capsule())
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            ForEach(displayedSVGItems) { item in
                                TheSVGVariantCardView(
                                    item: item,
                                    isSaving: savingVariantID == item.id,
                                    colorScheme: colorScheme
                                ) {
                                    handleSVGTap(item)
                                }
                                .disabled(savingVariantID != nil)
                            }
                        }
                        .padding(.horizontal, 16)

                        // Secondary Brandfetch Fallback Footer
                        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            brandfetchFallbackCard
                                .padding(.horizontal, 16)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 24)
                }
            } else {
                Spacer()
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                            .frame(width: 64, height: 64)
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    Text("No Offline Match for \"\(searchQuery)\"")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    Text("This brand isn't in your offline theSVG collection yet. Try searching with Brandfetch or import an image from Photos.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                generatorProviderRaw = BrandGeneratorProvider.brandfetch.rawValue
                            }
                            if hasConfiguredApiKey {
                                Task { await performBrandfetchSearch() }
                            }
                        } label: {
                            Label("Search with Brandfetch", systemImage: "photo.badge.magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            showingSettings = true
                        } label: {
                            Label("Check Updates", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.small)
                    .padding(.top, 4)
                }
                Spacer()
            }
        }
    }

    private var brandfetchFallbackCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.badge.magnifyingglass")
                .font(.title3)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 2) {
                Text("Looking for a different logo?")
                    .font(.subheadline.weight(.medium))
                Text("Search Brandfetch as a secondary cloud source")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button("Try Brandfetch") {
                withAnimation(.snappy(duration: 0.22)) {
                    generatorProviderRaw = BrandGeneratorProvider.brandfetch.rawValue
                }
                if hasConfiguredApiKey {
                    Task { await performBrandfetchSearch() }
                }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Secondary: Brandfetch Cloud Search Body

    private var brandfetchSecondaryBody: some View {
        VStack(spacing: 0) {
            if !hasConfiguredApiKey {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Brandfetch API Key Required")
                                .font(.subheadline.weight(.semibold))
                            Text("Add your free Brandfetch API key to search niche or regional brands not in the offline theSVG catalog.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        showingSettings = true
                    } label: {
                        Label("Configure Brandfetch API Key", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(14)
                .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }

            if let errorMessage {
                errorBanner(errorMessage)
            }

            if isSearchingBrandfetch {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Searching Brandfetch for \"\(searchQuery)\"...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else if !flattenedBrandfetchVariations.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Brandfetch Logos")
                                .font(.headline)
                            Spacer()
                            Text("\(flattenedBrandfetchVariations.count) available")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.gray, in: Capsule())
                        }
                        .padding(.horizontal, 16)

                        if let firstBrand = brandfetchResults.first, !firstBrand.colors.isEmpty {
                            HStack(spacing: 8) {
                                Text("Brand Colors")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                ForEach(firstBrand.colors.prefix(6)) { color in
                                    Circle()
                                        .fill(Color(hex: color.hex))
                                        .frame(width: 18, height: 18)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                        )
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                        }

                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            ForEach(flattenedBrandfetchVariations) { item in
                                LogoVariationCardView(
                                    variation: item,
                                    isDownloading: downloadingBrandfetchURL == item.logoURLString,
                                    colorScheme: colorScheme
                                ) {
                                    Task { await downloadAndSelectBrandfetch(item) }
                                }
                                .disabled(downloadingBrandfetchURL != nil)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .padding(.top, 4)
                }
            } else {
                Spacer()
                VStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.indigo.opacity(0.14))
                            .frame(width: 64, height: 64)
                        Image(systemName: "photo.badge.magnifyingglass")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.indigo)
                    }

                    Text("Search Brandfetch (Secondary)")
                        .font(.headline)

                    Text("Enter a brand name or website domain (e.g. netflix.com or a local service) and tap Search to query Brandfetch.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: - My Icons Tab

    private var myIconsContent: some View {
        VStack(spacing: 12) {
            if !isSelectionMode {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    let accent = appearance.effectiveAccentColor
                    let foreground = accent.contrastingForegroundColor
                    HStack(spacing: 8) {
                        if isImportingPhoto {
                            ProgressView()
                                .controlSize(.small)
                                .tint(foreground)
                            Text("Importing Image...")
                        } else {
                            Image(systemName: "photo.badge.plus")
                            Text("Import Icon from Photos")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(foreground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .disabled(isImportingPhoto)
                .onChange(of: selectedPhotoItem) { _, newItem in
                    guard let newItem else { return }
                    Task { await importPhoto(item: newItem) }
                }
            }

            if savedIcons.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.secondary.opacity(0.14))
                            .frame(width: 64, height: 64)
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    Text("No Saved Custom Icons")
                        .font(.headline)

                    Text("Icons you select from the offline catalog, Brandfetch, or Photos appear here for quick reuse.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: savedGridColumns, spacing: 12) {
                        ForEach(savedIcons) { icon in
                            let isSelected = selectedFileNames.contains(icon.fileName)
                            Button {
                                if isSelectionMode {
                                    if isSelected {
                                        selectedFileNames.remove(icon.fileName)
                                    } else {
                                        selectedFileNames.insert(icon.fileName)
                                    }
                                } else {
                                    onSelect(icon.fileName, icon.brandColorHexes)
                                    dismiss()
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    let metrics = CustomIconsStore.shared.visualMetrics(for: icon.fileName)
                                    let tileBackdrop: Color = {
                                        if colorScheme == .dark && metrics.needsLightBackingInDarkMode {
                                            return Color(hex: "#EAEFF8")
                                        }
                                        if colorScheme == .light && metrics.needsDarkBackingInLightMode {
                                            return Color(hex: "#1C212C")
                                        }
                                        return Color(nsColorOrUIColor: .secondarySystemGroupedBackground)
                                    }()

                                    ZStack(alignment: .topTrailing) {
                                        PayableIconView(
                                            iconName: "photo",
                                            customIconFileName: icon.fileName,
                                            size: 52,
                                            cornerRadius: 12,
                                            clipCustomIcon: !metrics.hasTransparentEdges
                                        )
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 76)
                                        .background(tileBackdrop)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(isSelected ? appearance.effectiveAccentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2.5 : 1)
                                        )
                                        .desktopHoverCard(cornerRadius: 14)

                                        if isSelectionMode {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(isSelected ? appearance.effectiveAccentColor : .secondary)
                                                .padding(6)
                                        }
                                    }

                                    Text(icon.brandName)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    onSelect(icon.fileName, icon.brandColorHexes)
                                    dismiss()
                                } label: {
                                    Label("Use Icon", systemImage: "checkmark.circle")
                                }

                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        isSelectionMode = true
                                        selectedFileNames.insert(icon.fileName)
                                    }
                                } label: {
                                    Label("Select Multiple", systemImage: "checklist")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    iconPendingDelete = icon
                                } label: {
                                    Label("Delete Icon", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: - Actions

    private func deleteIconsFromStoreAndDatabase(fileNames: Set<String>) {
        guard !fileNames.isEmpty else { return }

        // 1. Delete image files & metadata from CustomIconsStore
        CustomIconsStore.shared.deleteIcons(fileNames: fileNames)

        // 2. Clear any references & synced binary blobs in SwiftData Payables
        if let payables = try? modelContext.fetch(FetchDescriptor<Payable>()) {
            var didModify = false
            for payable in payables {
                if let iconFile = payable.customIconFileName, fileNames.contains(iconFile) {
                    payable.customIconFileName = nil
                    payable.customIconData = nil
                    payable.updatedAt = Date()
                    didModify = true
                }
            }
            if didModify {
                try? modelContext.save()
            }
        }

        withAnimation(.snappy(duration: 0.22)) {
            savedIcons = CustomIconsStore.shared.listIcons()
        }
    }

    private func refreshOfflineCatalogSearch() {
        scheduleOfflineCatalogSearch(debounced: false)
    }

    private func scheduleOfflineCatalogSearch(debounced: Bool) {
        catalogSearchTask?.cancel()
        let querySnapshot = searchQuery
        catalogSearchTask = Task {
            if debounced && !querySnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
            }
            let results = await Task.detached(priority: .userInitiated) {
                TheSVGCatalogService.shared.search(query: querySnapshot, limit: 48)
            }.value
            guard !Task.isCancelled else { return }
            catalogMatches = results
        }
    }

    private func handleSVGTap(_ item: TheSVGVariantItem) {
        // If browsing summary cards and this brand has multiple variants, drill into its variants first
        if item.isBrandSummaryCard && item.brand.variants.count > 1 {
            withAnimation(.snappy(duration: 0.22)) {
                focusedBrandForVariants = item.brand
            }
            return
        }

        Task { await rasterizeAndSelectSVG(item) }
    }

    private func rasterizeAndSelectSVG(_ item: TheSVGVariantItem) async {
        savingVariantID = item.id
        errorMessage = nil
        defer { savingVariantID = nil }

        guard let svgString = TheSVGCatalogService.shared.loadSVGString(
            slug: item.brand.slug,
            variant: item.variant
        ) else {
            errorMessage = "Could not read the offline SVG for \(item.brand.title)."
            return
        }

        // For mono SVGs that rely on currentColor, tint with the brand's own hex (or crisp contrast ink)
        let currentColorHex: String? = item.variant.lowercased() == "mono"
            ? (item.brand.normalizedHexColor ?? (colorScheme == .dark ? "#FFFFFF" : "#111111"))
            : nil

        guard let pngData = await SVGRasterizer.shared.renderPNGData(
            svgString: svgString,
            cacheKey: "thesvg_\(item.brand.slug)_\(item.variant)",
            pixelSize: 512,
            currentColorHex: currentColorHex
        ) else {
            errorMessage = "Failed to render \(item.brand.title). Try another logo variant."
            return
        }

        let colors = item.brand.brandColorHexes
        if let savedFileName = CustomIconsStore.shared.saveImageData(
            pngData,
            name: item.brand.title,
            brandColorHexes: colors
        ) {
            savedIcons = CustomIconsStore.shared.listIcons()
            onSelect(savedFileName, colors)
            dismiss()
        } else {
            errorMessage = "Failed to save icon to your library."
        }
    }

    private func performBrandfetchSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        isSearchingBrandfetch = true
        errorMessage = nil
        brandfetchResults = []

        let outcome = await BrandfetchService.searchBrands(query: query)
        isSearchingBrandfetch = false

        switch outcome {
        case .success(let results):
            brandfetchResults = results
            if results.isEmpty {
                errorMessage = "No logos were returned for \"\(query)\"."
            }
        case .notFound(let domain):
            errorMessage = "No brand found for \"\(domain)\". Try entering the website domain directly (e.g. netflix.com)."
        case .missingApiKey:
            hasConfiguredApiKey = false
            errorMessage = "No Brandfetch API key configured. Tap the settings button to add one, or use the offline catalog."
        case .invalidApiKey:
            errorMessage = "Brandfetch rejected your API key (401/403). Update your key in Settings → Brand Logos."
        case .rateLimitExceeded:
            errorMessage = "Brandfetch rate limit reached (429). Try again later."
        case .httpError(let code):
            errorMessage = "Brand search failed (HTTP \(code)). Please try again."
        case .networkError(let msg):
            errorMessage = "Network error while searching logos: \(msg)"
        }
    }

    private func downloadAndSelectBrandfetch(_ variation: FlattenedLogoVariation) async {
        downloadingBrandfetchURL = variation.logoURLString
        errorMessage = nil

        let savedFileName = await BrandfetchService.downloadAndCacheLogo(
            from: variation.logoURLString,
            brandName: variation.brandName,
            brandColorHexes: variation.brandColorHexes
        )
        downloadingBrandfetchURL = nil

        if let savedFileName {
            savedIcons = CustomIconsStore.shared.listIcons()
            onSelect(savedFileName, variation.brandColorHexes)
            dismiss()
        } else {
            errorMessage = "Failed to download this logo format. Try selecting another variation."
        }
    }

    private func importPhoto(item: PhotosPickerItem) async {
        isImportingPhoto = true
        defer {
            isImportingPhoto = false
            selectedPhotoItem = nil
        }

        if let data = try? await item.loadTransferable(type: Data.self),
           let fileName = CustomIconsStore.shared.saveImageData(data, name: "Imported Icon") {
            savedIcons = CustomIconsStore.shared.listIcons()
            onSelect(fileName, [])
            dismiss()
        }
    }
}
