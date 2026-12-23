//
//  AppleWatchSettingsView.swift
//  Payables
//
//  Dedicated iPhone settings page for configuring Payables on Apple Watch
//  (Dashboard, Wrist Privacy, Actions, Watch Face Complications /
//  Smart Stack, Notification Sync, and live sync status).
//

#if os(iOS)
import Foundation
import SwiftData
import SwiftUI
import UIKit

struct AppleWatchSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var watchSyncCoordinator = WatchSyncCoordinator.shared
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var previewMode: WatchPreviewMode = .app
    @State private var showingResetConfirmation = false
    @State private var isManuallyCheckingPairing = false

    private var preferences: WatchPreferences {
        watchSyncCoordinator.preferences
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<WatchPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { watchSyncCoordinator.preferences[keyPath: keyPath] },
            set: { newValue in
                var updated = watchSyncCoordinator.preferences
                updated[keyPath: keyPath] = newValue
                watchSyncCoordinator.updatePreferences(updated, modelContext: modelContext)
            }
        )
    }

    private var livePreviewSnapshot: WatchSnapshot {
        let records = WatchSyncCoordinator.makeWatchRecords(from: allPayables)
        if records.isEmpty {
            var sample = WatchSnapshot.sample(referenceDate: Date(), currency: defaultCurrency)
            sample.accentColorHex = appearance.effectiveAccentColor.toHex()
            sample.preferences = preferences
            return sample
        }
        return WatchSnapshot(
            schemaVersion: 1,
            generatedAt: Date(),
            defaultCurrency: defaultCurrency,
            liveRatesPerUSD: exchangeService.ratesPerUSD,
            accentColorHex: appearance.effectiveAccentColor.toHex(),
            payables: records,
            acknowledgedCommandIDs: [],
            preferences: preferences
        )
    }

    private var statusBadgeColor: Color {
        if watchSyncCoordinator.isCheckingStatus { return .blue }
        if !watchSyncCoordinator.isPaired { return Color(white: 0.42) }
        if !watchSyncCoordinator.isWatchAppInstalled { return .orange }
        if watchSyncCoordinator.isReachable { return .green }
        if watchSyncCoordinator.lastSyncedAt != nil { return .blue }
        return .cyan
    }

    private var statusIconName: String {
        if watchSyncCoordinator.isCheckingStatus { return "applewatch" }
        if !watchSyncCoordinator.isPaired { return "applewatch.slash" }
        if !watchSyncCoordinator.isWatchAppInstalled { return "applewatch.and.arrow.forward" }
        return "applewatch.radiowaves.left.and.right"
    }

    private var syncedSummaryText: String {
        let billCount = allPayables.count
        let billWord = billCount == 1 ? "bill" : "bills"
        guard preferences.showCustomIcons else {
            return "\(billCount) \(billWord)"
        }
        var iconKeys = Set<String>()
        for payable in allPayables {
            if let fileName = payable.customIconFileName, !fileName.isEmpty {
                iconKeys.insert(WatchSharedStore.sanitizedIconKey(fileName))
            } else if let data = payable.customIconData, !data.isEmpty {
                iconKeys.insert(WatchSharedStore.sanitizedIconKey("\(payable.id.uuidString).png"))
            }
        }
        let iconCount = iconKeys.count
        let iconWord = iconCount == 1 ? "icon" : "icons"
        return "\(billCount) \(billWord) · \(iconCount) \(iconWord)"
    }

    private var needsSetupHint: Bool {
        !watchSyncCoordinator.isCheckingStatus
            && (!watchSyncCoordinator.isPaired || !watchSyncCoordinator.isWatchAppInstalled)
    }

    private var setupSubtitleText: String {
        if !watchSyncCoordinator.isPaired {
            return "Pair in the Watch app"
        }
        return "Install Payables in the Watch app"
    }

    var body: some View {
        Group {
            if watchSyncCoordinator.isCheckingStatus {
                checkingWatchView
            } else if !watchSyncCoordinator.isPaired {
                AppleWatchPairOnboardingView(
                    isChecking: isManuallyCheckingPairing,
                    onOpenWatchApp: openWatchCompanionApp,
                    onRecheck: triggerManualPairingCheck
                )
                .transition(.opacity)
            } else {
                pairedSettingsForm
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.28), value: watchSyncCoordinator.isPaired)
        .animation(.snappy(duration: 0.22), value: watchSyncCoordinator.isCheckingStatus)
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if watchSyncCoordinator.isPaired {
                ToolbarItem(placement: .primaryAction) {
                    Button("Reset") {
                        showingResetConfirmation = true
                    }
                    .disabled(preferences == .default)
                }
            }
        }
        .confirmationDialog(
            "Reset Apple Watch Settings?",
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset to Defaults", role: .destructive) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    watchSyncCoordinator.resetPreferences(modelContext: modelContext)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restores Dashboard, Privacy, Actions, and Smart Stack preferences to their defaults.")
        }
        .onAppear {
            watchSyncCoordinator.refreshSessionState(probePeer: true)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                watchSyncCoordinator.refreshSessionState(probePeer: true)
            }
        }
    }

    private var checkingWatchView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Checking Apple Watch…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appCanvasBackground()
    }

    private var pairedSettingsForm: some View {
        Form {
            previewSection
            connectionSection
            dashboardSection
            privacySection
            actionsSection
            complicationsSection
            notificationsSection
        }
        .nativeGroupedFormStyle()
    }

    private func openWatchCompanionApp() {
        let candidates = [
            URL(string: "itms-watch://"),
            URL(string: "bridge://"),
            URL(string: UIApplication.openSettingsURLString)
        ].compactMap { $0 }

        func tryNext(_ index: Int) {
            guard index < candidates.count else { return }
            UIApplication.shared.open(candidates[index], options: [:]) { success in
                if !success {
                    tryNext(index + 1)
                }
            }
        }
        tryNext(0)
    }

    private func triggerManualPairingCheck() {
        guard !isManuallyCheckingPairing else { return }
        isManuallyCheckingPairing = true
        watchSyncCoordinator.recheckPairingStatus()
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            isManuallyCheckingPairing = false
        }
    }

    // MARK: - Live Watch Preview

    private var previewSection: some View {
        Section {
            VStack(spacing: 16) {
                AppleWatchLivePreview(
                    snapshot: livePreviewSnapshot,
                    preferences: preferences,
                    previewMode: previewMode,
                    allPayables: allPayables
                )

                NativeSegmentedControl(
                    "Preview",
                    selection: $previewMode,
                    options: [
                        NativeSegmentedOption(
                            value: .app,
                            title: WatchPreviewMode.app.rawValue,
                            systemImage: "applewatch"
                        ),
                        NativeSegmentedOption(
                            value: .complication,
                            title: WatchPreviewMode.complication.rawValue,
                            systemImage: "rectangle.stack.fill"
                        )
                    ],
                    placement: .standalone
                )
            }
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
    }

    // MARK: - Connection & Sync

    private var connectionSection: some View {
        Section {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: statusIconName, tint: statusBadgeColor)

                Text("Status")
                    .font(.body)
                    .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                Text(watchSyncCoordinator.statusSummary)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusBadgeColor.contrastingForegroundColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(statusBadgeColor, in: Capsule())
                    .lineLimit(1)
            }
            .nativeAdaptiveRowBackground()

            if let lastSyncedAt = watchSyncCoordinator.lastSyncedAt {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "clock.fill", tint: .blue)

                    Text("Last Synced")
                        .font(.body)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Text(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .nativeAdaptiveRowBackground()
            }

            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: "tray.full.fill", tint: .indigo)

                Text("Synced Data")
                    .font(.body)
                    .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                Text(syncedSummaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .nativeAdaptiveRowBackground()

            if needsSetupHint {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "applewatch.slash", tint: .orange)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Setup")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(setupSubtitleText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Button(action: openWatchCompanionApp) {
                        Text("Open Watch")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(appearance.effectiveAccentColor.contrastingForegroundColor)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(appearance.effectiveAccentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .nativeAdaptiveRowBackground()
            }

            Button {
                watchSyncCoordinator.syncNow(modelContext: modelContext, force: true)
            } label: {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(
                        systemName: "arrow.triangle.2.circlepath",
                        tint: appearance.effectiveAccentColor,
                        useAppAccent: true
                    )

                    Text(watchSyncCoordinator.isSyncing ? "Syncing…" : "Sync Now")
                        .font(.body)
                        .foregroundStyle(.primary)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    if watchSyncCoordinator.isSyncing {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(watchSyncCoordinator.isSyncing)
            .nativeAdaptiveRowBackground()
        } header: {
            Text("Connection & Sync")
        } footer: {
            Text("Syncs via WatchConnectivity and iCloud.")
        }
        .animation(.snappy, value: needsSetupHint)
    }

    // MARK: - Dashboard

    private var dashboardSection: some View {
        Section("Dashboard") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Summary Card")
                    .font(.body)

                NativeSegmentedControl(
                    "Summary Card",
                    selection: binding(\.summaryMetric),
                    items: WatchSummaryMetric.allCases,
                    title: { $0.watchHeroTitle }
                )
            }
            .padding(.vertical, 2)
            .nativeAdaptiveRowBackground()

            VStack(alignment: .leading, spacing: 10) {
                Text("Up Next")
                    .font(.body)

                NativeSegmentedControl(
                    "Up Next",
                    selection: binding(\.upNextWindow),
                    items: WatchUpNextWindow.allCases,
                    title: { $0.displayName }
                )
            }
            .padding(.vertical, 2)
            .nativeAdaptiveRowBackground()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Max Items")
                        .font(.body)
                    Spacer()
                    Text("\(preferences.upNextLimit) bills")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                NativeSegmentedControl(
                    "Max Items",
                    selection: binding(\.upNextLimit),
                    items: WatchPreferences.allowedUpNextLimits,
                    title: { "\($0)" },
                    size: .compact
                )
            }
            .padding(.vertical, 2)
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.showCustomIcons)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "app.badge.checkmark.fill", tint: .pink)
                    Text("Custom Brand Icons")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.showConvertedAmounts)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "arrow.left.arrow.right", tint: .teal)
                    Text("Converted Amounts")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()
        }
    }

    // MARK: - Privacy

    private var privacySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hide Amounts")
                    .font(.body)

                NativeSegmentedControl(
                    "Hide Amounts",
                    selection: binding(\.privacyMode),
                    items: WatchPrivacyMode.allCases,
                    title: { $0.displayName }
                )
            }
            .padding(.vertical, 2)
            .nativeAdaptiveRowBackground()
        } header: {
            Text("Privacy")
        } footer: {
            Text("Masks prices as •••• on your wrist.")
        }
    }

    // MARK: - Actions

    private var actionsSection: some View {
        Section {
            Toggle(isOn: binding(\.swipeToMarkPaidEnabled)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "checkmark.circle.fill", tint: .green)
                    Text("Swipe to Mark Paid")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.confirmMarkPaid)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "hand.tap.fill", tint: .blue)
                    Text("Confirm Mark Paid")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.showSecondaryActions)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "pause.circle.fill", tint: .orange)
                    Text("Pause & Finish")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.hapticsEnabled)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "waveform", tint: .purple)
                    Text("Haptics")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()
        } header: {
            Text("Actions")
        } footer: {
            Text("Controls swipe actions, confirmations, and detail buttons.")
        }
    }

    // MARK: - Complications & Smart Stack

    private var complicationsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Display")
                    .font(.body)

                NativeSegmentedControl(
                    "Display",
                    selection: binding(\.complicationMode),
                    options: [
                        NativeSegmentedOption(value: .nextDue, title: "Next Due"),
                        NativeSegmentedOption(value: .weeklyTotal, title: "Weekly"),
                        NativeSegmentedOption(value: .monthlyTotal, title: "Monthly")
                    ]
                )
            }
            .padding(.vertical, 2)
            .nativeAdaptiveRowBackground()

            Toggle(isOn: binding(\.smartStackUrgentBoost)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "sparkles", tint: .indigo)
                    Text("Urgent Boost")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()
        } header: {
            Text("Complications & Smart Stack")
        } footer: {
            Text("Surfaces overdue and due-today bills automatically.")
        }
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        Section {
            Toggle(isOn: binding(\.syncNotificationDismissals)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "bell.badge.fill", tint: .red)
                    Text("Sync Cleared Alerts")
                        .font(.body)
                        .nativeSeparatorAlignedToText()
                }
            }
            .nativeAdaptiveRowBackground()
        } header: {
            Text("Notifications")
        } footer: {
            Text("Clears delivered reminders on iPhone, iPad, and Mac.")
        }
    }
}

#Preview {
    NavigationStack {
        AppleWatchSettingsView()
            .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
    }
}
#endif
