//
//  DashboardView+Sections.swift
//  Payables
//

import SwiftUI
import SwiftData

extension DashboardView {
    // MARK: - 1. Overview Section

    var overviewSection: some View {
        Section("Overview") {
            filterRow(
                title: "All",
                count: activePayables.count,
                iconName: "square.grid.2x2.fill",
                tint: appearance.effectiveAccentColor,
                filter: .all
            )

            filterRow(
                title: "This Week",
                count: payablesDueThisWeek.count,
                iconName: "calendar.badge.clock",
                tint: .indigo,
                filter: .thisWeek
            )

            filterRow(
                title: "This Month",
                count: payablesDueThisMonth.count,
                iconName: "calendar",
                tint: .teal,
                filter: .thisMonth
            )
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - 2. Upcoming Payments Carousel

    var upcomingPaymentsSection: some View {
        let isEmpty = upcomingPayments.isEmpty

        return Section {
            if isEmpty {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "calendar.badge.checkmark", tint: .gray)
                    Text("No upcoming payments due this month")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .nativeSeparatorAlignedToText()
                }
                .appRowDensity()
                .nativeAdaptiveRowBackground()
            } else {
                PaginatedUpcomingPaymentsCarousel(
                    payables: upcomingPayments,
                    defaultCurrency: defaultCurrency,
                    rateTable: exchangeService.rateTable
                ) { payable in
                    if onSelectFilter != nil {
                        selectedPayableForDetail = payable
                    } else {
                        pushRoute(.payableDetail(payable))
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        } header: {
            HStack {
                Text("Upcoming Payments")
                Spacer()
                if !isEmpty {
                    Text("\(upcomingPayments.count)")
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: - 3. Categories Section

    var categoriesSection: some View {
        Section {
            if categories.isEmpty {
                HStack {
                    Text("No categories yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add") {
                        showingAddCategorySheet = true
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .appRowDensity()
            } else {
                ForEach(categories) { category in
                    let filter = PayableFilter.category(id: category.id, name: category.name)
                    filterRow(
                        title: category.name,
                        count: activeCount(for: category),
                        iconName: category.iconName,
                        tint: category.color,
                        filter: filter
                    )
                }
            }
        } header: {
            HStack {
                Text("Categories")
                Spacer()
                if let onManageCategories {
                    Button("Manage") {
                        onManageCategories()
                    }
                    .font(.subheadline)
                    .textCase(nil)
                } else if onSelectFilter == nil {
                    Button("Manage") {
                        pushRoute(.categoryManager)
                    }
                    .font(.subheadline)
                    .textCase(nil)
                }
            }
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - 4. Insights, AI Savings Advisor & Price Increase Tracker Section

    var insightsSection: some View {
        Section("Insights & Tools") {
            // Row 1: Spending Insights
            featureRow(
                title: "Spending Insights",
                subtitle: insightsSubtitle,
                iconName: "chart.bar.xaxis",
                tint: appearance.effectiveAccentColor,
                route: .insights,
                splitAction: onOpenInsights
            )

            // Row 2: AI Savings Advisor
            featureRow(
                title: "AI Savings Advisor",
                subtitle: activePayables.isEmpty
                    ? "Add payables to unlock AI savings tips"
                    : "Spot overlaps, simulate cuts & ask AI",
                iconName: "sparkles",
                tint: .purple,
                route: .aiAdvisor,
                splitAction: onOpenAiAdvisor
            )

            // Row 3: Price Increase Tracker
            let alertCount = priceTrackerService.activeAlertCount
            featureRow(
                title: "Price Increase Tracker",
                subtitle: priceTrackerSubtitle(alertCount: alertCount),
                subtitleColor: alertCount > 0 ? .red : .secondary,
                iconName: "chart.line.uptrend.xyaxis",
                tint: alertCount > 0 ? .red : .teal,
                badgeCount: alertCount > 0 ? alertCount : nil,
                badgeTint: .red,
                route: .priceTracker,
                splitAction: onOpenPriceTracker
            )
        }
        .nativeAdaptiveRowBackground()
    }

    func priceTrackerSubtitle(alertCount: Int) -> String {
        if alertCount == 1 {
            return "1 price hike alert detected"
        } else if alertCount > 1 {
            return "\(alertCount) price hike alerts detected"
        } else if !activePayables.isEmpty {
            return "Monitor subscription price hikes"
        } else {
            return "Add recurring bills to track price hikes"
        }
    }

    var insightsSubtitle: String {
        guard !activePayables.isEmpty else {
            return "Add payables to see spending breakdown"
        }
        let summary = dashboardInsightsSummary
        guard summary.activeRecurringCount > 0 else {
            return "Add recurring bills to see monthly run-rate"
        }
        let formattedMonthly = CurrencyConverter.format(double: summary.monthlyTotal, currencyCode: defaultCurrency)
        if let top = summary.topCategoryName {
            return "\(formattedMonthly)/mo · Top: \(top)"
        }
        return "\(formattedMonthly)/mo across \(summary.activeRecurringCount) active"
    }

    // MARK: - 5. Paused & Finished Section

    var pausedFinishedSection: some View {
        Section("Paused & Finished") {
            filterRow(
                title: "Paused",
                count: pausedPayables.count,
                iconName: "pause.fill",
                tint: .orange,
                filter: .paused
            )

            filterRow(
                title: "Finished",
                count: finishedPayables.count,
                iconName: "checkmark",
                tint: .green,
                filter: .finished
            )
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - Native Row Builders

    @ViewBuilder
    func filterRow(
        title: String,
        count: Int,
        iconName: String,
        tint: Color,
        filter: PayableFilter
    ) -> some View {
        let isSelected = selectedFilter == filter

        if onSelectFilter != nil {
            Button {
                openFilter(filter)
            } label: {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: iconName, tint: tint)

                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Text("\(count)")
                        .appAmountFont(.body, weight: .regular)
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .appRowDensity()
            .nativeAdaptiveRowBackground(highlight: isSelected ? tint.opacity(0.12) : nil)
        } else {
            NavigationLink(value: DashboardRoute.payables(filter)) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: iconName, tint: tint)

                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Text("\(count)")
                        .appAmountFont(.body, weight: .regular)
                        .foregroundStyle(.secondary)
                }
            }
            .appRowDensity()
        }
    }

    @ViewBuilder
    func featureRow(
        title: String,
        subtitle: String,
        subtitleColor: Color = .secondary,
        iconName: String,
        tint: Color,
        badgeCount: Int? = nil,
        badgeTint: Color = .red,
        route: DashboardRoute,
        splitAction: (() -> Void)?
    ) -> some View {
        let rowContent = HStack(alignment: .center, spacing: NativeMetrics.featureRowIconToLabelSpacing) {
            NativeIconBadge(
                systemName: iconName,
                tint: tint,
                size: NativeMetrics.featureRowIconSize,
                cornerRadius: NativeMetrics.featureRowIconCornerRadius,
                symbolSize: NativeMetrics.featureRowIconSymbolSize
            )

            VStack(alignment: .leading, spacing: NativeMetrics.featureRowLabelVerticalSpacing) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(subtitleColor)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeSeparatorAlignedToText()

            if let badgeCount {
                Text("\(badgeCount)")
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundStyle(badgeTint.contrastingForegroundColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badgeTint, in: Capsule())
            }
        }
        .frame(minHeight: 46)

        if let splitAction, onSelectFilter != nil {
            let isSelected = (selectedFeatureRoute == route)
            Button(action: splitAction) {
                HStack(spacing: 8) {
                    rowContent
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .appRowDensity(extraVerticalPadding: 4)
            .nativeAdaptiveRowBackground(highlight: isSelected ? tint.opacity(0.12) : nil)
        } else {
            NavigationLink(value: route) {
                rowContent
            }
            .appRowDensity(extraVerticalPadding: 4)
        }
    }
}

/// Displays Upcoming Payments in paginated 2-card pairs aligned flush to the leading and
/// trailing edges of grouped dashboard cards, with subtle page dots when > 2 items exist.
private struct PaginatedUpcomingPaymentsCarousel: View {
    private struct Page: Identifiable {
        let index: Int
        let first: Payable
        let second: Payable?

        var id: Int { index }
    }

    private let cardSpacing: CGFloat = 12
    private let cardHeight: CGFloat = 138

    let payables: [Payable]
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?
    let onSelect: (Payable) -> Void

    @State private var sectionWidth: CGFloat = 0
    @State private var visiblePage: Int = 0

    private var pages: [Page] {
        stride(from: 0, to: payables.count, by: 2).enumerated().map { pageIndex, startIndex in
            let first = payables[startIndex]
            let second = (startIndex + 1 < payables.count) ? payables[startIndex + 1] : nil
            return Page(index: pageIndex, first: first, second: second)
        }
    }

    var body: some View {
        let currentPages = pages
        let halfGap = cardSpacing / 2
        let pageWidth = sectionWidth + cardSpacing

        ScrollViewReader { scrollProxy in
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: cardHeight + 4)
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.width
                    } action: { newWidth in
                        guard newWidth > 1, abs(newWidth - sectionWidth) > 0.5 else { return }
                        let clampedPage = min(visiblePage, max(0, currentPages.count - 1))
                        sectionWidth = newWidth
                        if clampedPage > 0 {
                            scrollProxy.scrollTo(clampedPage, anchor: .leading)
                        }
                    }
                    .overlay {
                        if sectionWidth > 0 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 0) {
                                    ForEach(currentPages) { page in
                                        HStack(spacing: cardSpacing) {
                                            cardView(for: page.first)

                                            if let second = page.second {
                                                cardView(for: second)
                                            } else {
                                                Color.clear
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: cardHeight)
                                                    .allowsHitTesting(false)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        .padding(.horizontal, halfGap)
                                        .frame(width: pageWidth)
                                        .id(page.index)
                                    }
                                }
                                .scrollTargetLayout()
                                .padding(.vertical, 2)
                            }
                            .frame(width: pageWidth, height: cardHeight + 4)
                            .scrollTargetBehavior(.paging)
                            .scrollDisabled(currentPages.count <= 1)
                            .onScrollGeometryChange(for: Int.self) { geometry in
                                let width = geometry.containerSize.width
                                guard width > 1 else { return 0 }
                                let offsetX = geometry.contentOffset.x + geometry.contentInsets.leading
                                let rawPage = Int((offsetX / width).rounded())
                                return min(max(0, rawPage), max(0, currentPages.count - 1))
                            } action: { _, newPage in
                                guard newPage != visiblePage else { return }
                                withAnimation(.snappy(duration: 0.22)) {
                                    visiblePage = newPage
                                }
                            }
                            .onChange(of: currentPages.count) { _, newCount in
                                let maxIndex = max(0, newCount - 1)
                                if visiblePage > maxIndex {
                                    visiblePage = maxIndex
                                    scrollProxy.scrollTo(maxIndex, anchor: .leading)
                                }
                            }
                        }
                    }

                if currentPages.count > 1 {
                    HStack(spacing: 7) {
                        ForEach(currentPages) { page in
                            let isCurrent = visiblePage == page.index
                            Button {
                                withAnimation(.snappy(duration: 0.3)) {
                                    scrollProxy.scrollTo(page.index, anchor: .leading)
                                }
                            } label: {
                                Circle()
                                    .fill(isCurrent ? Color.primary.opacity(0.75) : Color.primary.opacity(0.22))
                                    .frame(width: 6, height: 6)
                                    .scaleEffect(isCurrent ? 1.15 : 1.0)
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Page \(page.index + 1) of \(currentPages.count)")
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        }
                    }
                    .padding(.top, 4)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func cardView(for payable: Payable) -> some View {
        UpcomingPaymentCardView(
            payable: payable,
            defaultCurrency: defaultCurrency,
            rateTable: rateTable
        ) {
            onSelect(payable)
        }
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight)
    }
}
