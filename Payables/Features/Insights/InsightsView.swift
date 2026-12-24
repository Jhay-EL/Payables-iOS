//
//  InsightsView.swift
//  Payables
//

import SwiftUI
import SwiftData
import Charts

struct BreakdownDisplayItem: Identifiable, Equatable {
    var id: String { "\(dimension.rawValue)::\(key)" }
    let dimension: BreakdownDimension
    let key: String
    let displayName: String
    let amount: Double
    let color: Color
    let percentage: Int
}

struct ConditionalHorizontalChartScrollModifier: ViewModifier {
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
    @Environment(\.appAppearance) var appearance
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @AppStorage("defaultCurrency") var defaultCurrency = "USD"

    @Query(sort: \Payable.nextDueDate) var allPayables: [Payable]
    @Query(sort: \Category.name) var categories: [Category]
    @Query(sort: \PaymentMethod.name) var paymentMethods: [PaymentMethod]

    var embedInNavigationStack: Bool = true
    var onBack: (() -> Void)? = nil
    var onAddPayable: (() -> Void)? = nil
    var onAddCategory: (() -> Void)? = nil

    @State var exchangeService = CurrencyExchangeService.shared
    @State var avgCostTimeframe: SpendingTimeframe = .monthly
    @State var spendingTimeframe: SpendingTimeframe = .monthly
    @State var breakdownDimension: BreakdownDimension = .category
    @State var breakdownSlideDirection: CGFloat = 1
    @State var expandedBreakdownKey: String? = nil
    @State var selectedChartKey: String? = nil
    @State var selectedCashFlowMonth: InsightsYearMonth? = nil
    @State var selectedTopFiveID: UUID? = nil
    @State var hasEnteredScreen: Bool = false
    @State var hasAnimatedHeroAmount: Bool = false
    @State var isPlayingBreakdownWave: Bool = false
    @State var barScaleByKey: [String: Double] = [:]
    @State var breakdownWaveTask: Task<Void, Never>? = nil
    @State var animateForecastBars: Bool = false
    @State var animateCashFlowBars: Bool = false
    @State var animateTopFiveChart: Bool = false
    #if os(macOS)
    @State var containerWidth: CGFloat = 920
    @State private var macCommands = MacAppCommandCoordinator.shared
    #else
    @State var containerWidth: CGFloat = 0
    #endif
    @State var chartWidth: CGFloat = 0

    static let fallbackPalette: [Color] = [
        Color(hex: "#42A5F5"),
        Color(hex: "#66BB6A"),
        Color(hex: "#FFA726"),
        Color(hex: "#AB47BC"),
        Color(hex: "#26A69A"),
        Color(hex: "#EC407A"),
        Color(hex: "#7E57C2")
    ]

    init(
        embedInNavigationStack: Bool = true,
        onBack: (() -> Void)? = nil,
        onAddPayable: (() -> Void)? = nil,
        onAddCategory: (() -> Void)? = nil
    ) {
        self.embedInNavigationStack = embedInNavigationStack
        self.onBack = onBack
        self.onAddPayable = onAddPayable
        self.onAddCategory = onAddCategory
    }

    // MARK: - Derived Insights Data

    var liveRates: [String: Double]? {
        exchangeService.ratesPerUSD.isEmpty ? nil : exchangeService.ratesPerUSD
    }

    var activePayables: [Payable] {
        allPayables.filter { $0.isActive }
    }

