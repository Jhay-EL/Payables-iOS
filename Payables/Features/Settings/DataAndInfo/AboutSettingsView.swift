//
//  AboutSettingsView.swift
//  Payables
//
//  Dedicated About Payables page and Erase Data danger zone page.
//

import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum AppLegalLinks {
    static let supportEmail = "jl.temporary@outlook.it"
    static let repositoryURL = URL(string: "https://github.com/Jhay-EL/Payables-iOS")!
    static let issuesURL = URL(string: "https://github.com/Jhay-EL/Payables-iOS/issues")!
    static let privacyPolicyURL = URL(string: "https://github.com/Jhay-EL/Payables-iOS#privacy--app-security-transparency")!

    static func supportEmailURL(appVersion: String) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Payables Support (v\(appVersion))")
        ]
        return components.url ?? URL(string: "mailto:\(supportEmail)")!
    }
}

private struct AboutFeatureItem: Identifiable {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String

    var id: String { title }
}

struct AboutSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var showingPrivacySheet = false
    @State private var showingSupportFallbackAlert = false
    @State private var copiedSupportEmail = false
    @State private var linkErrorMessage: String?
    @State private var showingLinkErrorAlert = false
    @State private var privacySheetLinkErrorMessage: String?
    @State private var showingPrivacySheetLinkError = false

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private let keyFeatures: [AboutFeatureItem] = [
        AboutFeatureItem(
            icon: "list.bullet.rectangle.portrait.fill",
            color: .blue,
            title: "Smart Bill & Subscription Tracking",
            subtitle: "Track recurring and one-time payables across weekly, monthly, quarterly, and yearly cycles with smart due dates, pause/resume, and mark-as-paid."
        ),
        AboutFeatureItem(
            icon: "folder.fill",
            color: .orange,
            title: "Categories & Payment Methods",
            subtitle: "Organize payables with customizable categories, payment methods, and last-4-digit labels."
        ),
        AboutFeatureItem(
            icon: "photo.on.rectangle.angled",
            color: .pink,
            title: "Brand Logos & Custom Icons",
            subtitle: "Search official brand logos and matching colors via Brandfetch or import custom images from Photos."
        ),
        AboutFeatureItem(
            icon: "chart.pie.fill",
            color: .mint,
            title: "Spending Insights & Price History",
            subtitle: "Explore Swift Charts category and cycle breakdowns, exact on-device totals, and price change history."
        ),
        AboutFeatureItem(
            icon: "dollarsign.circle.fill",
            color: .green,
            title: "Multi-Currency & Live Rates",
            subtitle: "Track 33 currencies with live converted totals via Frankfurter and automatic fallbacks."
        ),
        AboutFeatureItem(
            icon: "sparkles",
            color: .purple,
            title: "On-Device AI Savings Advisor",
            subtitle: "Spot overlaps, get spending verdicts, ask Q&A, and simulate cancellation savings with Apple Intelligence."
        ),
        AboutFeatureItem(
            icon: "envelope.badge.shield.half.filled.fill",
            color: .indigo,
            title: "On-Device AI Email Scanner",
            subtitle: "Scan iCloud Mail, Gmail, custom IMAP, .eml files, or shared receipts read-only on-device with local PII redaction."
        ),
        AboutFeatureItem(
            icon: "chart.line.uptrend.xyaxis",
            color: .orange,
            title: "Price Increase Tracker",
            subtitle: "Check region-aware Google News RSS feeds and verify subscription price hikes strictly on-device."
        ),
        AboutFeatureItem(
            icon: "bell.badge.fill",
            color: .red,
            title: "Reminders, AI Summaries & Calendar Sync",
            subtitle: "Get advance and due-date reminders, weekly/monthly AI summaries, and opt-in Apple Calendar sync."
        ),
        AboutFeatureItem(
            icon: "rectangle.3.group.fill",
            color: .indigo,
            title: "Home & Lock Screen Widgets",
            subtitle: "Add customizable Small, Medium, Large, and Lock Screen widgets with adaptive, tinted, or photo backgrounds."
        ),
        AboutFeatureItem(
            icon: "siri",
            color: .pink,
            title: "Siri, Spotlight & Shortcuts",
            subtitle: "Check upcoming bills hands-free with native App Intents and Shortcuts."
        ),
        AboutFeatureItem(
            icon: "lock.shield.fill",
            color: .blue,
            title: "App Lock & Privacy First",
            subtitle: "Protect records with Face ID, Touch ID, or passcode, Apple Keychain storage, and zero developer servers."
        ),
        AboutFeatureItem(
            icon: "paintbrush.fill",
            color: .cyan,
            title: "Appearance & 12 App Icons",
            subtitle: "Customize Light/Dark themes, accent colors, MeshGradient backdrops, Liquid Glass surfaces, and 12 native app icons."
        ),
        AboutFeatureItem(
            icon: "icloud.fill",
            color: .teal,
            title: "Backup, Export & iCloud Sync",
            subtitle: "Sync via SwiftData + private CloudKit, back up and restore JSON safely, or export CSV."
        )
    ]

    var body: some View {
        Form {
            Section {
                aboutHeroCard
            }
            .nativeAdaptiveRowBackground()

            Section("Key Features") {
                ForEach(keyFeatures) { feature in
                    featureRow(
                        icon: feature.icon,
                        color: feature.color,
                        title: feature.title,
                        subtitle: feature.subtitle
                    )
                }
            }
            .nativeAdaptiveRowBackground()

            Section("App Info") {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Developer", value: "Jhay EL")
                LabeledContent("Platforms", value: "iOS, iPadOS, macOS")
                LabeledContent("Data Engine", value: "SwiftData + CloudKit")
            }
            .nativeAdaptiveRowBackground()

            Section("Support & Legal") {
                Button {
                    showingPrivacySheet = true
                } label: {
                    actionRow(
                        icon: "hand.raised.fill",
                        tint: .blue,
                        title: "Privacy Policy",
                        trailingSystemImage: "chevron.right"
                    )
                }
                .buttonStyle(.plain)

                Button {
                    openSupportEmail()
                } label: {
                    actionRow(
                        icon: "envelope.fill",
                        tint: .teal,
                        title: "Support",
                        subtitle: copiedSupportEmail ? "Email copied to clipboard" : AppLegalLinks.supportEmail,
                        trailingSystemImage: copiedSupportEmail ? "checkmark" : "arrow.up.right"
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        openSupportEmail()
                    } label: {
                        Label("Email Support", systemImage: "envelope")
                    }
                    Button {
                        copySupportEmail()
                    } label: {
                        Label("Copy Email Address", systemImage: "doc.on.doc")
                    }
                }

                Button {
                    openExternalURL(AppLegalLinks.issuesURL, name: "GitHub Issues")
                } label: {
                    actionRow(
                        icon: "exclamationmark.bubble.fill",
                        tint: .orange,
                        title: "Report an Issue",
                        subtitle: "GitHub Issues",
                        trailingSystemImage: "arrow.up.right"
                    )
                }
                .buttonStyle(.plain)

                Button {
                    openExternalURL(AppLegalLinks.repositoryURL, name: "GitHub")
                } label: {
                    actionRow(
                        icon: "chevron.left.forwardslash.chevron.right",
                        tint: .indigo,
                        title: "Source Code",
                        subtitle: "github.com/Jhay-EL/Payables-iOS",
                        trailingSystemImage: "arrow.up.right"
                    )
                }
                .buttonStyle(.plain)
            }
            .nativeAdaptiveRowBackground()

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
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedFormStyle()
        .navigationTitle("About Payables")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Mail App Unavailable", isPresented: $showingSupportFallbackAlert) {
            Button("Copy Email") {
                copySupportEmail()
            }
            Button("Open GitHub Issues") {
                openExternalURL(AppLegalLinks.issuesURL, name: "GitHub Issues")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No Mail app is configured on this device. You can copy \(AppLegalLinks.supportEmail) or open GitHub Issues for support.")
        }
        .alert("Unable to Open Link", isPresented: $showingLinkErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(linkErrorMessage ?? "Please try again later.")
        }
        .sheet(isPresented: $showingPrivacySheet) {
            privacyPolicySheet
                .macOSSheetFrame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 580)
        }
    }

    private var aboutHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image("AppIconPreviewDefault")
                .resizable()
                .scaledToFill()
                .frame(width: NativeMetrics.heroIconSize, height: NativeMetrics.heroIconSize)
                .clipShape(RoundedRectangle(cornerRadius: NativeMetrics.heroIconCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NativeMetrics.heroIconCornerRadius, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.10),
                            lineWidth: 0.8
                        )
                )
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.35 : 0.10),
                    radius: 5,
                    y: 2
                )
                .accessibilityLabel("Payables app icon")

            VStack(alignment: .leading, spacing: 4) {
                Text("Payables")
                    .font(.title2.bold())
                    .foregroundStyle(.primary)

                Text("A privacy-first companion built to give you complete clarity and control over every recurring bill, subscription, and upcoming payment.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var privacyPolicySheet: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Privacy Policy")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            privacyPolicyScrollContent

            Divider()

            HStack {
                Spacer()
                Button("Done") {
                    showingPrivacySheet = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        .alert("Unable to Open Link", isPresented: $showingPrivacySheetLinkError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(privacySheetLinkErrorMessage ?? "Please try again later.")
        }
        #else
        NavigationStack {
            privacyPolicyScrollContent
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
                .alert("Unable to Open Link", isPresented: $showingPrivacySheetLinkError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(privacySheetLinkErrorMessage ?? "Please try again later.")
                }
        }
        #endif
    }

    private var privacyPolicyScrollContent: some View {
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
                    body: "AI Savings Advisor, Q&A, weekly/monthly AI summaries, and AI Email Scanner run locally on-device using Apple Intelligence (FoundationModels) with a deterministic on-device fallback. Email contents, prompts, notes, and financial records are never sent to cloud AI or developer servers."
                )

                policyBlock(
                    title: "3. Direct Email Connections",
                    body: "When you connect an email account (iCloud Mail, Gmail, or Custom IMAP), Payables connects directly over TLS in strict read-only mode (EXAMINE + BODY.PEEK). Credentials stay exclusively in Apple Keychain on this device. HTML is stripped, OTPs/alerts are dropped, and card numbers, IBANs, and codes are redacted locally before analysis. The Share Extension works with no email login."
                )

                policyBlock(
                    title: "4. Public RSS, Currency Rates & Brandfetch",
                    body: "Payables fetches live currency exchange rates primarily from Frankfurter (api.frankfurter.dev, open-source lineofflight/frankfurter), with optional fallback to FreecurrencyAPI (api.freecurrencyapi.com) when configured. Only your 3-letter base currency code is sent. When you scan Price Increase Tracker, it queries public Google News RSS using only cleaned subscription names (skipping generic personal bills). If you look up custom merchant logos, the requested brand name or domain is sent to Brandfetch (api.brandfetch.io)."
                )

                policyBlock(
                    title: "5. Full Control & Erasure",
                    body: "You can export your data anytime as PDF, Excel, or JSON, disconnect email accounts, or permanently erase individual categories or all app data from About Payables → Erase Data."
                )

                policyBlock(
                    title: "6. Contact & Support",
                    body: "Questions about privacy or support? Reach us via the Support button in About Payables or email \(AppLegalLinks.supportEmail)."
                )

                Button {
                    openExternalURL(AppLegalLinks.privacyPolicyURL, name: "the Privacy Policy", insidePrivacySheet: true)
                } label: {
                    Label("View Privacy Policy Online", systemImage: "safari")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .nativeSecondaryButton()
                .padding(.top, 4)

                Button {
                    copySupportEmail()
                } label: {
                    Label(
                        copiedSupportEmail ? "Support Email Copied" : "Copy Support Email",
                        systemImage: copiedSupportEmail ? "checkmark" : "doc.on.doc"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .nativeSecondaryButton()
            }
            .padding()
        }
    }

    private func actionRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String? = nil,
        trailingSystemImage: String
    ) -> some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: icon, tint: tint)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)

                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            Image(systemName: trailingSystemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func openSupportEmail() {
        let url = AppLegalLinks.supportEmailURL(appVersion: appVersion)
        openURL(url) { accepted in
            if !accepted {
                showingSupportFallbackAlert = true
            }
        }
    }

    private func openExternalURL(_ url: URL, name: String, insidePrivacySheet: Bool = false) {
        openURL(url) { accepted in
            if !accepted {
                let message = "Could not open \(name) on this device."
                if insidePrivacySheet {
                    privacySheetLinkErrorMessage = message
                    showingPrivacySheetLinkError = true
                } else {
                    linkErrorMessage = message
                    showingLinkErrorAlert = true
                }
            }
        }
    }

    private func copySupportEmail() {
        #if canImport(UIKit)
        UIPasteboard.general.string = AppLegalLinks.supportEmail
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AppLegalLinks.supportEmail, forType: .string)
        #endif
        copiedSupportEmail = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copiedSupportEmail = false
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
            .nativeAdaptiveRowBackground()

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
            .nativeAdaptiveRowBackground()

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
            .nativeAdaptiveRowBackground()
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
                    for item in allPaymentMethods {
                        modelContext.delete(item)
                    }
                    resultMessage = "All payment methods have been removed."
                case .categories:
                    for item in allCategories {
                        modelContext.delete(item)
                    }
                    resultMessage = "All categories have been removed."
                case .emailScannerAccounts:
                    emailAccountStore.eraseAll()
                    SharedEmailHandoffStore.clearAll()
                    resultMessage = "All connected email scanner accounts and credentials have been removed."
                case .everything:
                    NotificationManager.shared.cancelAllNotifications()
                    for item in allPayables {
                        modelContext.delete(item)
                    }
                    for item in allPaymentMethods {
                        modelContext.delete(item)
                    }
                    for item in allCategories {
                        modelContext.delete(item)
                    }
                    emailAccountStore.eraseAll()
                    SharedEmailHandoffStore.clearAll()
                    PriceIncreaseTrackerService.shared.clearAllAlerts()
                    let iconFiles = Set(CustomIconsStore.shared.listIcons().map(\.fileName))
                    CustomIconsStore.shared.deleteIcons(fileNames: iconFiles)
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
