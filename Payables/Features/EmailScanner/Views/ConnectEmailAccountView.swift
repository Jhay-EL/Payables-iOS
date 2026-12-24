//
//  ConnectEmailAccountView.swift
//  Payables
//
//  Connect Gmail (OAuth 2.0 PKCE or IMAP App Password), Outlook / Hotmail
//  (Microsoft OAuth 2.0 PKCE), Guided 2-Step iCloud Mail Assistant, or Custom IMAP.
//  Every connection path is gated by the prominent permission disclosure sheet.
//

import SwiftUI
#if canImport(SafariServices)
import SafariServices
#endif

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ConnectEmailAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var accountStore = EmailAccountStore.shared

    var onAccountConnected: (() -> Void)? = nil

    @State private var selectedProvider: EmailProvider = .icloud
    @State private var useManualImapForGmail = false

    // OAuth Client ID inputs
    @State private var gmailClientId: String = ""
    @State private var outlookClientId: String = ""

    // IMAP / iCloud Mail form inputs
    @State private var emailAddress: String = ""
    @State private var appPassword: String = ""
    @State private var showPassword = false
    @State private var customHost: String = EmailProvider.icloud.defaultHost
    @State private var customPort: String = "993"

    // Connection / Testing state
    @State private var isConnecting = false
    @State private var isTestingImap = false
    @State private var statusMessage: String?
    @State private var statusIsSuccess = false
    @State private var copiedRedirectToast = false
    @State private var pastedToast = false

    // In-App Safari sheet for Apple Account Security (iCloud Mail App-Specific Password)
    @State private var showingAppleSecurityBrowser = false

    // Permission Disclosure Sheet
    @State private var pendingDisclosureMode: EmailScannerDisclosureSheet.ContextMode?

    private var showsOAuthSection: Bool {
        switch selectedProvider {
        case .gmail: return accountStore.hasBuiltInGmailOAuth && !useManualImapForGmail
        case .outlook: return accountStore.hasBuiltInOutlookOAuth
        case .icloud, .customIMAP: return false
        }
    }

    private var canSaveImap: Bool {
        let trimmedEmail = emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let hostOK = selectedProvider != .customIMAP || !customHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return trimmedEmail.contains("@") && !appPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && hostOK
    }

    private var isValidApplePasswordFormat: Bool {
        EmailProvider.isValidAppleAppSpecificPassword(appPassword)
    }

    var body: some View {
        Form {
            // MARK: - Provider Selection
            Section {
                ForEach(EmailProvider.availableProviders(includeOutlookOAuth: accountStore.hasBuiltInOutlookOAuth)) { provider in
                    Button {
                        selectedProvider = provider
                        useManualImapForGmail = false
                        customHost = provider.defaultHost
                        customPort = String(provider.defaultPort)
                        statusMessage = nil
                    } label: {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            NativeIconBadge(systemName: provider.systemImage, tint: provider.tintColor)

                            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                Text(provider.displayName)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(provider.displaySubtitle(hasBuiltInGmailOAuth: accountStore.hasBuiltInGmailOAuth))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .nativeSeparatorAlignedToText()

                            Spacer(minLength: 8)

                            if selectedProvider == provider {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.tint)
                            } else {
                                Image(systemName: "circle")
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Choose Provider")
            }

            // MARK: - Provider Auth Section
            if showsOAuthSection {
                if selectedProvider == .gmail {
                    gmailOAuthSection
                } else if selectedProvider == .outlook {
                    outlookOAuthSection
                }
            } else if selectedProvider == .icloud {
                icloudGuidedAssistantSection
            } else {
                imapCredentialsSection
            }

            // MARK: - Status Feedback
            if let statusMessage {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: statusIsSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(statusIsSuccess ? .green : .red)
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(statusIsSuccess ? Color.primary : Color.red)
                    }
                }
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Connect Email")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            gmailClientId = accountStore.effectiveGmailClientId
            outlookClientId = accountStore.effectiveOutlookClientId
            customHost = selectedProvider.defaultHost
            customPort = String(selectedProvider.defaultPort)
        }
        .sheet(item: $pendingDisclosureMode) { mode in
            EmailScannerDisclosureSheet(
                mode: mode,
                onAllow: {
                    pendingDisclosureMode = nil
                    executeAuthorizedAction(for: mode)
                },
                onCancel: {
                    pendingDisclosureMode = nil
                }
            )
            .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 480, idealHeight: 540)
        }
        #if os(iOS) && canImport(SafariServices)
        .sheet(isPresented: $showingAppleSecurityBrowser) {
            AppleAccountSafariSheet(url: EmailProvider.appleAccountSecurityURL)
                .ignoresSafeArea()
        }
        #endif
    }

    // MARK: - Guided 2-Step iCloud Mail Assistant

    private var icloudGuidedAssistantSection: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        stepBadge(number: 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Generate App-Specific Password")
                                .font(.subheadline.weight(.semibold))
                            Text("Apple requires an App-Specific Password for read-only iCloud Mail access.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("1. Open Apple Account Security below and sign in.\n2. Tap App-Specific Passwords → \"+\" → name it Payables.\n3. Copy the generated xxxx-xxxx-xxxx-xxxx password and return here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 34)

                    Button {
                        openAppleAccountSecurity()
                    } label: {
                        HStack {
                            Image(systemName: "key.icloud.fill")
                            Text("Open Apple Account Security")
                                .fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .font(.footnote)
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 4)
            } header: {
                Text("Step 1 · Apple Account")
            }

            Section {
                HStack(spacing: 10) {
                    stepBadge(number: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paste & Connect iCloud Mail")
                            .font(.subheadline.weight(.semibold))
                        Text("Payables connects automatically to imap.mail.me.com (TLS read-only).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                TextField("you@icloud.com", text: $emailAddress)
                    #if os(iOS)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif

                HStack(spacing: 8) {
                    Group {
                        if showPassword {
                            TextField("xxxx-xxxx-xxxx-xxxx", text: $appPassword)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                                .font(.body.monospaced())
                        } else {
                            SecureField("xxxx-xxxx-xxxx-xxxx", text: $appPassword)
                                .font(.body.monospaced())
                        }
                    }
                    .onChange(of: appPassword) { _, newValue in
                        let normalized = EmailProvider.normalizeAppleAppSpecificPassword(newValue)
                        if normalized != newValue && EmailProvider.isValidAppleAppSpecificPassword(normalized) {
                            appPassword = normalized
                        }
                    }

                    Button {
                        pasteAppleAppPassword()
                    } label: {
                        Label(pastedToast ? "Pasted" : "Paste", systemImage: pastedToast ? "checkmark" : "doc.on.clipboard")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if isValidApplePasswordFormat {
                    Label("Valid Apple App-Specific Password format", systemImage: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Button {
                    pendingDisclosureMode = .imapAccount(.icloud)
                } label: {
                    HStack {
                        if isConnecting {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "icloud.and.arrow.down.fill")
                        }
                        Text(isConnecting ? "Verifying & Connecting…" : "Verify & Connect iCloud Mail")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveImap || isConnecting || isTestingImap)

                Button {
                    Task { await runImapTest() }
                } label: {
                    HStack {
                        if isTestingImap {
                            ProgressView().controlSize(.small)
                        }
                        Text(isTestingImap ? "Testing Connection…" : "Test Connection Only")
                            .font(.footnote)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
                .disabled(!canSaveImap || isConnecting || isTestingImap)
            } header: {
                Text("Step 2 · Connect")
            } footer: {
                Text("Prefer zero email login? You can also open any receipt in Apple Mail and tap Share → Payables to scan it on-device without an App-Specific Password.")
            }
        }
    }

    private func stepBadge(number: Int) -> some View {
        Text("\(number)")
            .font(.caption.bold())
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Color.cyan.gradient, in: Circle())
    }

    // MARK: - Gmail OAuth Section

    private var gmailOAuthSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Official Google Sign-In (Read-Only)", systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.semibold))

                Text("• Opens Google's official sign-in & permission screen.\n• Requests read-only gmail.readonly access — Payables can never send, modify, or delete emails.\n• OAuth tokens stay strictly in Apple Keychain on this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                pendingDisclosureMode = .gmailOAuth
            } label: {
                HStack {
                    if isConnecting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                    }
                    Text(isConnecting ? "Opening Google Sign-In…" : "Continue with Google")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isConnecting || !accountStore.hasBuiltInGmailOAuth)

            Button {
                useManualImapForGmail = true
                customHost = EmailProvider.gmail.defaultHost
                customPort = String(EmailProvider.gmail.defaultPort)
                statusMessage = nil
            } label: {
                Text("Use Gmail App Password (IMAP) instead")
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Direct Sign-In")
        } footer: {
            Text("Or tap \"Use Gmail App Password (IMAP) instead\" to connect via read-only IMAP.")
        }
    }

    // MARK: - Outlook OAuth Section

    private var outlookOAuthSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Official Microsoft Sign-In (Read-Only)", systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.semibold))

                Text("• Microsoft requires OAuth 2.0 for Outlook/Hotmail accounts (IMAP App Passwords are retired).\n• Opens Microsoft's official login sheet with read-only Mail.Read permission.\n• Tokens are stored in Apple Keychain and refreshed automatically.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                pendingDisclosureMode = .outlookOAuth
            } label: {
                HStack {
                    if isConnecting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                    }
                    Text(isConnecting ? "Opening Microsoft Sign-In…" : "Continue with Microsoft")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isConnecting || !accountStore.hasBuiltInOutlookOAuth)
        } header: {
            Text("Direct Sign-In")
        } footer: {
            Text("Payables only requests read-only Mail.Read permission and never modifies or deletes emails.")
        }
    }

    // MARK: - Generic IMAP Credentials Section (Gmail App Password & Custom IMAP)

    private var imapCredentialsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("How to connect \(selectedProvider.displayName)")
                    .font(.subheadline.weight(.semibold))
                Text(selectedProvider.setupHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            TextField("Email Address", text: $emailAddress)
                #if os(iOS)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #endif

            HStack {
                if showPassword {
                    TextField("App Password", text: $appPassword)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                } else {
                    SecureField("App Password", text: $appPassword)
                }
                Button {
                    showPassword.toggle()
                } label: {
                    Image(systemName: showPassword ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if selectedProvider == .customIMAP {
                TextField("IMAP Host (e.g. imap.mail.yahoo.com)", text: $customHost)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    #endif

                TextField("Port (default 993)", text: $customPort)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            }

            HStack(spacing: 12) {
                Button {
                    Task { await runImapTest() }
                } label: {
                    HStack {
                        if isTestingImap {
                            ProgressView().controlSize(.small)
                        }
                        Text(isTestingImap ? "Testing…" : "Test Connection")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!canSaveImap || isTestingImap)

                Button {
                    pendingDisclosureMode = .imapAccount(selectedProvider)
                } label: {
                    Text("Connect Account")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveImap || isTestingImap)
            }

            if selectedProvider == .gmail && accountStore.hasBuiltInGmailOAuth && useManualImapForGmail {
                Button {
                    useManualImapForGmail = false
                    statusMessage = nil
                } label: {
                    Text("Switch back to direct Google Sign-In")
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("IMAP SSL Credentials (Read-Only)")
        } footer: {
            Text("Connects strictly over TLS 1.2/1.3 using read-only EXAMINE mode and BODY.PEEK so unread mail is never altered. Your App Password is encrypted in Apple Keychain on this device.")
        }
    }

    // MARK: - Actions

    private func openAppleAccountSecurity() {
        BiometricAuthManager.shared.suppressNextAutoLock()
        #if os(iOS) && canImport(SafariServices)
        showingAppleSecurityBrowser = true
        #else
        openURL(EmailProvider.appleAccountSecurityURL)
        #endif
    }

    private func pasteAppleAppPassword() {
        guard let raw = readFromPasteboard(), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        appPassword = EmailProvider.normalizeAppleAppSpecificPassword(raw)
        pastedToast = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            pastedToast = false
        }
    }

    private func executeAuthorizedAction(for mode: EmailScannerDisclosureSheet.ContextMode) {
        switch mode {
        case .gmailOAuth:
            Task { await performGmailSignIn() }
        case .outlookOAuth:
            Task { await performOutlookSignIn() }
        case .imapAccount(let provider):
            if provider == .icloud {
                Task { await verifyAndConnectICloud() }
            } else {
                saveImapAccount()
            }
        case .importOrScan:
            break
        }
    }

    private func performGmailSignIn() async {
        isConnecting = true
        statusMessage = nil
        defer { isConnecting = false }

        let result = await GmailOAuthScannerClient.shared.signIn(clientId: gmailClientId)
        switch result {
        case .success(let account, let secrets):
            accountStore.upsertAccount(account, secrets: secrets)
            onAccountConnected?()
            dismiss()
        case .failure(let msg):
            statusIsSuccess = false
            statusMessage = msg
        }
    }

    private func performOutlookSignIn() async {
        isConnecting = true
        statusMessage = nil
        defer { isConnecting = false }

        let result = await OutlookOAuthScannerClient.shared.signIn(clientId: outlookClientId)
        switch result {
        case .success(let account, let secrets):
            accountStore.upsertAccount(account, secrets: secrets)
            onAccountConnected?()
            dismiss()
        case .failure(let msg):
            statusIsSuccess = false
            statusMessage = msg
        }
    }

    private func verifyAndConnectICloud() async {
        isConnecting = true
        statusMessage = nil
        defer { isConnecting = false }

        let normalizedPassword = EmailProvider.normalizeAppleAppSpecificPassword(appPassword)
        appPassword = normalizedPassword
        let account = buildDraftImapAccount()
        let result = await ImapEmailScannerClient.shared.testConnection(account: account, password: normalizedPassword)
        switch result {
        case .success:
            accountStore.upsertAccount(account, secrets: EmailAccountSecrets(password: normalizedPassword))
            onAccountConnected?()
            dismiss()
        case .authenticationFailed(let msg), .connectionError(let msg):
            statusIsSuccess = false
            statusMessage = msg
        }
    }

    private func buildDraftImapAccount() -> EmailAccountConfig {
        let portInt = Int(customPort.trimmingCharacters(in: .whitespacesAndNewlines)) ?? selectedProvider.defaultPort
        let host = selectedProvider == .customIMAP
            ? customHost.trimmingCharacters(in: .whitespacesAndNewlines)
            : selectedProvider.defaultHost
        return EmailAccountConfig(
            provider: selectedProvider,
            email: emailAddress.trimmingCharacters(in: .whitespacesAndNewlines),
            authMode: .imapPassword,
            imapHost: host,
            imapPort: portInt
        )
    }

    private func runImapTest() async {
        isTestingImap = true
        statusMessage = nil
        defer { isTestingImap = false }

        let trimmedPassword = selectedProvider == .icloud
            ? EmailProvider.normalizeAppleAppSpecificPassword(appPassword)
            : appPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = buildDraftImapAccount()
        let result = await ImapEmailScannerClient.shared.testConnection(account: draft, password: trimmedPassword)
        switch result {
        case .success(let count):
            statusIsSuccess = true
            statusMessage = "Connection verified (\(count) message\(count == 1 ? "" : "s") in Inbox)."
        case .authenticationFailed(let msg), .connectionError(let msg):
            statusIsSuccess = false
            statusMessage = msg
        }
    }

    private func saveImapAccount() {
        let account = buildDraftImapAccount()
        let secrets = EmailAccountSecrets(password: appPassword.trimmingCharacters(in: .whitespacesAndNewlines))
        accountStore.upsertAccount(account, secrets: secrets)
        onAccountConnected?()
        dismiss()
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private func readFromPasteboard() -> String? {
        #if canImport(UIKit)
        return UIPasteboard.general.string
        #elseif canImport(AppKit)
        return NSPasteboard.general.string(forType: .string)
        #else
        return nil
        #endif
    }
}

#if os(iOS) && canImport(SafariServices)
private struct AppleAccountSafariSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .done
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
#endif
