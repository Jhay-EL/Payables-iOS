//
//  PayableDetailView.swift
//  Payables
//
//  Apple-native iOS 26 detail screen with centered Liquid Glass hero,
//  tactile quick-action tiles, clean grouped metadata, and safe bottom delete.
//

import SwiftUI
import SwiftData

struct PayableDetailView: View {
    enum PresentationStyle {
        case page
        case inspector
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    @Bindable var payable: Payable
    var presentationStyle: PresentationStyle = .page
    var onDeleted: (() -> Void)? = nil

    @State private var showingEditSheet = false
    @State private var showingDeleteAlert = false
    @State private var paymentTrigger = 0
    @State private var statusTrigger = 0

    private var trimmedPlanDetails: String {
        payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNotes: String {
        payable.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasDifferentDefaultCurrency: Bool {
        payable.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() !=
            defaultCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private var convertedDetailAmountText: String? {
        guard hasDifferentDefaultCurrency,
              let converted = payable.convertedAmountIfAvailable(
                  targetCurrency: defaultCurrency,
                  rateTable: exchangeService.rateTable
              ) else {
            return nil
        }
        return converted.formatted(.currency(code: defaultCurrency))
    }

    private var exchangeRateLabelText: String? {
        guard hasDifferentDefaultCurrency else { return nil }
        let amountDouble = NSDecimalNumber(decimal: payable.amount).doubleValue
        if let live = exchangeService.resolveConversion(
            amount: amountDouble,
            from: payable.currencyCode,
            to: defaultCurrency
        ) {
            return CurrencyConverter.formatExchangeRate(
                payableCurrency: payable.currencyCode,
                mainCurrency: defaultCurrency,
                displayRate: live.displayRate
            )
        }
        if let fallback = CurrencyConverter.convertIfAvailable(
            amount: 1.0,
            from: payable.currencyCode,
            to: defaultCurrency,
            rateTable: exchangeService.rateTable
        ) {
            return CurrencyConverter.formatExchangeRate(
                payableCurrency: payable.currencyCode,
                mainCurrency: defaultCurrency,
                displayRate: fallback
            )
        }
        return nil
    }

    private var statusInfo: (text: String, icon: String, color: Color) {
        if payable.isFinished {
            return ("Finished", "checkmark.seal.fill", .indigo)
        } else if payable.isPaused {
            return ("Paused", "pause.circle.fill", .orange)
        } else if payable.isOverdue {
            return (payable.relativeDueDateString, "exclamationmark.circle.fill", .red)
        } else {
            return (payable.relativeDueDateString, "calendar", .blue)
        }
    }

    var body: some View {
        Group {
            #if os(macOS)
            macOSDetailContent
            #else
            iOSDetailListContent
            #endif
        }
        .sensoryFeedback(.success, trigger: paymentTrigger)
        .sensoryFeedback(.selection, trigger: statusTrigger)
        .task(id: "\(payable.currencyCode)-\(defaultCurrency)") {
            if payable.currencyCode.uppercased() != defaultCurrency.uppercased() {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 590, minHeight: 600, idealHeight: 690)
        }
        .alert("Delete Payable", isPresented: $showingDeleteAlert) {
            Button("Delete", role: .destructive) {
                NotificationManager.shared.cancelNotification(for: payable)
                modelContext.delete(payable)
                try? modelContext.save()
                if let onDeleted {
                    onDeleted()
                } else {
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete '\(payable.title)'? This cannot be undone.")
        }
    }

    private var iOSDetailListContent: some View {
        List {
            // Centered Hero Header
            Section {
                heroHeader
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            // Quick Actions (Apple Contacts / Wallet Liquid Glass Tiles)
            Section {
                actionTiles
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            // Billing & Schedule
            scheduleSection
                .nativeAdaptiveRowBackground()

            // Category & Payment
            categorizationSection
                .nativeAdaptiveRowBackground()

            // Notes
            if !trimmedNotes.isEmpty {
                notesSection
                    .nativeAdaptiveRowBackground()
            }

            // Website
            if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                websiteSection(url: url)
                    .nativeAdaptiveRowBackground()
            }

            // Safe Bottom Destructive Action (Apple HIG)
            Section {
                Button(role: .destructive) {
                    showingDeleteAlert = true
                } label: {
                    Text("Delete Payable")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
        #if os(iOS)
        .listSectionSpacing(18)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEditSheet = true
                }
            }
        }
    }

    #if os(macOS)
    private var macOSDetailContent: some View {
        Group {
            if presentationStyle == .inspector {
                macOSInspectorLayout
            } else {
                macOSPageLayout
            }
        }
        .background(AppCanvasBackdropView())
    }

    private var macOSPageLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Horizontal Desktop Hero Card (zero stray separators)
                macOSHeroCard

                // Compact Non-Stretched Action Bar
                macOSActionBar

                // Two-Column Metadata Grid
                HStack(alignment: .top, spacing: 18) {
                    macOSMetadataCard(title: "Billing & Schedule") {
                        macOSScheduleRows
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    macOSMetadataCard(title: "Details") {
                        macOSCategorizationRows
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }

                // Notes Card
                if !trimmedNotes.isEmpty {
                    macOSMetadataCard(title: "Notes") {
                        Text(trimmedNotes)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                // Price History Card (if recorded)
                if !payable.priceHistory.isEmpty {
                    macOSPriceHistoryCard
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            .macOSReadableWidth(860)
        }
        .navigationTitle(payable.title)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Menu {
                    Button(role: .destructive) {
                        showingDeleteAlert = true
                    } label: {
                        Label("Delete Payable…", systemImage: "trash")
                    }
                } label: {
                    Label("More Actions", systemImage: "ellipsis.circle")
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEditSheet = true
                }
                .keyboardShortcut("e", modifiers: .command)
            }
        }
    }

    private var macOSInspectorLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Compact Centered Hero
                heroHeader
                    .padding(14)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)

                // Tight Action Tiles Strip
                actionTilesRow

                // Stacked Metadata Cards
                macOSMetadataCard(title: "Billing & Schedule") {
                    macOSScheduleRows
                }

                macOSMetadataCard(title: "Details") {
                    macOSCategorizationRows
                }

                if !trimmedNotes.isEmpty {
                    macOSMetadataCard(title: "Notes") {
                        Text(trimmedNotes)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !payable.priceHistory.isEmpty {
                    macOSPriceHistoryCard
                }

                // Compact Inspector Footer Actions
                HStack(spacing: 10) {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("e", modifiers: .command)

                    Button(role: .destructive) {
                        showingDeleteAlert = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
    }

    private var macOSHeroCard: some View {
        HStack(alignment: .center, spacing: 20) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                tint: payable.color,
                size: 72,
                cornerRadius: 18
            )
            .shadow(color: payable.color.opacity(0.24), radius: 12, y: 5)

            VStack(alignment: .leading, spacing: 6) {
                Text(payable.title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(.primary)

                if !trimmedPlanDetails.isEmpty {
                    Text(trimmedPlanDetails)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: statusInfo.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusInfo.color)

                    Text(statusInfo.text)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(statusInfo.color)

                    Text("·")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.tertiary)

                    Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(statusInfo.color.opacity(0.12))
                .clipShape(Capsule())
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 4) {
                Text(payable.formattedAmount)
                    .appAmountFont(size: 34, weight: .bold)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                if payable.isRecurring {
                    Text("\(payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode))) / mo")
                        .appAmountFont(.subheadline, weight: .medium)
                        .foregroundStyle(.secondary)
                } else {
                    Text("One-time payment")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(22)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
    }

    private var macOSActionBar: some View {
        HStack(spacing: 12) {
            if payable.isActive {
                macOSCompactActionButton(
                    title: "Mark Paid",
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.markAsPaid()
                        paymentTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            if !payable.isFinished {
                macOSCompactActionButton(
                    title: payable.isPaused ? "Resume" : "Pause",
                    systemImage: payable.isPaused ? "play.fill" : "pause.fill",
                    tint: .orange
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.togglePause()
                        statusTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            macOSCompactActionButton(
                title: payable.isFinished ? "Reactivate" : "Finish",
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill",
                tint: payable.isFinished ? .blue : .indigo
            ) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    payable.toggleFinished()
                    statusTrigger += 1
                    updateNotification()
                    try? modelContext.save()
                }
            }

            Spacer(minLength: 8)

            if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                Link(destination: url) {
                    Label("Open Website", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func macOSCompactActionButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .nativeSurfaceCard(cornerRadius: 12, interactive: true)
        .desktopHoverCard(cornerRadius: 12)
    }

    private func macOSMetadataCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)

            VStack(spacing: 10) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        }
    }

    @ViewBuilder
    private var macOSScheduleRows: some View {
        if payable.isFinished, let finishedAt = payable.finishedAt {
            macOSKeyValueRow("Finished On", value: finishedAt.formatted(date: .long, time: .omitted))
        } else if payable.isPaused, let pausedAt = payable.pausedAt {
            macOSKeyValueRow("Paused On", value: pausedAt.formatted(date: .long, time: .omitted))
        } else {
            macOSKeyValueRow(
                payable.isRecurring ? "Next Due Date" : "Due Date",
                value: payable.nextDueDate.formatted(date: .long, time: .omitted)
            )
        }

        Divider()
        macOSKeyValueRow(
            "Billing Cycle",
            value: payable.isRecurring ? payable.billingCycle.displayName : "One-time"
        )

        Divider()
        macOSKeyValueRow("Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))

        if let endDate = payable.endDate {
            Divider()
            macOSKeyValueRow("End Date", value: endDate.formatted(date: .long, time: .omitted))
        }

        if hasDifferentDefaultCurrency {
            Divider()
            macOSKeyValueRow(
                "In \(defaultCurrency.uppercased())",
                value: convertedDetailAmountText ?? "Rate unavailable",
                monospaced: convertedDetailAmountText != nil
            )
            if let exchangeRateLabelText {
                Divider()
                macOSKeyValueRow("Exchange Rate", value: exchangeRateLabelText, monospaced: true)
            }
        }

        if payable.isRecurring {
            Divider()
            macOSKeyValueRow(
                "Monthly Equivalent",
                value: payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)),
                monospaced: true
            )

            Divider()
            macOSKeyValueRow(
                "Yearly Estimate",
                value: (payable.monthlyEquivalentAmount * 12).formatted(.currency(code: payable.currencyCode)),
                monospaced: true
            )
        }
    }

    @ViewBuilder
    private var macOSCategorizationRows: some View {
        HStack {
            Text("Category")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if let category = payable.category {
                HStack(spacing: 6) {
                    Image(systemName: category.iconName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(category.color)
                    Text(category.name)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            } else {
                Text("None")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }

        Divider()

        HStack {
            Text("Payment Method")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if let method = payable.paymentMethod {
                HStack(spacing: 6) {
                    Image(systemName: method.iconName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(method.color)
                    Text(method.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            } else {
                Text("None")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }

        Divider()
        macOSKeyValueRow("Currency", value: payable.currencyCode)

        if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
            Divider()
            HStack {
                Text("Website")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text(url.host ?? payable.websiteURLString)
                            .lineLimit(1)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private func macOSKeyValueRow(_ label: String, value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if monospaced {
                Text(value)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            } else {
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
    }

    private var macOSPriceHistoryCard: some View {
        let sortedHistory = payable.priceHistory.sorted { $0.effectiveDate > $1.effectiveDate }

        return macOSMetadataCard(title: "Price History") {
            ForEach(Array(sortedHistory.enumerated()), id: \.element.id) { index, entry in
                HStack {
                    Text(entry.effectiveDate.formatted(date: .abbreviated, time: .omitted))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(entry.amount.formatted(.currency(code: entry.currencyCode)))
                        .appAmountFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                }
                if index < sortedHistory.count - 1 {
                    Divider()
                }
            }
        }
    }
    #endif

    // MARK: - Centered Hero Header

    private var heroHeader: some View {
        VStack(spacing: 12) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                tint: payable.color,
                size: 72,
                cornerRadius: 18
            )
            .shadow(color: payable.color.opacity(0.25), radius: 14, y: 6)

            VStack(spacing: 3) {
                Text(payable.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                if !trimmedPlanDetails.isEmpty {
                    Text(trimmedPlanDetails)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            Text(payable.formattedAmount)
                .appAmountFont(size: 38, weight: .bold)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .padding(.top, 2)

            HStack(spacing: 6) {
                Image(systemName: statusInfo.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusInfo.color)

                Text(statusInfo.text)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(statusInfo.color)

                Text("·")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.tertiary)

                Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(statusInfo.color.opacity(0.12))
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Quick Action Tiles

    private var actionTiles: some View {
        #if os(visionOS)
        actionTilesRow
        #else
        GlassEffectContainer(spacing: 10) {
            actionTilesRow
        }
        #endif
    }

    private var actionTilesRow: some View {
        HStack(spacing: 10) {
            if payable.isActive {
                quickActionTile(
                    title: "Mark Paid",
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.markAsPaid()
                        paymentTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            if !payable.isFinished {
                quickActionTile(
                    title: payable.isPaused ? "Resume" : "Pause",
                    systemImage: payable.isPaused ? "play.fill" : "pause.fill",
                    tint: .orange
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.togglePause()
                        statusTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            quickActionTile(
                title: payable.isFinished ? "Reactivate" : "Finish",
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill",
                tint: payable.isFinished ? .blue : .indigo
            ) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    payable.toggleFinished()
                    statusTrigger += 1
                    updateNotification()
                    try? modelContext.save()
                }
            }
        }
    }

    private func quickActionTile(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(DetailActionGlassModifier())
    }

    // MARK: - Schedule Section

    private var scheduleSection: some View {
        Section("Billing & Schedule") {
            if payable.isFinished, let finishedAt = payable.finishedAt {
                LabeledContent("Finished On", value: finishedAt.formatted(date: .long, time: .omitted))
            } else if payable.isPaused, let pausedAt = payable.pausedAt {
                LabeledContent("Paused On", value: pausedAt.formatted(date: .long, time: .omitted))
            } else {
                LabeledContent(
                    payable.isRecurring ? "Next Due Date" : "Due Date",
                    value: payable.nextDueDate.formatted(date: .long, time: .omitted)
                )
            }

            LabeledContent(
                "Billing Cycle",
                value: payable.isRecurring ? payable.billingCycle.displayName : "One-time"
            )

            LabeledContent("Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))

            if let endDate = payable.endDate {
                LabeledContent("End Date", value: endDate.formatted(date: .long, time: .omitted))
            }

            if hasDifferentDefaultCurrency {
                LabeledContent("In \(defaultCurrency.uppercased())") {
                    Text(convertedDetailAmountText ?? "Rate unavailable")
                        .appAmountFont(.body, weight: .regular)
                        .foregroundStyle(convertedDetailAmountText != nil ? .primary : .secondary)
                }

                if let exchangeRateLabelText {
                    LabeledContent("Exchange Rate") {
                        Text(exchangeRateLabelText)
                            .appAmountFont(.footnote, weight: .regular)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if payable.isRecurring {
                LabeledContent("Monthly Equivalent") {
                    Text(payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)))
                        .appAmountFont(.body, weight: .regular)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Yearly Estimate") {
                    Text((payable.monthlyEquivalentAmount * 12).formatted(.currency(code: payable.currencyCode)))
                        .appAmountFont(.body, weight: .regular)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Categorization Section

    private var categorizationSection: some View {
        Section("Details") {
            LabeledContent("Category") {
                if let category = payable.category {
                    HStack(spacing: 6) {
                        Image(systemName: category.iconName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(category.color)
                        Text(category.name)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("None")
                        .foregroundStyle(.tertiary)
                }
            }

            LabeledContent("Payment Method") {
                if let method = payable.paymentMethod {
                    HStack(spacing: 6) {
                        Image(systemName: method.iconName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(method.color)
                        Text(method.displayTitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("None")
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Notes & Website Sections

    private var notesSection: some View {
        Section("Notes") {
            Text(trimmedNotes)
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
        }
    }

    private func websiteSection(url: URL) -> some View {
        Section {
            Link(destination: url) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "safari", tint: .blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Visit Service Website")
                            .font(.body)
                            .foregroundStyle(.primary)
                        if let host = url.host {
                            Text(host)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func updateNotification() {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
}

private struct DetailActionGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .nativeSurfaceCard(cornerRadius: 16, interactive: true)
    }
}
