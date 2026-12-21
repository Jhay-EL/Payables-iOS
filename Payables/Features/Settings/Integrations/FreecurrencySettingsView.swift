//
//  FreecurrencySettingsView.swift
//  Payables
//
//  Dedicated FreecurrencyAPI configuration, rate source & quota page
//  (mirrors BrandfetchSettingsView and Android Settings -> App API -> FreecurrencyAPI).
//

import SwiftUI

struct FreecurrencySettingsView: View {
    @Environment(\.appAppearance) private var appearance
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    @State private var apiKeyInput: String = ""
    @State private var savedCustomKey: String = ""
    @State private var showKey: Bool = false
    @State private var isValidating: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    @State private var isLoadingQuota: Bool = false
    @State private var quotaError: String?

    private var hasEffectiveKey: Bool {
        !savedCustomKey.isEmpty || FreecurrencyKeyStore.hasBuiltInKey
    }

    private var statusBadgeText: String {
        if !savedCustomKey.isEmpty {
            return "Custom fallback key configured"
        } else if FreecurrencyKeyStore.hasBuiltInKey {
            return "Built-in fallback key active"
        } else {
            return "Optional fallback (Frankfurter is primary)"
        }
    }

    private var statusBadgeColor: Color {
        if !savedCustomKey.isEmpty || FreecurrencyKeyStore.hasBuiltInKey {
            return .green
        }
        return .blue
    }

    var body: some View {
        Form {
            // MARK: - API Key Configuration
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
                            Text("Validating API Key...")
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
            } header: {
                Text("FreecurrencyAPI Key")
            } footer: {
                Text("Frankfurter (api.frankfurter.dev) is the primary keyless exchange-rate source across all 33 currencies. Adding a FreecurrencyAPI key here enables it as Fallback #1 (before fawazahmed0) whenever Frankfurter is unavailable. Your key is stored securely in Keychain.")
            }

            // MARK: - Active Rate Source
            Section {
                LabeledContent("Base Currency", value: exchangeService.cachedBaseCurrency ?? defaultCurrency)
                LabeledContent("Active Source", value: exchangeService.lastSource?.shortName ?? "Not fetched yet")
                if let lastUpdated = exchangeService.lastUpdated {
                    LabeledContent("Last Updated") {
                        Text(lastUpdated, style: .relative)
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
                            Text("Refreshing Rates...")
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
            } header: {
                Text("Exchange Rate Cache")
            } footer: {
                Text("Cached rates remain fresh for 48 hours and are re-based locally with zero API calls when you switch your default currency.")
            }

            // MARK: - Usage & Quota
            Section {
                if hasEffectiveKey {
                    if isLoadingQuota {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Checking quota...")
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
                        Text("\(lastStatus.displayLabel) · \(lastAt, style: .relative)")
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
                Text("Usage & Quota")
            }

            // MARK: - Developer Portal Link
            Section("Get an API Key") {
                if let url = URL(string: "https://app.freecurrencyapi.com/register") {
                    Link(destination: url) {
                        HStack {
                            Label("Open FreecurrencyAPI", systemImage: "safari")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("FreecurrencyAPI")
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
