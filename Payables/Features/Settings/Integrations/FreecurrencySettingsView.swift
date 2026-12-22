//
//  FreecurrencySettingsView.swift
//  Payables
//
//  Currency Exchange settings page:
//  - Select the primary exchange-rate provider (Frankfurter or FreecurrencyAPI)
//  - Inspect active service details, fallback order, and cached exchange rates
//  - Configure an optional FreecurrencyAPI key & inspect /v1/status quota
//

import SwiftUI

typealias FreecurrencySettingsView = CurrencyExchangeSettingsView

struct CurrencyExchangeSettingsView: View {
    @Environment(\.appAppearance) private var appearance
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage(CurrencyExchangeProvider.storageKey)
    private var providerRawValue: String = CurrencyExchangeProvider.frankfurter.rawValue
    @State private var exchangeService = CurrencyExchangeService.shared

    @State private var apiKeyInput: String = ""
    @State private var savedCustomKey: String = ""
    @State private var showKey: Bool = false
    @State private var isValidating: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    @State private var isLoadingQuota: Bool = false
    @State private var quotaError: String?

    private var selectedProvider: CurrencyExchangeProvider {
        get { CurrencyExchangeProvider(rawValue: providerRawValue) ?? .frankfurter }
        nonmutating set { providerRawValue = newValue.rawValue }
    }

    private var hasEffectiveKey: Bool {
        !savedCustomKey.isEmpty || FreecurrencyKeyStore.hasBuiltInKey
    }

    private var activeServiceStatusText: String {
        switch selectedProvider {
        case .frankfurter:
            return "Active · Keyless central bank rates"
        case .freecurrency:
            if !savedCustomKey.isEmpty {
                return "Active · Custom API key"
            } else if FreecurrencyKeyStore.hasBuiltInKey {
                return "Active · Built-in API key"
            } else {
                return "API key required · Using fallback"
            }
        }
    }

    private var activeServiceStatusColor: Color {
        switch selectedProvider {
        case .frankfurter:
            return .green
        case .freecurrency:
            return hasEffectiveKey ? .green : .orange
        }
    }

    private var freecurrencyKeyBadgeText: String {
        if !savedCustomKey.isEmpty {
            return "Custom API key active"
        } else if FreecurrencyKeyStore.hasBuiltInKey {
            return "Built-in API key active"
        } else {
            return selectedProvider == .freecurrency
                ? "Not configured (falling back until key is added)"
                : "Not configured (optional fallback)"
        }
    }

    private var freecurrencyKeyBadgeColor: Color {
        if hasEffectiveKey {
            return .green
        }
        return selectedProvider == .freecurrency ? .orange : .secondary
    }

    private var fallbackChainSummary: String {
        selectedProvider.fallbackOrder
            .dropFirst()
            .map(\.displayName)
            .joined(separator: " → ")
    }

    private func tint(for provider: CurrencyExchangeProvider) -> Color {
        switch provider {
        case .frankfurter: return .green
        case .freecurrency: return .teal
        }
    }

