//
//  CustomIconsPickerView.swift
//  Payables
//
//  Mirrors Android Payables' CustomIconsScreen:
//  - "Search Brand" tab powered by the Brandfetch API (logos + brand colors)
//  - "My Icons" tab for previously downloaded Brandfetch icons & imported photos
//

import SwiftUI
import PhotosUI
#if canImport(ImagePlayground)
import ImagePlayground
#endif

private enum CustomIconsPickerTab: String, CaseIterable, Identifiable {
    case searchBrand = "Brand Generator"
    case myIcons = "My Icons"

    var id: String { rawValue }
}

private struct FlattenedLogoVariation: Identifiable {
    let id: String
    let brandName: String
    let domain: String
    let logoType: String
    let logoTheme: String
    let logoFormat: String
    let logoURLString: String
    let brandColorHexes: [String]
}

struct CustomIconsPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    #if canImport(ImagePlayground)
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    #else
    private let supportsImagePlayground = false
    #endif

    @AppStorage(BrandGeneratorProvider.storageKey)
    private var generatorProviderRaw: String = BrandGeneratorProvider.appleIntelligence.rawValue

    var initialQuery: String = ""
    let onSelect: (_ fileName: String, _ brandColorHexes: [String]) -> Void

    @State private var activeTab: CustomIconsPickerTab = .searchBrand

    // Brand Search & Apple Intelligence Generation State
    @State private var searchQuery: String
    @State private var searchResults: [BrandSearchResult] = []
    @State private var aiProposal: BrandGenerationProposal? = nil
    @State private var aiPreviews: [GeneratedBrandIconPreview] = []
    @State private var isGeneratingAI: Bool = false
    @State private var showingImagePlayground: Bool = false
    @State private var isSearching: Bool = false
    @State private var downloadingURL: String? = nil
    @State private var errorMessage: String? = nil
    @State private var showingApiSettings: Bool = false
    @State private var hasConfiguredApiKey: Bool = BrandfetchKeyStore.isConfigured

    private var activeProvider: BrandGeneratorProvider {
        BrandGeneratorProvider(rawValue: generatorProviderRaw) ?? .appleIntelligence
    }

    // Saved / Imported Icons State
    @State private var savedIcons: [SavedCustomIcon]
    @State private var isSelectionMode: Bool = false
    @State private var selectedFileNames: Set<String> = []
    @State private var showingDeleteConfirm: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto: Bool = false

    init(
        initialQuery: String = "",
        onSelect: @escaping (_ fileName: String, _ brandColorHexes: [String]) -> Void
    ) {
        self.initialQuery = initialQuery
        self.onSelect = onSelect
        self._searchQuery = State(initialValue: initialQuery.trimmingCharacters(in: .whitespacesAndNewlines))
        self._savedIcons = State(initialValue: CustomIconsStore.shared.listIcons())
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 144, maximum: 200), spacing: 12)
    ]

    private let savedGridColumns = [
        GridItem(.adaptive(minimum: 96, maximum: 130), spacing: 12)
    ]

    private var flattenedVariations: [FlattenedLogoVariation] {
        var items: [FlattenedLogoVariation] = []
        for (brandIdx, brand) in searchResults.enumerated() {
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
        NavigationStack {
            VStack(spacing: 0) {
                // Mode Switcher
                Picker("Icon Source", selection: Binding(
                    get: { activeTab },
                    set: { newTab in
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            activeTab = newTab
                        }
                    }
                )) {
                    ForEach(CustomIconsPickerTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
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
                    if activeTab == .searchBrand {
                        brandSearchContent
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
                    if activeTab == .searchBrand {
                        Button {
                            showingApiSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Brand Generator Settings")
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
            .sheet(isPresented: $showingApiSettings, onDismiss: {
                hasConfiguredApiKey = BrandfetchKeyStore.isConfigured
                let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                if activeProvider == .brandfetch {
                    if hasConfiguredApiKey {
                        if errorMessage?.contains("API key") == true {
                            errorMessage = nil
                        }
                        if !trimmed.isEmpty && searchResults.isEmpty {
                            Task { await performBrandSearch() }
                        }
                    }
                } else {
                    errorMessage = nil
                    if !trimmed.isEmpty && aiPreviews.isEmpty {
                        Task { await performAppleIntelligenceGeneration() }
                    }
                }
            }) {
                NavigationStack {
                    BrandGeneratorSettingsView(isPresentedInSheet: true)
                }
                .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 420, idealHeight: 520)
            }
            #if canImport(ImagePlayground)
            .imagePlaygroundSheet(
                isPresented: $showingImagePlayground,
                concepts: [
                    .text(aiProposal?.conceptPrompt ?? "Minimalist modern app icon for \(searchQuery.isEmpty ? "subscription" : searchQuery)")
                ],
                onCompletion: { url in
                    Task { await saveImagePlaygroundResult(from: url) }
                }
            )
            #endif
            .confirmationDialog(
                "Delete Selected Icons",
                isPresented: $showingDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete \(selectedFileNames.count) \(selectedFileNames.count == 1 ? "Icon" : "Icons")", role: .destructive) {
                    CustomIconsStore.shared.deleteIcons(fileNames: selectedFileNames)
                    savedIcons = CustomIconsStore.shared.listIcons()
                    selectedFileNames.removeAll()
                    isSelectionMode = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes the selected custom icons from your library.")
            }
            .onAppear {
                hasConfiguredApiKey = BrandfetchKeyStore.isConfigured
                let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                if activeProvider == .appleIntelligence && !trimmed.isEmpty && aiPreviews.isEmpty {
                    Task { await performAppleIntelligenceGeneration() }
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #endif
    }

    // MARK: - Brand Generator Tab (Apple Intelligence / Brandfetch)

    private var brandSearchContent: some View {
        VStack(spacing: 0) {
            // Search / Generate Input Bar
            LiquidGlassSearchBar(
                text: $searchQuery,
                prompt: activeProvider == .appleIntelligence
                    ? "Service or bill name (e.g., Spotify, Gym)"
                    : "Brand name or domain (e.g., Spotify)",
                actionTitle: activeProvider == .appleIntelligence ? "Generate" : "Search",
                actionDisabled: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || isSearching
                    || isGeneratingAI
                    || downloadingURL != nil,
                onClear: {
                    searchResults = []
                    aiProposal = nil
                    aiPreviews = []
                    errorMessage = nil
                },
                onSubmit: {
                    if activeProvider == .appleIntelligence {
                        Task { await performAppleIntelligenceGeneration() }
                    } else {
                        Task { await performBrandSearch() }
                    }
                }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            // Active Generator Banner with Quick Switch
            HStack(spacing: 8) {
                Image(systemName: activeProvider.iconName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(activeProvider == .appleIntelligence ? .purple : .indigo)

                Text("Using \(activeProvider.displayName)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Switch") {
                    showingApiSettings = true
                }
                .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            if activeProvider == .appleIntelligence {
                appleIntelligenceGeneratorContent
            } else {
                brandfetchGeneratorContent
            }
        }
    }

    // MARK: - Apple Intelligence Generator Body

    private var appleIntelligenceGeneratorContent: some View {
        Group {
            if isGeneratingAI {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Generating brand icon & colors…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else if let proposal = aiProposal, !aiPreviews.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Inferred Brand Colors
                        HStack(spacing: 8) {
                            Text("Brand Colors")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            ForEach(proposal.brandColorHexes, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                    )
                            }

                            Spacer()

                            Text(proposal.usedOnDeviceAI ? "Apple Intelligence" : "Smart Match")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.purple)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.purple.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        .padding(.horizontal, 16)

                        // Native Apple Image Playground Launcher (when supported on device)
                        if supportsImagePlayground {
                            Button {
                                showingImagePlayground = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "apple.intelligence")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Generate Custom Artwork in Image Playground")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            }
                            #if os(visionOS)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            #else
                            .buttonStyle(.glassProminent)
                            #endif
                            .tint(.purple)
                            .padding(.horizontal, 16)
                        }

                        // Instant Styled Brand Icon Emblems
                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            ForEach(aiPreviews) { preview in
                                GeneratedBrandPreviewCard(
                                    preview: preview,
                                    brandName: proposal.brandName
                                ) {
                                    selectGeneratedPreview(preview, brandName: proposal.brandName)
                                }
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
                            .fill(Color.purple.opacity(0.14))
                            .frame(width: 64, height: 64)
                        Image(systemName: "apple.intelligence")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.purple)
                    }

                    Text("Generate Brand Icon")
                        .font(.headline)

                    Text("Enter a service or bill name (like Spotify, Netflix, or Gym) to generate a matching icon and color palette on-device with Apple Intelligence.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            }
        }
    }

    // MARK: - Brandfetch Generator Body

    private var brandfetchGeneratorContent: some View {
        Group {
            if !hasConfiguredApiKey {
                Spacer()
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.orange.opacity(0.14))
                            .frame(width: 64, height: 64)
                        Image(systemName: "key.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.orange)
                    }

                    Text("Brandfetch API Key Required")
                        .font(.headline)

                    Text("Add your free Brandfetch Brand API key in Brand Generator settings, or switch to Apple Intelligence.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Button {
                        showingApiSettings = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline.weight(.semibold))
                            Text("Open Brand Generator Settings")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 8)
                    }
                    #if os(visionOS)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    #else
                    .buttonStyle(.glassProminent)
                    #endif
                    .controlSize(.large)
                    .padding(.top, 4)
                }
                Spacer()
            } else {
                // Error Banner
                if let errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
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

                // Results / Loading / Empty State
                if isSearching {
                    Spacer()
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Searching \"\(searchQuery)\"...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                } else if !flattenedVariations.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // Header + Available Count
                            HStack {
                                Text("Logos")
                                    .font(.headline)
                                Spacer()
                                Text("\(flattenedVariations.count) available")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.secondary.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 16)

                            // Extracted Brand Colors preview
                            if let firstBrand = searchResults.first, !firstBrand.colors.isEmpty {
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

                            // Logo Variation Cards Grid
                            LazyVGrid(columns: gridColumns, spacing: 12) {
                                ForEach(flattenedVariations) { item in
                                    LogoVariationCardView(
                                        variation: item,
                                        isDownloading: downloadingURL == item.logoURLString,
                                        colorScheme: colorScheme
                                    ) {
                                        Task { await downloadAndSelect(item) }
                                    }
                                    .disabled(downloadingURL != nil)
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
                                .fill(appearance.effectiveAccentColor.opacity(0.14))
                                .frame(width: 64, height: 64)
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(appearance.effectiveAccentColor)
                        }

                        Text("Search Brand Logos")
                            .font(.headline)

                        Text("Search by brand name or website domain (like Netflix, Spotify, or apple.com) to fetch official logos and matching brand colors.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - My Icons Tab

    private var myIconsContent: some View {
        VStack(spacing: 12) {
            if !isSelectionMode {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    HStack(spacing: 8) {
                        if isImportingPhoto {
                            ProgressView()
                                .controlSize(.small)
                            Text("Importing Image...")
                        } else {
                            Image(systemName: "photo.badge.plus")
                            Text("Import Icon from Photos")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(appearance.effectiveAccentColor.opacity(0.14))
                    .foregroundStyle(appearance.effectiveAccentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

                    Text("Icons you download from Brandfetch or import from Photos appear here for quick reuse.")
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
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: - Actions

    private func performBrandSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        isSearching = true
        errorMessage = nil
        searchResults = []

        let outcome = await BrandfetchService.searchBrands(query: query)
        isSearching = false

        switch outcome {
        case .success(let results):
            searchResults = results
            if results.isEmpty {
                errorMessage = "No logos were returned for \"\(query)\"."
            }
        case .notFound(let domain):
            errorMessage = "No brand found for \"\(domain)\". Try entering the website domain directly (e.g. netflix.com)."
        case .missingApiKey:
            hasConfiguredApiKey = false
            errorMessage = "No Brandfetch API key configured. Tap Switch or open Settings → AI Engine → Brand Generator."
        case .invalidApiKey:
            errorMessage = "Brandfetch rejected your API key (401/403). Update your key in Settings → AI Engine → Brand Generator."
        case .rateLimitExceeded:
            errorMessage = "Brandfetch rate limit reached (429). Try again later."
        case .httpError(let code):
            errorMessage = "Brand search failed (HTTP \(code)). Please try again."
        case .networkError(let msg):
            errorMessage = "Network error while searching logos: \(msg)"
        }
    }

    private func performAppleIntelligenceGeneration() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        isGeneratingAI = true
        errorMessage = nil

        let proposal = await BrandGeneratorService.generateProposal(for: query)
        let previews = BrandGeneratorService.renderPreviewVariants(for: proposal)

        aiProposal = proposal
        aiPreviews = previews
        isGeneratingAI = false
    }

    private func selectGeneratedPreview(_ preview: GeneratedBrandIconPreview, brandName: String) {
        if let fileName = CustomIconsStore.shared.saveImageData(
            preview.imageData,
            name: "\(brandName)_\(preview.style.rawValue)",
            brandColorHexes: preview.brandColorHexes
        ) {
            savedIcons = CustomIconsStore.shared.listIcons()
            onSelect(fileName, preview.brandColorHexes)
            dismiss()
        } else {
            errorMessage = "Could not save the generated icon. Please try again."
        }
    }

    private func saveImagePlaygroundResult(from url: URL) async {
        guard let data = try? Data(contentsOf: url) else {
            errorMessage = "Could not load the generated Image Playground icon."
            return
        }
        let brandName = aiProposal?.brandName ?? searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let colors = aiProposal?.brandColorHexes ?? []
        if let fileName = CustomIconsStore.shared.saveImageData(
            data,
            name: brandName.isEmpty ? "ai_icon" : brandName,
            brandColorHexes: colors
        ) {
            savedIcons = CustomIconsStore.shared.listIcons()
            onSelect(fileName, colors)
            dismiss()
        } else {
            errorMessage = "Could not save the generated Image Playground icon."
        }
    }

    private func downloadAndSelect(_ variation: FlattenedLogoVariation) async {
        downloadingURL = variation.logoURLString
        errorMessage = nil

        let savedFileName = await BrandfetchService.downloadAndCacheLogo(
            from: variation.logoURLString,
            brandName: variation.brandName,
            brandColorHexes: variation.brandColorHexes
        )
        downloadingURL = nil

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

// MARK: - Logo Variation Card

private struct LogoVariationCardView: View {
    let variation: FlattenedLogoVariation
    let isDownloading: Bool
    let colorScheme: ColorScheme
    let onTap: () -> Void

    private var previewBackdropColor: Color {
        let isDark = colorScheme == .dark
        let theme = variation.logoTheme.lowercased()
        if isDark && theme == "light" {
            return Color(hex: "#EAEFF8")
        } else if !isDark && theme == "dark" {
            return Color(hex: "#1C212C")
        } else {
            return Color.secondary.opacity(0.12)
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(previewBackdropColor)

                    if let url = URL(string: variation.logoURLString) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(14)
                            case .failure:
                                Image(systemName: "photo")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            case .empty:
                                ProgressView()
                                    .controlSize(.small)
                            @unknown default:
                                EmptyView()
                            }
                        }
                    }

                    if isDownloading {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.ultraThinMaterial)
                        ProgressView()
                    }
                }
                .frame(height: 112)
                .frame(maxWidth: .infinity)

                Text(variation.brandName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(variation.logoType.capitalized) • \(variation.logoTheme.capitalized)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(variation.logoFormat.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(10)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .desktopHoverCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Generated Brand Preview Card (Apple Intelligence)

private struct GeneratedBrandPreviewCard: View {
    let preview: GeneratedBrandIconPreview
    let brandName: String
    let onTap: () -> Void

    private var previewImage: PlatformImage? {
        PlatformImage(data: preview.imageData)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.1))

                    if let image = previewImage {
                        #if canImport(UIKit)
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(12)
                        #elseif canImport(AppKit)
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(12)
                        #endif
                    }
                }
                .frame(height: 112)
                .frame(maxWidth: .infinity)

                Text(brandName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(preview.style.rawValue)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("AI")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(10)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .desktopHoverCard(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}
