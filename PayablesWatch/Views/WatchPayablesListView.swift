//
//  WatchPayablesListView.swift
//  PayablesWatch
//
//  Filtered watchOS list for This Week, This Month, All Active, Paused, and Completed.
//

import Foundation
import SwiftUI

struct WatchPayablesListView: View {
    @Environment(WatchConnectivityManager.self) private var connectivity
    let scope: WatchScope

    var body: some View {
        let now = Date()
        let snapshot = connectivity.effectiveSnapshot ?? WatchSnapshot()
        let prefs = snapshot.preferences
        let items = WatchSummaryCalculator.filter(snapshot.payables, scope: scope, today: now)

        List {
            if !items.isEmpty && (scope == .thisWeek || scope == .thisMonth || scope == .allActive) {
                let total = WatchSummaryCalculator.totalConvertedAmount(
                    for: items,
                    mainCurrency: snapshot.defaultCurrency,
                    ratesPerUSD: snapshot.liveRatesPerUSD,
                    today: now
                )
                let totalText = prefs.privacyMode.masksWatchApp
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : WatchSummaryCalculator.formatCurrency(total, currencyCode: snapshot.defaultCurrency)
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(scope == .allActive ? "Active Cycle Total" : "Due Total")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(totalText)
                                .font(.system(.headline, design: .rounded).weight(.bold))
                        }
                        Spacer()
                        WatchSolidCapsule(
                            text: "\(items.count)",
                            fillColor: accentFillColor(for: snapshot),
                            foregroundColor: accentForegroundColor(for: snapshot)
                        )
                    }
                    .padding(.vertical, 2)
                }
            }

            if items.isEmpty {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: scope.systemImage)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("No \(scope.title.lowercased()) bills")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                Section {
                    ForEach(items) { record in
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
                }
            }
        }
        .navigationTitle(scope.title)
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
}