    var body: some View {
        Form {
            // MARK: - Default Rate Source
            Section {
                ForEach(CurrencyExchangeProvider.allCases) { provider in
                    Button {
                        selectProvider(provider)
                    } label: {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(
                                systemName: provider.iconName,
                                tint: tint(for: provider)
                            )

                            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                Text(provider.displayName)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(provider.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .nativeSeparatorAlignedToText()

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
                    .appRowDensity()
                }
            } header: {
                Text("Default Rate Source")
            } footer: {
                Text("Falls back automatically to \(fallbackChainSummary) if \(selectedProvider.displayName) is unavailable.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - Chosen Service & Rate Cache
            Section {
                HStack(spacing: 10) {
                    Circle()
                        .fill(activeServiceStatusColor)
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedProvider.displayName)
                            .font(.subheadline.weight(.medium))
                        Text(activeServiceStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                LabeledContent("Endpoint", value: selectedProvider.endpointDescription)
                LabeledContent("Base Currency", value: exchangeService.cachedBaseCurrency ?? defaultCurrency)
                LabeledContent(
                    "Last Source",
                    value: exchangeService.lastSource?.label(forPreferred: selectedProvider) ?? "Not fetched yet"
                )
                if let lastUpdated = exchangeService.lastUpdated {
                    LabeledContent("Updated") {
                        Text(lastUpdated.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    Task {
                        _ = await exchangeService.refreshRates(baseCurrency: defaultCurrency, force: true)
                        WidgetSyncCoordinator.shared.syncNow()
                    }
                } label: {
                    HStack {
                        if exchangeService.isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                            Text("Refreshing Rates…")
                        } else {
                            Label("Refresh Rates Now", systemImage: "arrow.clockwise")
                        }
                    }
                }
                .disabled(exchangeService.isRefreshing)

                if let err = exchangeService.lastErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let url = selectedProvider.homepageURL {
                    Link(destination: url) {
                        HStack {
                            Label(selectedProvider.homepageLinkTitle, systemImage: "safari")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(selectedProvider.displayName)
            } footer: {
                Text("Cached for 48 hours and re-based locally with zero network calls when you switch default currency.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - FreecurrencyAPI Key Configuration
            Section {
                HStack(spacing: 10) {
                    Circle()
                        .fill(freecurrencyKeyBadgeColor)
                        .frame(width: 10, height: 10)
                    Text(freecurrencyKeyBadgeText)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }

                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField("Paste FreecurrencyAPI Key", text: $apiKeyInput)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                        } else {
                            SecureField("Paste FreecurrencyAPI Key", text: $apiKeyInput)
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
                            Text("Validating API Key…")
                        } else {
                            Label("Validate & Save Key", systemImage: "checkmark.shield.fill")
                        }
                    }
                }
                .disabled(isValidating || FreecurrencyApiClient.sanitizeApiKey(apiKeyInput).isEmpty)

                if !savedCustomKey.isEmpty {
                    Button(role: .destructive) {
                        clearSavedKey()
                    } label: {
                        Label("Remove Saved Key", systemImage: "trash")
                    }
                    .disabled(isValidating)
                }

                if selectedProvider != .freecurrency,
                   let url = CurrencyExchangeProvider.freecurrency.homepageURL {
                    Link(destination: url) {
                        HStack {
                            Label("Get a FreecurrencyAPI Key", systemImage: "safari")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(
                    selectedProvider == .freecurrency
                        ? "FreecurrencyAPI Key"
                        : "FreecurrencyAPI (Fallback Option)"
                )
            } footer: {
                Text("Stored securely in your device's Keychain.")
            }
            .nativeAdaptiveRowBackground()

            // MARK: - FreecurrencyAPI Usage & Quota
            if hasEffectiveKey || exchangeService.usageStats.totalRequests > 0 {
                Section {
                    if hasEffectiveKey {
                        if isLoadingQuota {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Checking quota…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let snapshot = exchangeService.quotaSnapshot {
                            if let plan = snapshot.planName, !plan.isEmpty {
                                LabeledContent("Plan", value: plan)
                            }
                            if let used = snapshot.used, let limit = snapshot.limit, limit > 0 {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("Monthly Quota")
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
                            if let renewsAt = snapshot.renewsAt, !renewsAt.isEmpty {
                                LabeledContent("Resets", value: String(renewsAt.prefix(10)))
                            }
                        } else if let quotaError {
                            Label(quotaError, systemImage: "exclamationmark.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Tap Refresh Quota to check live monthly limits via /v1/status.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent(
                        "This Device",
                        value: "\(exchangeService.usageStats.requestsThisMonth) this month · \(exchangeService.usageStats.requestsToday) today"
                    )

                    if exchangeService.usageStats.rateLimitHitsThisMonth > 0 {
                        LabeledContent("Rate Limits (429)") {
                            Text("\(exchangeService.usageStats.rateLimitHitsThisMonth)")
                                .foregroundStyle(.red)
                        }
                    }

                    if let lastAt = exchangeService.usageStats.lastRequestAt,
                       let lastStatus = exchangeService.usageStats.lastStatus {
                        LabeledContent("Last Call") {
                            Text("\(lastStatus.displayLabel) · \(lastAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(
                                    (lastStatus == .invalidKey || lastStatus == .rateLimited) ? .red : .secondary
                                )
                        }
                    }

                    if hasEffectiveKey {
                        Button {
                            Task { await refreshQuota() }
                        } label: {
                            Label("Refresh Quota", systemImage: "arrow.clockwise")
                        }
                        .disabled(isLoadingQuota)
                    }

                    if exchangeService.usageStats.totalRequests > 0 {
                        Button("Reset Local Stats") {
                            exchangeService.resetUsageStats()
                        }
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("FreecurrencyAPI Usage & Quota")
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Currency Exchange")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            savedCustomKey = FreecurrencyKeyStore.loadCustomApiKey()
            apiKeyInput = savedCustomKey
            if hasEffectiveKey && exchangeService.quotaSnapshot == nil {
                Task { await refreshQuota() }
            }
        }
    }

    // MARK: - Actions

    private func selectProvider(_ provider: CurrencyExchangeProvider) {
        let changed = selectedProvider != provider
        withAnimation(.snappy(duration: 0.22)) {
            selectedProvider = provider
        }
        guard changed else { return }
        if provider != .freecurrency || hasEffectiveKey {
            Task {
                _ = await exchangeService.refreshForProviderChange(baseCurrency: defaultCurrency)
                WidgetSyncCoordinator.shared.syncNow()
            }
        }
    }

    private func validateAndSaveKey() async {
        let candidate = FreecurrencyApiClient.sanitizeApiKey(apiKeyInput)
        guard !candidate.isEmpty else {
            errorMessage = "Please enter a FreecurrencyAPI key."
            return
        }

        isValidating = true
        errorMessage = nil
        statusMessage = nil

        let result = await exchangeService.validateAndRefreshWithKey(
            candidate,
            mainCurrency: defaultCurrency
        )
        isValidating = false

        switch result {
        case .success:
            FreecurrencyKeyStore.saveCustomApiKey(candidate)
            savedCustomKey = candidate
            apiKeyInput = candidate
            statusMessage = "FreecurrencyAPI key verified, saved & rates updated."
            WidgetSyncCoordinator.shared.syncNow()
            await refreshQuota()
        case .missingApiKey:
            errorMessage = "Please enter a FreecurrencyAPI key."
        case .invalidApiKey:
            errorMessage = "Invalid FreecurrencyAPI key (401/403). Please double-check your key."
        case .rateLimitExceeded:
            errorMessage = "Rate limit reached (429) for this key. Try again later."
        case .unsupportedCurrency(let code):
            errorMessage = "Validation failed: currency \(code) is unsupported."
        case .httpError(let code):
            errorMessage = "FreecurrencyAPI verification failed (HTTP \(code))."
        case .networkError(let msg):
            errorMessage = "Network error while verifying key: \(msg)"
        }
    }

    private func clearSavedKey() {
        FreecurrencyKeyStore.deleteCustomApiKey()
        savedCustomKey = ""
        apiKeyInput = ""
        statusMessage = nil
        errorMessage = nil
        quotaError = nil
        Task {
            _ = await exchangeService.refreshForUpdatedApiKey(mainCurrency: defaultCurrency)
            WidgetSyncCoordinator.shared.syncNow()
        }
    }

    private func refreshQuota() async {
        isLoadingQuota = true
        quotaError = nil
        let result = await exchangeService.refreshQuotaStatus(apiKey: savedCustomKey)
        isLoadingQuota = false

        switch result {
        case .success:
            break
        case .missingApiKey:
            quotaError = "No FreecurrencyAPI key configured."
        case .invalidApiKey:
            quotaError = "API key was rejected when checking quota (401/403)."
        case .httpError(let code):
            quotaError = "Could not load quota (HTTP \(code))."
        case .networkError(let msg):
            quotaError = "Network error: \(msg)"
        }
    }
}
