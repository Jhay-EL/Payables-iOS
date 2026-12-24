//
//  EmailScannerDisclosureSheet.swift
//  Payables
//
//  Prominent permission and privacy disclosure sheet shown before connecting
//  any email account or scanning emails with on-device Apple Intelligence.
//

import SwiftUI

struct EmailScannerDisclosureSheet: View {
    enum ContextMode: Identifiable {
        case gmailOAuth
        case outlookOAuth
        case imapAccount(EmailProvider)
        case importOrScan

        var id: String {
            switch self {
            case .gmailOAuth: return "gmail"
            case .outlookOAuth: return "outlook"
            case .imapAccount(let provider): return "imap_\(provider.rawValue)"
            case .importOrScan: return "import_scan"
            }
        }

        var title: String {
            switch self {
            case .gmailOAuth: return "Gmail Read-Only Permission"
            case .outlookOAuth: return "Outlook Read-Only Permission"
            case .imapAccount(let provider): return "\(provider.displayName) Access Permission"
            case .importOrScan: return "Email Scanner Permission"
            }
        }

        var subtitle: String {
            switch self {
            case .gmailOAuth:
                return "Payables requests read-only Gmail access (gmail.readonly) solely to detect recurring subscriptions, bills, and renewal receipts."
            case .outlookOAuth:
                return "Payables requests read-only Outlook access (Mail.Read) via Microsoft OAuth 2.0 solely to detect subscriptions and bills."
            case .imapAccount(let provider):
                return "Payables connects directly over TLS to \(provider.displayName) in strict read-only mode (EXAMINE + BODY.PEEK) to detect billing receipts."
            case .importOrScan:
                return "Payables uses on-device Apple Intelligence to scan billing emails and detect recurring subscriptions for your review."
            }
        }

        var accessScopeDetail: String {
            switch self {
            case .gmailOAuth:
                return "Uses Google's official sign-in with gmail.readonly scope. Payables can never send, modify, or delete your emails. Revoke anytime in your Google Account."
            case .outlookOAuth:
                return "Uses Microsoft's official OAuth 2.0 PKCE sign-in with Mail.Read scope. Payables can never send, modify, or delete emails. Revoke anytime in Microsoft Account settings."
            case .imapAccount:
                return "Opens INBOX in read-only EXAMINE mode using BODY.PEEK so unread messages remain unread. Credentials are stored strictly in Apple Keychain on this device."
            case .importOrScan:
                return "Only the emails or .eml files you explicitly select or connect are read. Payables never accesses Apple Mail or other apps."
            }
        }
    }

    let mode: ContextMode
    let onAllow: () -> Void
    let onCancel: () -> Void

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Permission & Privacy")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            disclosureScrollContent

            Divider()

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    onCancel()
                }
                .nativeSecondaryButton()
                .keyboardShortcut(.cancelAction)

                Button("Allow & Continue") {
                    EmailAccountStore.shared.hasAcceptedDisclosure = true
                    onAllow()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        #else
        NavigationStack {
            disclosureScrollContent
                .navigationTitle("Permission & Privacy")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 10) {
                        Button {
                            EmailAccountStore.shared.hasAcceptedDisclosure = true
                            onAllow()
                        } label: {
                            Text("I Understand, Allow & Continue")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)

                        Button(role: .cancel) {
                            onCancel()
                        } label: {
                            Text("Cancel")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding()
                    .background(.ultraThinMaterial)
                }
        }
        #endif
    }

    private var disclosureScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 12) {
                    NativeHeroIconBadge(systemName: "lock.shield.fill", tint: .purple)

                    Text(mode.title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)

                    Text(mode.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                VStack(spacing: 14) {
                    disclosureRow(
                        icon: "eye.fill",
                        tint: .blue,
                        title: "Strict Read-Only Access",
                        detail: mode.accessScopeDetail
                    )

                    disclosureRow(
                        icon: "apple.intelligence",
                        tint: .purple,
                        title: "100% On-Device Apple Intelligence",
                        detail: "Email extraction runs exclusively on this device using Apple Intelligence (FoundationModels). Zero email content is ever sent to cloud AI or any developer server."
                    )

                    disclosureRow(
                        icon: "shield.lefthalf.filled",
                        tint: .green,
                        title: "Local Pre-Filtering & PII Redaction",
                        detail: "Before Apple Intelligence runs, Payables strips HTML/scripts, drops OTPs, password resets, and shipping alerts, and redacts full card numbers, IBANs, and verification codes locally."
                    )

                    disclosureRow(
                        icon: "checkmark.circle.fill",
                        tint: .orange,
                        title: "You Review Before Saving",
                        detail: "Nothing is automatically added or changed. You review every detected subscription, edit details if needed, and choose exactly what to import."
                    )
                }
                .padding(16)
                .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)

                Text("By continuing, you grant Payables permission to scan matching billing emails on-device as described above. You can disconnect accounts or erase all scanner data anytime in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding()
        }
    }

    private func disclosureRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            NativeIconBadge(systemName: icon, tint: tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
