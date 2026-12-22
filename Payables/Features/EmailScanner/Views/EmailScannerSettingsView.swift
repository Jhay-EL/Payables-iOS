//
//  EmailScannerSettingsView.swift
//  Payables
//
//  Dedicated AI Email Scanner settings hub mirroring Android Payables'
//  EmailScannerSettingsScreen with native Apple Intelligence status,
//  connected email accounts, quick Paste / .eml import, scan range, and privacy controls.
//

import SwiftUI
import UniformTypeIdentifiers

struct EmailScannerSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    @State private var accountStore = EmailAccountStore.shared
    @State private var scannerService = AppleIntelligenceEmailScannerService.shared

    var embedInNavigationStack: Bool = false

    @State private var testingAccountID: String?
    @State private var accountStatusByID: [String: (isSuccess: Bool, message: String)] = [:]
    @State private var accountPendingDelete: EmailAccountConfig?

    // Scan navigation & ad-hoc Paste / .eml import
    @State private var activeScanTarget: EmailScanLaunchTarget?
    @State private var showingPasteSheet = false
    @State private var showingFileImporter = false
    @State private var pendingImportDisclosureAction: (() -> Void)?
    @State private var showingDisclosureSheet = false
    @State private var importErrorMessage: String?

    private var aiStatus: AppleIntelligenceAvailabilityStatus {
        scannerService.availabilityStatus
    }

    private var aiStatusShortLabel: String {
        switch aiStatus {
        case .available: return "Ready"
        case .appleIntelligenceNotEnabled: return "Off"
        case .modelNotReady: return "Preparing"
        case .deviceNotEligible: return "Unsupported"
        case .unavailable: return "Unavailable"
        }
    }

    private var aiStatusSubtitle: String? {
        switch aiStatus {
        case .available: return nil
        case .appleIntelligenceNotEnabled: return "Turn on in System Settings"
        case .modelNotReady: return "Downloading on-device models"
        case .deviceNotEligible: return "Not supported on this device"
        case .unavailable(let reason): return reason
        }
    }

    private var canStartAccountScan: Bool {
        aiStatus.isAvailable && !accountStore.enabledAccounts.isEmpty
    }

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    scannerForm
                }
            } else {
                scannerForm
            }
        }
    }

    private var scannerForm: some View {
        Form {
            // MARK: - 1. AI Engine Status
            Section {
                NavigationLink {
                    AiEngineSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: aiStatus.isAvailable ? "apple.intelligence" : "exclamationmark.triangle.fill",
                            tint: aiStatus.isAvailable ? .purple : .orange
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Apple Intelligence")
                                .font(.body)
                                .foregroundStyle(.primary)
                            if let subtitle = aiStatusSubtitle {
                                Text(subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                        }
                        .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Text(aiStatusShortLabel)
                            .font(.subheadline)
                            .foregroundStyle(aiStatus.isAvailable ? Color.secondary : Color.orange)
                    }
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("AI Engine")
            } footer: {
                Text("Runs on-device only. Cloud AI is never used for emails.")
            }

            // MARK: - 2. Email Accounts
            Section {
                if accountStore.accounts.isEmpty {
                    NavigationLink {
                        ConnectEmailAccountView()
                    } label: {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(systemName: "plus", tint: .blue, useAppAccent: true)

                            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                Text("Add Account")
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(accountStore.hasBuiltInOutlookOAuth ? "iCloud, Gmail, Outlook, or IMAP" : "iCloud, Gmail, or IMAP")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .nativeSeparatorAlignedToText()
                        }
                    }
                } else {
                    ForEach(accountStore.accounts) { account in
                        accountRow(account)
                    }

                    NavigationLink {
                        ConnectEmailAccountView()
                    } label: {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(systemName: "plus", tint: .blue, useAppAccent: true)

                            Text("Add Account")
                                .font(.body)
                                .foregroundStyle(.primary)
                                .nativeSeparatorAlignedToText()
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Email Accounts")
                    Spacer()
                    if !accountStore.accounts.isEmpty {
                        Text("\(accountStore.enabledAccounts.count) active")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
            } footer: {
                if !accountStore.accounts.isEmpty {
                    Text("Enabled accounts are scanned read-only. Credentials stay in Keychain.")
                } else {
                    Text("Read-only access. Credentials stay in Apple Keychain.")
                }
            }
            .nativeAdaptiveRowBackground()

            // MARK: - 3. Quick Scan
            Section {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "square.and.arrow.up.fill", tint: .purple)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Share from Mail or Files")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Share emails, .eml, or PDFs → Scan with Payables")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
                .nativeAdaptiveRowBackground()

                Button {
                    triggerWithDisclosure {
                        showingPasteSheet = true
                    }
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "doc.on.clipboard.fill", tint: .teal)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Paste Text")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Scan a copied billing email")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .buttonStyle(.plain)
                .disabled(!aiStatus.isAvailable)
                .opacity(aiStatus.isAvailable ? 1.0 : 0.55)
                .nativeAdaptiveRowBackground()

                Button {
                    triggerWithDisclosure {
                        showingFileImporter = true
                    }
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "tray.and.arrow.down.fill", tint: .indigo)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Import Files")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Select .eml or plain-text files")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
                .buttonStyle(.plain)
                .disabled(!aiStatus.isAvailable)
                .opacity(aiStatus.isAvailable ? 1.0 : 0.55)
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Quick Scan")
            } footer: {
                if !aiStatus.isAvailable {
                    Text("Requires Apple Intelligence to scan.")
                } else {
                    Text("Scan without connecting an account.")
                }
            }

            // MARK: - 4. Scan Range
            Section {
                NativeSegmentedControl(
                    "Scan Range",
                    selection: $accountStore.scanWindowMonths,
                    options: [
                        NativeSegmentedOption(value: 3, title: "3 Months"),
                        NativeSegmentedOption(value: 6, title: "6 Months"),
                        NativeSegmentedOption(value: 12, title: "12 Months"),
                    ]
                )
                .padding(.vertical, 2)
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Scan Range")
            } footer: {
                Text("How far back to search connected inboxes.")
            }

            // MARK: - 5. Primary Scan CTA
            Section {
                Button {
                    triggerWithDisclosure {
                        activeScanTarget = .connectedAccounts
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "apple.intelligence")
                            .font(.subheadline.weight(.semibold))
                        Text("Scan Emails")
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(canStartAccountScan ? appearance.effectiveAccentColor.contrastingForegroundColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        canStartAccountScan
                            ? appearance.effectiveAccentColor
                            : Color.secondary.opacity(0.22),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canStartAccountScan)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } footer: {
                if !aiStatus.isAvailable {
                    Text("Apple Intelligence is required to scan.")
                } else if accountStore.enabledAccounts.isEmpty {
                    Text("Enable an account above, or use Quick Scan.")
                } else {
                    Text("Review every detected item before anything is saved.")
                }
            }

            // MARK: - 6. Privacy
            Section {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "lock.shield.fill", tint: .green)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("On-Device & Read-Only")
                            .font(.body)
                        Text("Card numbers, IBANs, and OTPs are redacted locally before scanning.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
                .nativeAdaptiveRowBackground()
            } header: {
                Text("Privacy")
            }
        }
        .nativeGroupedFormStyle()
        .animation(.easeInOut(duration: 0.22), value: accountStore.accounts.count)
        .animation(.easeInOut(duration: 0.22), value: accountStatusByID.keys.sorted())
        .animation(.easeInOut(duration: 0.22), value: aiStatus)
        .navigationTitle("AI Email Scanner")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(item: $activeScanTarget) { target in
            EmailScanReviewView(launchTarget: target)
        }
        .sheet(isPresented: $showingDisclosureSheet) {
            EmailScannerDisclosureSheet(
                mode: .importOrScan,
                onAllow: {
                    showingDisclosureSheet = false
                    let action = pendingImportDisclosureAction
                    pendingImportDisclosureAction = nil
                    action?()
                },
                onCancel: {
                    showingDisclosureSheet = false
                    pendingImportDisclosureAction = nil
                }
            )
            .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 480, idealHeight: 540)
        }
        .sheet(isPresented: $showingPasteSheet) {
            PasteReceiptEmailSheet { parsed in
                showingPasteSheet = false
                activeScanTarget = .importedMessages([parsed], label: "Pasted Email")
            }
            .macOSSheetFrame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 480)
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "eml") ?? .emailMessage,
                .emailMessage,
                .plainText
            ],
            allowsMultipleSelection: true
        ) { result in
            handleImportedEMLFiles(result)
        }
        .alert("Remove Email Account?", isPresented: Binding(
            get: { accountPendingDelete != nil },
            set: { if !$0 { accountPendingDelete = nil } }
        )) {
            Button("Remove", role: .destructive) {
                if let account = accountPendingDelete {
                    accountStore.removeAccount(id: account.id)
                    accountStatusByID.removeValue(forKey: account.id)
                }
                accountPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                accountPendingDelete = nil
            }
        } message: {
            if let account = accountPendingDelete {
                Text("Deletes saved Keychain credentials for \(account.displayLabel). Imported payables are kept.")
            }
        }
        .alert("Could Not Import Email", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("OK") { importErrorMessage = nil }
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    // MARK: - Account Row

    @ViewBuilder
    private func accountRow(_ account: EmailAccountConfig) -> some View {
        let isTesting = testingAccountID == account.id
        let accent = appearance.effectiveAccentColor
        let accentForeground = accent.contrastingForegroundColor

        VStack(alignment: .leading, spacing: 12) {
            // Account Identity & Standard Toggle
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: account.provider.systemImage, tint: account.provider.tintColor)

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text(account.email)
                        .font(.body.weight(.medium))
                        .foregroundStyle(account.enabled ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(account.provider.displayName) · \(account.authBadge)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: Binding(
                    get: { account.enabled },
                    set: { accountStore.setAccountEnabled(id: account.id, enabled: $0) }
                ))
                .labelsHidden()
            }

            // Connection Test Feedback (solid semantic capsule with crisp single-tone foreground)
            if let status = accountStatusByID[account.id] {
                let statusColor: Color = status.isSuccess ? .green : .red
                HStack(spacing: 6) {
                    Image(systemName: status.isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.caption.weight(.semibold))
                    Text(status.message)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(statusColor)
                .clipShape(Capsule())
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Divider()
                .opacity(0.55)

            // Symmetrical Solid Single-Tone Action Capsules
            HStack(spacing: 10) {
                Button {
                    Task { await testConnection(for: account) }
                } label: {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(accentForeground)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                        }
                        Text(isTesting ? "Testing…" : "Test Connection")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(accentForeground)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(accent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(testingAccountID != nil)
                .opacity(testingAccountID != nil && !isTesting ? 0.5 : 1.0)

                Spacer(minLength: 8)

                Button {
                    accountPendingDelete = account
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.semibold))
                        Text("Remove")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.red)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading] + NativeMetrics.rowIconSize + NativeMetrics.iconToLabelSpacing
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                accountPendingDelete = account
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    // MARK: - Helpers

    private func triggerWithDisclosure(_ action: @escaping () -> Void) {
        if accountStore.hasAcceptedDisclosure {
            action()
        } else {
            pendingImportDisclosureAction = action
            showingDisclosureSheet = true
        }
    }

    private func testConnection(for account: EmailAccountConfig) async {
        testingAccountID = account.id
        defer { testingAccountID = nil }

        let result: EmailConnectionResult
        switch account.authMode {
        case .googleOAuth:
            result = await GmailOAuthScannerClient.shared.testConnection(account: account, store: accountStore)
        case .microsoftOAuth:
            result = await OutlookOAuthScannerClient.shared.testConnection(account: account, store: accountStore)
        case .imapPassword:
            let secrets = accountStore.loadSecrets(forAccountID: account.id)
            result = await ImapEmailScannerClient.shared.testConnection(account: account, password: secrets.password)
        }

        switch result {
        case .success(let count):
            accountStatusByID[account.id] = (true, "Connected · \(count) \(count == 1 ? "message" : "messages")")
        case .authenticationFailed(let msg), .connectionError(let msg):
            accountStatusByID[account.id] = (false, msg)
        }
    }

    private func handleImportedEMLFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importErrorMessage = error.localizedDescription
        case .success(let urls):
            var parsedMessages: [FilteredEmailMessage] = []
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }

                guard let data = try? Data(contentsOf: url),
                      let rawString = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                      let parsed = EmailPreFilter.parseRawEmailOrEML(rawString, sourceLabel: url.lastPathComponent) else {
                    continue
                }
                parsedMessages.append(parsed)
            }

            if parsedMessages.isEmpty {
                importErrorMessage = "No readable email content was found in the selected file(s)."
            } else {
                let label = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) Imported Files"
                activeScanTarget = .importedMessages(parsedMessages, label: label)
            }
        }
    }
}

// MARK: - Paste Receipt Email Sheet

private struct PasteReceiptEmailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onScan: (FilteredEmailMessage) -> Void

    @State private var rawEmailText = ""

    private var canSubmit: Bool {
        rawEmailText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 15
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $rawEmailText)
                        .frame(minHeight: 220)
                        .font(.body)
                        .nativeAdaptiveRowBackground()
                } header: {
                    Text("Receipt Text")
                } footer: {
                    Text("Card numbers, IBANs, and OTPs are redacted locally before scanning.")
                }
            }
            .nativeGroupedFormStyle()
            .navigationTitle("Paste Email")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Scan") {
                        if let parsed = EmailPreFilter.parseRawEmailOrEML(rawEmailText, sourceLabel: "Pasted Email") {
                            onScan(parsed)
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
    }
}
