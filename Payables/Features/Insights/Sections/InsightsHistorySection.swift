//
//  InsightsHistorySection.swift
//  Payables
//

import SwiftUI
import SwiftData

extension InsightsView {
    // MARK: - 5. Spending History & Recent Price Changes

    var spendingHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spending History")
                .font(.headline)

            cardContainer {
                VStack(alignment: .leading, spacing: 12) {
                    historySummaryBody

                    if !recentPriceChanges.isEmpty {
                        Divider()

                        Text("Recent Price Changes")
                            .font(.subheadline.weight(.semibold))

                        VStack(spacing: 8) {
                            ForEach(recentPriceChanges) { change in
                                NavigationLink {
                                    PayableDetailView(payable: change.payable)
                                } label: {
                                    HStack(spacing: 10) {
                                        recentPriceChangeRow(change: change)
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    var historySummaryBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                historyMetricTile(label: "This Month", amount: historicalSummary.paidThisMonth)
                historyMetricTile(label: "Year-to-Date", amount: historicalSummary.paidYearToDate)
                historyMetricTile(label: "All Time", amount: historicalSummary.paidAllTime)
            }

            Text(
                historicalSummary.totalPaymentsCount == 1
                    ? "Across 1 recorded payment (incl. paused & finished)"
                    : "Across \(historicalSummary.totalPaymentsCount) recorded payments (incl. paused & finished)"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    func recentPriceChangeRow(change: PriceChangeInsight) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(change.payable.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                let prevText = CurrencyConverter.format(
                    double: change.previousAmount,
                    currencyCode: change.previousCurrency
                )
                let newText = CurrencyConverter.format(
                    double: change.newAmount,
                    currencyCode: change.newCurrency
                )
                let dateText = change.effectiveDate.formatted(date: .abbreviated, time: .omitted)

                Text("\(prevText) → \(newText) · \(dateText)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let delta = change.deltaInMainCurrency {
                let sign = delta >= 0.0 ? "+" : "-"
                let formattedDelta = CurrencyConverter.format(
                    double: abs(delta),
                    currencyCode: defaultCurrency
                )
                Text("\(sign)\(formattedDelta)/\(change.billingCycleShortLabel)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(delta >= 0.0 ? Color.red : appearance.effectiveAccentColor)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
    }

    func historyMetricTile(label: String, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .appAmountFont(.subheadline, weight: .semibold)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .contentTransition(.numericText(value: amount))
                .animation(fluidSpring, value: amount)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        .background(nestedTileBackground(cornerRadius: 12))
    }

}
