//
//  AboutSettingsView.swift
//  Payables
//
//  Dedicated About Payables page and Erase Data danger zone page.
//

import SwiftUI
import SwiftData

enum AppLegalLinks {
    // TODO: Update these placeholders with your hosted Privacy Policy URL and support email before App Store submission.
    static let privacyPolicyURL = URL(string: "https://payables.app/privacy")!
    static let supportEmailURL = URL(string: "mailto:support@payables.app")!
}

struct AboutSettingsView: View {
    @State private var showingPrivacySheet = false

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                NativeSectionHeroCard(
                    iconName: "creditcard.and.123",
                    tint: .blue,
                    title: "Payables",
                    description: "A privacy-first companion built to give you complete clarity and control over every recurring bill, subscription, and upcoming payment.",
                    useAppAccent: true
                )
            }

            Section("Key Features") {
                featureRow(
                    icon: "list.bullet.rectangle.portrait.fill",
                    color: .blue,
                    title: "Smart Bill & Subscription Tracking",
                    subtitle: "Manage recurring and one-time payables with custom categories and payment methods."
                )
                featureRow(
                    icon: "sparkles",
                    color: .purple,
                    title: "On-Device AI Savings Advisor",
                    subtitle: "Analyze spending, spot overlaps, and simulate cancellation savings with Apple Intelligence."
                )
                featureRow(
                    icon: "envelope.badge.shield.half.filled.fill",
                    color: .indigo,
                    title: "On-Device AI Email Scanner",
                    subtitle: "Scan iCloud Mail, Gmail (IMAP), custom IMAP, or shared .eml receipts strictly on-device with Apple Intelligence."
                )
                featureRow(
                    icon: "chart.line.uptrend.xyaxis",
                    color: .orange,
                    title: "Price Increase Tracker",
                    subtitle: "Monitor subscription price hike news and review historical changes."
                )
                featureRow(
                    icon: "icloud.fill",
                    color: .teal,
                    title: "Backup, Export & iCloud Sync",
                    subtitle: "Sync seamlessly with SwiftData + CloudKit or export to JSON and CSV."
                )
            }

            Section("App Info") {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Developer", value: "Jhay EL")
                LabeledContent("Platforms", value: "iOS, iPadOS, macOS")
                LabeledContent("Data Engine", value: "SwiftData + CloudKit")

                Button {
                    showingPrivacySheet = true
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "hand.raised.fill", tint: .blue)

                        Text("Privacy Policy")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)

                Link(destination: AppLegalLinks.supportEmailURL) {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "envelope.fill", tint: .teal)

                        Text("Support")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }

            Section {
                NavigationLink {
                    EraseDataSettingsView()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "trash.fill", tint: .red)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Erase Data")
                                .font(.body)
                                .foregroundStyle(.red)
                            Text("Remove payables, categories, or all app data")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
            } header: {
                Text("Danger Zone")
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("About Payables")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showingPrivacySheet) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Data Protection & Privacy")
                            .font(.title2.bold())

                        Text("Payables is built with a strict privacy-first philosophy. We do not collect, harvest, or send your personal or financial data to any developer server.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        policyBlock(
                            title: "1. Local & iCloud Storage",
                            body: "All payables, categories, and payment methods are stored locally in SwiftData and synced through your private Apple iCloud (CloudKit) container when iCloud is enabled on your device. Widgets and the Share Extension exchange limited snapshots strictly on-device via an App Group container."
                        )

                        policyBlock(
                            title: "2. On-Device AI Processing",
                            body: "AI Savings Advisor, Q&A, and AI Email Scanner run locally on-device using Apple Intelligence (FoundationModels) with a deterministic on-device fallback. Email contents, prompts, notes, and financial records are never sent to cloud AI or developer servers."
                        )

                        policyBlock(
                            title: "3. Direct Email Connections",
                            body: "When you connect an email account (iCloud Mail, Gmail, or Custom IMAP), Payables connects directly over TLS in strict read-only mode (EXAMINE + BODY.PEEK). Credentials stay exclusively in Apple Keychain on this device. HTML is stripped, OTPs/alerts are dropped, and card numbers, IBANs, and codes are redacted locally before analysis. The Share Extension works with no email login."
                        )

                        policyBlock(
                            title: "4. Public RSS, Currency Rates & Brandfetch",
                            body: "Payables fetches public currency exchange rates from cdn.jsdelivr.net (fallback: api.frankfurter.dev) with no user data sent. When you scan Price Increase Tracker, it queries public Google News RSS using only cleaned subscription names (skipping generic personal bills). If you look up custom merchant logos, the requested brand name or domain is sent to Brandfetch (api.brandfetch.io)."
                        )

                        policyBlock(
                            title: "5. Full Control & Erasure",
                            body: "You can export your data anytime as JSON or CSV, disconnect email accounts, or permanently erase individual categories or all app data from About Payables → Erase Data."
                        )

                        policyBlock(
                            title: "6. Contact & Support",
                            body: "Questions about privacy or support? Reach us via the Support link in About Payables or email support@payables.app."
                        )

                        Link(destination: AppLegalLinks.privacyPolicyURL) {
                            Label("View Privacy Policy Online", systemImage: "safari")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .padding(.top, 4)
                    }
                    .padding()
                }
                .navigationTitle("Privacy Policy")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            showingPrivacySheet = false
                        }
                    }
                }
            }
        }
    }

    private func featureRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: icon, tint: color)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .nativeSeparatorAlignedToText()
        }
    }

    private func policyBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Erase Data Screen

