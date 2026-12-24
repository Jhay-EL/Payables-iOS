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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appAppearance) private var appearance
    @Environment(\.dualPaneBrandBackdrop) private var dualPaneBrandBackdrop
    #if os(iOS)
    @Environment(\.hasVerticalSideBar) private var hasVerticalSideBar
    #endif

    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    @Bindable var payable: Payable
    var presentationStyle: PresentationStyle = .page
    var onDeleted: (() -> Void)? = nil

    @State private var showingEditSheet = false
    @State private var showingExportSheet = false
    @State private var showingDeleteAlert = false
    @State private var paymentTrigger = 0
    @State private var statusTrigger = 0
    @State private var scrollState = PayableDetailScrollState()
    @State private var localBackdropVisible = false

    private var trimmedPlanDetails: String {
        payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNotes: String {
        payable.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var activePriceEntry: PayablePriceHistoryEntry {
        payable.activePriceEntry()
    }

    private var nextScheduledPrice: PayablePriceHistoryEntry? {
        payable.nextScheduledPriceChange()
    }

    private var hasDifferentDefaultCurrency: Bool {
        activePriceEntry.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() !=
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
        let amountDouble = NSDecimalNumber(decimal: activePriceEntry.amount).doubleValue
        if let live = exchangeService.resolveConversion(
            amount: amountDouble,
            from: activePriceEntry.currencyCode,
            to: defaultCurrency
        ) {
            return CurrencyConverter.formatExchangeRate(
                payableCurrency: activePriceEntry.currencyCode,
                mainCurrency: defaultCurrency,
                displayRate: live.displayRate
            )
        }
        if let fallback = CurrencyConverter.convertIfAvailable(
            amount: 1.0,
            from: activePriceEntry.currencyCode,
            to: defaultCurrency,
            rateTable: exchangeService.rateTable
        ) {
            return CurrencyConverter.formatExchangeRate(
                payableCurrency: activePriceEntry.currencyCode,
                mainCurrency: defaultCurrency,
                displayRate: fallback
            )
        }
        return nil
    }

    private var brandAccent: Color {
        payable.color.adaptiveBrandAccent(for: colorScheme)
    }

    private var resolvedCompanionBrandHexes: [String] {
        let stored = payable.brandColorHexes
        if !stored.isEmpty {
            return stored
        }
        if let fileName = payable.customIconFileName, !fileName.isEmpty {
            return CustomIconsStore.shared.brandColors(for: fileName)
        }
        return []
    }

    private var brandBleedPalette: PayableBrandBleedPalette {
        PayableBrandBleedPalette(
            primaryColor: payable.color,
            companionHexes: resolvedCompanionBrandHexes,
            colorScheme: colorScheme
        )
    }

    private var paymentPlanSummary: PayablePaymentPlanSummary {
        PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable
        )
    }

    private var statusInfo: (text: String, icon: String, color: Color) {
        if payable.isFinished {
            return ("Finished", "flag.checkered.circle.fill", .indigo)
        } else if payable.isPaused {
            return ("Paused", "pause.circle.fill", .orange)
        } else if payable.isOverdue {
            return (payable.relativeDueDateString, "exclamationmark.circle.fill", .red)
        } else {
            return (payable.relativeDueDateString, "calendar", brandAccent)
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
        .task(id: "\(activePriceEntry.currencyCode)-\(defaultCurrency)") {
            if activePriceEntry.currencyCode.uppercased() != defaultCurrency.uppercased() {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            #if os(macOS)
            AddEditPayableSheet(payableToEdit: payable)
                .macOSSheetFrame(minWidth: 560, idealWidth: 600, minHeight: 580, idealHeight: 680)
            #else
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
            #endif
        }
        .sheet(isPresented: $showingExportSheet) {
            ExportPayableSheet(payable: payable)
                #if os(iOS)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                #endif
                .macOSSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 460, idealHeight: 500)
        }
        .alert("Delete Payable", isPresented: $showingDeleteAlert) {
            Button("Delete", role: .destructive) {
                dualPaneBrandBackdrop?.deactivate(payableID: payable.id)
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
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 20) {
                // Centered Hero Header
                heroHeader
                    .padding(.horizontal, 16)
                    .padding(.top, 4)

                // Quick Actions (Unclipped, edge-bleeding responsive Liquid Glass tiles)
                actionTilesRow
                    .padding(.horizontal, 12)

                // Billing & Schedule
                iOSDetailCard(title: "Billing & Schedule") {
                    iOSScheduleRows
                }
                .padding(.horizontal, 16)

                // Payment Plan / Payment History (Android-parity logic, Apple Card / Wallet UI)
                iOSDetailCard(title: paymentPlanSummary.sectionTitle) {
                    PayablePaymentPlanCard(
                        summary: paymentPlanSummary,
                        payableIsPaused: payable.isPaused,
                        payableIsFinished: payable.isFinished,
                        onUpdatePaymentStatus: handleUpdatePaymentStatus
                    )
                }
                .padding(.horizontal, 16)

                // Price History (when price changes have been recorded)
                if !payable.priceHistory.isEmpty {
                    iOSDetailCard(title: "Price History") {
                        iOSPriceHistoryRows
                    }
                    .padding(.horizontal, 16)
                }

                // Category & Payment
                iOSDetailCard(title: "Details") {
                    iOSCategorizationRows
                }
                .padding(.horizontal, 16)

                // Notes
                if !trimmedNotes.isEmpty {
                    iOSDetailCard(title: "Notes") {
                        Text(trimmedNotes)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                    }
                    .padding(.horizontal, 16)
                }

                // Website
                if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                    iOSDetailCard {
                        iOSWebsiteRow(url: url)
                    }
                    .padding(.horizontal, 16)
                }

                // Safe Bottom Actions: Export alongside Delete (Apple HIG)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        iOSExportBottomButton
                        iOSDeleteBottomButton
                    }

                    VStack(spacing: 12) {
                        iOSExportBottomButton
                        iOSDeleteBottomButton
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let raw = geometry.contentOffset.y + geometry.contentInsets.top
            let clamped = max(-90, min(raw, 240))
            return (clamped / 2).rounded() * 2
        } action: { _, newOffset in
            if scrollState.offset != newOffset {
                scrollState.offset = newOffset
            }
        }
        #if os(iOS)
        .containerBackground(.clear, for: .navigation)
        #endif
        .background {
            if dualPaneBrandBackdrop == nil {
                ZStack {
                    Color(nsColorOrUIColor: .systemGroupedBackground)
                        .ignoresSafeArea()

                    PayableBrandBackdropView(
                        primaryColor: payable.color,
                        companionHexes: resolvedCompanionBrandHexes,
                        scrollState: scrollState,
                        includesBaseCanvas: false
                    )
                    .scaleEffect(reduceMotion ? 1.0 : (localBackdropVisible ? 1.0 : 1.08), anchor: UnitPoint(x: 0.5, y: 0.24))
                    .opacity(localBackdropVisible ? 1.0 : 0.0)
                }
            }
        }
        .onAppear {
            syncDualPaneBrandBackdrop()
            if dualPaneBrandBackdrop == nil {
                withAnimation(.smooth(duration: 0.48, extraBounce: 0.0)) {
                    localBackdropVisible = true
                }
            }
        }
        .onChange(of: payable.id) { _, _ in
            syncDualPaneBrandBackdrop()
        }
        .onChange(of: payable.hexColor) { _, _ in
            syncDualPaneBrandBackdrop()
        }
        .onChange(of: resolvedCompanionBrandHexes) { _, _ in
            syncDualPaneBrandBackdrop()
        }
        .onDisappear {
            dualPaneBrandBackdrop?.deactivate(payableID: payable.id)
            if dualPaneBrandBackdrop == nil {
                withAnimation(.smooth(duration: 0.40, extraBounce: 0.0)) {
                    localBackdropVisible = false
                }
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                #if os(iOS)
                if hasVerticalSideBar {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .tint(brandAccent)
                    .accessibilityLabel("Edit Payable")
                } else {
                    Button("Edit") {
                        showingEditSheet = true
                    }
                    .tint(brandAccent)
                }
                #else
                Button("Edit") {
                    showingEditSheet = true
                }
                .tint(brandAccent)
                #endif
            }
            .preferVerticalBarAxis()
        }
    }

    private func syncDualPaneBrandBackdrop() {
        dualPaneBrandBackdrop?.activate(
            payableID: payable.id,
            primaryColorHex: payable.color.toHex(),
            companionHexes: resolvedCompanionBrandHexes,
            scrollState: scrollState
        )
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
        .background {
            PayableBrandBackdropView(
                primaryColor: payable.color,
                companionHexes: resolvedCompanionBrandHexes,
                scrollOffset: 0,
                includesBaseCanvas: false
            )
        }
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

                // Payment Plan / Payment History Card
                VStack(alignment: .leading, spacing: 12) {
                    Text(paymentPlanSummary.sectionTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    PayablePaymentPlanCard(
                        summary: paymentPlanSummary,
                        payableIsPaused: payable.isPaused,
                        payableIsFinished: payable.isFinished,
                        onUpdatePaymentStatus: handleUpdatePaymentStatus
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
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
                    Button {
                        showingExportSheet = true
                    } label: {
                        Label("Export Payable…", systemImage: "square.and.arrow.up")
                    }
                    .keyboardShortcut("e", modifiers: [.command, .shift])

                    Divider()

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

                VStack(alignment: .leading, spacing: 10) {
                    Text(paymentPlanSummary.sectionTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    PayablePaymentPlanCard(
                        summary: paymentPlanSummary,
                        payableIsPaused: payable.isPaused,
                        payableIsFinished: payable.isFinished,
                        compactLayout: true,
                        onUpdatePaymentStatus: handleUpdatePaymentStatus
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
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
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Button {
                            showingEditSheet = true
                        } label: {
                            Label("Edit", systemImage: "pencil")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("e", modifiers: .command)

                        Button {
                            showingExportSheet = true
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .nativeSecondaryButton()
                        .keyboardShortcut("e", modifiers: [.command, .shift])

                        Button(role: .destructive) {
                            showingDeleteAlert = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }

                    VStack(spacing: 8) {
                        Button {
                            showingEditSheet = true
                        } label: {
                            Label("Edit Payable", systemImage: "pencil")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("e", modifiers: .command)

                        HStack(spacing: 8) {
                            Button {
                                showingExportSheet = true
                            } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .nativeSecondaryButton()
                            .keyboardShortcut("e", modifiers: [.command, .shift])

                            Button(role: .destructive) {
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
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
                customIconData: payable.customIconData,
                tint: payable.color,
                size: 68,
                cornerRadius: 18,
                presentation: .hero
            )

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

                    Text(statusInfo.text)
                        .font(.footnote.weight(.semibold))

                    Text("·")
                        .font(.footnote.weight(.bold))

                    Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                        .font(.footnote.weight(.medium))
                }
                .foregroundStyle(statusInfo.color.contrastingForegroundColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(statusInfo.color, in: Capsule())
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 4) {
                Text(payable.formattedAmount)
                    .appAmountFont(size: 34, weight: .bold)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                if let scheduled = nextScheduledPrice {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.caption.weight(.semibold))
                        Text("From \(scheduled.effectiveDate.formatted(date: .abbreviated, time: .omitted)): \(scheduled.amount.formatted(.currency(code: scheduled.currencyCode)))")
                            .appAmountFont(.caption, weight: .semibold)
                    }
                    .foregroundStyle(brandAccent)
                }

                if payable.isRecurring {
                    Text("\(payable.monthlyEquivalentAmount.formatted(.currency(code: activePriceEntry.currencyCode))) / mo")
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
                    systemImage: payable.isPaused ? "play.circle.fill" : "pause.circle.fill",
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
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "flag.checkered.circle.fill",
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

            Button {
                showingExportSheet = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)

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

        if let scheduled = nextScheduledPrice {
            Divider()
            HStack {
                Text("From \(scheduled.effectiveDate.formatted(date: .long, time: .omitted))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(scheduled.amount.formatted(.currency(code: scheduled.currencyCode)))
                    .appAmountFont(.subheadline, weight: .semibold)
                    .foregroundStyle(brandAccent)
                    .lineLimit(1)
            }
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
                value: payable.monthlyEquivalentAmount.formatted(.currency(code: activePriceEntry.currencyCode)),
                monospaced: true
            )

            Divider()
            macOSKeyValueRow(
                "Yearly Estimate",
                value: (payable.monthlyEquivalentAmount * 12).formatted(.currency(code: activePriceEntry.currencyCode)),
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
                    NativeSymbolImage(name: method.iconName, size: 13, weight: .semibold)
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
        macOSKeyValueRow("Currency", value: activePriceEntry.currencyCode)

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
        let calendar = Calendar.current
        let todayDay = calendar.startOfDay(for: Date())
        let activeDay = calendar.startOfDay(for: activePriceEntry.effectiveDate)
        let sortedHistory = Payable.normalizePriceHistory(payable.priceHistory, calendar: calendar)
            .sorted { $0.effectiveDate > $1.effectiveDate }

        return macOSMetadataCard(title: "Price History") {
            ForEach(Array(sortedHistory.enumerated()), id: \.element.id) { index, entry in
                let entryDay = calendar.startOfDay(for: entry.effectiveDate)
                let isFuture = entryDay > todayDay
                let isCurrent = !isFuture && entryDay == activeDay && !payable.isPaused && !payable.isFinished

                HStack(spacing: 8) {
                    Text(entry.effectiveDate.formatted(date: .abbreviated, time: .omitted))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if isFuture {
                        Text("Scheduled")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(brandAccent.contrastingForegroundColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(brandAccent, in: Capsule())
                    } else if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.gray, in: Capsule())
                    }

                    Spacer()

                    Text(entry.amount.formatted(.currency(code: entry.currencyCode)))
                        .appAmountFont(.subheadline, weight: .semibold)
                        .foregroundStyle(isFuture ? brandAccent : .primary)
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
                customIconData: payable.customIconData,
                tint: payable.color,
                size: 68,
                cornerRadius: 18,
                presentation: .hero
            )
            .shadow(color: brandBleedPalette.heroShadow, radius: 22, y: 10)
            .animation(.easeInOut(duration: 0.35), value: payable.hexColor)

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

            VStack(spacing: 4) {
                Text(payable.formattedAmount)
                    .appAmountFont(size: 38, weight: .bold)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                if let scheduled = nextScheduledPrice {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.caption.weight(.semibold))
                        Text("From \(scheduled.effectiveDate.formatted(date: .abbreviated, time: .omitted)): \(scheduled.amount.formatted(.currency(code: scheduled.currencyCode)))")
                            .appAmountFont(.caption, weight: .semibold)
                    }
                    .foregroundStyle(brandAccent)
                }
            }
            .padding(.top, 2)

            HStack(spacing: 6) {
                Image(systemName: statusInfo.icon)
                    .font(.caption.weight(.semibold))

                Text(statusInfo.text)
                    .font(.footnote.weight(.semibold))

                Text("·")
                    .font(.footnote.weight(.bold))

                Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                    .font(.footnote.weight(.medium))
            }
            .foregroundStyle(statusInfo.color.contrastingForegroundColor)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(statusInfo.color, in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Quick Action Tiles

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
                    systemImage: payable.isPaused ? "play.circle.fill" : "pause.circle.fill",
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
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "flag.checkered.circle.fill",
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
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(DetailActionGlassModifier(brandTint: brandAccent))
    }

    // MARK: - iOS Grouped Detail Cards

    private var iOSRowVerticalPadding: CGFloat {
        appearance.listDensity == .compact ? 11 : 14
    }

    private func iOSDetailCard<Content: View>(
        title: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
            }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(DetailGroupedCardSurfaceModifier(brandAccent: brandAccent))
        }
    }

    private var iOSInsetDivider: some View {
        Divider()
            .padding(.leading, 18)
    }

    private func iOSKeyValueRow(
        _ label: String,
        value: String,
        valueColor: Color = .secondary,
        isAmount: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.body)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if isAmount {
                Text(value)
                    .appAmountFont(.body, weight: .regular)
                    .foregroundStyle(valueColor)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            } else {
                Text(value)
                    .font(.body)
                    .foregroundStyle(valueColor)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, iOSRowVerticalPadding)
    }

    // MARK: - Schedule Rows

    @ViewBuilder
    private var iOSScheduleRows: some View {
        if payable.isFinished, let finishedAt = payable.finishedAt {
            iOSKeyValueRow("Finished On", value: finishedAt.formatted(date: .long, time: .omitted))
        } else if payable.isPaused, let pausedAt = payable.pausedAt {
            iOSKeyValueRow("Paused On", value: pausedAt.formatted(date: .long, time: .omitted))
        } else {
            iOSKeyValueRow(
                payable.isRecurring ? "Next Due Date" : "Due Date",
                value: payable.nextDueDate.formatted(date: .long, time: .omitted)
            )
        }

        if let scheduled = nextScheduledPrice {
            iOSInsetDivider
            iOSKeyValueRow(
                "From \(scheduled.effectiveDate.formatted(date: .long, time: .omitted))",
                value: scheduled.amount.formatted(.currency(code: scheduled.currencyCode)),
                valueColor: brandAccent,
                isAmount: true
            )
        }

        iOSInsetDivider
        iOSKeyValueRow(
            "Billing Cycle",
            value: payable.isRecurring ? payable.billingCycle.displayName : "One-time"
        )

        iOSInsetDivider
        iOSKeyValueRow("Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))

        if let endDate = payable.endDate {
            iOSInsetDivider
            iOSKeyValueRow("End Date", value: endDate.formatted(date: .long, time: .omitted))
        }

        if hasDifferentDefaultCurrency {
            iOSInsetDivider
            iOSKeyValueRow(
                "In \(defaultCurrency.uppercased())",
                value: convertedDetailAmountText ?? "Rate unavailable",
                valueColor: convertedDetailAmountText != nil ? .primary : .secondary,
                isAmount: true
            )

            if let exchangeRateLabelText {
                iOSInsetDivider
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Exchange Rate")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(exchangeRateLabelText)
                        .appAmountFont(.footnote, weight: .regular)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, iOSRowVerticalPadding)
            }
        }

        if payable.isRecurring {
            iOSInsetDivider
            iOSKeyValueRow(
                "Monthly Equivalent",
                value: payable.monthlyEquivalentAmount.formatted(.currency(code: activePriceEntry.currencyCode)),
                isAmount: true
            )

            iOSInsetDivider
            iOSKeyValueRow(
                "Yearly Estimate",
                value: (payable.monthlyEquivalentAmount * 12).formatted(.currency(code: activePriceEntry.currencyCode)),
                isAmount: true
            )
        }
    }

    // MARK: - iOS Price History Rows

    @ViewBuilder
    private var iOSPriceHistoryRows: some View {
        let calendar = Calendar.current
        let todayDay = calendar.startOfDay(for: Date())
        let activeDay = calendar.startOfDay(for: activePriceEntry.effectiveDate)
        let sortedHistory = Payable.normalizePriceHistory(payable.priceHistory, calendar: calendar)
            .sorted { $0.effectiveDate > $1.effectiveDate }

        ForEach(Array(sortedHistory.enumerated()), id: \.element.id) { index, entry in
            let entryDay = calendar.startOfDay(for: entry.effectiveDate)
            let isFuture = entryDay > todayDay
            let isCurrent = !isFuture && entryDay == activeDay && !payable.isPaused && !payable.isFinished

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.effectiveDate.formatted(date: .long, time: .omitted))
                        .font(.body)
                        .foregroundStyle(.primary)

                    if isFuture {
                        Text("Scheduled price change")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(brandAccent)
                    } else if isCurrent {
                        Text("Current price")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Text(entry.amount.formatted(.currency(code: entry.currencyCode)))
                    .appAmountFont(.body, weight: .semibold)
                    .foregroundStyle(isFuture ? brandAccent : .primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, iOSRowVerticalPadding)

            if index < sortedHistory.count - 1 {
                iOSInsetDivider
            }
        }
    }

    // MARK: - Categorization Rows

    @ViewBuilder
    private var iOSCategorizationRows: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Category")
                .font(.body)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if let category = payable.category {
                Text(category.name)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("None")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, iOSRowVerticalPadding)

        iOSInsetDivider

        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Payment Method")
                .font(.body)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if let method = payable.paymentMethod {
                Text(method.displayTitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("None")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, iOSRowVerticalPadding)
    }

    // MARK: - Website Row

    private func iOSWebsiteRow(url: URL) -> some View {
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

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .contentShape(RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous))
        }
    }

    // MARK: - Bottom Action Buttons (iOS)

    private var iOSExportBottomButton: some View {
        iOSDetailCard {
            Button {
                showingExportSheet = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.body.weight(.medium))
                    .foregroundStyle(brandAccent)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 15)
                    .padding(.horizontal, 12)
                    .contentShape(RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Export this payable as PDF, Excel, or JSON")
        }
    }

    private var iOSDeleteBottomButton: some View {
        iOSDetailCard {
            Button(role: .destructive) {
                showingDeleteAlert = true
            } label: {
                Label("Delete", systemImage: "trash")
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 15)
                    .padding(.horizontal, 12)
                    .contentShape(RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous))
            }
            .tint(.red)
        }
    }

    // MARK: - Helpers

    private func handleUpdatePaymentStatus(
        for item: PayablePaymentScheduleItem,
        overrideStatus: PayablePaymentStatusOverride?
    ) {
        withAnimation(.smooth(duration: 0.30)) {
            payable.setPaymentStatus(overrideStatus, for: item.date)
            statusTrigger += 1
            try? modelContext.save()
        }
    }

    private func updateNotification() {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
}

private struct DetailActionGlassModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let brandTint: Color

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .nativeSurfaceCard(cornerRadius: 20, interactive: true)
        } else {
            #if os(visionOS)
            content
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(brandTint.opacity(0.12))
                )
                .glassBackgroundEffect(in: .rect(cornerRadius: 20))
            #else
            let glass: Glass = .regular
                .tint(brandTint.opacity(colorScheme == .dark ? 0.12 : 0.08))
                .interactive()
            content
                .glassEffect(glass, in: .rect(cornerRadius: 20))
            #endif
        }
    }
}

private struct DetailGroupedCardSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    let brandAccent: Color

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous)

        if reduceTransparency || appearance.surfaceStyle == .standard {
            content
                .background(shape.fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground)))
                .clipShape(shape)
        } else if appearance.surfaceStyle == .translucentGlass {
            content
                .background(shape.fill(.regularMaterial))
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.12 : 0.50),
                        lineWidth: 0.7
                    )
                )
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(brandAccent.opacity(colorScheme == .dark ? 0.07 : 0.045))
                        shape.fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.white.opacity(0.48))
                    }
                }
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.12 : 0.52),
                        lineWidth: 0.7
                    )
                )
        }
    }
}
