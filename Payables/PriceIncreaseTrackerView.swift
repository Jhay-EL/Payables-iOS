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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Scanner Header Card
                scannerStatusCard

                // Active Price Increase Alerts
                if trackerService.activeAlerts.isEmpty {
                    emptyAlertsCard
                } else {
                    alertsSection
                }

                // Monitored Services Summary
                monitoredServicesSection
            }
            .padding(.vertical, 12)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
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
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((trackerService.activeAlertCount > 0 ? Color.red : Color.accentColor).opacity(0.16))
                        .frame(width: 44, height: 44)

                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(trackerService.activeAlertCount > 0 ? .red : .accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(trackerService.activeAlertCount == 0
                         ? "No Price Hikes Detected"
                         : "\(trackerService.activeAlertCount) Active Price Alert\(trackerService.activeAlertCount == 1 ? "" : "s")")
                        .font(.headline)

                    HStack(spacing: 6) {
                        Text(trackerService.activeAnalysisMode.rawValue)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        if let lastScan = trackerService.lastScanDate {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text("Scanned \(lastScan, style: .relative) ago")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()
            }

            if trackerService.isScanning {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView()
                        .progressViewStyle(.linear)
                    Text(trackerService.scanProgressText.isEmpty ? "Scanning subscription news…" : trackerService.scanProgressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                if let lastScanSummary {
                    Text(lastScanSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await runScan() }
                } label: {
                    Label("Scan \(activeRecurringPayables.count) Active Subscriptions", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(activeRecurringPayables.isEmpty)
            }
        }
        .padding(16)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var emptyAlertsCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 36))
                .foregroundStyle(.green)

            Text("All Clear")
                .font(.headline)

            Text("We check recent regional news for price hikes affecting your active recurring subscriptions. Tap Scan to check for updates.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Detected Price Increases")
                .font(.headline)
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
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
            .padding(.horizontal, 16)
        }
    }

    private var monitoredServicesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Monitored Subscriptions (\(activeRecurringPayables.count))")
                .font(.headline)
                .padding(.horizontal, 20)

            if activeRecurringPayables.isEmpty {
                Text("Add active recurring subscriptions to monitor them for price increases.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(activeRecurringPayables.enumerated()), id: \.element.id) { index, payable in
                        HStack(spacing: 12) {
                            PayableIconView(
                                iconName: payable.iconName,
                                customIconFileName: payable.customIconFileName,
                                size: 34,
                                symbolFontSize: 16,
                                foregroundColor: payable.color,
                                cornerRadius: 9
                            )
                            .padding(payable.customIconFileName != nil ? 4 : 0)
                            .frame(width: 34, height: 34)
                            .background(payable.color.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(payable.title)
                                    .font(.subheadline.weight(.medium))
                                Text("\(payable.formattedAmount) · \(payable.billingCycle.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if PriceIncreaseTrackerService.isGenericPersonalBill(payable.title) {
                                Text("Personal")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Watching")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.green.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)

                        if index < activeRecurringPayables.count - 1 {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
                .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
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
        .padding(14)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