struct EraseDataSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allPayables: [Payable]
    @Query private var allPaymentMethods: [PaymentMethod]
    @Query private var allCategories: [Category]
    @State private var emailAccountStore = EmailAccountStore.shared

    private enum EraseTarget: Identifiable {
        case activePayables
        case pausedPayables
        case finishedPayables
        case paymentMethods
        case categories
        case emailScannerAccounts
        case everything

        var id: Self { self }

        var title: String {
            switch self {
            case .activePayables: return "Remove Active Payables"
            case .pausedPayables: return "Remove Paused Payables"
            case .finishedPayables: return "Remove Finished Payables"
            case .paymentMethods: return "Remove Payment Methods"
            case .categories: return "Remove Categories"
            case .emailScannerAccounts: return "Remove Email Scanner Accounts"
            case .everything: return "Remove All Data"
            }
        }

        var message: String {
            switch self {
            case .activePayables: return "Are you sure you want to delete all active payables? This cannot be undone."
            case .pausedPayables: return "Are you sure you want to delete all paused payables? This cannot be undone."
            case .finishedPayables: return "Are you sure you want to delete all finished payables? This cannot be undone."
            case .paymentMethods: return "Are you sure you want to delete all saved payment methods? This cannot be undone."
            case .categories: return "Are you sure you want to delete all categories? Default categories will be recreated on next launch."
            case .emailScannerAccounts: return "Remove all connected email accounts, Keychain tokens, and scanner consent preferences? Imported payables will remain."
            case .everything: return "Are you absolutely sure you want to delete ALL payables, categories, payment methods, and connected email scanner accounts? This cannot be undone."
            }
        }
    }

    @State private var pendingTarget: EraseTarget?
    @State private var resultMessage: String?
    @State private var showingResultAlert = false

    private var activeCount: Int { allPayables.filter { $0.isActive }.count }
    private var pausedCount: Int { allPayables.filter { $0.isPaused && !$0.isFinished }.count }
    private var finishedCount: Int { allPayables.filter { $0.isFinished }.count }

    var body: some View {
        Form {
            Section {
                eraseButton(
                    title: "Remove Active Payables",
                    subtitle: "\(activeCount) active item(s)",
                    disabled: activeCount == 0
                ) {
                    pendingTarget = .activePayables
                }

                eraseButton(
                    title: "Remove Paused Payables",
                    subtitle: "\(pausedCount) paused item(s)",
                    disabled: pausedCount == 0
                ) {
                    pendingTarget = .pausedPayables
                }

                eraseButton(
                    title: "Remove Finished Payables",
                    subtitle: "\(finishedCount) finished item(s)",
                    disabled: finishedCount == 0
                ) {
                    pendingTarget = .finishedPayables
                }
            } header: {
                Text("Subscriptions & Bills")
            }

            Section("Resources & Metadata") {
                eraseButton(
                    title: "Remove Payment Methods",
                    subtitle: "\(allPaymentMethods.count) saved method(s)",
                    disabled: allPaymentMethods.isEmpty
                ) {
                    pendingTarget = .paymentMethods
                }

                eraseButton(
                    title: "Remove Categories",
                    subtitle: "\(allCategories.count) category(s)",
                    disabled: allCategories.isEmpty
                ) {
                    pendingTarget = .categories
                }

                eraseButton(
                    title: "Remove Email Scanner Accounts",
                    subtitle: "\(emailAccountStore.accounts.count) connected account(s)",
                    disabled: emailAccountStore.accounts.isEmpty && !emailAccountStore.hasAcceptedDisclosure
                ) {
                    pendingTarget = .emailScannerAccounts
                }
            }

            Section {
                Button(role: .destructive) {
                    pendingTarget = .everything
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remove All Data")
                                .fontWeight(.semibold)
                            Text("Delete all payables, payment methods, and categories")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                }
            } header: {
                Text("Danger Zone")
            } footer: {
                Text("Deleted items cannot be recovered unless you have a JSON backup.")
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Erase Data")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert(item: $pendingTarget) { target in
            Alert(
                title: Text(target.title),
                message: Text(target.message),
                primaryButton: .destructive(Text("Delete")) {
                    performErase(target)
                },
                secondaryButton: .cancel()
            )
        }
        .alert("Data Erased", isPresented: $showingResultAlert) {
            Button("OK") {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func eraseButton(title: String, subtitle: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(disabled)
    }

    private func performErase(_ target: EraseTarget) {
        withAnimation {
            do {
                switch target {
                case .activePayables:
                    for item in allPayables where item.isActive {
                        NotificationManager.shared.cancelNotification(for: item)
                        modelContext.delete(item)
                    }
                    resultMessage = "Active payables have been removed."
                case .pausedPayables:
                    for item in allPayables where item.isPaused && !item.isFinished {
                        modelContext.delete(item)
                    }
                    resultMessage = "Paused payables have been removed."
                case .finishedPayables:
                    for item in allPayables where item.isFinished {
                        modelContext.delete(item)
                    }
                    resultMessage = "Finished payables have been removed."
                case .paymentMethods:
                    try modelContext.delete(model: PaymentMethod.self)
                    resultMessage = "All payment methods have been removed."
                case .categories:
                    try modelContext.delete(model: Category.self)
                    resultMessage = "All categories have been removed."
                case .emailScannerAccounts:
                    emailAccountStore.eraseAll()
                    SharedEmailHandoffStore.clearAll()
                    resultMessage = "All connected email scanner accounts and credentials have been removed."
                case .everything:
                    try modelContext.delete(model: Payable.self)
                    try modelContext.delete(model: PaymentMethod.self)
                    try modelContext.delete(model: Category.self)
                    emailAccountStore.eraseAll()
                    SharedEmailHandoffStore.clearAll()
                    UserDefaults.standard.removeObject(forKey: "payables_ai_advisor_cached_report_v1")
                    resultMessage = "All app data has been erased."
                }
                try modelContext.save()
                showingResultAlert = true
            } catch {
                resultMessage = "Failed to erase data: \(error.localizedDescription)"
                showingResultAlert = true
            }
        }
    }
}
