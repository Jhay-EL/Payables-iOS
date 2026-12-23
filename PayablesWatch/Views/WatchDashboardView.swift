//
//  WatchDashboardView.swift
//  PayablesWatch
//
//  Primary wrist-first Payables hub: monthly spend summary, urgent upcoming
//  bills with one-swipe Mark Paid, scoped lists, and sync status.
//

import Foundation
import SwiftUI

enum WatchNavigationRoute: Hashable {
    case scope(WatchScope)
    case payable(UUID)
}

struct WatchDashboardView: View {
    @Environment(WatchConnectivityManager.self) private var connectivity
    @Binding var pendingDeepLink: WatchDeepLink?

    @State private var navigationPath: [WatchNavigationRoute] = []

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if let snapshot = connectivity.effectiveSnapshot {
                    dashboardList(for: snapshot)
                } else {
                    emptyWaitingView
                }
            }
            .navigationTitle("Payables")
            .navigationDestination(for: WatchNavigationRoute.self) { route in
                switch route {
                case .scope(let scope):
                    WatchPayablesListView(scope: scope)
                case .payable(let payableID):
                    WatchPayableDetailView(payableID: payableID)
                }
            }
        }
        .onChange(of: pendingDeepLink) { _, newLink in
            guard let newLink else { return }
            handleDeepLink(newLink)
            pendingDeepLink = nil
        }
        .onAppear {
            if let existing = pendingDeepLink {
                handleDeepLink(existing)
                pendingDeepLink = nil
            }
        }
    }

    // MARK: - Main Dashboard List

    private func dashboardList(for snapshot: WatchSnapshot) -> some View {
        let now = Date()
        let prefs = snapshot.preferences
        let metrics = WatchSummaryCalculator.summarize(snapshot: snapshot, today: now)
        let upNext = WatchSummaryCalculator.upNextItems(
            from: snapshot.payables,
            window: prefs.upNextWindow,
            today: now,
            limit: prefs.upNextLimit
        )
        let heroAmount: String = {
            if prefs.privacyMode.masksWatchApp {
                return WatchSummaryCalculator.maskedAmountPlaceholder
            }
            switch prefs.summaryMetric {
            case .monthlyTotal: return metrics.formattedMonthlyTotal
            case .thisWeekDue: return metrics.formattedDueThisWeekTotal
            case .thisMonthDue: return metrics.formattedDueThisMonthTotal
            }
        }()

        return List {
            // 1. Summary Hero
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(prefs.summaryMetric.watchHeroTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    Text(heroAmount)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        WatchSolidCapsule(
                            text: "\(metrics.activeCount) active",
                            fillColor: accentFillColor(for: snapshot),
                            foregroundColor: accentForegroundColor(for: snapshot)
                        )

                        if metrics.overdueCount > 0 {
                            WatchSolidCapsule(
                                text: "\(metrics.overdueCount) late",
                                systemImage: "exclamationmark.triangle.fill",
                                fillColor: .red,
                                foregroundColor: .white
                            )
                        } else if metrics.dueThisWeekCount > 0 {
                            WatchSolidCapsule(
                                text: "\(metrics.dueThisWeekCount) this wk",
                                fillColor: .orange,
                                foregroundColor: .white
                            )
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            // 2. Up Next (with one-swipe Mark Paid)
            if !upNext.isEmpty {
                Section {
                    ForEach(upNext) { record in
                        NavigationLink(value: WatchNavigationRoute.payable(record.id)) {
                            WatchPayableRow(
                                record: record,
                                snapshot: snapshot,
                                iconRevision: connectivity.iconRevision,
                                today: now
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if prefs.swipeToMarkPaidEnabled
                                && record.isActive
                                && !WatchSummaryCalculator.isPaidForCurrentCycle(record, today: now) {
                                Button {
                                    connectivity.performMutation(.markAsPaid, for: record.id)
                                } label: {
                                    Label("Paid", systemImage: "checkmark.circle.fill")
                                }
                                .tint(.green)
                            }
                        }
                    }
                } header: {
                    upNextSectionHeader(count: upNext.count, limit: prefs.upNextLimit)
                }
            } else {
                Section {
                    Label("All caught up", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                } header: {
                    upNextSectionHeader(count: 0, limit: prefs.upNextLimit)
                }
            }

            // 3. Browse Scopes
            Section("Browse") {
                scopeRow(.thisWeek, count: metrics.dueThisWeekCount)
                scopeRow(.thisMonth, count: metrics.dueThisMonthCount)
                scopeRow(.allActive, count: metrics.activeCount)
                if metrics.pausedCount > 0 {
                    scopeRow(.paused, count: metrics.pausedCount)
                }
                if metrics.finishedCount > 0 {
                    scopeRow(.finished, count: metrics.finishedCount)
                }
            }

            // 4. Sync Status & Manual Refresh
            Section {
                Button {
                    guard !connectivity.isSyncing else { return }
                    connectivity.requestSyncFromPhone(userInitiated: true)
                } label: {
                    HStack(spacing: 8) {
                        if connectivity.isSyncing {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .frame(width: 16, height: 16)
                                .fixedSize()
                            Text("Syncing…")
                        } else {
                            Label("Refresh", systemImage: "arrow.triangle.2.circlepath")
                        }
                        Spacer()
                        if connectivity.pendingMutationCount > 0 {
                            WatchSolidCapsule(
                                text: "\(connectivity.pendingMutationCount) queued",
                                fillColor: .orange,
                                foregroundColor: .white
                            )
                        }
                    }
                }
            } footer: {
                Text(syncFooterText)
                    .font(.caption2)
            }
        }
    }

    private func upNextSectionHeader(count: Int, limit: Int) -> some View {
        HStack {
            Text("Up Next")
            Spacer()
            Text("\(count)/\(limit)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func scopeRow(_ scope: WatchScope, count: Int) -> some View {
        NavigationLink(value: WatchNavigationRoute.scope(scope)) {
            HStack {
                Label(scope.title, systemImage: scope.systemImage)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Empty State (First Launch Before iPhone Sync)

    private var emptyWaitingView: some View {
        VStack(spacing: 6) {
            Image(systemName: connectivity.cloudStatus.isCloudAvailable ? "icloud.and.arrow.down" : "iphone.and.arrow.forward")
                .font(.title3)
                .foregroundStyle(.tint)

            Text("Sync Payables")
                .font(.headline)

            Text(connectivity.syncStatusMessage ?? "Syncs via iCloud or paired iPhone.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                guard !connectivity.isSyncing else { return }
                connectivity.requestSyncFromPhone(userInitiated: true)
            } label: {
                Group {
                    if connectivity.isSyncing {
                        HStack(spacing: 8) {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.white)
                                .frame(width: 16, height: 16)
                                .fixedSize()
                            Text("Syncing…")
                                .font(.system(.body, design: .rounded).weight(.semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("Refresh")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .padding(.top, 2)
        }
        .padding(.horizontal, 6)
    }

    // MARK: - Helpers

    private var syncFooterText: String {
        if let status = connectivity.syncStatusMessage {
            return status
        }
        if connectivity.pendingMutationCount > 0 {
            let count = connectivity.pendingMutationCount
            return count == 1 ? "1 change waiting for iPhone." : "\(count) changes waiting for iPhone."
        }
        let source = connectivity.syncSource.label
        if let updated = connectivity.lastUpdatedAt {
            return "\(source) · \(updated.formatted(date: .omitted, time: .shortened))."
        }
        return "Synced via \(source)."
    }

    private func accentFillColor(for snapshot: WatchSnapshot) -> Color {
        if let hex = snapshot.accentColorHex, !hex.isEmpty {
            return WatchColorHelper.color(fromHex: hex)
        }
        return .blue
    }

    private func accentForegroundColor(for snapshot: WatchSnapshot) -> Color {
        if let hex = snapshot.accentColorHex, !hex.isEmpty {
            return WatchColorHelper.contrastingForegroundColor(forHex: hex)
        }
        return .white
    }

    private func handleDeepLink(_ link: WatchDeepLink) {
        switch link {
        case .dashboard:
            navigationPath = []
        case .scope(let scope):
            navigationPath = [.scope(scope)]
        case .payable(let id):
            navigationPath = [.payable(id)]
        }
    }
}

#Preview {
    WatchDashboardView(pendingDeepLink: .constant(nil))
        .environment(WatchConnectivityManager.shared)
}
