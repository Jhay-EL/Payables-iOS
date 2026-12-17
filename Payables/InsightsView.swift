//
//  InsightsView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData
import Charts

private struct BreakdownDisplayItem: Identifiable {
    var id: String { key }
    let key: String
    let displayName: String
    let amount: Double
    let color: Color
    let percentage: Int
}

struct InsightsView: View {
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"

    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    var embedInNavigationStack: Bool = true

    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var avgCostTimeframe: SpendingTimeframe = .monthly
    @State private var spendingTimeframe: SpendingTimeframe = .monthly
    @State private var breakdownDimension: BreakdownDimension = .category
    @State private var expandedBreakdownKey: String? = nil
    @State private var selectedCashFlowMonth: InsightsYearMonth? = nil
    @State private var animateForecastBars: Bool = false
    @State private var containerWidth: CGFloat = 0

    private static let fallbackPalette: [Color] = [
        Color(hex: "#42A5F5"),
        Color(hex: "#66BB6A"),
        Color(hex: "#FFA726"),
        Color(hex: "#AB47BC"),
        Color(hex: "#26A69A"),
        Color(hex: "#EC407A"),
        Color(hex: "#7E57C2")
    ]

    // MARK: - Derived Insights Data

    private var liveRates: [String: Double]? {
        exchangeService.ratesPerUSD.isEmpty ? nil : exchangeService.ratesPerUSD
    }

    private var activePayables: [Payable] {
        allPayables.filter { $0.isActive }
    }

