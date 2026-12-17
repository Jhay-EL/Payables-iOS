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

private enum CustomIconsPickerTab: String, CaseIterable, Identifiable {
    case searchBrand = "Search Brand"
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
    @Environment(\.colorScheme) private var colorScheme

    var initialQuery: String = ""
    let onSelect: (_ fileName: String, _ brandColorHexes: [String]) -> Void

    @State private var activeTab: CustomIconsPickerTab = .searchBrand

    // Brand Search State
    @State private var searchQuery: String = ""
    @State private var searchResults: [BrandSearchResult] = []
    @State private var isSearching: Bool = false
    @State private var downloadingURL: String? = nil
    @State private var errorMessage: String? = nil
    @State private var showingApiSettings: Bool = false
    @State private var hasConfiguredApiKey: Bool = BrandfetchKeyStore.isConfigured

    // Saved / Imported Icons State
    @State private var savedIcons: [SavedCustomIcon] = []
    @State private var isSelectionMode: Bool = false
    @State private var selectedFileNames: Set<String> = []
    @State private var showingDeleteConfirm: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var isImportingPhoto: Bool = false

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
                Picker("Icon Source", selection: $activeTab) {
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
                Group {
                    switch activeTab {
                    case .searchBrand:
                        brandSearchContent
                    case .myIcons:
                        myIconsContent
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            Image(systemName: "key.fill")
                        }
                        .accessibilityLabel("Brandfetch API Settings")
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
                if hasConfiguredApiKey {
                    if errorMessage?.contains("API key") == true {
                        errorMessage = nil
                    }
                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searchResults.isEmpty {
                        Task { await performBrandSearch() }
                    }
                }
            }) {
                NavigationStack {
                    BrandfetchSettingsView(isPresentedInSheet: true)
                }
            }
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
                savedIcons = CustomIconsStore.shared.listIcons()
                if searchQuery.isEmpty && !initialQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    searchQuery = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
    }

    // MARK: - Search Brand Tab

    private var brandSearchContent: some View {
        VStack(spacing: 0) {
            // Search Input Bar
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)

                    TextField("Brand name or domain (e.g., Spotify)", text: $searchQuery)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        #endif
                        .onSubmit {
                            Task { await performBrandSearch() }
                        }

                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            searchResults = []
                            errorMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    Task { await performBrandSearch() }
                } label: {
                    Text("Search")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .disabled(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching || downloadingURL != nil)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            // Missing API Key Callout
            if !hasConfiguredApiKey {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Brandfetch API Key Required")
                                .font(.subheadline.weight(.semibold))
                            Text("Add your free Brandfetch Brand API key to search official brand logos and colors.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        showingApiSettings = true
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
                            .fill(Color.accentColor.opacity(0.14))
                            .frame(width: 64, height: 64)
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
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
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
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
                                    ZStack(alignment: .topTrailing) {
                                        PayableIconView(
                                            iconName: "photo",
                                            customIconFileName: icon.fileName,
                                            size: 56,
                                            cornerRadius: 12
                                        )
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 76)
                                        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2.5 : 1)
                                        )

                                        if isSelectionMode {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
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
            errorMessage = "No Brandfetch API key configured. Tap the key icon or open Settings → Brandfetch API."
        case .invalidApiKey:
            errorMessage = "Brandfetch rejected your API key (401/403). Update your key in Settings → Brandfetch API."
        case .rateLimitExceeded:
            errorMessage = "Brandfetch rate limit reached (429). Try again later."
        case .httpError(let code):
            errorMessage = "Brand search failed (HTTP \(code)). Please try again."
        case .networkError(let msg):
            errorMessage = "Network error while searching logos: \(msg)"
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
        }
        .buttonStyle(.plain)
    }
}
