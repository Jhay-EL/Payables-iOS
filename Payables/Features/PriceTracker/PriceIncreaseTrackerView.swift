//
//  PriceIncreaseTrackerView.swift
//  Payables
//
//  Monitors active recurring subscriptions for price increase news via Google News RSS
//  and verifies alerts on-device with Apple Intelligence or local heuristics.
//

import SwiftUI
import SwiftData

struct PriceIncreaseTrackerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance
    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]

    var embedInNavigationStack: Bool = true
    var onAddPayable: (() -> Void)? = nil
    var onAddCategory: (() -> Void)? = nil

    @State private var trackerService = PriceIncreaseTrackerService.shared
    @State private var lastScanSummary: String?
    @State private var alertToApplyPrice: PriceIncreaseAlert?
    #if os(macOS)
    @State private var macCommands = MacAppCommandCoordinator.shared
    #endif

    private var activeRecurringPayables: [Payable] {
        allPayables.filter { $0.isActive && $0.isRecurring }
    }

    private var payablesById: [String: Payable] {
        var map: [String: Payable] = [:]
        map.reserveCapacity(allPayables.count)
        for payable in allPayables {
            map[payable.id.uuidString] = payable
        }
        return map
    }

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    trackerContent
                }
            } else {
                trackerContent
            }
        }
        .onAppear {
            trackerService.markAllRead()
        }
        #if os(macOS)
        .onChange(of: macCommands.refreshTrigger) { _, _ in
            Task { await runScan() }
        }
        #endif
        .alert(
            "Update Subscription Price?",
            isPresented: Binding(
                get: { alertToApplyPrice != nil },
                set: { if !$0 { alertToApplyPrice = nil } }
            ),
            presenting: alertToApplyPrice
        ) { alert in
            Button("Update Price") {
                applyDetectedPrice(from: alert)
                alertToApplyPrice = nil
            }
            Button("Cancel", role: .cancel) {
                alertToApplyPrice = nil
            }
        } message: { alert in
            let matchedPayable = payablesById[alert.payableId]
            let currentFormatted = PriceAlertDisplayHelper.formattedCurrentPrice(for: alert, payable: matchedPayable)
            let newFormatted = PriceAlertDisplayHelper.formattedDetectedPrice(for: alert) ?? currentFormatted
            Text("Update '\(alert.payableName)' from \(currentFormatted) to \(newFormatted)?")
        }
    }

    private var trackerContent: some View {
        Group {
            #if os(macOS)
            macOSTrackerContent
            #else
            List {
                // Scanner Hero Card
                Section {
                    scannerStatusCard
                } footer: {
                    engineStatusFooter
                }
                .nativeAdaptiveRowBackground()

                // Active Price Increase Alerts
                if !trackerService.activeAlerts.isEmpty {
                    alertsSection
                }

                // Monitored Services Summary
                monitoredServicesSection
                    .nativeAdaptiveRowBackground()
            }
            .nativeGroupedListStyle()
            #endif
        }
        .navigationTitle("Price Increase Tracker")
        #if os(iOS)
        .navigationBarTitleDisplayMode(PadInterfaceHelper.isPad ? .inline : .large)
        #endif
        .toolbar {
            #if os(iOS)
            if let onAddPayable {
                ToolbarItem(placement: .primaryAction) {
                    SideBarAddControl(
                        onAddPayable: onAddPayable,
                        onAddCategory: onAddCategory
                    )
                }
                .preferVerticalBarAxis()

                if PadInterfaceHelper.isPad {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }
            }
            #endif

            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await runScan() }
                } label: {
                    if trackerService.isScanning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Scan Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(trackerService.isScanning || activeRecurringPayables.isEmpty)
                .help("Scan Subscriptions for Price Changes (⌘R)")
            }
            .preferVerticalBarAxis()
        }
    }

    #if os(macOS)
    private var macOSTrackerContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Horizontal Scanner Status Card (compact button, not 800pt wide)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 16) {
                        NativeHeroIconBadge(
                            systemName: "chart.line.uptrend.xyaxis",
                            tint: trackerService.activeAlertCount > 0 ? .red : appearance.effectiveAccentColor
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            Text(trackerService.activeAlertCount == 0
                                 ? "No Price Hikes Detected"
                                 : "\(trackerService.activeAlertCount) Active Price Alert\(trackerService.activeAlertCount == 1 ? "" : "s")")
                                .font(.title2.bold())
                                .foregroundStyle(.primary)

                            HStack(spacing: 6) {
                                Image(systemName: trackerService.activeAnalysisMode == .appleIntelligence ? "apple.intelligence" : "cpu")
                                Text(engineStatusText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                            if let lastScanSummary, !trackerService.isScanning {
                                Text(lastScanSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer(minLength: 16)

                        if !trackerService.isScanning {
                            Button {
                                Task { await runScan() }
                            } label: {
                                Label("Scan \(activeRecurringPayables.count) Subscription\(activeRecurringPayables.count == 1 ? "" : "s")", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(activeRecurringPayables.isEmpty)
                        }
                    }

                    if trackerService.isScanning {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView()
                                .progressViewStyle(.linear)
                            Text(trackerService.scanProgressText.isEmpty ? "Scanning subscription news…" : trackerService.scanProgressText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
                .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)

                // 2-column content grid: Alerts + Monitored Subscriptions
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        DesktopSectionHeader(
                            title: "Detected Price Increases",
                            count: trackerService.activeAlerts.isEmpty ? nil : trackerService.activeAlerts.count
                        )

                        if trackerService.activeAlerts.isEmpty {
                            emptyAlertsCard
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                        } else {
                            let lookup = payablesById
                            VStack(spacing: 12) {
                                ForEach(trackerService.activeAlerts) { alert in
                                    PriceAlertCard(
                                        alert: alert,
                                        payable: lookup[alert.payableId],
                                        onApplyPrice: PriceAlertDisplayHelper.parseDecimal(alert.detectedNewPrice) != nil ? {
                                            alertToApplyPrice = alert
                                        } : nil,
                                        onDismiss: {
                                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                                trackerService.dismissAlert(id: alert.id)
                                            }
                                        }
                                    )
                                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 12) {
                        DesktopSectionHeader(
                            title: "Monitored Subscriptions",
                            count: activeRecurringPayables.count
                        )

                        VStack(spacing: 0) {
                            if activeRecurringPayables.isEmpty {
                                Text("Add active recurring subscriptions to monitor them for price increases.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(16)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ForEach(Array(activeRecurringPayables.enumerated()), id: \.element.id) { index, payable in
                                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                                        NativePayableIconBadge(
                                            iconName: payable.iconName,
                                            customIconFileName: payable.customIconFileName,
                                            customIconData: payable.customIconData,
                                            tint: payable.color,
                                            size: NativeMetrics.rowIconSize,
                                            cornerRadius: NativeMetrics.rowIconCornerRadius
                                        )

                                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                            Text(payable.title)
                                                .font(.body)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)

                                            Text("\(payable.formattedAmount) · \(payable.billingCycle.displayName)")
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 8)

                                        if PriceIncreaseTrackerService.isGenericPersonalBill(payable.title) {
                                            Text("Personal")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.secondary)
                                        } else {
                                            Text("Watching")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < activeRecurringPayables.count - 1 {
                                        Divider().padding(.leading, 55)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(1040)
        }
        .background(AppCanvasBackdropView())
    }
    #endif

    // MARK: - Subviews

    private var hasActiveAlerts: Bool {
        trackerService.activeAlertCount > 0
    }

    private var statusBadgeTint: Color {
        if trackerService.isScanning {
            return appearance.effectiveAccentColor
        }
        return hasActiveAlerts ? .red : .green
    }

    private var statusIconTint: Color {
        hasActiveAlerts ? .red : appearance.effectiveAccentColor
    }

    private var statusBadgeTitle: String {
        if trackerService.isScanning {
            return "Scanning"
        }
        if hasActiveAlerts {
            let count = trackerService.activeAlertCount
            return "\(count) Alert\(count == 1 ? "" : "s")"
        }
        return "All Clear"
    }

    private var heroSubtitleText: String {
        if let lastScanSummary {
            return lastScanSummary
        }
        if activeRecurringPayables.isEmpty {
            return "Add active recurring subscriptions to monitor regional news for price hikes."
        }
        if hasActiveAlerts {
            return "Review detected price hikes below to update your subscription amounts or dismiss alerts."
        }
        return "We check recent regional news for price hikes affecting your active recurring subscriptions."
    }

    private var engineStatusText: String {
        let engine = trackerService.activeAnalysisMode.rawValue
        guard let lastScan = trackerService.lastScanDate else {
            return "Powered by \(engine)"
        }
        let timestamp = Calendar.current.isDateInToday(lastScan)
            ? lastScan.formatted(date: .omitted, time: .shortened)
            : lastScan.formatted(date: .abbreviated, time: .shortened)
        return "\(engine) · Scanned \(timestamp)"
    }

    private var engineStatusFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: trackerService.activeAnalysisMode == .appleIntelligence ? "apple.intelligence" : "cpu")
            Text(engineStatusText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var scannerStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                NativeIconBadge(
                    systemName: "chart.line.uptrend.xyaxis",
                    tint: statusIconTint,
                    size: 28,
                    cornerRadius: 7,
                    symbolSize: 13
                )

                Text("Price Monitor")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(statusBadgeTitle)
                    .font(.caption.bold())
                    .foregroundStyle(statusBadgeTint.contrastingForegroundColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(statusBadgeTint, in: Capsule())
            }

            Text(trackerService.activeAlertCount == 0
                 ? "No Price Hikes Detected"
                 : "\(trackerService.activeAlertCount) Active Price Alert\(trackerService.activeAlertCount == 1 ? "" : "s")")
                .font(.title2.bold())
                .foregroundStyle(.primary)

            if trackerService.isScanning {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(appearance.effectiveAccentColor)
                    Text(trackerService.scanProgressText.isEmpty ? "Scanning subscription news…" : trackerService.scanProgressText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(heroSubtitleText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    Task { await runScan() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        Text("Scan \(activeRecurringPayables.count) Active Subscription\(activeRecurringPayables.count == 1 ? "" : "s")")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(activeRecurringPayables.isEmpty)
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    #if os(macOS)
    private var emptyAlertsCard: some View {
        HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "checkmark.shield.fill", tint: .green)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text("All Clear")
                    .font(.body)
                    .foregroundStyle(.primary)

                Text("We check recent regional news for price hikes affecting your active recurring subscriptions. Click Scan to check for updates.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .nativeSeparatorAlignedToText()
        }
    }
    #endif

    private var alertsSection: some View {
        let alerts = trackerService.activeAlerts
        let lookup = payablesById

        return Section {
            ForEach(Array(alerts.enumerated()), id: \.element.id) { index, alert in
                PriceAlertCard(
                    alert: alert,
                    payable: lookup[alert.payableId],
                    onApplyPrice: PriceAlertDisplayHelper.parseDecimal(alert.detectedNewPrice) != nil ? {
                        alertToApplyPrice = alert
                    } : nil,
                    onDismiss: {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            trackerService.dismissAlert(id: alert.id)
                        }
                    }
                )
                .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                .listRowInsets(EdgeInsets(
                    top: index == 0 ? 0 : 6,
                    leading: 0,
                    bottom: index == alerts.count - 1 ? 0 : 6,
                    trailing: 0
                ))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            trackerService.dismissAlert(id: alert.id)
                        }
                    } label: {
                        Label("Dismiss", systemImage: "xmark")
                    }
                }
            }
        } header: {
            HStack {
                Text("Detected Price Increases")
                Spacer()
                Text("\(alerts.count)")
                    .monospacedDigit()
            }
        }
    }

    private var monitoredServicesSection: some View {
        Section("Monitored Subscriptions (\(activeRecurringPayables.count))") {
            if activeRecurringPayables.isEmpty {
                Text("Add active recurring subscriptions to monitor them for price increases.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(activeRecurringPayables) { payable in
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativePayableIconBadge(
                            iconName: payable.iconName,
                            customIconFileName: payable.customIconFileName,
                            customIconData: payable.customIconData,
                            tint: payable.color,
                            size: NativeMetrics.rowIconSize,
                            cornerRadius: NativeMetrics.rowIconCornerRadius
                        )

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text(payable.title)
                                .font(.body)
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text("\(payable.formattedAmount) · \(payable.billingCycle.displayName)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        if PriceIncreaseTrackerService.isGenericPersonalBill(payable.title) {
                            Text("Personal")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Watching")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func runScan() async {
        let result = await trackerService.scan(payables: activeRecurringPayables)
        if result.newlyDiscoveredCount > 0 {
            lastScanSummary = "Found \(result.newlyDiscoveredCount) new alert\(result.newlyDiscoveredCount == 1 ? "" : "s") across \(result.scannedServicesCount) services."
        } else {
            lastScanSummary = "Checked \(result.scannedServicesCount) services — no new price increases found."
        }
    }

    private func applyDetectedPrice(from alert: PriceIncreaseAlert) {
        guard let newDecimal = PriceAlertDisplayHelper.parseDecimal(alert.detectedNewPrice),
              let target = allPayables.first(where: { $0.id.uuidString == alert.payableId }) else {
            return
        }
        let targetCurrency = alert.detectedCurrency ?? target.currencyCode
        let effectiveDate = Payable.resolveDisplayDueDate(
            startDate: target.startDate,
            cycle: target.billingCycle,
            isRecurring: target.isRecurring,
            endDate: target.endDate,
            paidThroughDate: target.paidThroughDate
        )
        let updatedHistory = Payable.resolveUpdatedPriceHistoryOnSave(
            isRecurring: target.isRecurring,
            oldStartDate: target.startDate,
            newStartDate: target.startDate,
            oldAmount: target.amount,
            oldCurrencyCode: target.currencyCode,
            existingPriceHistory: target.priceHistory,
            newAmount: newDecimal,
            newCurrencyCode: targetCurrency,
            applyPriceChangeOption: true,
            effectiveDate: effectiveDate,
            endDate: target.endDate
        )
        target.priceHistory = updatedHistory
        target.amount = newDecimal
        target.currencyCode = targetCurrency
        target.updatedAt = Date()
        try? modelContext.save()
        trackerService.dismissAlert(id: alert.id)
    }
}

// MARK: - Price Alert Display Helpers

private enum PriceAlertDisplayHelper {
    enum DeltaBadgeStyle {
        case increase(label: String)
        case same(label: String)
        case verify(label: String)

        var tint: Color {
            switch self {
            case .increase: return .red
            case .same: return Color(white: 0.45)
            case .verify: return .orange
            }
        }

        var iconName: String {
            switch self {
            case .increase: return "arrow.up.right"
            case .same: return "equal"
            case .verify: return "exclamationmark.triangle.fill"
            }
        }

        var label: String {
            switch self {
            case .increase(let text), .same(let text), .verify(let text):
                return text
            }
        }
    }

    static func parseDecimal(_ raw: String?) -> Decimal? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Keep only digits, commas, and periods so currency symbols or spaces never break parsing.
        let filtered = String(trimmed.filter { $0.isNumber || $0 == "." || $0 == "," })
        guard !filtered.isEmpty else { return nil }

        let normalized: String
        let lastDot = filtered.lastIndex(of: ".")
        let lastComma = filtered.lastIndex(of: ",")

        switch (lastDot, lastComma) {
        case (.some(let dot), .some(let comma)):
            if comma > dot {
                // European format e.g. 1.299,99
                normalized = filtered.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                // US format e.g. 1,299.99
                normalized = filtered.replacingOccurrences(of: ",", with: "")
            }
        case (.none, .some):
            let commaCount = filtered.filter { $0 == "," }.count
            if commaCount == 1 {
                normalized = filtered.replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = filtered.replacingOccurrences(of: ",", with: "")
            }
        default:
            normalized = filtered
        }

        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              value > 0 else {
            return nil
        }
        return value
    }

    static func currentAmount(for alert: PriceIncreaseAlert, payable: Payable?) -> Decimal? {
        if let payable {
            return payable.activeAmount
        }
        return parseDecimal(alert.currentPrice)
    }

    static func currentCurrency(for alert: PriceIncreaseAlert, payable: Payable?) -> String {
        payable?.activeCurrencyCode ?? alert.currentCurrency
    }

    static func formattedCurrentPrice(for alert: PriceIncreaseAlert, payable: Payable?) -> String {
        let code = currentCurrency(for: alert, payable: payable)
        if let amount = currentAmount(for: alert, payable: payable) {
            return amount.formatted(.currency(code: code))
        }
        return "\(alert.currentPrice) \(code)"
    }

    static func formattedDetectedPrice(for alert: PriceIncreaseAlert) -> String? {
        guard let amount = parseDecimal(alert.detectedNewPrice) else { return nil }
        let code = alert.detectedCurrency ?? alert.currentCurrency
        return amount.formatted(.currency(code: code))
    }

    static func deltaBadge(for alert: PriceIncreaseAlert, payable: Payable?) -> DeltaBadgeStyle? {
        guard let detected = parseDecimal(alert.detectedNewPrice),
              let current = currentAmount(for: alert, payable: payable),
              current > 0 else {
            return nil
        }

        let currentCode = currentCurrency(for: alert, payable: payable).uppercased()
        let detectedCode = (alert.detectedCurrency ?? alert.currentCurrency).uppercased()
        guard currentCode == detectedCode else {
            return .verify(label: "Verify")
        }

        if detected > current {
            let diff = detected - current
            let pct = ((NSDecimalNumber(decimal: diff).doubleValue / NSDecimalNumber(decimal: current).doubleValue) * 100.0).rounded()
            if pct >= 1 && pct <= 999 {
                return .increase(label: "+\(Int(pct))%")
            }
            return .increase(label: "+\(diff.formatted(.currency(code: detectedCode)))")
        } else if detected == current {
            return .same(label: "Same")
        } else {
            return .verify(label: "Other Tier")
        }
    }

    /// Strips redundant trailing " - SourceName" or " | SourceName" appended by Google News RSS.
    static func cleanedHeadline(for alert: PriceIncreaseAlert) -> String {
        stripTrailingSource(alert.headline, sourceName: alert.sourceName)
    }

    /// Returns the summary only if it provides meaningful detail beyond the headline.
    static func distinctSummary(for alert: PriceIncreaseAlert) -> String? {
        let cleanedTitle = cleanedHeadline(for: alert)
        let cleanedBody = stripTrailingSource(alert.summary, sourceName: alert.sourceName)
        guard !cleanedBody.isEmpty else { return nil }

        let normTitle = normalizeForComparison(cleanedTitle)
        let normBody = normalizeForComparison(cleanedBody)
        guard !normBody.isEmpty else { return nil }

        if normTitle == normBody { return nil }
        if normTitle.contains(normBody) || normBody.contains(normTitle) {
            let shorter = min(normTitle.count, normBody.count)
            let longer = max(normTitle.count, normBody.count)
            if longer == 0 || Double(shorter) / Double(longer) >= 0.72 {
                return nil
            }
        }
        return cleanedBody
    }

    private static func stripTrailingSource(_ text: String, sourceName: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return trimmed }

        for separator in [" - ", " — ", " – ", " | "] {
            let suffix = separator + source
            if trimmed.lowercased().hasSuffix(suffix.lowercased()) {
                let endIdx = trimmed.index(trimmed.endIndex, offsetBy: -suffix.count)
                let candidate = String(trimmed[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return trimmed
    }

    private static func normalizeForComparison(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

// MARK: - Price Alert Card

private struct PriceAlertCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    let alert: PriceIncreaseAlert
    let payable: Payable?
    let onApplyPrice: (() -> Void)?
    let onDismiss: () -> Void

    private var accentColor: Color {
        appearance.effectiveAccentColor
    }

    private var secondaryControlFill: Color {
        colorScheme == .dark
            ? Color(red: 0.21, green: 0.21, blue: 0.23)
            : Color(red: 0.91, green: 0.91, blue: 0.93)
    }

    private var priceStripFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.038)
    }

    private var priceStripBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.06)
    }

    private var subscriptionMetadataText: String {
        var parts: [String] = []
        if let plan = payable?.planDetails.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty {
            parts.append(plan)
        } else if !alert.billingCycle.isEmpty {
            parts.append(alert.billingCycle)
        }
        if !alert.regionName.isEmpty {
            parts.append(alert.regionName)
        }
        return parts.joined(separator: " · ")
    }

    private var cleanedHeadline: String {
        PriceAlertDisplayHelper.cleanedHeadline(for: alert)
    }

    private var distinctSummary: String? {
        PriceAlertDisplayHelper.distinctSummary(for: alert)
    }

    private var formattedDetectedPrice: String? {
        PriceAlertDisplayHelper.formattedDetectedPrice(for: alert)
    }

    private var formattedCurrentPrice: String {
        PriceAlertDisplayHelper.formattedCurrentPrice(for: alert, payable: payable)
    }

    private var deltaBadge: PriceAlertDisplayHelper.DeltaBadgeStyle? {
        PriceAlertDisplayHelper.deltaBadge(for: alert, payable: payable)
    }

    private var isConfirmedIncrease: Bool {
        if case .increase = deltaBadge { return true }
        return false
    }

    private var trimmedEffectiveDate: String? {
        guard let raw = alert.effectiveDateText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var sourceURL: URL? {
        URL(string: alert.sourceUrl)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            priceImpactSection
            newsContextSection
            actionButtonsRow
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 1. Subscription Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: NativeMetrics.iconToLabelSpacing) {
            if let payable {
                NativePayableIconBadge(
                    iconName: payable.iconName,
                    customIconFileName: payable.customIconFileName,
                    customIconData: payable.customIconData,
                    tint: payable.color,
                    size: NativeMetrics.payableRowIconSize,
                    cornerRadius: NativeMetrics.payableRowIconCornerRadius
                )
            } else {
                NativeIconBadge(
                    systemName: "chart.line.uptrend.xyaxis",
                    tint: .red,
                    size: NativeMetrics.payableRowIconSize,
                    cornerRadius: NativeMetrics.payableRowIconCornerRadius,
                    symbolSize: 18
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(alert.payableName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subscriptionMetadataText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(secondaryControlFill, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss alert for \(alert.payableName)")
        }
    }

    // MARK: 2. Price Impact Strip or Status Capsule

    @ViewBuilder
    private var priceImpactSection: some View {
        if let formattedDetectedPrice {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CURRENT")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(.secondary)

                        Text(formattedCurrentPrice)
                            .appAmountFont(.subheadline, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .strikethrough(isConfirmedIncrease, color: .secondary.opacity(0.65))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 10)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("REPORTED")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(.secondary)

                        Text(formattedDetectedPrice)
                            .appAmountFont(.title3, weight: .bold)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Spacer(minLength: 4)

                    if let deltaBadge {
                        solidStatusPill(
                            text: deltaBadge.label,
                            iconName: deltaBadge.iconName,
                            tint: deltaBadge.tint
                        )
                    }
                }

                if let effectiveDate = trimmedEffectiveDate {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.caption2.weight(.semibold))
                        Text("Effective \(effectiveDate)")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(priceStripFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(priceStripBorder, lineWidth: 0.75)
            )
        } else {
            HStack(spacing: 8) {
                solidStatusPill(
                    text: "Price Hike Reported",
                    iconName: "arrow.up.right",
                    tint: .red
                )

                if let effectiveDate = trimmedEffectiveDate {
                    Text("Effective \(effectiveDate)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func solidStatusPill(text: String, iconName: String, tint: Color) -> some View {
        let fg = tint.contrastingForegroundColor
        return HStack(spacing: 4) {
            Image(systemName: iconName)
                .font(.caption2.weight(.bold))
            Text(text)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(tint, in: Capsule())
    }

    // MARK: 3. News Story & Attribution

    private var newsContextSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(cleanedHeadline)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if let distinctSummary {
                Text(distinctSummary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 5) {
                Image(systemName: "newspaper")
                    .font(.caption2)
                Text(alert.sourceName)
                    .lineLimit(1)
                Text("·")
                Text(alert.publishedAt.formatted(date: .abbreviated, time: .omitted))
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.top, 1)
        }
    }

    // MARK: 4. Action Buttons

    @ViewBuilder
    private var actionButtonsRow: some View {
        if sourceURL != nil || onApplyPrice != nil {
            HStack(spacing: 10) {
                if let url = sourceURL {
                    Link(destination: url) {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                                .font(.footnote.weight(.semibold))
                            Text("Read Source")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(secondaryControlFill, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if let onApplyPrice {
                    Button(action: onApplyPrice) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.bold))
                            Text("Update Price")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(accentColor.contrastingForegroundColor)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(accentColor, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
    }
}