    private var averageCostAmount: Double {
        SpendingInsightsCalculator.averageCost(
            activePayables: activePayables,
            timeframe: avgCostTimeframe,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var unconvertedCount: Int {
        SpendingInsightsCalculator.countUnconvertedPayables(
            payables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var breakdownItems: [BreakdownDisplayItem] {
        let map = SpendingInsightsCalculator.calculateBreakdown(
            activePayables: activePayables,
            dimension: breakdownDimension,
            timeframe: spendingTimeframe,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        let sorted = map.filter { $0.value > 0.0 }.sorted { $0.value > $1.value }
        let total = sorted.reduce(0.0) { $0 + $1.value }

        return sorted.enumerated().map { index, entry in
            let (displayName, color) = resolveBreakdownDisplay(rawKey: entry.key, index: index)
            let pct = total > 0.0 ? Int(((entry.value / total) * 100.0).rounded()) : 0
            return BreakdownDisplayItem(
                key: entry.key,
                displayName: displayName,
                amount: entry.value,
                color: color,
                percentage: pct
            )
        }
    }

    private var forecast: SpendingForecast {
        SpendingInsightsCalculator.calculateSpendingForecast(
            activePayables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var historicalSummary: HistoricalSpendSummary {
        SpendingInsightsCalculator.calculateHistoricalSpend(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var recentPriceChanges: [PriceChangeInsight] {
        SpendingInsightsCalculator.extractRecentPriceChanges(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            limit: 5,
            liveRatesPerUSD: liveRates
        )
    }

    private var pausedAndExpiring: PausedAndExpiringSummary {
        SpendingInsightsCalculator.calculatePausedAndExpiring(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var topFivePayables: [RankedPayable] {
        SpendingInsightsCalculator.topExpensivePayables(
            activePayables: activePayables,
            limit: 5,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    private var useTwoColumnLayout: Bool {
        containerWidth >= 760
    }

    // MARK: - Body

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    insightsScrollContent
                }
            } else {
                insightsScrollContent
            }
        }
        .task(id: defaultCurrency) {
            if unconvertedCount > 0 {
                await exchangeService.ensureRatesLoaded()
            }
        }
        .onChange(of: breakdownDimension) { _, _ in
            expandedBreakdownKey = nil
        }
        .onChange(of: spendingTimeframe) { _, _ in
            expandedBreakdownKey = nil
        }
    }

    private var insightsScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                summaryHeroSection
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)

                if unconvertedCount > 0 {
                    unconvertedRatesBanner
                }

                if useTwoColumnLayout {
                    HStack(alignment: .top, spacing: 20) {
                        spendingBreakdownSection
                            .frame(maxWidth: .infinity)
                        spendingForecastSection
                            .frame(maxWidth: .infinity)
                    }

                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 24) {
                            spendingHistorySection
                            if pausedAndExpiring.pausedCount > 0 || !pausedAndExpiring.expiringSoon.isEmpty {
                                pausedAndExpiringSection
                            }
                        }
                        .frame(maxWidth: .infinity)

                        topFiveSection
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    spendingBreakdownSection
                    spendingForecastSection
                    spendingHistorySection

                    if pausedAndExpiring.pausedCount > 0 || !pausedAndExpiring.expiringSoon.isEmpty {
                        pausedAndExpiringSection
                    }

                    topFiveSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            containerWidth = newWidth
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
        .navigationTitle("Insights")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }

    // MARK: - 1. Average Cost Summary Hero

    private var summaryHeroSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(avgCostTimeframe.averageTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(CurrencyConverter.format(double: averageCostAmount, currencyCode: defaultCurrency))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: averageCostAmount)
            }

            Picker("Average Cost Timeframe", selection: $avgCostTimeframe) {
                ForEach(SpendingTimeframe.allCases) { tf in
                    Text(tf.displayName).tag(tf)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - 2. Unconverted Rates Banner

    private var unconvertedRatesBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle.fill")
                .font(.body)
                .foregroundStyle(Color.accentColor)

            Text(
                unconvertedCount == 1
                    ? "Exchange rates unavailable for 1 payable; totals exclude unconverted amounts."
                    : "Exchange rates unavailable for \(unconvertedCount) payables; totals exclude unconverted amounts."
            )
            .font(.caption)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task { await exchangeService.refreshRates() }
            } label: {
                Text(exchangeService.isRefreshing ? "Refreshing…" : "Retry")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(exchangeService.isRefreshing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.accentColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 3. Spending Breakdown

    private var spendingBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spending Breakdown")
                        .font(.headline)

                    Text("\(spendingTimeframe.displayName) · By \(breakdownDimension.label)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Menu {
                    ForEach(SpendingTimeframe.allCases) { tf in
                        Button {
                            spendingTimeframe = tf
                        } label: {
                            if spendingTimeframe == tf {
                                Label(tf.displayName, systemImage: "checkmark")
                            } else {
                                Text(tf.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(spendingTimeframe.displayName)
                            .font(.caption.weight(.semibold))
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                    }
                    .foregroundStyle(Color.accentColor)
                }
            }

            Picker("Breakdown Dimension", selection: $breakdownDimension) {
                ForEach(BreakdownDimension.allCases) { dim in
                    Text(dim.label).tag(dim)
                }
            }
            .pickerStyle(.segmented)

            cardContainer {
                if breakdownItems.isEmpty {
                    emptyCardState(
                        icon: "chart.bar",
                        message: "No recurring spending data available."
                    )
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        let maxVal = breakdownItems.map(\.amount).max() ?? 0.0
                        let showDecimals = maxVal > 0.0 && maxVal < 10.0

                        Chart(breakdownItems) { item in
                            BarMark(
                                x: .value("Group", item.displayName),
                                y: .value("Amount", item.amount)
                            )
                            .foregroundStyle(item.color.gradient)
                            .cornerRadius(6)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { value in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    .foregroundStyle(Color.secondary.opacity(0.25))
                                AxisValueLabel {
                                    if let num = value.as(Double.self) {
                                        Text(
                                            CurrencyConverter.format(
                                                double: num,
                                                currencyCode: defaultCurrency,
                                                showDecimals: showDecimals
                                            )
                                        )
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { value in
                                AxisValueLabel {
                                    if let label = value.as(String.self) {
                                        Text(label)
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(height: 190)

                        VStack(spacing: 4) {
                            ForEach(breakdownItems) { item in
                                breakdownRow(item: item)
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func breakdownRow(item: BreakdownDisplayItem) -> some View {
        let isExpanded = expandedBreakdownKey == item.key
        let matchingPayables = isExpanded
            ? SpendingInsightsCalculator.payablesMatchingBreakdownKey(
                activePayables: activePayables,
                dimension: breakdownDimension,
                key: item.key,
                mainCurrency: defaultCurrency,
                liveRatesPerUSD: liveRates
            )
            : []

        return VStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    expandedBreakdownKey = isExpanded ? nil : item.key
                }
            } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(item.color)
                        .frame(width: 12, height: 12)

                    Text(item.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text("\(CurrencyConverter.format(double: item.amount, currencyCode: defaultCurrency)) (\(item.percentage)%)")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && !matchingPayables.isEmpty {
                VStack(spacing: 4) {
                    ForEach(matchingPayables) { payable in
                        let converted = SpendingInsightsCalculator.resolvedMainCurrencyAmount(
                            for: payable,
                            mainCurrency: defaultCurrency,
                            liveRatesPerUSD: liveRates
                        )
                        let scaledConverted = converted.map {
                            SpendingInsightsCalculator.scaleAmountForTimeframe(
                                amountValue: $0,
                                billingCycle: payable.billingCycle,
                                timeframe: spendingTimeframe,
                                isRecurring: payable.isRecurring
                            )
                        }
                        let displayAmountText = if let scaledConverted {
                            CurrencyConverter.format(double: scaledConverted, currencyCode: defaultCurrency)
                        } else {
                            payable.formattedAmount
                        }

                        NavigationLink {
                            PayableDetailView(payable: payable)
                        } label: {
                            HStack(spacing: 8) {
                                Text(payable.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                Spacer()

                                Text(displayAmountText)
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.accentColor)

                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .background(Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 20)
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - 4. Spending Forecast

    private var spendingForecastSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spending Forecast")
                .font(.headline)

            cardContainer {
                if activePayables.isEmpty {
                    emptyCardState(
                        icon: "calendar.badge.clock",
                        message: "No active payables to forecast."
                    )
                } else {
                    let today = Date()
                    let nextMonthDate = Calendar.current.date(byAdding: .month, value: 1, to: today) ?? today
                    let thisMonthShort = today.formatted(.dateTime.month(.abbreviated))
                    let nextMonthFull = nextMonthDate.formatted(.dateTime.month(.wide))

                    VStack(alignment: .leading, spacing: 16) {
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

                        // Horizontal horizon bars
                        let maxForecast = max(
                            forecast.forecast3Months,
                            forecast.forecast6Months,
                            forecast.forecast1Year,
                            1.0
                        )
                        VStack(spacing: 10) {
                            forecastHorizonBar(
                                label: "3M",
                                ratio: animateForecastBars ? (forecast.forecast3Months / maxForecast) : 0,
                                color: .teal
                            )
                            forecastHorizonBar(
                                label: "6M",
                                ratio: animateForecastBars ? (forecast.forecast6Months / maxForecast) : 0,
                                color: .indigo
                            )
                            forecastHorizonBar(
                                label: "1Y",
                                ratio: animateForecastBars ? (forecast.forecast1Year / maxForecast) : 0,
                                color: .accentColor
                            )
                        }
                        .onAppear {
                            withAnimation(.easeOut(duration: 0.7)) {
                                animateForecastBars = true
                            }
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
                                color: .accentColor
                            )
                        }

                        if !forecast.monthlyTimeline.isEmpty {
                            Divider()
                            monthlyCashFlowTimelineView(timeline: forecast.monthlyTimeline)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func calloutTile(label: String, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func forecastHorizonBar(label: String, ratio: Double, color: Color) -> some View {
        let clamped = min(max(ratio, 0), 1)
        return HStack(spacing: 10) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColorOrUIColor: .systemGroupedBackground))

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.7), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * clamped)
                }
            }
            .frame(height: 22)
        }
    }

    private func forecastPeriodRow(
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
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer()

            trendBadge(for: trend)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }

    private func trendBadge(for trend: ForecastTrend) -> some View {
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
            tint = .accentColor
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

    private func monthlyCashFlowTimelineView(timeline: [MonthlyCashFlowPoint]) -> some View {
        let maxAmount = timeline.map(\.amount).max() ?? 0.0
        let peakPoint = timeline.max { $0.amount < $1.amount }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("12-Month Cash Flow")
                    .font(.subheadline.weight(.semibold))

                Spacer()

                if let peak = peakPoint, peak.amount > 0.0 {
                    Text("Peak: \(peak.month.shortMonthLabel()) (\(CurrencyConverter.format(double: peak.amount, currencyCode: defaultCurrency)))")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                }
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(timeline) { point in
                    let isPeak = peakPoint?.month == point.month && point.amount > 0.0
                    let isSelected = selectedCashFlowMonth == point.month
                    let fraction = maxAmount > 0.0 ? min(max(point.amount / maxAmount, 0.06), 1.0) : 0.06

                    Button {
                        withAnimation(.snappy) {
                            selectedCashFlowMonth = isSelected ? nil : point.month
                        }
                    } label: {
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                Color.clear.frame(height: 58)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? Color.accentColor
                                            : (isPeak ? Color.accentColor : Color.accentColor.opacity(0.38))
                                    )
                                    .overlay {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
                                        }
                                    }
                                    .frame(height: 58 * fraction)
                            }

                            Text(point.month.narrowMonthLabel())
                                .font(.caption2.weight(isPeak || isSelected ? .bold : .regular))
                                .foregroundStyle(isPeak || isSelected ? Color.accentColor : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let selected = selectedCashFlowMonth,
               let point = timeline.first(where: { $0.month == selected }) {
                HStack {
                    Text(point.month.fullMonthYearLabel())
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(CurrencyConverter.format(double: point.amount, currencyCode: defaultCurrency)) · \(point.paymentCount) \(point.paymentCount == 1 ? "payment" : "payments")")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .transition(.opacity)
            }
        }
    }

    // MARK: - 5. Spending History & Recent Price Changes

    private var spendingHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spending History")
                .font(.headline)

            cardContainer {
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
                    .font(.caption)
                    .foregroundStyle(.secondary)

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
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(change.payable.title)
                                                .font(.subheadline.weight(.medium))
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
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        if let delta = change.deltaInMainCurrency {
                                            let sign = delta >= 0.0 ? "+" : "-"
                                            let formattedDelta = CurrencyConverter.format(
                                                double: abs(delta),
                                                currencyCode: defaultCurrency
                                            )
                                            Text("\(sign)\(formattedDelta)/\(change.billingCycleShortLabel)")
                                                .font(.caption.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(delta >= 0.0 ? Color.red : Color.accentColor)
                                        }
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

    private func historyMetricTile(label: String, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(CurrencyConverter.format(double: amount, currencyCode: defaultCurrency))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(Color(nsColorOrUIColor: .systemGroupedBackground).opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 6. Savings & Expiring Soon

    private var pausedAndExpiringSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Savings & Expiring Soon")
                .font(.headline)

            cardContainer {
                VStack(alignment: .leading, spacing: 14) {
                    if pausedAndExpiring.pausedCount > 0 {
                        HStack(spacing: 12) {
                            Image(systemName: "pause.circle")
                                .font(.title3)
                                .foregroundStyle(.orange)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Saved by Pausing (\(pausedAndExpiring.pausedCount))")
                                    .font(.subheadline.weight(.semibold))

                                let monthlyText = CurrencyConverter.format(
                                    double: pausedAndExpiring.monthlySavedFromPaused,
                                    currencyCode: defaultCurrency
                                )
                                let yearlyText = CurrencyConverter.format(
                                    double: pausedAndExpiring.yearlySavedFromPaused,
                                    currencyCode: defaultCurrency
                                )
                                Text("\(monthlyText)/mo (\(yearlyText)/yr)")
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.orange)
                            }

                            Spacer()
                        }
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
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(expiring.payable.title)
                                                .font(.subheadline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)

                                            Text(expiringDaysLabel(expiring.daysRemaining))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        if expiring.monthlyDropOff > 0.0 {
                                            let formatted = CurrencyConverter.format(
                                                double: expiring.monthlyDropOff,
                                                currencyCode: defaultCurrency
                                            )
                                            Text("-\(formatted)/mo")
                                                .font(.caption.weight(.medium))
                                                .monospacedDigit()
                                                .foregroundStyle(Color.accentColor)
                                        }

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

    private func expiringDaysLabel(_ days: Int) -> String {
        switch days {
        case 0: return "Ends today"
        case 1: return "Ends tomorrow"
        default: return "Ends in \(days) days"
        }
    }

    // MARK: - 7. Top 5 Most Expensive

    private var topFiveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top 5 Most Expensive")
                .font(.headline)

            if topFivePayables.isEmpty {
                cardContainer {
                    emptyCardState(
                        icon: "trophy",
                        message: "No data available."
                    )
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(topFivePayables.enumerated()), id: \.element.id) { index, ranked in
                        topFiveRow(ranked: ranked, rank: index + 1)
                    }
                }
            }
        }
    }

    private func topFiveRow(ranked: RankedPayable, rank: Int) -> some View {
        let payable = ranked.payable
        let rankColor: Color = switch rank {
        case 1: Color(hex: "#FFD700")
        case 2: Color(hex: "#C0C0C0")
        case 3: Color(hex: "#CD7F32")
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

        return NavigationLink {
            PayableDetailView(payable: payable)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(rankColor.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Circle()
                        .strokeBorder(rankColor.opacity(0.5), lineWidth: 1)
                        .frame(width: 36, height: 36)
                    Text("#\(rank)")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(rankColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(payable.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(buildTopFiveSubtitle(for: payable))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(primaryCostText)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)

                    if let cycleAmountDisplay {
                        Text(cycleAmountDisplay)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func buildTopFiveSubtitle(for payable: Payable) -> String {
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

    // MARK: - Helpers

    private func resolveBreakdownDisplay(rawKey: String, index: Int) -> (String, Color) {
        switch breakdownDimension {
        case .category:
            if rawKey == "Not set" {
                return ("Uncategorized", .secondary)
            }
            let matched = categories.first { $0.name == rawKey }
            return (rawKey, matched?.color ?? Self.fallbackPalette[index % Self.fallbackPalette.count])
        case .paymentMethod:
            if rawKey == "Not set" {
                return ("Unassigned", .secondary)
            }
            let matched = paymentMethods.first { $0.displayTitle == rawKey || $0.name == rawKey }
            return (rawKey, matched?.color ?? Self.fallbackPalette[index % Self.fallbackPalette.count])
        case .billingCycle:
            let color: Color = switch rawKey {
            case BillingCycle.monthly.rawValue: .accentColor
            case BillingCycle.yearly.rawValue: .indigo
            case BillingCycle.quarterly.rawValue: .teal
            case BillingCycle.weekly.rawValue: .orange
            default: Self.fallbackPalette[index % Self.fallbackPalette.count]
            }
            return (rawKey, color)
        }
    }

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func emptyCardState(icon: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 140)
        .padding(20)
    }
}
