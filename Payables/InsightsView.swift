//
//  InsightsView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData
import Charts

private struct BreakdownDisplayItem: Identifiable, Equatable {
    var id: String { "\(dimension.rawValue)::\(key)" }
    let dimension: BreakdownDimension
    let key: String
    let displayName: String
    let amount: Double
    let color: Color
    let percentage: Int
}

private struct ConditionalHorizontalChartScrollModifier: ViewModifier {
    let enabled: Bool
    let visibleDomainLength: Int

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: visibleDomainLength)
        } else {
            content
        }
    }
}

struct InsightsView: View {
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"

    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    var embedInNavigationStack: Bool = true
    var onBack: (() -> Void)? = nil

    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var avgCostTimeframe: SpendingTimeframe = .monthly
    @State private var spendingTimeframe: SpendingTimeframe = .monthly
    @State private var breakdownDimension: BreakdownDimension = .category
    @State private var breakdownSlideDirection: CGFloat = 1
    @State private var expandedBreakdownKey: String? = nil
    @State private var selectedChartKey: String? = nil
    @State private var selectedCashFlowMonth: InsightsYearMonth? = nil
    @State private var hasEnteredScreen: Bool = false
    @State private var hasAnimatedHeroAmount: Bool = false
    @State private var isPlayingBreakdownWave: Bool = false
    @State private var barScaleByKey: [String: Double] = [:]
    @State private var breakdownWaveTask: Task<Void, Never>? = nil
    @State private var animateForecastBars: Bool = false
    @State private var animateCashFlowBars: Bool = false
    @State private var containerWidth: CGFloat = 0
    @State private var chartWidth: CGFloat = 0

    private static let fallbackPalette: [Color] = [
        Color(hex: "#42A5F5"),
        Color(hex: "#66BB6A"),
        Color(hex: "#FFA726"),
        Color(hex: "#AB47BC"),
        Color(hex: "#26A69A"),
        Color(hex: "#EC407A"),
        Color(hex: "#7E57C2")
    ]

    // MARK: - Animation Helpers