    var averageCostAmount: Double {
        SpendingInsightsCalculator.averageCost(
            activePayables: activePayables,
            timeframe: avgCostTimeframe,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var unconvertedCount: Int {
        SpendingInsightsCalculator.countUnconvertedPayables(
            payables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var breakdownItems: [BreakdownDisplayItem] {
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

    var selectedChartItem: BreakdownDisplayItem? {
        guard let selectedChartKey else { return nil }
        return breakdownItems.first { $0.key == selectedChartKey }
    }

    var forecast: SpendingForecast {
        SpendingInsightsCalculator.calculateSpendingForecast(
            activePayables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var historicalSummary: HistoricalSpendSummary {
        SpendingInsightsCalculator.calculateHistoricalSpend(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var recentPriceChanges: [PriceChangeInsight] {
        SpendingInsightsCalculator.extractRecentPriceChanges(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            limit: 5,
            liveRatesPerUSD: liveRates
        )
    }

    var pausedAndExpiring: PausedAndExpiringSummary {
        SpendingInsightsCalculator.calculatePausedAndExpiring(
            allPayables: allPayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var topFivePayables: [RankedPayable] {
        SpendingInsightsCalculator.topExpensivePayables(
            activePayables: activePayables,
            limit: 5,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
    }

    var useTwoColumnLayout: Bool {
        containerWidth >= 760
    }

    func matchingPayables(for item: BreakdownDisplayItem) -> [Payable] {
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
        .sensoryFeedback(.selection, trigger: selectedTopFiveID)
    }

    var insightsScrollContent: some View {
        Group {
            #if os(macOS)
            twoColumnScrollContent
            #else
            if useTwoColumnLayout {
                twoColumnScrollContent
            } else {
                compactListContent
            }
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            containerWidth = newWidth
        }
        #if os(macOS)
        .onChange(of: macCommands.refreshTrigger) { _, _ in
            Task { await exchangeService.refreshRates(baseCurrency: defaultCurrency) }
        }
        #endif
        .task {
            await runOpeningChoreography()
        }
        .onDisappear {
            resetOpeningAnimations()
        }
        .background(AppCanvasBackdropView())
        .navigationTitle("Insights")
        #if os(iOS)
        .padNavigationSubtitle(
            activePayables.isEmpty
                ? "Spending breakdown"
                : "\(CurrencyConverter.format(double: averageCostAmount, currencyCode: defaultCurrency)) · \(activePayables.count) active"
        )
        .navigationBarTitleDisplayMode(PadInterfaceHelper.isPad ? .inline : .large)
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

            if let onAddPayable {
                ToolbarItem(placement: .primaryAction) {
                    SideBarAddControl(
                        onAddPayable: onAddPayable,
                        onAddCategory: onAddCategory
                    )
                }
                .preferVerticalBarAxis()
            }
        }
        #elseif os(macOS)
        .toolbar {
            if unconvertedCount > 0 || activePayables.contains(where: { $0.activeCurrencyCode.uppercased() != defaultCurrency.uppercased() }) {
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
                    .help("Refresh Currency Exchange Rates (⌘R)")
                }
            }
        }
        #endif
    }

    var compactListContent: some View {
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
                    NativeSegmentedControl(
                        "Breakdown Dimension",
                        selection: breakdownDimensionSelection,
                        items: BreakdownDimension.allCases,
                        title: { $0.label }
                    )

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
                            .transition(.opacity)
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
                    if topFiveTotal > 0 {
                        topFiveConcentrationView
                            .padding(.vertical, 4)
                    }

                    ForEach(topFiveItems) { item in
                        NavigationLink {
                            PayableDetailView(payable: item.ranked.payable)
                        } label: {
                            topFiveRowContent(item: item)
                        }
                    }
                }
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.86),
            value: expandedBreakdownKey
        )
    }

    var twoColumnScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                #if os(macOS)
                macOSHeroSummaryCard
                #else
                summaryHeroSection
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                #endif

                if unconvertedCount > 0 {
                    unconvertedRatesBanner
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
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
            #if os(macOS)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(1180)
            #else
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            #endif
            .animation(
                reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.86),
                value: expandedBreakdownKey
            )
        }
    }

    #if os(macOS)
    var macOSHeroSummaryCard: some View {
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

            NativeSegmentedControl(
                "Average Cost Timeframe",
                selection: $avgCostTimeframe.animation(fluidSpring),
                items: SpendingTimeframe.allCases,
                title: { $0.displayName },
                size: .compact,
                expandsToFill: false
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? 0 : 10)
    }

    func macOSHeroStat(label: String, value: String) -> some View {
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


    // MARK: - Helpers

    func resolveBreakdownDisplay(rawKey: String, index: Int) -> (String, Color) {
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

    func nestedTileBackground(cornerRadius: CGFloat = 12) -> some View {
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

    func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
    }

    func emptyCardState(icon: String, message: String) -> some View {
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
