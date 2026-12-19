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

    @State private var trackerService = PriceIncreaseTrackerService.shared
    @State private var lastScanSummary: String?
    @State private var alertToApplyPrice: PriceIncreaseAlert?

    private var activeRecurringPayables: [Payable] {
        allPayables.filter { $0.isActive && $0.isRecurring }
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
            let newPrice = alert.detectedNewPrice ?? alert.currentPrice
            Text("Update '\(alert.payableName)' from \(alert.currentPrice) to \(newPrice) \(alert.currentCurrency)?")
        }
    }

    private var trackerContent: some View {
        List {
            // Scanner Hero Card
            Section {
                scannerStatusCard
            }

            // Active Price Increase Alerts or Empty State
            if trackerService.activeAlerts.isEmpty {
                Section {
                    emptyAlertsCard
                }
            } else {
                alertsSection
            }

            // Monitored Services Summary
            monitoredServicesSection
        }
        .nativeGroupedListStyle()
        .navigationTitle("Price Increase Tracker")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await runScan() }
                } label: {
                    if trackerService.isScanning {
                        ProgressView()
                    } else {
                        Label("Scan Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(trackerService.isScanning || activeRecurringPayables.isEmpty)
            }
        }
    }

    // MARK: - Subviews

    private var scannerStatusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                    Text(trackerService.activeAnalysisMode.rawValue)
                    if let lastScan = trackerService.lastScanDate {
                        Text("·")
                        Text("Scanned \(lastScan, style: .relative) ago")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            if trackerService.isScanning {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView()
                        .progressViewStyle(.linear)
                    Text(trackerService.scanProgressText.isEmpty ? "Scanning subscription news…" : trackerService.scanProgressText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                if let lastScanSummary {
                    Text(lastScanSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await runScan() }
                } label: {
                    Label("Scan \(activeRecurringPayables.count) Active Subscriptions", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(activeRecurringPayables.isEmpty)
            }
        }
        .padding(.vertical, 6)
    }

    private var emptyAlertsCard: some View {
        HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "checkmark.shield.fill", tint: .green)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text("All Clear")
                    .font(.body)
                    .foregroundStyle(.primary)

                Text("We check recent regional news for price hikes affecting your active recurring subscriptions. Tap Scan to check for updates.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .nativeSeparatorAlignedToText()
        }
    }

    private var alertsSection: some View {
        Section("Detected Price Increases") {
            ForEach(trackerService.activeAlerts) { alert in
                PriceAlertCard(
                    alert: alert,
                    onApplyPrice: alert.detectedNewPrice != nil ? {
                        alertToApplyPrice = alert
                    } : nil,
                    onDismiss: {
                        withAnimation {
                            trackerService.dismissAlert(id: alert.id)
                        }
                    }
                )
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
        guard let newPriceString = alert.detectedNewPrice,
              let newDecimal = Decimal(string: newPriceString),
              newDecimal > 0,
              let target = allPayables.first(where: { $0.id.uuidString == alert.payableId }) else {
            return
        }
        target.amount = newDecimal
        target.updatedAt = Date()
        try? modelContext.save()
        trackerService.dismissAlert(id: alert.id)
    }
}

// MARK: - Price Alert Card

private struct PriceAlertCard: View {
    let alert: PriceIncreaseAlert
    let onApplyPrice: (() -> Void)?
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(alert.payableName)
                            .font(.headline)
                        Text(alert.regionName)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14))
                            .clipShape(Capsule())
                    }

                    Text("\(alert.sourceName) · \(alert.publishedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }

            Text(alert.headline)
                .font(.subheadline.weight(.semibold))

            if alert.summary != alert.headline {
                Text(alert.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let newPrice = alert.detectedNewPrice {
                HStack(spacing: 6) {
                    Label("Detected new price: \(newPrice) \(alert.detectedCurrency ?? alert.currentCurrency)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 10) {
                if let url = URL(string: alert.sourceUrl) {
                    Link(destination: url) {
                        Label("Read Source", systemImage: "safari")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }

                if let onApplyPrice {
                    Button(action: onApplyPrice) {
                        Label("Apply New Price", systemImage: "checkmark")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
