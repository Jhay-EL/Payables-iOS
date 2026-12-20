//
//  InsightsSummaryAndBannerSection.swift
//  Payables
//

import SwiftUI
import SwiftData

extension InsightsView {
    // MARK: - 1. Average Cost Summary Hero

    var summaryHeroSection: some View {
        let displayedAmount = (reduceMotion || hasAnimatedHeroAmount) ? averageCostAmount : 0.0
        let isVisible = reduceMotion || hasEnteredScreen

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(avgCostTimeframe.averageTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(fluidSpring, value: avgCostTimeframe)

                Text(CurrencyConverter.format(double: displayedAmount, currencyCode: defaultCurrency))
                    .appAmountFont(.largeTitle, weight: .bold)
                    .foregroundStyle(appearance.effectiveAccentColor)
                    .contentTransition(.numericText(value: displayedAmount))
                    .animation(heroCounterSpring, value: displayedAmount)
            }

            Picker("Average Cost Timeframe", selection: $avgCostTimeframe.animation(fluidSpring)) {
                ForEach(SpendingTimeframe.allCases) { tf in
                    Text(tf.displayName).tag(tf)
                }
            }
            .pickerStyle(.segmented)
        }
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? 0 : 10)
    }

    // MARK: - 2. Unconverted Rates Banner

    var unconvertedRatesBanner: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "info.circle.fill", tint: appearance.effectiveAccentColor)

            Text(
                unconvertedCount == 1
                    ? "Exchange rates unavailable for 1 payable; totals exclude unconverted amounts."
                    : "Exchange rates unavailable for \(unconvertedCount) payables; totals exclude unconverted amounts."
            )
            .font(.footnote)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeSeparatorAlignedToText()

            Button {
                Task { await exchangeService.refreshRates(baseCurrency: defaultCurrency) }
            } label: {
                Text(exchangeService.isRefreshing ? "Refreshing…" : "Retry")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(exchangeService.isRefreshing)
        }
    }

}
