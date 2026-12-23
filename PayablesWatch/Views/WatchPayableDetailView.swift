//
//  WatchPayableDetailView.swift
//  PayablesWatch
//
//  Single-payable wrist view with full status, converted amount, one-tap
//  Mark Paid confirmation (previewing next due date), Pause/Resume, and Finish.
//

import Foundation
import SwiftUI

struct WatchPayableDetailView: View {
    @Environment(WatchConnectivityManager.self) private var connectivity
    let payableID: UUID

    @State private var showingMarkPaidConfirmation = false

    var body: some View {
        let now = Date()
        let snapshot = connectivity.effectiveSnapshot ?? WatchSnapshot()

        if let record = snapshot.payables.first(where: { $0.id == payableID }) {
            detailContent(record: record, snapshot: snapshot, today: now)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.questionmark")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("Payable not found")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Details")
        }
    }

    private func detailContent(
        record: WatchPayableRecord,
        snapshot: WatchSnapshot,
        today: Date
    ) -> some View {
        let prefs = snapshot.preferences
        let hideAmounts = prefs.privacyMode.masksWatchApp
        let nativeAmount = hideAmounts
            ? WatchSummaryCalculator.maskedAmountPlaceholder
            : WatchSummaryCalculator.formattedNativeAmount(for: record, asOf: today)
        let convertedSubtitle: String? = (hideAmounts || !prefs.showConvertedAmounts)
            ? nil
            : WatchSummaryCalculator.convertedAmountString(
                for: record,
                targetCurrency: snapshot.defaultCurrency,
                ratesPerUSD: snapshot.liveRatesPerUSD,
                today: today
            )
        let nextAfterPayment = WatchSummaryCalculator.previewNextDueDateAfterPayment(for: record)
        let isPaidCurrentCycle = WatchSummaryCalculator.isPaidForCurrentCycle(record, today: today)

        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Header
                HStack(spacing: 10) {
                    WatchPayableIconBadge(
                        iconName: record.iconName,
                        hexColor: record.displayHexColor,
                        customIconKey: record.customIconKey,
                        needsLightBacking: record.iconNeedsLightBacking,
                        showCustomIcon: prefs.showCustomIcons,
                        iconRevision: connectivity.iconRevision,
                        size: 36
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.title)
                            .font(.system(.headline, design: .rounded))
                            .lineLimit(2)
                        if !record.planDetails.isEmpty {
                            Text(record.planDetails)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                // Amount & Status Pill
                VStack(alignment: .leading, spacing: 4) {
                    Text(nativeAmount)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)

                    if let convertedSubtitle {
                        Text(convertedSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    WatchDueStatusPill(record: record, today: today)
                        .padding(.top, 2)
                }

                // Primary Action: Mark Paid (hidden once current cycle is already paid)
                if record.isActive && !isPaidCurrentCycle {
                    Button {
                        if prefs.confirmMarkPaid {
                            showingMarkPaidConfirmation = true
                        } else {
                            connectivity.performMutation(.markAsPaid, for: record.id)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Mark Paid")
                                .lineLimit(1)
                        }
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 10)
                        .background(Color.green, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .confirmationDialog(
                        "Mark \(record.title) paid?",
                        isPresented: $showingMarkPaidConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Mark Paid") {
                            connectivity.performMutation(.markAsPaid, for: record.id)
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        if let nextAfterPayment {
                            Text("Advances to \(nextAfterPayment.formatted(date: .abbreviated, time: .omitted)).")
                        } else {
                            Text("Marks this bill as completed.")
                        }
                    }
                } else if isPaidCurrentCycle {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Paid · Next \(record.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                            .lineLimit(1)
                    }
                    .font(.system(.caption2, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 9)
                    .background(Color.green, in: Capsule())
                }

                // Compact Metadata
                VStack(alignment: .leading, spacing: 6) {
                    if record.isFinished {
                        metadataRow("Ended", value: (record.endDate ?? record.nextDueDate).formatted(date: .abbreviated, time: .omitted))
                    } else {
                        metadataRow(
                            record.isRecurring ? "Next Due" : "Due Date",
                            value: record.nextDueDate.formatted(date: .abbreviated, time: .omitted)
                        )
                    }
                    if let paidThrough = record.paidThroughDate {
                        metadataRow("Paid", value: paidThrough.formatted(date: .abbreviated, time: .omitted))
                    }
                    metadataRow("Cycle", value: record.isRecurring ? record.billingCycle.displayName : "One-time")
                    if let category = record.categoryName, !category.isEmpty {
                        metadataRow("Category", value: category)
                    }
                    if let method = record.paymentMethodName, !method.isEmpty {
                        metadataRow("Method", value: method)
                    }
                    if !record.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Notes")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(record.notes)
                                .font(.caption2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.vertical, 4)

                // Secondary Actions
                if prefs.showSecondaryActions {
                    VStack(alignment: .center, spacing: 6) {
                        if !record.isFinished {
                            Button {
                                connectivity.performMutation(.togglePause, for: record.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: record.isPaused ? "play.fill" : "pause.fill")
                                    Text(record.isPaused ? "Resume" : "Pause")
                                        .lineLimit(1)
                                }
                                .font(.system(.footnote, design: .rounded).weight(.medium))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 9)
                                .background(Color(white: 0.20), in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            connectivity.performMutation(.toggleFinished, for: record.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: record.isFinished ? "arrow.uturn.backward" : "checkmark.seal.fill")
                                Text(record.isFinished ? "Reopen" : "Mark Finished")
                                    .lineLimit(1)
                            }
                            .font(.system(.footnote, design: .rounded).weight(.medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 9)
                            .background(Color(white: 0.20), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }

                if connectivity.pendingMutationCount > 0 {
                    Text("Syncs automatically with iPhone.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func metadataRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value)
                .font(.caption2.weight(.medium))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }
}
