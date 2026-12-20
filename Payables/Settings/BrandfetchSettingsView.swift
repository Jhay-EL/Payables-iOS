//
//  BrandfetchSettingsView.swift
//  Payables
//
//  Brand Generator configuration sheet & settings page:
//  switch between Apple Intelligence (on-device icon & brand color generation)
//  and Brandfetch (official brand logos & colors via API).
//

import SwiftUI
#if canImport(ImagePlayground)
import ImagePlayground
#endif

typealias BrandGeneratorSettingsView = BrandfetchSettingsView

struct BrandfetchSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAppearance) private var appearance
    #if canImport(ImagePlayground)
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    #else
    private let supportsImagePlayground = false
    #endif

    @AppStorage(BrandGeneratorProvider.storageKey)
    private var providerRawValue: String = BrandGeneratorProvider.appleIntelligence.rawValue

    var isPresentedInSheet: Bool = false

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
        get { BrandGeneratorProvider(rawValue: providerRawValue) ?? .appleIntelligence }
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
            return "Not configured"
        }
    }

    private var statusBadgeColor: Color {
        if !savedCustomKey.isEmpty || BrandfetchKeyStore.hasBuiltInKey {
            return .green
        }
        return .orange
    }

    var body: some View {
        Form {
            // MARK: - Generator Engine Switcher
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
                                tint: provider == .appleIntelligence ? .purple : .indigo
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
                Text("Generator Source")
            } footer: {
                Text("Choose whether Payables generates brand icons and colors on-device with Apple Intelligence or fetches official logos using Brandfetch.")
            }

            // MARK: - Apple Intelligence Details
            if selectedProvider == .appleIntelligence {
                Section {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(BrandGeneratorService.isLanguageModelAvailable ? Color.green : Color.orange)
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Brand Color & Concept Engine")
                                .font(.subheadline.weight(.medium))
                            Text(
                                BrandGeneratorService.isLanguageModelAvailable
                                    ? "On-device Apple Intelligence ready"
                                    : "Using smart on-device fallback on this device"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Circle()
                            .fill(supportsImagePlayground ? Color.green : Color.secondary)
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Image Playground")
                                .font(.subheadline.weight(.medium))
                            Text(
                                supportsImagePlayground
                                    ? "Ready to generate custom AI icons on-device"
                                    : "Unavailable on this device — styled brand emblems active"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                } header: {
                    Text("Apple Intelligence")
                } footer: {
                    Text("Apple Intelligence generates matching brand colors, minimalist emblems, and Image Playground artwork privately on your device with no API key required. Switch to Brandfetch anytime if you want official company logos.")
                }
            }

            // MARK: - Brandfetch Configuration (Secondary Provider)
            if selectedProvider == .brandfetch {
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
                } header: {
                    Text("Brandfetch Brand API")
                } footer: {
                    Text("Brandfetch lets you search official brand logos and matching brand colors for your payables. Your key is stored securely in your device's Keychain.")
                }

                // MARK: - API Quota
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
                        Text("Usage & Quota")
                    }
                }

                // MARK: - Developer Portal Link
                Section("Get an API Key") {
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
                }
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Brand Generator")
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
        .onAppear {
            savedCustomKey = BrandfetchKeyStore.loadCustomApiKey()
            apiKeyInput = savedCustomKey
            if selectedProvider == .brandfetch && hasEffectiveKey && quotaSnapshot == nil {
                Task { await refreshQuota() }
            }
        }
        .onChange(of: providerRawValue) { _, _ in
            if selectedProvider == .brandfetch && hasEffectiveKey && quotaSnapshot == nil {
                Task { await refreshQuota() }
            }
        }
    }

    // MARK: - Actions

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
            // Validation domain didn't return logos, but key authenticated with 200/404.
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
