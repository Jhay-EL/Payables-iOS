//
//  InsightsSavingsAndTopSection.swift
//  Payables
//

import SwiftUI
import SwiftData

extension InsightsView {
    // MARK: - 6. Savings & Expiring Soon

    var pausedSavingsRow: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "pause.fill", tint: .orange)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text("Saved by Pausing (\(pausedAndExpiring.pausedCount))")
                    .font(.body)
                    .foregroundStyle(.primary)

                let monthlyText = CurrencyConverter.format(
                    double: pausedAndExpiring.monthlySavedFromPaused,
                    currencyCode: defaultCurrency
                )
                let yearlyText = CurrencyConverter.format(
                    double: pausedAndExpiring.yearlySavedFromPaused,
                    currencyCode: defaultCurrency
                )
                Text("\(monthlyText)/mo (\(yearlyText)/yr)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)
        }
    }

    func expiringSoonRow(expiring: ExpiringPayableInfo) -> some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "calendar.badge.clock", tint: expiring.payable.color)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(expiring.payable.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(expiringDaysLabel(expiring.daysRemaining))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            if expiring.monthlyDropOff > 0.0 {
                let formatted = CurrencyConverter.format(
                    double: expiring.monthlyDropOff,
                    currencyCode: defaultCurrency
                )
                Text("-\(formatted)/mo")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(appearance.effectiveAccentColor)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
    }

    var pausedAndExpiringSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Savings & Expiring Soon")
                .font(.headline)

            cardContainer {
                VStack(alignment: .leading, spacing: 14) {
                    if pausedAndExpiring.pausedCount > 0 {
                        pausedSavingsRow
                    }

                    if pausedAndExpiring.pausedCount > 0 && !pausedAndExpiring.expiringSoon.isEmpty {
                        Divider()
                    }

                    if !pausedAndExpiring.expiringSoon.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Ending Within 90 Days", systemImage: "calendar.badge.clock")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            ForEach(pausedAndExpiring.expiringSoon) { expiring in
                                NavigationLink {
                                    PayableDetailView(payable: expiring.payable)
                                } label: {
                                    HStack(spacing: 10) {
                                        expiringSoonRow(expiring: expiring)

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

    func expiringDaysLabel(_ days: Int) -> String {
        switch days {
        case 0: return "Ends today"
        case 1: return "Ends tomorrow"
        default: return "Ends in \(days) days"
        }
    }

    // MARK: - 7. Top 5 Most Expensive

    var topFiveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top 5 Most Expensive")
                .font(.headline)

            cardContainer {
                if topFivePayables.isEmpty {
                    emptyCardState(
                        icon: "trophy",
                        message: "No data available."
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(topFivePayables.enumerated()), id: \.element.id) { index, ranked in
                            NavigationLink {
                                PayableDetailView(payable: ranked.payable)
                            } label: {
                                HStack(spacing: 10) {
                                    topFiveRowContent(ranked: ranked, rank: index + 1)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .desktopHoverCard(cornerRadius: 10)

                            if index < topFivePayables.count - 1 {
                                Divider()
                                    .padding(.leading, 57)
                            }
                        }
                    }
                }
            }
        }
    }

    func topFiveRowContent(ranked: RankedPayable, rank: Int) -> some View {
        let payable = ranked.payable
        let rankColor: Color = switch rank {
        case 1: Color(hex: "#D4AF37")
        case 2: Color(hex: "#8E8E93")
        case 3: Color(hex: "#B87333")
        default: .secondary
        }

        let formattedRankedCost = CurrencyConverter.format(
            double: ranked.rankedCost,
            currencyCode: defaultCurrency
        )
        let primaryCostText: String = switch ranked.costType {
        case .annualized: "\(formattedRankedCost)/yr"
        case .remaining: "\(formattedRankedCost) remaining"
        case .oneTime: "\(formattedRankedCost) one-time"
        }

        let cycleAmountInMain = SpendingInsightsCalculator.resolvedMainCurrencyAmount(
            for: payable,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        let cycleAmountDisplay: String? = if payable.isRecurring &&
            (ranked.costType != .annualized || payable.billingCycle != .yearly) {
            if let amt = cycleAmountInMain {
                "\(CurrencyConverter.format(double: amt, currencyCode: defaultCurrency))/\(payable.billingCycle.shortLabel)"
            } else {
                "\(payable.formattedAmount)/\(payable.billingCycle.shortLabel)"
            }
        } else {
            nil
        }

        return HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeTextBadge(text: "#\(rank)", tint: rankColor)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(payable.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(buildTopFiveSubtitle(for: payable))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(primaryCostText)
                    .appAmountFont(.body, weight: .regular)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: true, vertical: false)

                if let cycleAmountDisplay {
                    Text(cycleAmountDisplay)
                        .appAmountFont(.caption, weight: .regular)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .layoutPriority(1)
        }
    }

    func buildTopFiveSubtitle(for payable: Payable) -> String {
        let plan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !payable.isRecurring {
            return plan.isEmpty ? "One-time" : "\(plan) · One-time"
        }
        let cycle = payable.billingCycle.displayName
        if plan.isEmpty || plan.caseInsensitiveCompare(cycle) == .orderedSame {
            return cycle
        }
        return "\(plan) · \(cycle)"
    }

}
