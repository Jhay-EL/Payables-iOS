//
//  EmailScanReviewView.swift
//  Payables
//
//  Executes the read-only fetch -> local PII redaction -> strictly on-device
//  Apple Intelligence (FoundationModels) extraction -> deduplication -> optional
//  Brandfetch logo enrichment pipeline, then lets the user review, edit, and
//  import detected subscriptions & price updates into SwiftData.
//

import SwiftUI
import SwiftData

enum EmailScanLaunchTarget: Hashable, Identifiable {
    case connectedAccounts
    case importedMessages([FilteredEmailMessage], label: String)

    var id: String {
        switch self {
        case .connectedAccounts:
            return "connected_accounts"
        case .importedMessages(let msgs, let label):
            return "imported_\(label)_\(msgs.count)"
        }
    }
}

struct EmailScanReviewView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    @Query(sort: \Payable.title) private var existingPayables: [Payable]
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1

    let launchTarget: EmailScanLaunchTarget

    @State private var accountStore = EmailAccountStore.shared
    @State private var scannerService = AppleIntelligenceEmailScannerService.shared

    @State private var scanNonce = 0
    @State private var progress: EmailScanProgress = .idle
    @State private var reviewItems: [ReviewedSubscriptionItem] = []
    @State private var editingIndex: Int?
    @State private var isImporting = false
    @State private var importSummaryMessage: String?
    @State private var selectionFeedbackTrigger = 0
    @State private var importSuccessTrigger = 0

    private var selectedCount: Int {
        reviewItems.filter(\.isSelected).count
    }

    private var newItemsIndices: [Int] {
        reviewItems.indices.filter { reviewItems[$0].status == .new }
    }

    private var priceChangedIndices: [Int] {
        reviewItems.indices.filter { reviewItems[$0].status == .priceChanged }
    }

    private var alreadyTrackedIndices: [Int] {
        reviewItems.indices.filter { reviewItems[$0].status == .alreadyTracked }
    }

    var body: some View {
        Group {
            switch progress {
            case .idle, .connecting, .fetching, .analyzing, .enriching:
                scanProgressView
            case .failed(let message):
                scanFailedView(message: message)
            case .completed(let summary):
                if reviewItems.isEmpty {
                    emptyResultsView(summary: summary)
                } else {
                    reviewResultsList(summary: summary)
                }
            }
        }
        .navigationTitle("Email Scan Results")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .sensoryFeedback(.selection, trigger: selectionFeedbackTrigger)
        .sensoryFeedback(.success, trigger: importSuccessTrigger)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if case .completed = progress {
                    Button {
                        scanNonce += 1
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                    }
                } else if case .failed = progress {
                    Button {
                        scanNonce += 1
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .task(id: scanNonce) {
            await runScanPipeline()
        }
        .sheet(isPresented: Binding(
            get: { editingIndex != nil },
            set: { if !$0 { editingIndex = nil } }
        )) {
            if let idx = editingIndex, reviewItems.indices.contains(idx) {
                EditDetectedPayableSheet(
                    draft: reviewItems[idx].detected,
                    categories: categories,
                    paymentMethods: paymentMethods
                ) { updated in
                    reviewItems[idx].detected = updated
                    editingIndex = nil
                }
                .macOSSheetFrame(minWidth: 500, idealWidth: 540, minHeight: 480, idealHeight: 560)
            }
        }
        .alert("Import Complete", isPresented: Binding(
            get: { importSummaryMessage != nil },
            set: { if !$0 { importSummaryMessage = nil } }
        )) {
            Button("Done") {
                importSummaryMessage = nil
                dismiss()
            }
        } message: {
            Text(importSummaryMessage ?? "")
        }
    }

    // MARK: - Progress View

    private var scanProgressView: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.purple.opacity(0.24), Color.indigo.opacity(0.08), .clear],
                            center: .center,
                            startRadius: 8,
                            endRadius: 60
                        )
                    )
                    .frame(width: 112, height: 112)

                Circle()
                    .fill(Color.purple.opacity(colorScheme == .dark ? 0.22 : 0.14))
                    .frame(width: 80, height: 80)

                Image(systemName: "apple.intelligence")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.pink, .purple, .indigo],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .symbolEffect(.pulse)
            }

            VStack(spacing: 6) {
                Text(progressHeadline)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(progressDetail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)

            if let fraction = progressFraction {
                ProgressView(value: fraction)
                    .tint(appearance.effectiveAccentColor)
                    .frame(maxWidth: 240)
            } else {
                ProgressView()
                    .tint(appearance.effectiveAccentColor)
            }

            Button(role: .cancel) {
                dismiss()
            } label: {
                Text("Cancel")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .padding(.top, 6)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
    }

    private var progressHeadline: String {
        switch progress {
        case .idle:
            return "Preparing On-Device Scan…"
        case .connecting(let label, let idx, let total):
            return "Connecting to \(label) (\(idx)/\(total))…"
        case .fetching(let label, _):
            return "Scanning \(label)…"
        case .analyzing(let idx, let total, _):
            return "Analyzing with Apple Intelligence (\(idx)/\(total))…"
        case .enriching(let done, let total):
            return "Fetching Brand Logos & Colors (\(done)/\(total))…"
        case .completed, .failed:
            return ""
        }
    }

    private var progressDetail: String {
        switch progress {
        case .idle:
            return "Verifying on-device Apple Intelligence availability"
        case .connecting:
            return "Opening mailbox in strict read-only mode"
        case .fetching(_, let count):
            return "Found \(count) billing email\(count == 1 ? "" : "s") so far"
        case .analyzing(_, _, let totalCandidates):
            return "Reviewing \(totalCandidates) locally redacted billing snippet\(totalCandidates == 1 ? "" : "s") on-device"
        case .enriching:
            return "Matching official merchant icons and colors"
        case .completed, .failed:
            return ""
        }
    }

    private var progressFraction: Double? {
        switch progress {
        case .analyzing(let idx, let total, _) where total > 0:
            return Double(idx) / Double(total)
        case .enriching(let done, let total) where total > 0:
            return Double(done) / Double(total)
        default:
            return nil
        }
    }

    // MARK: - Failed & Empty Views

    private func scanFailedView(message: String) -> some View {
        ContentUnavailableView {
            Label("Scan Failed", systemImage: "exclamationmark.triangle.fill")
        } description: {
            Text(message)
        } actions: {
            HStack(spacing: 12) {
                Button("Back") { dismiss() }
                    .buttonStyle(.bordered)
                Button("Retry") { scanNonce += 1 }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func emptyResultsView(summary: EmailScanSummary) -> some View {
        ContentUnavailableView {
            Label("No Subscriptions Found", systemImage: "tray")
        } description: {
            Text("Analyzed \(summary.emailsAnalyzed) billing email\(summary.emailsAnalyzed == 1 ? "" : "s") on-device with Apple Intelligence. Try widening your scan range to 12 months if older receipts were missed.")
        } actions: {
            Button("Back to Settings") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Review List

    private var importButtonTitle: String {
        if isImporting {
            return "Importing…"
        }
        guard selectedCount > 0 else {
            return "Select Subscriptions to Import"
        }
        let selectedItems = reviewItems.filter(\.isSelected)
        let newCount = selectedItems.filter { $0.status != .priceChanged }.count
        let updateCount = selectedItems.filter { $0.status == .priceChanged }.count
        if newCount > 0 && updateCount > 0 {
            return "Import & Update (\(selectedCount))"
        } else if updateCount > 0 {
            return "Update \(updateCount) Price\(updateCount == 1 ? "" : "s")"
        } else {
            return "Import \(newCount) Subscription\(newCount == 1 ? "" : "s")"
        }
    }

    private func reviewResultsList(summary: EmailScanSummary) -> some View {
        List {
            // 1. Apple Intelligence Summary & Metric Strip
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(
                            systemName: "apple.intelligence",
                            tint: .purple,
                            size: NativeMetrics.featureRowIconSize,
                            cornerRadius: NativeMetrics.featureRowIconCornerRadius,
                            symbolSize: NativeMetrics.featureRowIconSymbolSize
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("\(reviewItems.count) Subscription\(reviewItems.count == 1 ? "" : "s") Found")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("Analyzed \(summary.emailsAnalyzed) redacted email\(summary.emailsAnalyzed == 1 ? "" : "s") on-device")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Compact semantic status breakdown pills
                    HStack(spacing: 8) {
                        if !newItemsIndices.isEmpty {
                            statusMetricPill(
                                count: newItemsIndices.count,
                                label: "New",
                                tint: appearance.effectiveAccentColor
                            )
                        }
                        if !priceChangedIndices.isEmpty {
                            statusMetricPill(
                                count: priceChangedIndices.count,
                                label: priceChangedIndices.count == 1 ? "Price Update" : "Price Updates",
                                tint: .orange
                            )
                        }
                        if !alreadyTrackedIndices.isEmpty {
                            statusMetricPill(
                                count: alreadyTrackedIndices.count,
                                label: "Tracked",
                                tint: .secondary
                            )
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, 4)

                if !summary.warnings.isEmpty {
                    ForEach(summary.warnings, id: \.self) { warning in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                            Text(warning)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .nativeAdaptiveRowBackground()

            // 2. New Subscriptions
            if !newItemsIndices.isEmpty {
                Section {
                    ForEach(newItemsIndices, id: \.self) { idx in
                        reviewedItemRow(index: idx)
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("New Subscriptions (\(newItemsIndices.count))")
                        Spacer()
                        Button(allNewSelected ? "Deselect All" : "Select All") {
                            let targetState = !allNewSelected
                            for idx in newItemsIndices {
                                reviewItems[idx].isSelected = targetState
                            }
                            selectionFeedbackTrigger += 1
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .textCase(nil)
                    }
                } footer: {
                    Text("Tap the checkmark to include or exclude, or tap any subscription to review and edit details before importing.")
                }
                .nativeAdaptiveRowBackground()
            }

            // 3. Price Changes Detected
            if !priceChangedIndices.isEmpty {
                Section {
                    ForEach(priceChangedIndices, id: \.self) { idx in
                        reviewedItemRow(index: idx)
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Price Updates (\(priceChangedIndices.count))")
                        Spacer()
                        Button(allPriceChangedSelected ? "Deselect All" : "Select All") {
                            let targetState = !allPriceChangedSelected
                            for idx in priceChangedIndices {
                                reviewItems[idx].isSelected = targetState
                            }
                            selectionFeedbackTrigger += 1
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .textCase(nil)
                    }
                }
                .nativeAdaptiveRowBackground()
            }

            // 4. Already Tracked
            if !alreadyTrackedIndices.isEmpty {
                Section("Already Tracked (\(alreadyTrackedIndices.count))") {
                    ForEach(alreadyTrackedIndices, id: \.self) { idx in
                        reviewedItemRow(index: idx)
                    }
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedListStyle()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Button {
                    Task { await performImport() }
                } label: {
                    HStack(spacing: 8) {
                        if isImporting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else if selectedCount > 0 {
                            Image(systemName: "square.and.arrow.down.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        Text(importButtonTitle)
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(appearance.effectiveAccentColor)
                .disabled(selectedCount == 0 || isImporting)
                .shadow(
                    color: appearance.effectiveAccentColor.opacity(selectedCount > 0 ? (colorScheme == .dark ? 0.30 : 0.22) : 0),
                    radius: 12,
                    y: 4
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .background {
                LinearGradient(
                    colors: [
                        Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.0),
                        Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.92),
                        Color(nsColorOrUIColor: .systemGroupedBackground)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func statusMetricPill(count: Int, label: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text("\(count) \(label)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
        .clipShape(Capsule())
    }

    private var allNewSelected: Bool {
        !newItemsIndices.isEmpty && newItemsIndices.allSatisfy { reviewItems[$0].isSelected }
    }

    private var allPriceChangedSelected: Bool {
        !priceChangedIndices.isEmpty && priceChangedIndices.allSatisfy { reviewItems[$0].isSelected }
    }

    @ViewBuilder
    private func reviewedItemRow(index: Int) -> some View {
        let item = reviewItems[index]
        let detected = item.detected
        let isMutedTracked = item.status == .alreadyTracked && !item.isSelected

        let cleanedPlan = detected.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let showPlan = !cleanedPlan.isEmpty &&
            cleanedPlan.caseInsensitiveCompare(detected.title.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame

        let metadataParts: [String] = {
            var parts: [String] = [detected.isRecurring ? detected.billingCycle.displayName : "One-time"]
            if showPlan {
                parts.append(cleanedPlan)
            }
            if detected.receiptCount > 1 {
                parts.append("\(detected.receiptCount) receipts")
            }
            return parts
        }()

        HStack(alignment: .center, spacing: NativeMetrics.iconToLabelSpacing) {
            // Leading multi-select circle with generous Apple HIG touch target
            Button {
                reviewItems[index].isSelected.toggle()
                selectionFeedbackTrigger += 1
            } label: {
                Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(item.isSelected ? appearance.effectiveAccentColor : Color.secondary.opacity(0.55))
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isSelected ? "Deselect \(detected.title)" : "Select \(detected.title)")

            // Brand Logo Badge
            NativePayableIconBadge(
                iconName: detected.iconName,
                customIconFileName: detected.customIconFileName,
                tint: Color(hex: detected.brandColorHex),
                size: NativeMetrics.payableRowIconSize,
                cornerRadius: NativeMetrics.payableRowIconCornerRadius
            )
            .opacity(isMutedTracked ? 0.65 : 1.0)

            // Main Row Body — Tap anywhere to inspect & edit (no noisy Edit pill!)
            Button {
                editingIndex = index
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(detected.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(isMutedTracked ? .secondary : .primary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(detected.formattedAmount)
                                .appAmountFont(.body, weight: .semibold)
                                .foregroundStyle(isMutedTracked ? .secondary : .primary)
                                .layoutPriority(1)
                        }

                        Text(metadataParts.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if item.status == .priceChanged,
                           let oldAmount = item.matchedPayableAmount,
                           let oldCurrency = item.matchedPayableCurrency {
                            let oldFormatted = CurrencyConverter.format(amount: oldAmount, currencyCode: oldCurrency)
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.circle.fill")
                                    .font(.caption2)
                                Text("\(oldFormatted) → \(detected.formattedAmount)")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(colorScheme == .dark ? 0.18 : 0.12))
                            .clipShape(Capsule())
                            .padding(.top, 1)
                        } else if item.status == .alreadyTracked, let existingTitle = item.matchedPayableTitle {
                            Text("Already tracked as \(existingTitle)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        } else if !detected.sourceSubject.isEmpty {
                            Text(detected.sourceSubject)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .nativeSeparatorAlignedToText()
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                editingIndex = index
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.indigo)
        }
    }

    // MARK: - Pipeline Execution

    private func runScanPipeline() async {
        // Strict Apple Intelligence gate
        let aiStatus = scannerService.availabilityStatus
        guard aiStatus.isAvailable else {
            progress = .failed(aiStatus.detailedExplanation)
            return
        }

        let categoryNames = categories.map(\.name)
        let savedMethods = paymentMethods.map(\.name)
        let knownMethods = Array(Set(savedMethods + ["Apple Pay", "PayPal", "Credit Card", "Debit Card", "Bank Transfer"]))

        var allCandidates: [FilteredEmailMessage] = []
        var warnings: [String] = []
        var accountsScanned = 0
        var sourceDesc = ""

        do {
            switch launchTarget {
            case .importedMessages(let messages, let label):
                sourceDesc = label
                accountsScanned = 1
                allCandidates = EmailPreFilter.deduplicateCandidates(messages)

            case .connectedAccounts:
                let enabledAccounts = accountStore.enabledAccounts
                guard !enabledAccounts.isEmpty else {
                    progress = .failed("No enabled email accounts found. Connect and enable an account first.")
                    return
                }
                let windowMonths = accountStore.scanWindowMonths
                sourceDesc = "\(enabledAccounts.count) account(s)"

                for (idx, account) in enabledAccounts.enumerated() {
                    try Task.checkCancellation()
                    progress = .connecting(
                        accountLabel: account.displayLabel,
                        accountIndex: idx + 1,
                        totalAccounts: enabledAccounts.count
                    )

                    let label = account.displayLabel
                    let onProgress: @Sendable (Int) -> Void = { count in
                        Task { @MainActor in
                            progress = .fetching(accountLabel: label, matchedCount: count)
                        }
                    }

                    let fetchResult: EmailFetchResult
                    switch account.authMode {
                    case .googleOAuth:
                        fetchResult = await GmailOAuthScannerClient.shared.fetchBillingCandidates(
                            account: account,
                            windowMonths: windowMonths,
                            store: accountStore,
                            onMatchedProgress: onProgress
                        )
                    case .microsoftOAuth:
                        fetchResult = await OutlookOAuthScannerClient.shared.fetchBillingCandidates(
                            account: account,
                            windowMonths: windowMonths,
                            store: accountStore,
                            onMatchedProgress: onProgress
                        )
                    case .imapPassword:
                        let secrets = accountStore.loadSecrets(forAccountID: account.id)
                        fetchResult = await ImapEmailScannerClient.shared.fetchBillingCandidates(
                            account: account,
                            password: secrets.password,
                            windowMonths: windowMonths,
                            onMatchedProgress: onProgress
                        )
                    }

                    switch fetchResult {
                    case .success(let messages):
                        accountsScanned += 1
                        allCandidates.append(contentsOf: messages)
                    case .error(let errMsg):
                        warnings.append(errMsg)
                    }
                }

                if accountsScanned == 0, let firstWarning = warnings.first {
                    progress = .failed(firstWarning)
                    return
                }
            }

            if allCandidates.isEmpty {
                reviewItems = []
                progress = .completed(
                    EmailScanSummary(
                        accountsScanned: accountsScanned,
                        emailsMatched: 0,
                        emailsAnalyzed: 0,
                        items: [],
                        warnings: warnings,
                        sourceDescription: sourceDesc
                    )
                )
                return
            }

            // Strictly on-device Apple Intelligence extraction
            let detected = try await scannerService.extractSubscriptions(
                emails: allCandidates,
                existingCategoryNames: categoryNames,
                existingPaymentMethods: knownMethods,
                defaultCurrency: defaultCurrency
            ) { emailIndex, totalEmails in
                progress = .analyzing(
                    emailIndex: emailIndex,
                    totalEmails: totalEmails,
                    totalCandidates: allCandidates.count
                )
            }

            let classified = SubscriptionDeduplicator.consolidateAndClassify(
                detected: detected,
                existingPayables: existingPayables
            )

            // Brand logo & color enrichment (offline theSVG catalog first, Brandfetch fallback if configured)
            let enriched: [ReviewedSubscriptionItem]
            if !classified.isEmpty {
                progress = .enriching(completed: 0, total: classified.count)
                enriched = await scannerService.enrichWithBrandAssets(items: classified) { done, total in
                    progress = .enriching(completed: done, total: total)
                }
            } else {
                enriched = classified
            }

            reviewItems = enriched
            progress = .completed(
                EmailScanSummary(
                    accountsScanned: accountsScanned,
                    emailsMatched: allCandidates.count,
                    emailsAnalyzed: allCandidates.count,
                    items: enriched,
                    warnings: warnings,
                    sourceDescription: sourceDesc
                )
            )
        } catch is CancellationError {
            // Dismissed / cancelled cleanly
        } catch {
            progress = .failed(error.localizedDescription)
        }
    }

    // MARK: - SwiftData Import / Update

    private func performImport() async {
        isImporting = true
        defer { isImporting = false }

        let selected = reviewItems.filter(\.isSelected)
        var insertedCount = 0
        var updatedCount = 0

        for item in selected {
            let detected = item.detected
            let billingDate = detected.parsedBillingDate

            if item.status == .priceChanged,
               let matchedID = item.matchedPayableID,
               let existing = existingPayables.first(where: { $0.id == matchedID }) {
                let updatedHistory = Payable.applyPriceChange(
                    existingStartDate: existing.startDate,
                    existingAmount: existing.amount,
                    existingCurrencyCode: existing.currencyCode,
                    existingPriceHistory: existing.priceHistory,
                    newAmount: detected.amount,
                    newCurrencyCode: detected.currencyCode,
                    effectiveDate: billingDate
                )
                existing.priceHistory = updatedHistory
                existing.amount = detected.amount
                existing.currencyCode = detected.currencyCode
                existing.updatedAt = Date()
                if notificationsEnabled {
                    NotificationManager.shared.scheduleNotification(for: existing, daysBefore: reminderDaysBefore)
                }
                updatedCount += 1
            } else {
                let matchedCategory = categories.first {
                    $0.name.caseInsensitiveCompare(detected.suggestedCategory) == .orderedSame
                }
                let matchedMethod = paymentMethods.first {
                    $0.name.caseInsensitiveCompare(detected.suggestedPaymentMethod) == .orderedSame
                }

                let noteText: String
                if !detected.notes.isEmpty {
                    noteText = detected.notes
                } else if !detected.sourceSubject.isEmpty {
                    noteText = "Imported via AI Email Scanner (\(detected.sourceSubject))"
                } else {
                    noteText = "Imported via AI Email Scanner"
                }

                let websiteString: String
                if detected.website.isEmpty {
                    websiteString = ""
                } else if detected.website.lowercased().hasPrefix("http") {
                    websiteString = detected.website
                } else {
                    websiteString = "https://\(detected.website)"
                }

                let payable = Payable(
                    title: detected.title,
                    planDetails: detected.planDetails,
                    amount: detected.amount,
                    currencyCode: detected.currencyCode,
                    billingCycle: detected.billingCycle,
                    startDate: billingDate,
                    endDate: detected.parsedEndDate,
                    isRecurring: detected.isRecurring,
                    notes: noteText,
                    websiteURLString: websiteString,
                    iconName: detected.iconName,
                    customIconFileName: detected.customIconFileName,
                    brandColorsCSV: detected.brandColorsCSV,
                    hexColor: detected.brandColorHex,
                    category: matchedCategory,
                    paymentMethod: matchedMethod
                )
                payable.priceHistory = [
                    PayablePriceHistoryEntry(
                        effectiveDate: billingDate,
                        amount: detected.amount,
                        currencyCode: detected.currencyCode
                    )
                ]
                modelContext.insert(payable)
                if notificationsEnabled {
                    NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
                }
                insertedCount += 1
            }
        }

        try? modelContext.save()
        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        if insertedCount > 0 || updatedCount > 0 {
            importSuccessTrigger += 1
        }

        switch (insertedCount, updatedCount) {
        case (let ins, let upd) where ins > 0 && upd > 0:
            importSummaryMessage = "Imported \(ins) new payable\(ins == 1 ? "" : "s") and updated \(upd) price\(upd == 1 ? "" : "s")."
        case (let ins, 0) where ins > 0:
            importSummaryMessage = "Imported \(ins) payable\(ins == 1 ? "" : "s") into Payables."
        case (0, let upd) where upd > 0:
            importSummaryMessage = "Updated \(upd) payable price\(upd == 1 ? "" : "s") with price history."
        default:
            importSummaryMessage = "No changes were applied."
        }
    }
}

// MARK: - Edit Detected Draft Sheet

private struct EditDetectedPayableSheet: View {
    @Environment(\.dismiss) private var dismiss

    let categories: [Category]
    let paymentMethods: [PaymentMethod]
    let onSave: (DetectedSubscription) -> Void

    @State private var title: String
    @State private var planDetails: String
    @State private var amountText: String
    @State private var currencyCode: String
    @State private var isRecurring: Bool
    @State private var billingCycle: BillingCycle
    @State private var billingDate: Date
    @State private var hasEndDate: Bool
    @State private var endDate: Date
    @State private var selectedCategoryName: String
    @State private var selectedPaymentMethodName: String
    @State private var website: String
    @State private var notes: String
    @State private var selectedColorHex: String

    private let original: DetectedSubscription
    private let colorSwatches = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    init(
        draft: DetectedSubscription,
        categories: [Category],
        paymentMethods: [PaymentMethod],
        onSave: @escaping (DetectedSubscription) -> Void
    ) {
        self.original = draft
        self.categories = categories
        self.paymentMethods = paymentMethods
        self.onSave = onSave

        _title = State(initialValue: draft.title)
        _planDetails = State(initialValue: draft.planDetails)
        _amountText = State(initialValue: "\(draft.amount)")
        _currencyCode = State(initialValue: draft.currencyCode)
        _isRecurring = State(initialValue: draft.isRecurring)
        _billingCycle = State(initialValue: draft.billingCycle)
        _billingDate = State(initialValue: draft.parsedBillingDate)
        _hasEndDate = State(initialValue: draft.parsedEndDate != nil)
        _endDate = State(initialValue: draft.parsedEndDate ?? Calendar.current.date(byAdding: .year, value: 1, to: draft.parsedBillingDate) ?? Date())
        _selectedCategoryName = State(initialValue: draft.suggestedCategory)
        _selectedPaymentMethodName = State(initialValue: draft.suggestedPaymentMethod)
        _website = State(initialValue: draft.website)
        _notes = State(initialValue: draft.notes)
        _selectedColorHex = State(initialValue: draft.brandColorHex)
    }

    private var parsedAmount: Decimal? {
        AppleIntelligenceEmailScannerService.parsePositiveDecimal(amountText)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (parsedAmount ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Subscription Details") {
                    TextField("Title", text: $title)
                    TextField("Plan Details (optional)", text: $planDetails)

                    HStack {
                        TextField("Amount", text: $amountText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Picker("Currency", selection: $currencyCode) {
                            ForEach(CurrencyOption.supported) { opt in
                                Text(opt.code).tag(opt.code)
                            }
                            if !CurrencyOption.supported.contains(where: { $0.code == currencyCode }) {
                                Text(currencyCode).tag(currencyCode)
                            }
                        }
                        .labelsHidden()
                    }
                }

                Section("Billing Schedule") {
                    Toggle("Recurring Subscription", isOn: $isRecurring)

                    if isRecurring {
                        Picker("Billing Cycle", selection: $billingCycle) {
                            ForEach(BillingCycle.allCases) { cycle in
                                Text(cycle.displayName).tag(cycle)
                            }
                        }
                    }

                    DatePicker("Billing Date", selection: $billingDate, displayedComponents: .date)

                    if isRecurring {
                        Toggle("Has End Date", isOn: $hasEndDate)
                        if hasEndDate {
                            DatePicker("End Date", selection: $endDate, in: billingDate..., displayedComponents: .date)
                        }
                    }
                }

                Section("Organization") {
                    Picker("Category", selection: $selectedCategoryName) {
                        Text("None").tag("")
                        ForEach(categories) { cat in
                            Text(cat.name).tag(cat.name)
                        }
                    }

                    Picker("Payment Method", selection: $selectedPaymentMethodName) {
                        Text("None").tag("")
                        ForEach(paymentMethods) { method in
                            Text(method.displayTitle).tag(method.name)
                        }
                    }

                    TextField("Website (e.g. netflix.com)", text: $website)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        #endif

                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("Accent Color") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(colorSwatches, id: \.self) { hex in
                                Button {
                                    selectedColorHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 32, height: 32)
                                        .overlay {
                                            if selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame {
                                                Image(systemName: "checkmark")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .nativeGroupedFormStyle()
            .navigationTitle("Edit Detected Payable")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let amount = parsedAmount else { return }
                        var updated = original
                        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.planDetails = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.amount = amount
                        updated.currencyCode = currencyCode
                        updated.isRecurring = isRecurring
                        updated.billingCycle = billingCycle
                        updated.billingDateIso = DetectedSubscription.formatISODate(billingDate)
                        updated.endDateIso = (isRecurring && hasEndDate) ? DetectedSubscription.formatISODate(endDate) : nil
                        updated.suggestedCategory = selectedCategoryName
                        updated.suggestedPaymentMethod = selectedPaymentMethodName
                        updated.website = SubscriptionDeduplicator.normalizeDomain(website)
                        updated.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.brandColorHex = selectedColorHex
                        onSave(updated)
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
        }
    }
}
