//
//  PayablesIntentSnippets.swift
//  Payables
//
//  Apple-native SwiftUI snippet cards rendered inline by Siri and Apple Shortcuts
//  without launching the full Payables app.
//

import SwiftUI

// MARK: - Upcoming Payables Siri Snippet

struct UpcomingPayablesSnippetView: View {
    let timeframeTitle: String
    let items: [PayableIntentSnapshot]
    let formattedTotal: String
    let unconvertedCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(timeframeTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(items.isEmpty ? "All caught up" : "\(items.count) \(items.count == 1 ? "payable" : "payables")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if !items.isEmpty {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(formattedTotal)
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        if unconvertedCount > 0 {
                            Text("+\(unconvertedCount) unconverted")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("No payables match this timeframe.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                Divider()

                VStack(spacing: 10) {
                    ForEach(Array(items.prefix(4)), id: \.id) { item in
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(hex: item.hexColor).opacity(0.18))
                                    .frame(width: 30, height: 30)
                                Image(systemName: item.iconName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(hex: item.hexColor))
                            }

                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(item.relativeDueDate)
                                    .font(.caption)
                                    .foregroundStyle(item.isOverdue ? Color.red : Color.secondary)
                            }

                            Spacer(minLength: 8)

                            Text(item.formattedAmount)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }

                    if items.count > 4 {
                        Text("+\(items.count - 4) more in Payables")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Spending Summary Siri Snippet

struct SpendingSummarySnippetView: View {
    let summary: SpendingSummarySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Spending Summary", systemImage: "chart.pie.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(summary.activeCount) active")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
            }

            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(summary.formattedMonthlyTotal)
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("Yearly")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(summary.formattedYearlyTotal)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                if summary.dueThisWeekCount > 0 {
                    Label(
                        "\(summary.dueThisWeekCount) due this week (\(summary.formattedDueThisWeekTotal))",
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.caption)
                    .foregroundStyle(.primary)
                } else {
                    Label("Nothing due this week", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Spacer()

                if summary.overdueCount > 0 {
                    Text("\(summary.overdueCount) overdue")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Single Payable Status Siri Snippet

struct PayableStatusSnippetView: View {
    let snapshot: PayableIntentSnapshot
    var actionBannerText: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let actionBannerText {
                Label(actionBannerText, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: snapshot.hexColor).opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: snapshot.iconName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(hex: snapshot.hexColor))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(snapshot.isRecurring ? snapshot.billingCycle.displayName : "One-time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Text(snapshot.formattedAmount)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.isFinished ? "Status" : "Next Due")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(
                        snapshot.isFinished
                            ? "Completed"
                            : "\(snapshot.nextDueDate.formatted(date: .abbreviated, time: .omitted)) (\(snapshot.relativeDueDate))"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(snapshot.isOverdue ? Color.red : Color.primary)
                }

                Spacer()

                if !snapshot.paymentMethodName.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Payment")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(snapshot.paymentMethodName)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(16)
    }
}
