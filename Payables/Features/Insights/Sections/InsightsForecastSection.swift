//
//  InsightsForecastSection.swift
//  Payables
//

import SwiftUI
import SwiftData
import Charts

extension InsightsView {
    // MARK: - 4. Spending Forecast

    var spendingForecastSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spending Forecast")
                .font(.headline)
                .frame(minHeight: 22, alignment: .bottomLeading)

            cardContainer {
                if activePayables.isEmpty {
                    emptyCardState(
                        icon: "calendar.badge.clock",
                        message: "No active payables to forecast."
                    )
                } else {
                    forecastCardBody
                        .padding(16)
                }
            }
        }
    }

    var forecastCardBody: some View {
        let today = Date()
        let nextMonthDate = Calendar.current.date(byAdding: .month, value: 1, to: today) ?? today
        let thisMonthShort = today.formatted(.dateTime.month(.abbreviated))
        let nextMonthFull = nextMonthDate.formatted(.dateTime.month(.wide))
        let maxForecast = max(
            forecast.forecast3Months,
            forecast.forecast6Months,
            forecast.forecast1Year,
            1.0
        )

        return VStack(alignment: .leading, spacing: 16) {
            // Cash-flow callout tiles
            HStack(spacing: 10) {
                calloutTile(
                    label: "Rest of \(thisMonthShort)",
                    amount: forecast.dueRemainingThisMonth
                )
                calloutTile(
                    label: nextMonthFull,
                    amount: forecast.dueNextMonth
                )
            }

            // Horizontal horizon bars with staggered spring animations
            VStack(spacing: 10) {
                forecastHorizonBar(
                    label: "3M",
                    ratio: animateForecastBars ? (forecast.forecast3Months / maxForecast) : 0,
                    hasAmount: forecast.forecast3Months > 0,
                    color: .teal,
                    delay: 0.0
                )
                forecastHorizonBar(
                    label: "6M",
                    ratio: animateForecastBars ? (forecast.forecast6Months / maxForecast) : 0,
                    hasAmount: forecast.forecast6Months > 0,
                    color: .indigo,
                    delay: 0.07
                )
                forecastHorizonBar(
                    label: "1Y",
                    ratio: animateForecastBars ? (forecast.forecast1Year / maxForecast) : 0,
                    hasAmount: forecast.forecast1Year > 0,
                    color: appearance.effectiveAccentColor,
                    delay: 0.14
                )
            }
            .task(id: hasEnteredScreen) {
                guard hasEnteredScreen, !animateForecastBars else { return }
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(70))
                }
                guard !Task.isCancelled else { return }
                animateForecastBars = true
            }

            // Period summary rows with trend indicators
            VStack(spacing: 10) {
                forecastPeriodRow(
                    label: "Next 3 Months",
                    amount: forecast.forecast3Months,
                    trend: forecast.trend3Months,
                    color: .teal
                )
                forecastPeriodRow(
                    label: "Next 6 Months",
                    amount: forecast.forecast6Months,
                    trend: forecast.trend6Months,
                    color: .indigo
                )
                forecastPeriodRow(
                    label: "Next 1 Year",
                    amount: forecast.forecast1Year,
                    trend: forecast.trend1Year,
                    color: appearance.effectiveAccentColor
                )
            }

            if !forecast.monthlyTimeline.isEmpty {
                Divider()
                monthlyCashFlowTimelineView(timeline: forecast.monthlyTimeline)
            }
        }
    }

    func calloutTile(label: String, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .appAmountFont(.headline, weight: .semibold)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .contentTransition(.numericText(value: amount))
                .animation(fluidSpring, value: amount)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(nestedTileBackground(cornerRadius: 12))
    }

    func forecastHorizonBar(
        label: String,
        ratio: Double,
        hasAmount: Bool,
        color: Color,
        delay: Double
    ) -> some View {
        let clamped = min(max(ratio, 0), 1)
        let visualRatio = (hasAmount && clamped > 0) ? max(0.03, clamped) : clamped

        return HStack(spacing: 10) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055))

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.72), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * visualRatio)
                        .animation(barSpring(delay: reduceMotion ? 0 : delay), value: visualRatio)
                }
            }
            .frame(height: 22)
        }
    }

    func forecastPeriodRow(
        label: String,
        amount: Double,
        trend: ForecastTrend,
        color: Color
    ) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 12, height: 12)

            Text(label)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            trendBadge(for: trend)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .appAmountFont(.body, weight: .regular)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .contentTransition(.numericText(value: amount))
                .animation(fluidSpring, value: amount)
        }
    }

    func trendBadge(for trend: ForecastTrend) -> some View {
        let iconName: String
        let tint: Color
        let label: String
        switch trend {
        case .up:
            iconName = "arrow.up.right"
            tint = .red
            label = "Trending up"
        case .down:
            iconName = "arrow.down.right"
            tint = appearance.effectiveAccentColor
            label = "Trending down"
        case .stable:
            iconName = "arrow.right"
            tint = .secondary
            label = "Stable"
        }

        return Image(systemName: iconName)
            .font(.caption.weight(.bold))
            .foregroundStyle(tint)
            .accessibilityLabel(label)
    }

    func monthlyCashFlowTimelineView(timeline: [MonthlyCashFlowPoint]) -> some View {
        let maxAmount = timeline.map(\.amount).max() ?? 0.0
        let peakPoint = timeline.max { $0.amount < $1.amount }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("12-Month Cash Flow")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 8)

                if let peak = peakPoint, peak.amount > 0.0 {
                    Text("Peak: \(peak.month.shortMonthLabel()) (\(CurrencyConverter.format(double: peak.amount, currencyCode: defaultCurrency)))")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .layoutPriority(1)
                }
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(timeline.enumerated()), id: \.element.id) { index, point in
                    let isPeak = peakPoint?.month == point.month && point.amount > 0.0
                    let isSelected = selectedCashFlowMonth == point.month
                    let fraction = maxAmount > 0.0 ? min(max(point.amount / maxAmount, 0.06), 1.0) : 0.06
                    let barHeight = animateCashFlowBars ? (58 * fraction) : 4

                    Button {
                        withAnimation(fluidSpring) {
                            selectedCashFlowMonth = isSelected ? nil : point.month
                        }
                    } label: {
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                Color.clear.frame(height: 58)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? appearance.effectiveAccentColor
                                            : (isPeak ? appearance.effectiveAccentColor : appearance.effectiveAccentColor.opacity(0.38))
                                    )
                                    .overlay {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
                                        }
                                    }
                                    .frame(height: barHeight)
                                    .scaleEffect(isSelected ? 1.04 : 1.0, anchor: .bottom)
                                    .animation(
                                        barSpring(delay: reduceMotion ? 0 : Double(index) * 0.02),
                                        value: animateCashFlowBars
                                    )
                                    .animation(fluidSpring, value: isSelected)
                            }

                            Text(point.month.narrowMonthLabel())
                                .font(.caption2.weight(isPeak || isSelected ? .bold : .regular))
                                .foregroundStyle(isPeak || isSelected ? appearance.effectiveAccentColor : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(point.month.shortMonthLabel()): \(CurrencyConverter.format(double: point.amount, currencyCode: defaultCurrency))")
                    .accessibilityLabel("\(point.month.shortMonthLabel()), \(CurrencyConverter.format(double: point.amount, currencyCode: defaultCurrency))")
                }
            }
            .task(id: hasEnteredScreen) {
                guard hasEnteredScreen, !animateCashFlowBars else { return }
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(120))
                }
                guard !Task.isCancelled else { return }
                animateCashFlowBars = true
            }

            if let selected = selectedCashFlowMonth,
               let point = timeline.first(where: { $0.month == selected }) {
                HStack(spacing: 8) {
                    Text(point.month.fullMonthYearLabel())
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(CurrencyConverter.format(double: point.amount, currencyCode: defaultCurrency)) · \(point.paymentCount) \(point.paymentCount == 1 ? "payment" : "payments")")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(nestedTileBackground(cornerRadius: 8))
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }

}