    private var fluidSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.42, dampingFraction: 0.84)
    }

    private var entranceSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.48, dampingFraction: 0.86)
    }

    private var heroCounterSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.58, dampingFraction: 0.84)
    }

    private func barSpring(delay: Double = 0) -> Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.62, dampingFraction: 0.78).delay(delay)
    }

    private func effectiveBarScale(for key: String) -> Double {
        if reduceMotion { return 1.0 }
        guard hasEnteredScreen else { return 0.0 }
        if isPlayingBreakdownWave {
            return barScaleByKey[key] ?? 0.0
        }
        return barScaleByKey[key] ?? 1.0
    }

    private func isBreakdownRowRevealed(for key: String) -> Bool {
        if reduceMotion { return true }
        guard hasEnteredScreen else { return false }
        if isPlayingBreakdownWave {
            return (barScaleByKey[key] ?? 0.0) > 0.0
        }
        return true
    }

    @MainActor
    private func runOpeningChoreography() async {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil

        if reduceMotion {
            hasEnteredScreen = true
            hasAnimatedHeroAmount = true
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            animateForecastBars = true
            animateCashFlowBars = true
            return
        }

        hasEnteredScreen = false
        hasAnimatedHeroAmount = false
        isPlayingBreakdownWave = true
        barScaleByKey = [:]
        animateForecastBars = false
        animateCashFlowBars = false

        // Wait briefly so the initial 0-height bars & starting hero state render on screen first.
        try? await Task.sleep(for: .milliseconds(55))
        guard !Task.isCancelled else { return }

        withAnimation(entranceSpring) {
            hasEnteredScreen = true
        }

        try? await Task.sleep(for: .milliseconds(45))
        guard !Task.isCancelled else { return }

        withAnimation(heroCounterSpring) {
            hasAnimatedHeroAmount = true
        }

        let keys = breakdownItems.map(\.key)
        for (index, key) in keys.enumerated() {
            if index > 0 {
                try? await Task.sleep(for: .milliseconds(55))
            }
            guard !Task.isCancelled else { return }
            withAnimation(barSpring()) {
                barScaleByKey[key] = 1.0
            }
        }

        isPlayingBreakdownWave = false
    }

    private func dimensionIndex(_ dimension: BreakdownDimension) -> Int {
        switch dimension {
        case .category: return 0
        case .paymentMethod: return 1
        case .billingCycle: return 2
        }
    }

    private var breakdownTabTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let offset: CGFloat = 18
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: breakdownSlideDirection * offset)),
            removal: .opacity.combined(with: .offset(x: -breakdownSlideDirection * offset))
        )
    }

    private var breakdownDimensionSelection: Binding<BreakdownDimension> {
        Binding(
            get: { breakdownDimension },
            set: { newDimension in
                guard newDimension != breakdownDimension else { return }
                switchBreakdownDimension(to: newDimension)
            }
        )
    }

    @MainActor
    private func switchBreakdownDimension(to newDimension: BreakdownDimension) {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil

        let forward = dimensionIndex(newDimension) >= dimensionIndex(breakdownDimension)
        breakdownSlideDirection = forward ? 1 : -1

        if reduceMotion {
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            withAnimation(fluidSpring) {
                breakdownDimension = newDimension
                expandedBreakdownKey = nil
                selectedChartKey = nil
            }
            return
        }

        // Reset bar scale atomically before flipping dimension so new bars start at 0 with zero flash.
        isPlayingBreakdownWave = true
        barScaleByKey = [:]

        withAnimation(fluidSpring) {
            breakdownDimension = newDimension
            expandedBreakdownKey = nil
            selectedChartKey = nil
        }

        startBreakdownBarWave(
            keys: breakdownKeys(for: newDimension, timeframe: spendingTimeframe),
            initialDelayMs: 65,
            staggerMs: 50
        )
    }

    @MainActor
    private func switchSpendingTimeframe(to newTimeframe: SpendingTimeframe) {
        guard newTimeframe != spendingTimeframe else { return }
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil
        breakdownSlideDirection = 1

        if reduceMotion {
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            withAnimation(fluidSpring) {
                spendingTimeframe = newTimeframe
                expandedBreakdownKey = nil
                selectedChartKey = nil
            }
            return
        }

        isPlayingBreakdownWave = true
        barScaleByKey = [:]

        withAnimation(fluidSpring) {
            spendingTimeframe = newTimeframe
            expandedBreakdownKey = nil
            selectedChartKey = nil
        }

        startBreakdownBarWave(
            keys: breakdownKeys(for: breakdownDimension, timeframe: newTimeframe),
            initialDelayMs: 55,
            staggerMs: 45
        )
    }

    private func breakdownKeys(for dimension: BreakdownDimension, timeframe: SpendingTimeframe) -> [String] {
        SpendingInsightsCalculator.calculateBreakdown(
            activePayables: activePayables,
            dimension: dimension,
            timeframe: timeframe,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        .filter { $0.value > 0.0 }
        .sorted { $0.value > $1.value }
        .map(\.key)
    }

    @MainActor
    private func startBreakdownBarWave(keys: [String], initialDelayMs: Int, staggerMs: Int) {
        breakdownWaveTask?.cancel()

        breakdownWaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(initialDelayMs))
            guard !Task.isCancelled else { return }

            for (index, key) in keys.enumerated() {
                if index > 0 {
                    try? await Task.sleep(for: .milliseconds(staggerMs))
                }
                guard !Task.isCancelled else { return }
                withAnimation(barSpring()) {
                    barScaleByKey[key] = 1.0
                }
            }

            isPlayingBreakdownWave = false
        }
    }

    @MainActor
    private func resetOpeningAnimations() {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil
        hasEnteredScreen = false
        hasAnimatedHeroAmount = false
        isPlayingBreakdownWave = false
        barScaleByKey = [:]
        animateForecastBars = false
        animateCashFlowBars = false
    }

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
                dimension: breakdownDimension,
                key: entry.key,
                displayName: displayName,
                amount: entry.value,
                color: color,
                percentage: pct
            )
        }
    }

    private var selectedChartItem: BreakdownDisplayItem? {
        guard let selectedChartKey else { return nil }
        return breakdownItems.first { $0.key == selectedChartKey }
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

    private func matchingPayables(for item: BreakdownDisplayItem) -> [Payable] {
        SpendingInsightsCalculator.payablesMatchingBreakdownKey(
            activePayables: activePayables,
            dimension: breakdownDimension,
            key: item.key,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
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
            if unconvertedCount > 0 || exchangeService.cachedBaseCurrency != defaultCurrency {
                await exchangeService.ensureRatesLoaded(
                    mainCurrency: defaultCurrency,
                    hasForeignPayables: unconvertedCount > 0
                )
            }
        }
        .sensoryFeedback(.selection, trigger: avgCostTimeframe)
        .sensoryFeedback(.selection, trigger: breakdownDimension)
        .sensoryFeedback(.selection, trigger: spendingTimeframe)
        .sensoryFeedback(.selection, trigger: selectedChartKey)
        .sensoryFeedback(.selection, trigger: expandedBreakdownKey)
        .sensoryFeedback(.selection, trigger: selectedCashFlowMonth)
    }

    private var insightsScrollContent: some View {
        Group {
            if useTwoColumnLayout {
                twoColumnScrollContent
            } else {
                compactListContent
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            containerWidth = newWidth
        }
        .task {
            await runOpeningChoreography()
        }
        .onDisappear {
            resetOpeningAnimations()
        }
        .background(AppCanvasBackdropView())
        .navigationTitle("Insights")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let onBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onBack()
                    } label: {
                        Label("Dashboard", systemImage: "chevron.backward")
                    }
                    .accessibilityLabel("Back to Dashboard")
                }
            }
        }
        #elseif os(macOS)
        .toolbar {
            if unconvertedCount > 0 {
                ToolbarItem(placement: .automatic) {
                    Button {
                        Task { await exchangeService.refreshRates(baseCurrency: defaultCurrency) }
                    } label: {
                        if exchangeService.isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Refresh Rates", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(exchangeService.isRefreshing)
                    .help("Refresh Currency Exchange Rates")
                }
            }
        }
        #endif
    }

    private var compactListContent: some View {
        List {
            Section {
                summaryHeroSection
                    .padding(.vertical, 4)
            }
            .nativeAdaptiveRowBackground()

            if unconvertedCount > 0 {
                Section {
                    unconvertedRatesBanner
                }
                .nativeAdaptiveRowBackground()
            }

            Section {
                VStack(spacing: 14) {
                    Picker("Breakdown Dimension", selection: breakdownDimensionSelection) {
                        ForEach(BreakdownDimension.allCases) { dim in
                            Text(dim.label).tag(dim)
                        }
                    }
                    .pickerStyle(.segmented)

                    if breakdownItems.isEmpty {
                        emptyCardState(
                            icon: "chart.bar",
                            message: "No recurring spending data available."
                        )
                        .id("empty-\(breakdownDimension.rawValue)")
                        .transition(breakdownTabTransition)
                    } else {
                        if let selectedItem = selectedChartItem {
                            selectedBarCallout(for: selectedItem)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        animatedBreakdownChartContainer
                    }
                }
                .padding(.vertical, 4)
                .animation(fluidSpring, value: selectedChartKey)
                .animation(fluidSpring, value: breakdownDimension)

                ForEach(breakdownItems) { item in
                    breakdownHeaderRow(item: item)

                    if expandedBreakdownKey == item.key {
                        let matching = matchingPayables(for: item)
                        ForEach(matching) { payable in
                            NavigationLink {
                                PayableDetailView(payable: payable)
                            } label: {
                                breakdownChildPayableRow(payable: payable)
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            } header: {
                spendingBreakdownHeader
            }
            .nativeAdaptiveRowBackground()

            Section("Spending Forecast") {
                if activePayables.isEmpty {
                    emptyCardState(
                        icon: "calendar.badge.clock",
                        message: "No active payables to forecast."
                    )
                } else {
                    forecastCardBody
                        .padding(.vertical, 4)
                }
            }
            .nativeAdaptiveRowBackground()

            Section("Spending History") {
                historySummaryBody
                    .padding(.vertical, 4)

                if !recentPriceChanges.isEmpty {
                    ForEach(recentPriceChanges) { change in
                        NavigationLink {
                            PayableDetailView(payable: change.payable)
                        } label: {
                            recentPriceChangeRow(change: change)
                        }
                    }
                }
            }
            .nativeAdaptiveRowBackground()

            if pausedAndExpiring.pausedCount > 0 || !pausedAndExpiring.expiringSoon.isEmpty {
                Section("Savings & Expiring Soon") {
                    if pausedAndExpiring.pausedCount > 0 {
                        pausedSavingsRow
                    }

                    ForEach(pausedAndExpiring.expiringSoon) { expiring in
                        NavigationLink {
                            PayableDetailView(payable: expiring.payable)
                        } label: {
                            expiringSoonRow(expiring: expiring)
                        }
                    }
                }
                .nativeAdaptiveRowBackground()
            }

            Section("Top 5 Most Expensive") {
                if topFivePayables.isEmpty {
                    emptyCardState(
                        icon: "trophy",
                        message: "No data available."
                    )
                } else {
                    ForEach(Array(topFivePayables.enumerated()), id: \.element.id) { index, ranked in
                        NavigationLink {
                            PayableDetailView(payable: ranked.payable)
                        } label: {
                            topFiveRowContent(ranked: ranked, rank: index + 1)
                        }
                    }
                }
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
    }

    private var twoColumnScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                #if os(macOS)
                macOSHeroSummaryCard
                #else
                summaryHeroSection
                    .padding(16)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                #endif

                if unconvertedCount > 0 {
                    unconvertedRatesBanner
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                }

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
            }
            #if os(macOS)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(1180)
            #else
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            #endif
        }
    }

    #if os(macOS)
    private var macOSHeroSummaryCard: some View {
        let displayedAmount = (reduceMotion || hasAnimatedHeroAmount) ? averageCostAmount : 0.0
        let isVisible = reduceMotion || hasEnteredScreen
        let showQuickStats = containerWidth >= 880

        return HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(avgCostTimeframe.averageTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(fluidSpring, value: avgCostTimeframe)

                Text(CurrencyConverter.format(double: displayedAmount, currencyCode: defaultCurrency))
                    .appAmountFont(size: 36, weight: .bold)
                    .foregroundStyle(appearance.effectiveAccentColor)
                    .contentTransition(.numericText(value: displayedAmount))
                    .animation(heroCounterSpring, value: displayedAmount)
            }

            if showQuickStats {
                Spacer(minLength: 12)

                HStack(spacing: 18) {
                    macOSHeroStat(
                        label: "Due Next Month",
                        value: CurrencyConverter.format(double: forecast.dueNextMonth, currencyCode: defaultCurrency)
                    )

                    Divider().frame(height: 32)

                    macOSHeroStat(
                        label: "Year-to-Date",
                        value: CurrencyConverter.format(double: historicalSummary.paidYearToDate, currencyCode: defaultCurrency)
                    )

                    Divider().frame(height: 32)

                    macOSHeroStat(
                        label: "Active",
                        value: "\(activePayables.count)"
                    )
                }
            }

            Spacer(minLength: 12)

            Picker("Average Cost Timeframe", selection: $avgCostTimeframe.animation(fluidSpring)) {
                ForEach(SpendingTimeframe.allCases) { tf in
                    Text(tf.displayName).tag(tf)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? 0 : 10)
    }

    private func macOSHeroStat(label: String, value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value)
                .appAmountFont(.headline, weight: .semibold)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
    #endif

    // MARK: - 1. Average Cost Summary Hero

    private var summaryHeroSection: some View {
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

    private var unconvertedRatesBanner: some View {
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

    // MARK: - 3. Spending Breakdown

    private var spendingTimeframeMenu: some View {
        #if os(macOS)
        Picker("Timeframe", selection: Binding(
            get: { spendingTimeframe },
            set: { newTimeframe in
                Task { @MainActor in
                    switchSpendingTimeframe(to: newTimeframe)
                }
            }
        )) {
            ForEach(SpendingTimeframe.allCases) { tf in
                Text(tf.displayName).tag(tf)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        #else
        Menu {
            ForEach(SpendingTimeframe.allCases) { tf in
                Button {
                    switchSpendingTimeframe(to: tf)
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
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(appearance.effectiveAccentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(appearance.effectiveAccentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
            .clipShape(Capsule())
            .textCase(nil)
        }
        #endif
    }

    private var spendingBreakdownHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Spending Breakdown")
                Text("\(spendingTimeframe.displayName) · By \(breakdownDimension.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                    .id("\(spendingTimeframe.rawValue)-\(breakdownDimension.rawValue)")
                    .transition(.opacity)
                    .animation(fluidSpring, value: spendingTimeframe)
                    .animation(fluidSpring, value: breakdownDimension)
            }

            Spacer(minLength: 8)

            spendingTimeframeMenu
        }
    }

    private func selectedBarCallout(for item: BreakdownDisplayItem) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(item.color)
                .frame(width: 10, height: 10)

            Text(item.displayName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 6)

            Text("\(CurrencyConverter.format(double: item.amount, currencyCode: defaultCurrency)) (\(item.percentage)%)")
                .appAmountFont(.footnote, weight: .semibold)
                .foregroundStyle(appearance.effectiveAccentColor)
                .fixedSize(horizontal: true, vertical: false)

            Button {
                withAnimation(fluidSpring) {
                    selectedChartKey = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear chart selection")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(nestedTileBackground(cornerRadius: 10))
    }

    private var animatedBreakdownChartContainer: some View {
        ZStack {
            breakdownChartView
                .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                .transition(breakdownTabTransition)
        }
        .frame(height: 204)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            chartWidth = newWidth
        }
        .animation(fluidSpring, value: breakdownDimension)
        .animation(fluidSpring, value: spendingTimeframe)
    }

    private var breakdownChartView: some View {
        let items = breakdownItems
        let maxVal = items.map(\.amount).max() ?? 0.0
        let showDecimals = maxVal > 0.0 && maxVal < 10.0
        let isScrollable = items.count > 5
        let visibleSlots = min(max(items.count, 1), 5)
        #if os(macOS)
        let plotWidth = max(180, (chartWidth > 0 ? chartWidth : 440) - 42)
        let slotLabelWidth = max(56, floor(plotWidth / CGFloat(visibleSlots)) - 2)
        #else
        let plotWidth = max(140, (chartWidth > 0 ? chartWidth : 310) - 68)
        let slotLabelWidth = max(44, floor(plotWidth / CGFloat(visibleSlots)) - 6)
        #endif
        let compactMap = SpendingInsightsCalculator.compactAxisLabels(for: items.map(\.displayName))
        let displayByKey = Dictionary(uniqueKeysWithValues: items.map { ($0.key, compactMap[$0.displayName] ?? $0.displayName) })

        return Chart(items) { item in
            let isDimmed = selectedChartKey != nil && selectedChartKey != item.key
            let barScale = effectiveBarScale(for: item.key)
            BarMark(
                x: .value("Group", item.key),
                y: .value("Amount", item.amount * barScale),
                width: .ratio(0.62)
            )
            .foregroundStyle(item.color.gradient)
            .opacity(isDimmed ? 0.32 : 1.0)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 8,
                    bottomLeadingRadius: 3,
                    bottomTrailingRadius: 3,
                    topTrailingRadius: 8,
                    style: .continuous
                )
            )
        }
        .chartYScale(domain: 0...(maxVal > 0 ? maxVal * 1.16 : 10))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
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
            AxisMarks(values: items.map(\.key)) { value in
                AxisValueLabel(centered: true, verticalSpacing: 8) {
                    if let key = value.as(String.self) {
                        Text(displayByKey[key] ?? key)
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(selectedChartKey == key ? Color.primary : Color.secondary)
                            .fontWeight(selectedChartKey == key ? .semibold : .regular)
                            .frame(width: slotLabelWidth, alignment: .center)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedChartKey)
        .modifier(ConditionalHorizontalChartScrollModifier(enabled: isScrollable, visibleDomainLength: 5))
        .frame(height: 204)
        .animation(barSpring(), value: barScaleByKey)
        .animation(fluidSpring, value: selectedChartKey)
    }

    private var spendingBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Spending Breakdown")
                    .font(.headline)

                Text("\(spendingTimeframe.displayName) · By \(breakdownDimension.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .id("\(spendingTimeframe.rawValue)-\(breakdownDimension.rawValue)")
                    .transition(.opacity)
                    .animation(fluidSpring, value: spendingTimeframe)
                    .animation(fluidSpring, value: breakdownDimension)

                Spacer(minLength: 8)

                spendingTimeframeMenu
            }

            #if !os(macOS)
            Picker("Breakdown Dimension", selection: breakdownDimensionSelection) {
                ForEach(BreakdownDimension.allCases) { dim in
                    Text(dim.label).tag(dim)
                }
            }
            .pickerStyle(.segmented)
            #endif

            cardContainer {
                #if os(macOS)
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Breakdown Dimension", selection: breakdownDimensionSelection) {
                        ForEach(BreakdownDimension.allCases) { dim in
                            Text(dim.label).tag(dim)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if breakdownItems.isEmpty {
                        emptyCardState(
                            icon: "chart.bar",
                            message: "No recurring spending data available."
                        )
                        .id("empty-\(breakdownDimension.rawValue)")
                        .transition(breakdownTabTransition)
                    } else {
                        if let selectedItem = selectedChartItem {
                            selectedBarCallout(for: selectedItem)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        animatedBreakdownChartContainer

                        Divider()

                        VStack(spacing: 4) {
                            ForEach(breakdownItems) { item in
                                VStack(spacing: 4) {
                                    breakdownHeaderRow(item: item)

                                    if expandedBreakdownKey == item.key {
                                        let matching = matchingPayables(for: item)
                                        if !matching.isEmpty {
                                            VStack(spacing: 4) {
                                                ForEach(matching) { payable in
                                                    NavigationLink {
                                                        PayableDetailView(payable: payable)
                                                    } label: {
                                                        HStack(spacing: 8) {
                                                            breakdownChildPayableRow(payable: payable, indented: false)
                                                            Image(systemName: "chevron.right")
                                                                .font(.caption2)
                                                                .foregroundStyle(.tertiary)
                                                        }
                                                        .padding(.vertical, 6)
                                                        .padding(.horizontal, 10)
                                                        .background(nestedTileBackground(cornerRadius: 10))
                                                    }
                                                    .buttonStyle(.plain)
                                                    .desktopHoverCard(cornerRadius: 10)
                                                }
                                            }
                                            .padding(.leading, 22)
                                            .padding(.bottom, 4)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                        }
                                    }
                                }
                            }
                        }
                        .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                        .transition(breakdownTabTransition)
                    }
                }
                .padding(16)
                .clipped()
                .animation(fluidSpring, value: selectedChartKey)
                .animation(fluidSpring, value: breakdownDimension)
                .animation(fluidSpring, value: spendingTimeframe)
                #else
                if breakdownItems.isEmpty {
                    emptyCardState(
                        icon: "chart.bar",
                        message: "No recurring spending data available."
                    )
                    .id("empty-\(breakdownDimension.rawValue)")
                    .transition(breakdownTabTransition)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        if let selectedItem = selectedChartItem {
                            selectedBarCallout(for: selectedItem)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        animatedBreakdownChartContainer

                        Divider()

                        VStack(spacing: 4) {
                            ForEach(breakdownItems) { item in
                                VStack(spacing: 4) {
                                    breakdownHeaderRow(item: item)

                                    if expandedBreakdownKey == item.key {
                                        let matching = matchingPayables(for: item)
                                        if !matching.isEmpty {
                                            VStack(spacing: 4) {
                                                ForEach(matching) { payable in
                                                    NavigationLink {
                                                        PayableDetailView(payable: payable)
                                                    } label: {
                                                        HStack(spacing: 8) {
                                                            breakdownChildPayableRow(payable: payable, indented: false)
                                                            Image(systemName: "chevron.right")
                                                                .font(.caption2)
                                                                .foregroundStyle(.tertiary)
                                                        }
                                                        .padding(.vertical, 6)
                                                        .padding(.horizontal, 10)
                                                        .background(nestedTileBackground(cornerRadius: 10))
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.leading, 22)
                                            .padding(.bottom, 4)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                        }
                                    }
                                }
                            }
                        }
                        .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                        .transition(breakdownTabTransition)
                    }
                    .padding(16)
                    .clipped()
                    .animation(fluidSpring, value: selectedChartKey)
                    .animation(fluidSpring, value: breakdownDimension)
                    .animation(fluidSpring, value: spendingTimeframe)
                }
                #endif
            }
        }
    }

    private func breakdownHeaderRow(item: BreakdownDisplayItem) -> some View {
        let isExpanded = expandedBreakdownKey == item.key
        let isSelectedInChart = selectedChartKey == item.key
        let isRevealed = isBreakdownRowRevealed(for: item.key)

        return Button {
            withAnimation(fluidSpring) {
                expandedBreakdownKey = isExpanded ? nil : item.key
            }
        } label: {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(item.color)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isSelectedInChart ? 1.2 : 1.0)
                    .animation(fluidSpring, value: isSelectedInChart)

                Text(item.displayName)
                    .font(isSelectedInChart ? .body.weight(.semibold) : .body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeSeparatorAlignedToText()

                Text("\(CurrencyConverter.format(double: item.amount, currencyCode: defaultCurrency)) (\(item.percentage)%)")
                    .appAmountFont(.body, weight: isSelectedInChart ? .semibold : .regular)
                    .foregroundStyle(isSelectedInChart ? appearance.effectiveAccentColor : .secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .contentTransition(.numericText(value: item.amount))

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(fluidSpring, value: isExpanded)
            }
            .padding(.vertical, 2)
            .opacity(isRevealed ? 1.0 : 0.25)
            .offset(y: isRevealed ? 0 : 6)
            .animation(fluidSpring, value: isRevealed)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .desktopHoverCard(cornerRadius: 8)
        .appRowDensity()
    }

    private func breakdownChildPayableRow(payable: Payable, indented: Bool = true) -> some View {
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

        return HStack(spacing: 8) {
            Text(payable.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, indented ? 24 : 0)

            Text(displayAmountText)
                .appAmountFont(.footnote, weight: .medium)
                .foregroundStyle(appearance.effectiveAccentColor)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
    }

    // MARK: - 4. Spending Forecast

    private var spendingForecastSection: some View {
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

    private var forecastCardBody: some View {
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

    private func calloutTile(label: String, amount: Double) -> some View {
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

    private func forecastHorizonBar(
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

    private func monthlyCashFlowTimelineView(timeline: [MonthlyCashFlowPoint]) -> some View {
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

    // MARK: - 5. Spending History & Recent Price Changes

    private var spendingHistorySection: some View {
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

    private var historySummaryBody: some View {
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

    private func recentPriceChangeRow(change: PriceChangeInsight) -> some View {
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

    private func historyMetricTile(label: String, amount: Double) -> some View {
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

    // MARK: - 6. Savings & Expiring Soon

    private var pausedSavingsRow: some View {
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

    private func expiringSoonRow(expiring: ExpiringPayableInfo) -> some View {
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

    private var pausedAndExpiringSection: some View {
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

    private func topFiveRowContent(ranked: RankedPayable, rank: Int) -> some View {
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
            case BillingCycle.monthly.rawValue: appearance.effectiveAccentColor
            case BillingCycle.yearly.rawValue: .indigo
            case BillingCycle.quarterly.rawValue: .teal
            case BillingCycle.weekly.rawValue: .orange
            default: Self.fallbackPalette[index % Self.fallbackPalette.count]
            }
            return (rawKey, color)
        }
    }

    private func nestedTileBackground(cornerRadius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return shape
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.045))
            .overlay {
                if appearance.surfaceStyle != .standard {
                    shape.strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                        lineWidth: 0.5
                    )
                }
            }
    }

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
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
