//
//  BrandfetchSettingsView.swift
//  Payables
//
//  Brand Logo Catalog settings & Brandfetch API fallback configuration:
//  - Manage the bundled 8,153+ offline theSVG brand logo catalog
//  - Check for & download newly added brand logos from thesvg.org for offline use
//  - Configure Brandfetch Brand API as a secondary lookup & Email Scanner fallback
//

import SwiftUI

typealias BrandGeneratorSettingsView = BrandfetchSettingsView

struct BrandfetchSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAppearance) private var appearance

    @AppStorage(BrandGeneratorProvider.storageKey)
    private var providerRawValue: String = BrandGeneratorProvider.theSVG.rawValue

    var isPresentedInSheet: Bool = false

    // Offline theSVG Catalog Update State
    @State private var catalogStats: TheSVGCatalogStats = TheSVGCatalogService.shared.stats()
    @State private var isCheckingUpdates: Bool = false
    @State private var isDownloadingUpdates: Bool = false
    @State private var downloadProgressCompleted: Int = 0
    @State private var downloadProgressTotal: Int = 0
    @State private var updateCheckResult: TheSVGUpdateCheckResult? = nil
    @State private var catalogStatusMessage: String? = nil
    @State private var catalogErrorMessage: String? = nil
    @State private var showingResetCatalogConfirm: Bool = false

    // Secondary Brandfetch API State
    @State private var apiKeyInput: String = ""
    @State private var savedCustomKey: String = ""
    @State private var showKey: Bool = false
    @State private var isValidating: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    @State private var quotaSnapshot: BrandfetchQuotaSnapshot?
    @State private var isLoadingQuota: Bool = false
    @State private var quotaError: String?

    private var selectedProvider: BrandGeneratorProvider {
        get { BrandGeneratorProvider(rawValue: providerRawValue) ?? .theSVG }
        nonmutating set { providerRawValue = newValue.rawValue }
    }

    private var hasEffectiveKey: Bool {
        !BrandfetchKeyStore.effectiveApiKey.isEmpty
    }

    private var statusBadgeText: String {
        if !savedCustomKey.isEmpty {
            return "Custom API key active"
        } else if BrandfetchKeyStore.hasBuiltInKey {
            return "Built-in API key active"
        } else {
            return "Not configured (optional fallback)"
        }
    }

    private var statusBadgeColor: Color {
        if !savedCustomKey.isEmpty || BrandfetchKeyStore.hasBuiltInKey {
            return .green
        }
        return .secondary
    }

    var body: some View {
        Form {
            // MARK: - Primary Brand Logo Source
            Section {
                ForEach(BrandGeneratorProvider.allCases) { provider in
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            selectedProvider = provider
                        }
                    } label: {
                        HStack(spacing: 12) {
                            NativeIconBadge(
                                systemName: provider.iconName,
                                tint: provider == .theSVG ? .blue : .indigo
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(provider.displayName)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(provider.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            if selectedProvider == provider {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(appearance.effectiveAccentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Default Icon Source")
            } footer: {
                Text("Payables includes an offline brand logo collection powered by theSVG with no API key required. Email Scanner also matches the offline catalog first and falls back to Brandfetch if configured.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - Offline theSVG Brand Catalog & Updater
            Section {
                HStack(spacing: 10) {
                    Circle()
                        .fill(catalogStats.totalBrandCount > 0 ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(catalogStats.totalBrandCount.formatted()) Brands Available Offline")
                            .font(.subheadline.weight(.medium))
                        Text(
                            catalogStats.updatedOverlayBrandCount > 0
                                ? "\(catalogStats.bundledBrandCount.formatted()) bundled + \(catalogStats.updatedOverlayBrandCount.formatted()) downloaded updates (\(catalogStats.totalVariantCount.formatted()) logos)"
                                : "\(catalogStats.totalVariantCount.formatted()) vector logo variants bundled in app"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if let lastChecked = catalogStats.lastCheckedAt {
                    LabeledContent("Last Checked") {
                        Text(lastChecked.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }

                if let lastUpdated = catalogStats.lastUpdatedAt {
                    LabeledContent("Last Updated") {
                        Text(lastUpdated.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }

                if isDownloadingUpdates && downloadProgressTotal > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Downloading new brand logos…")
                                .font(.subheadline)
                            Spacer()
                            Text("\(downloadProgressCompleted) / \(downloadProgressTotal)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(
                            value: Double(downloadProgressCompleted),
                            total: Double(downloadProgressTotal)
                        )
                        .tint(appearance.effectiveAccentColor)
                    }
                    .padding(.vertical, 2)
                }

                if let catalogErrorMessage {
                    Label(catalogErrorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let catalogStatusMessage {
                    Label(catalogStatusMessage, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                if let pending = updateCheckResult, pending.hasUpdates, !isDownloadingUpdates {
                    Button {
                        Task { await downloadCatalogUpdates(pending) }
                    } label: {
                        Label(
                            pending.newBrandCount > 0
                                ? "Download \(pending.newBrandCount) New \(pending.newBrandCount == 1 ? "Brand" : "Brands") (\(pending.newVariantCount) Logos)"
                                : "Download \(pending.newVariantCount) New Logo \(pending.newVariantCount == 1 ? "Variant" : "Variants")",
                            systemImage: "arrow.down.circle.fill"
                        )
                    }
                    .fontWeight(.semibold)
                }

                Button {
                    Task { await checkForCatalogUpdates() }
                } label: {
                    HStack(spacing: 8) {
                        if isCheckingUpdates {
                            ProgressView()
                                .controlSize(.small)
                            Text("Checking thesvg.org for new logos…")
                        } else {
                            Label("Check for New Brand Logos", systemImage: "arrow.clockwise")
                        }
                    }
                }
                .disabled(isCheckingUpdates || isDownloadingUpdates)

                if catalogStats.updatedOverlayBrandCount > 0 {
                    Button(role: .destructive) {
                        showingResetCatalogConfirm = true
                    } label: {
                        Label("Reset Downloaded Updates", systemImage: "trash")
                    }
                    .disabled(isCheckingUpdates || isDownloadingUpdates)
                }

                if let url = URL(string: "https://github.com/GLINCKER/thesvg") {
                    Link(destination: url) {
                        HStack {
                            Label("theSVG Open-Source Catalog", systemImage: "safari")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Offline Brand Catalog (theSVG)")
            } footer: {
                Text("All bundled logos work 100% offline. Checking for updates fetches only newly added brands from thesvg.org and stores them locally on your device.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - Brandfetch Configuration (Secondary Provider)
            Section {
                HStack(spacing: 10) {
                    Circle()
                        .fill(statusBadgeColor)
                        .frame(width: 10, height: 10)
                    Text(statusBadgeText)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }

                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField("Paste Brandfetch API Key", text: $apiKeyInput)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                        } else {
                            SecureField("Paste Brandfetch API Key", text: $apiKeyInput)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                        }
                    }
                    .onChange(of: apiKeyInput) { _, _ in
                        errorMessage = nil
                        statusMessage = nil
                    }

                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showKey ? "Hide API key" : "Show API key")
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let statusMessage {
                    Label(statusMessage, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Button {
                    Task { await validateAndSaveKey() }
                } label: {
                    HStack {
                        if isValidating {
                            ProgressView()
                                .controlSize(.small)
                            Text("Validating API Key...")
                        } else {
                            Label("Validate & Save Key", systemImage: "checkmark.shield.fill")
                        }
                    }
                }
                .disabled(isValidating || BrandfetchService.sanitizeApiKey(apiKeyInput).isEmpty)

                if !savedCustomKey.isEmpty {
                    Button(role: .destructive) {
                        clearSavedKey()
                    } label: {
                        Label("Remove Saved Key", systemImage: "trash")
                    }
                    .disabled(isValidating)
                }

                if let url = URL(string: "https://developers.brandfetch.com/") {
                    Link(destination: url) {
                        HStack {
                            Label("Open Brandfetch Developers", systemImage: "safari")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Brandfetch API (Secondary Option)")
            } footer: {
                Text("Optional fallback for niche or regional brands not yet in the offline theSVG catalog. Your key is stored securely in your device's Keychain.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - Brandfetch API Quota
            if hasEffectiveKey {
                Section {
                    if isLoadingQuota {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Checking quota...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else if let snapshot = quotaSnapshot {
                        if let plan = snapshot.planName, !plan.isEmpty {
                            LabeledContent("Plan", value: plan)
                        }
                        if let used = snapshot.used, let limit = snapshot.limit, limit > 0 {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("API Requests")
                                        .font(.subheadline)
                                    Spacer()
                                    Text("\(used) / \(limit)")
                                        .font(.subheadline.monospacedDigit().weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                ProgressView(value: min(Double(used), Double(limit)), total: Double(limit))
                                    .tint(Double(used) / Double(limit) > 0.85 ? .orange : appearance.effectiveAccentColor)
                            }
                            .padding(.vertical, 2)
                        }
                        if let remaining = snapshot.remaining {
                            LabeledContent("Remaining", value: "\(remaining)")
                        }
                    } else if let quotaError {
                        Label(quotaError, systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Tap Refresh to check your Brandfetch credit usage.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task { await refreshQuota() }
                    } label: {
                        Label("Refresh Quota", systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoadingQuota)
                } header: {
                    Text("Brandfetch Usage & Quota")
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Brand Logos")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if isPresentedInSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .confirmationDialog(
            "Reset Downloaded Updates?",
            isPresented: $showingResetCatalogConfirm,
            titleVisibility: .visible
        ) {
            Button("Reset Updates", role: .destructive) {
                TheSVGCatalogService.shared.resetDownloadedUpdates()
                catalogStats = TheSVGCatalogService.shared.stats()
                updateCheckResult = nil
                catalogStatusMessage = "Reverted to bundled offline catalog."
                catalogErrorMessage = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes brand logos downloaded after app installation. The bundled \(catalogStats.bundledBrandCount.formatted()) offline brands will remain intact.")
        }
        .onAppear {
            catalogStats = TheSVGCatalogService.shared.stats()
            savedCustomKey = BrandfetchKeyStore.loadCustomApiKey()
            apiKeyInput = savedCustomKey
            if hasEffectiveKey && quotaSnapshot == nil {
                Task { await refreshQuota() }
            }
        }
    }

    // MARK: - theSVG Catalog Update Actions

    private func checkForCatalogUpdates() async {
        isCheckingUpdates = true
        catalogErrorMessage = nil
        catalogStatusMessage = nil
        updateCheckResult = nil

        do {
            let result = try await TheSVGCatalogService.shared.checkForUpdates()
            isCheckingUpdates = false
            catalogStats = TheSVGCatalogService.shared.stats()
            updateCheckResult = result

            if !result.hasUpdates {
                catalogStatusMessage = "Your offline catalog is up to date (\(catalogStats.totalBrandCount.formatted()) brands)."
            } else if result.newBrandCount > 0 {
                catalogStatusMessage = "Found \(result.newBrandCount) new \(result.newBrandCount == 1 ? "brand" : "brands") (\(result.newVariantCount) logo \(result.newVariantCount == 1 ? "variant" : "variants"))."
            } else {
                catalogStatusMessage = "Found \(result.newVariantCount) new logo \(result.newVariantCount == 1 ? "variant" : "variants")."
            }
        } catch {
            isCheckingUpdates = false
            catalogErrorMessage = error.localizedDescription
        }
    }

    private func downloadCatalogUpdates(_ checkResult: TheSVGUpdateCheckResult) async {
        isDownloadingUpdates = true
        catalogErrorMessage = nil
        catalogStatusMessage = nil
        downloadProgressCompleted = 0
        downloadProgressTotal = checkResult.newVariantCount

        let downloaded = await TheSVGCatalogService.shared.downloadUpdates(checkResult) { completed, total in
            self.downloadProgressCompleted = completed
            self.downloadProgressTotal = total
        }

        isDownloadingUpdates = false
        catalogStats = TheSVGCatalogService.shared.stats()
        updateCheckResult = nil

        if downloaded > 0 {
            catalogStatusMessage = "Downloaded \(downloaded) new logo \(downloaded == 1 ? "variant" : "variants") for offline use."
        } else {
            catalogErrorMessage = "Could not download the new logo files. Please check your connection and try again."
        }
    }

    // MARK: - Brandfetch Actions

    private func validateAndSaveKey() async {
        let candidate = BrandfetchService.sanitizeApiKey(apiKeyInput)
        guard !candidate.isEmpty else {
            errorMessage = "Please enter a Brandfetch API key."
            return
        }

        isValidating = true
        errorMessage = nil
        statusMessage = nil

        let outcome = await BrandfetchService.validateApiKey(candidate)
        isValidating = false

        switch outcome {
        case .success:
            BrandfetchKeyStore.saveCustomApiKey(candidate)
            savedCustomKey = candidate
            apiKeyInput = candidate
            statusMessage = "Brandfetch API key verified and saved."
            await refreshQuota()
        case .missingApiKey:
            errorMessage = "Please enter a Brandfetch API key."
        case .invalidApiKey:
            errorMessage = "Brandfetch rejected this API key (401/403). Please double-check your Brand API key."
        case .rateLimitExceeded:
            errorMessage = "Brandfetch rate limit reached (429). Try again shortly."
        case .notFound:
            BrandfetchKeyStore.saveCustomApiKey(candidate)
            savedCustomKey = candidate
            apiKeyInput = candidate
            statusMessage = "Brandfetch API key saved."
            await refreshQuota()
        case .httpError(let code):
            errorMessage = "Brandfetch returned HTTP \(code). Please try again."
        case .networkError(let msg):
            errorMessage = "Network error while verifying key: \(msg)"
        }
    }

    private func clearSavedKey() {
        BrandfetchKeyStore.deleteCustomApiKey()
        savedCustomKey = ""
        apiKeyInput = ""
        statusMessage = nil
        errorMessage = nil
        quotaSnapshot = nil
        quotaError = nil
    }

    private func refreshQuota() async {
        isLoadingQuota = true
        quotaError = nil
        let result = await BrandfetchService.fetchQuotaStatus()
        isLoadingQuota = false

        switch result {
        case .success(let snapshot):
            quotaSnapshot = snapshot
        case .missingApiKey:
            quotaError = "No Brandfetch API key configured."
        case .invalidApiKey:
            quotaError = "API key was rejected when checking quota (401/403)."
        case .httpError(let code):
            quotaError = "Could not load quota (HTTP \(code))."
        case .networkError(let msg):
            quotaError = "Network error: \(msg)"
        }
    }
}
