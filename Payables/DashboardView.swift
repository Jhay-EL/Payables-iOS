//
//  DashboardView.swift
//  Payables
//
//  Redesigned to mirror the Android Payables Dashboard architecture & logic,
//  crafted natively for iOS, iPadOS, foldables, and macOS.
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appAppearance) private var appearance

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("dashboardHideUpcoming") private var hideUpcomingPayments = false
    @AppStorage("dashboardHideCategories") private var hideCategories = false
    @AppStorage("dashboardHideInsights") private var hideInsights = false
    @AppStorage("dashboardHidePausedFinished") private var hidePausedFinished = false

    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]
    @Query(sort: \Category.name) private var categories: [Category]

    /// Optional callbacks used when embedded in a NavigationSplitView (iPad / Foldable / macOS).
    var selectedFilter: PayableFilter? = nil
    var onSelectFilter: ((PayableFilter) -> Void)? = nil
    var onOpenInsights: (() -> Void)? = nil
    var onOpenAiAdvisor: (() -> Void)? = nil
    var onOpenPriceTracker: (() -> Void)? = nil
    var onManageCategories: (() -> Void)? = nil
    var resetNavigationTrigger: Int = 0

    @State private var priceTrackerService = PriceIncreaseTrackerService.shared
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var navigationFilter: PayableFilter?
    @State private var selectedPayableForDetail: Payable?
    @State private var payableToEdit: Payable?
    @State private var showingInsightsPush = false
    @State private var showingAiAdvisorPush = false
    @State private var showingPriceTrackerPush = false
    @State private var showingAddPayableSheet = false
    @State private var showingAddCategorySheet = false
    @State private var showingEmailScannerSheet = false
    @State private var showingCategoryManager = false
    #if os(macOS)
    @State private var macContainerWidth: CGFloat = 920
    #endif

    // MARK: - Derived Data (Matching Android Dashboard Logic)

    private var activePayables: [Payable] {
        allPayables.filter { $0.isActive }
    }

    private var pausedPayables: [Payable] {
        allPayables.filter { $0.isPaused && !$0.isFinished }
    }

    private var finishedPayables: [Payable] {
        allPayables.filter { $0.isFinished }
    }

    private var payablesDueThisWeek: [Payable] {
        activePayables.filter { $0.isDueThisWeek() }
    }

    private var payablesDueThisMonth: [Payable] {
        activePayables.filter { $0.isDueThisMonth() }
    }

    private var upcomingPayments: [Payable] {
        payablesDueThisMonth.sorted { $0.nextDueDate < $1.nextDueDate }
    }

    private var dashboardInsightsSummary: DashboardInsightsSummary {
        let rates = exchangeService.ratesPerUSD.isEmpty ? nil : exchangeService.ratesPerUSD
        return SpendingInsightsCalculator.summarizeForDashboard(
            activePayables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: rates
        )
    }

    private func activeCount(for category: Category) -> Int {
        activePayables.filter { $0.category?.id == category.id }.count
    }

    private func openFilter(_ filter: PayableFilter) {
        if let onSelectFilter {
            onSelectFilter(filter)
        } else {
            navigationFilter = filter
        }
    }

    // MARK: - Body

    var body: some View {
        Group {
            if onSelectFilter != nil {
                dashboardScrollContent
            } else {
                NavigationStack {
                    dashboardScrollContent
                        .navigationDestination(item: $navigationFilter) { filter in
                            PayablesListView(filter: filter, embedInNavigationStack: false)
                        }
                        .navigationDestination(item: $selectedPayableForDetail) { payable in
                            PayableDetailView(payable: payable)
                        }
                        .navigationDestination(isPresented: $showingInsightsPush) {
                            InsightsView(embedInNavigationStack: false)
                        }
                        .navigationDestination(isPresented: $showingAiAdvisorPush) {
                            AiAdvisorView(embedInNavigationStack: false)
                        }
                        .navigationDestination(isPresented: $showingPriceTrackerPush) {
                            PriceIncreaseTrackerView(embedInNavigationStack: false)
                        }
                        .navigationDestination(isPresented: $showingCategoryManager) {
                            CategoryManagerView()
                        }
                }
            }
        }
        .task(id: "\(defaultCurrency)-\(activePayables.contains { $0.currencyCode.uppercased() != defaultCurrency.uppercased() })") {
            let hasForeign = activePayables.contains { $0.currencyCode.uppercased() != defaultCurrency.uppercased() }
            if hasForeign {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .sheet(isPresented: $showingAddPayableSheet) {
            NavigationStack {
                AddEditPayableSheet()
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 590, minHeight: 600, idealHeight: 690)
        }
        .sheet(item: $payableToEdit) { payable in
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 590, minHeight: 600, idealHeight: 690)
        }
        .sheet(isPresented: $showingAddCategorySheet) {
            QuickAddCategorySheet()
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 420, idealHeight: 460)
        }
        .sheet(isPresented: $showingEmailScannerSheet) {
            NavigationStack {
                EmailScannerSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showingEmailScannerSheet = false
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 620, idealWidth: 680, minHeight: 540, idealHeight: 620)
        }
        .onChange(of: resetNavigationTrigger) { _, _ in
            navigationFilter = nil
            selectedPayableForDetail = nil
            showingInsightsPush = false
            showingAiAdvisorPush = false
            showingPriceTrackerPush = false
            showingCategoryManager = false
        }
    }

    // MARK: - Main Scroll Content

    private var dashboardScrollContent: some View {
        Group {
            #if os(macOS)
            macOSDashboardContent
            #else
            iOSDashboardListContent
            #endif
        }
        .navigationTitle("Payables")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .automatic) {
                Button {
                    showingAddCategorySheet = true
                } label: {
                    Label("Add Category", systemImage: "folder.badge.plus")
                }
                .help("New Category (⇧⌘N)")
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    showingEmailScannerSheet = true
                } label: {
                    Label("Scan Email", systemImage: "envelope.badge")
                }
                .help("Scan Email for Payables")
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddPayableSheet = true
                } label: {
                    Label("New Payable", systemImage: "plus")
                }
                .help("New Payable (⌘N)")
            }
            #else
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        showingAddPayableSheet = true
                    } label: {
                        Label("Add Payable", systemImage: "plus.circle")
                    }

                    Button {
                        showingAddCategorySheet = true
                    } label: {
                        Label("Add Category", systemImage: "folder.badge.plus")
                    }

                    Button {
                        showingEmailScannerSheet = true
                    } label: {
                        Label("Scan Email for Payables", systemImage: "envelope.badge.shield.half.filled.fill")
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
            #endif
        }
        .sheet(item: Binding(
            get: { onSelectFilter != nil ? selectedPayableForDetail : nil },
            set: { selectedPayableForDetail = $0 }
        )) { payable in
            NavigationStack {
                PayableDetailView(payable: payable)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                selectedPayableForDetail = nil
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 620, idealWidth: 720, minHeight: 520, idealHeight: 600)
        }
    }

    private var iOSDashboardListContent: some View {
        List {
            // 1. Overview Section (All, This Week, This Month)
            overviewSection

            // 2. Upcoming Payments Carousel (Due This Month)
            if !hideUpcomingPayments {
                upcomingPaymentsSection
            }

            // 3. Categories Section
            if !hideCategories {
                categoriesSection
            }

            // 4. Insights Preview Card
            if !hideInsights {
                insightsSection
            }

            // 5. Paused & Finished Section
            if !hidePausedFinished {
                pausedFinishedSection
            }
        }
        .nativeGroupedListStyle()
    }

    #if os(macOS)
    private var macThisWeekTotal: Decimal {
        payablesDueThisWeek.reduce(Decimal(0)) {
            $0 + ($1.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? 0)
        }
    }

    private var macThisMonthTotal: Decimal {
        payablesDueThisMonth.reduce(Decimal(0)) {
            $0 + ($1.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? 0)
        }
    }

    private var macOSDashboardContent: some View {
        let showTwoColumns = macContainerWidth >= 700
        let showCategories = !hideCategories
        let showRightColumn = !hideInsights || !hidePausedFinished

        let kpiColumns = Array(
            repeating: GridItem(.flexible(), spacing: 14),
            count: macContainerWidth >= 780 ? 4 : 2
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // 1. Overview KPI Strip
                LazyVGrid(columns: kpiColumns, spacing: 14) {
                    DesktopKPICard(
                        title: "Monthly Run-Rate",
                        value: CurrencyConverter.format(
                            double: dashboardInsightsSummary.monthlyTotal,
                            currencyCode: defaultCurrency
                        ),
                        subtitle: dashboardInsightsSummary.topCategoryName.map { "Top: \($0)" }
                            ?? "\(dashboardInsightsSummary.activeRecurringCount) recurring",
                        iconName: "chart.bar.xaxis",
                        tint: appearance.effectiveAccentColor,
                        useAppAccent: true,
                        valueColor: appearance.effectiveAccentColor
                    ) {
                        if let onOpenInsights {
                            onOpenInsights()
                        } else {
                            showingInsightsPush = true
                        }
                    }

                    DesktopKPICard(
                        title: "All Active",
                        value: "\(activePayables.count)",
                        subtitle: activePayables.count == 1 ? "Active payable" : "Active payables",
                        iconName: "square.grid.2x2.fill",
                        tint: appearance.effectiveAccentColor,
                        useAppAccent: true
                    ) {
                        openFilter(.all)
                    }

                    DesktopKPICard(
                        title: "This Week",
                        value: "\(payablesDueThisWeek.count)",
                        subtitle: payablesDueThisWeek.isEmpty
                            ? "Nothing due soon"
                            : "\(macThisWeekTotal.formatted(.currency(code: defaultCurrency))) due",
                        iconName: "calendar.badge.clock",
                        tint: .indigo
                    ) {
                        openFilter(.thisWeek)
                    }

                    DesktopKPICard(
                        title: "This Month",
                        value: "\(payablesDueThisMonth.count)",
                        subtitle: payablesDueThisMonth.isEmpty
                            ? "All settled"
                            : "\(macThisMonthTotal.formatted(.currency(code: defaultCurrency))) due",
                        iconName: "calendar",
                        tint: .teal
                    ) {
                        openFilter(.thisMonth)
                    }
                }

                // 2. Upcoming Payments Grid (No nested frame, fills full row cleanly)
                if !hideUpcomingPayments {
                    VStack(alignment: .leading, spacing: 12) {
                        DesktopSectionHeader(
                            title: "Upcoming Payments",
                            count: upcomingPayments.isEmpty ? nil : upcomingPayments.count,
                            trailingActionTitle: upcomingPayments.isEmpty ? nil : "View This Month",
                            trailingAction: upcomingPayments.isEmpty ? nil : { openFilter(.thisMonth) }
                        )

                        if upcomingPayments.isEmpty {
                            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                                NativeIconBadge(systemName: "calendar.badge.checkmark", tint: .gray)
                                Text("No upcoming payments due this month")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(16)
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                        } else {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 225, maximum: 320), spacing: 14)],
                                spacing: 14
                            ) {
                                ForEach(upcomingPayments) { payable in
                                    UpcomingPaymentCardView(
                                        payable: payable,
                                        defaultCurrency: defaultCurrency,
                                        rateTable: exchangeService.rateTable
                                    ) {
                                        selectedPayableForDetail = payable
                                    }
                                    .frame(height: 132)
                                    .desktopHoverCard(cornerRadius: NativeMetrics.cardCornerRadius)
                                    .contextMenu {
                                        if payable.isActive {
                                            Button {
                                                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                                    payable.markAsPaid()
                                                    updateNotification(for: payable)
                                                    try? modelContext.save()
                                                }
                                            } label: {
                                                Label("Mark as Paid", systemImage: "checkmark.circle.fill")
                                            }
                                        }

                                        Button {
                                            selectedPayableForDetail = payable
                                        } label: {
                                            Label("View Details", systemImage: "info.circle")
                                        }

                                        Button {
                                            payableToEdit = payable
                                        } label: {
                                            Label("Edit", systemImage: "pencil")
                                        }

                                        if !payable.isFinished {
                                            Divider()
                                            Button {
                                                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                                    payable.togglePause()
                                                    updateNotification(for: payable)
                                                    try? modelContext.save()
                                                }
                                            } label: {
                                                Label(
                                                    payable.isPaused ? "Resume" : "Pause",
                                                    systemImage: payable.isPaused ? "play.fill" : "pause.fill"
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. Lower Balanced Bento Grid: Categories + Insights/AI/Status
                if showCategories || showRightColumn {
                    if showTwoColumns && showCategories && showRightColumn {
                        HStack(alignment: .top, spacing: 20) {
                            macCategoriesCard
                                .frame(maxWidth: .infinity, alignment: .topLeading)

                            VStack(alignment: .leading, spacing: 20) {
                                if !hideInsights {
                                    macInsightsCard
                                }
                                if !hidePausedFinished {
                                    macPausedFinishedStrip
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            if showCategories {
                                macCategoriesCard
                            }
                            if !hideInsights {
                                macInsightsCard
                            }
                            if !hidePausedFinished {
                                macPausedFinishedStrip
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(1180)
        }
        .background(AppCanvasBackdropView())
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            macContainerWidth = newWidth
        }
    }

    private var macCategoriesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DesktopSectionHeader(
                title: "Categories",
                count: categories.isEmpty ? nil : categories.count,
                trailingActionTitle: "Manage",
                trailingAction: {
                    if let onManageCategories {
                        onManageCategories()
                    } else {
                        showingCategoryManager = true
                    }
                }
            )

            VStack(spacing: 0) {
                if categories.isEmpty {
                    HStack {
                        Text("No categories yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Add Category") {
                            showingAddCategorySheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(16)
                } else {
                    ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                        let filter = PayableFilter.category(id: category.id, name: category.name)
                        Button {
                            openFilter(filter)
                        } label: {
                            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                                NativeIconBadge(systemName: category.iconName, tint: category.color)

                                Text(category.name)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                Text("\(activeCount(for: category))")
                                    .appAmountFont(.subheadline, weight: .medium)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12))
                                    .clipShape(Capsule())

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .desktopHoverCard(cornerRadius: 10)

                        if index < categories.count - 1 {
                            Divider()
                                .padding(.leading, 55)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        }
    }

    private var macInsightsCard: some View {
        let alertCount = priceTrackerService.activeAlertCount

        return VStack(alignment: .leading, spacing: 12) {
            DesktopSectionHeader(title: "Insights & AI")

            VStack(spacing: 0) {
                macFeatureCardRow(
                    title: "Spending Insights",
                    subtitle: insightsSubtitle,
                    iconName: "chart.bar.xaxis",
                    tint: appearance.effectiveAccentColor
                ) {
                    if let onOpenInsights {
                        onOpenInsights()
                    } else {
                        showingInsightsPush = true
                    }
                }

                Divider().padding(.leading, 55)

                macFeatureCardRow(
                    title: "AI Savings Advisor",
                    subtitle: activePayables.isEmpty
                        ? "Add payables to unlock AI savings tips"
                        : "Spot overlaps, simulate cuts & ask AI",
                    iconName: "sparkles",
                    tint: .purple
                ) {
                    if let onOpenAiAdvisor {
                        onOpenAiAdvisor()
                    } else {
                        showingAiAdvisorPush = true
                    }
                }

                Divider().padding(.leading, 55)

                macFeatureCardRow(
                    title: "Price Increase Tracker",
                    subtitle: priceTrackerSubtitle(alertCount: alertCount),
                    subtitleColor: alertCount > 0 ? .red : .secondary,
                    iconName: "chart.line.uptrend.xyaxis",
                    tint: alertCount > 0 ? .red : .teal,
                    badgeCount: alertCount > 0 ? alertCount : nil
                ) {
                    if let onOpenPriceTracker {
                        onOpenPriceTracker()
                    } else {
                        showingPriceTrackerPush = true
                    }
                }
            }
            .padding(.vertical, 4)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        }
    }

    private func macFeatureCardRow(
        title: String,
        subtitle: String,
        subtitleColor: Color = .secondary,
        iconName: String,
        tint: Color,
        badgeCount: Int? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: iconName, tint: tint)

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(subtitleColor)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let badgeCount {
                    Text("\(badgeCount)")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red)
                        .clipShape(Capsule())
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .desktopHoverCard(cornerRadius: 10)
    }

    private var macPausedFinishedStrip: some View {
        VStack(alignment: .leading, spacing: 12) {
            DesktopSectionHeader(title: "Archive")

            HStack(spacing: 14) {
                DesktopKPICard(
                    title: "Paused",
                    value: "\(pausedPayables.count)",
                    subtitle: pausedPayables.isEmpty ? "None paused" : "Temporarily paused",
                    iconName: "pause.fill",
                    tint: .orange
                ) {
                    openFilter(.paused)
                }

                DesktopKPICard(
                    title: "Finished",
                    value: "\(finishedPayables.count)",
                    subtitle: finishedPayables.isEmpty ? "None finished" : "Completed items",
                    iconName: "checkmark",
                    tint: .green
                ) {
                    openFilter(.finished)
                }
            }
        }
    }

    private func updateNotification(for payable: Payable) {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
    #endif

    // MARK: - 1. Overview Section

    private var overviewSection: some View {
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

    private var upcomingPaymentsSection: some View {
        Section {
            if upcomingPayments.isEmpty {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "calendar.badge.checkmark", tint: .gray)
                    Text("No upcoming payments due this month")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .nativeSeparatorAlignedToText()
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(upcomingPayments) { payable in
                            UpcomingPaymentCardView(
                                payable: payable,
                                defaultCurrency: defaultCurrency,
                                rateTable: exchangeService.rateTable
                            ) {
                                selectedPayableForDetail = payable
                            }
                            .frame(width: 212, height: 138)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 2)
                }
                .scrollTargetBehavior(.viewAligned)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        } header: {
            HStack {
                Text("Upcoming Payments")
                Spacer()
                if !upcomingPayments.isEmpty {
                    Text("\(upcomingPayments.count)")
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: - 3. Categories Section

    private var categoriesSection: some View {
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
                if onSelectFilter == nil {
                    Button("Manage") {
                        showingCategoryManager = true
                    }
                    .font(.subheadline)
                    .textCase(nil)
                }
            }
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - 4. Insights, AI Savings Advisor & Price Increase Tracker Section

    private var insightsSection: some View {
        Section("Insights") {
            // Row 1: Spending Insights
            featureRow(
                title: "Spending Insights",
                subtitle: insightsSubtitle,
                iconName: "chart.bar.xaxis",
                tint: appearance.effectiveAccentColor,
                destination: { InsightsView(embedInNavigationStack: false) },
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
                destination: { AiAdvisorView(embedInNavigationStack: false) },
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
                destination: { PriceIncreaseTrackerView(embedInNavigationStack: false) },
                splitAction: onOpenPriceTracker
            )
        }
        .nativeAdaptiveRowBackground()
    }

    private func priceTrackerSubtitle(alertCount: Int) -> String {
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

    private var insightsSubtitle: String {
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

    private var pausedFinishedSection: some View {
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
    private func filterRow(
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
            NavigationLink {
                PayablesListView(filter: filter, embedInNavigationStack: false)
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
                }
            }
            .appRowDensity()
        }
    }

    @ViewBuilder
    private func featureRow<Destination: View>(
        title: String,
        subtitle: String,
        subtitleColor: Color = .secondary,
        iconName: String,
        tint: Color,
        badgeCount: Int? = nil,
        badgeTint: Color = .red,
        @ViewBuilder destination: () -> Destination,
        splitAction: (() -> Void)?
    ) -> some View {
        let rowContent = HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: iconName, tint: tint)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(subtitleColor)
                    .lineLimit(1)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            if let badgeCount {
                Text("\(badgeCount)")
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badgeTint)
                    .clipShape(Capsule())
            }
        }

        if let splitAction, onSelectFilter != nil {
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
            .appRowDensity()
        } else {
            NavigationLink {
                destination()
            } label: {
                rowContent
            }
            .appRowDensity()
        }
    }
}

// MARK: - Upcoming Payment Card (Native Apple Grouped Surface)

private struct UpcomingPaymentCardView: View {
    @Environment(\.appAppearance) private var appearance

    let payable: Payable
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?
    let onTap: () -> Void

    private var dayString: String {
        payable.nextDueDate.formatted(.dateTime.day(.twoDigits))
    }

    private var monthString: String {
        payable.nextDueDate.formatted(.dateTime.month(.abbreviated)).uppercased()
    }

    private var displayPrice: String {
        if payable.currencyCode.uppercased() != defaultCurrency.uppercased(),
           let converted = payable.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: rateTable) {
            return converted.formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    @ViewBuilder
    private var dateBadge: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        switch appearance.badgeStyle {
        case .gradient:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(payable.color.contrastingForegroundColor)

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(payable.color.secondaryContrastingForegroundColor)
            }
            .frame(width: 42, height: 44)
            .background(payable.color.gradient)
            .clipShape(shape)

        case .tintedGlass:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(payable.color)

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(payable.color.opacity(0.85))
            }
            .frame(width: 42, height: 44)
            .background(shape.fill(payable.color.opacity(0.16)))
            .overlay(shape.strokeBorder(payable.color.opacity(0.32), lineWidth: 0.75))

        case .monochrome:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(.primary.opacity(0.88))

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 42, height: 44)
            .background(shape.fill(Color.primary.opacity(0.09)))
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Top Row: Date Badge + Title & Relative Due Date
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    dateBadge

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text(payable.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(payable.relativeDueDateString)
                            .font(.footnote)
                            .foregroundStyle(payable.isOverdue ? .red : .secondary)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 8)

                // Bottom Row: Billing Cycle + Converted Price
                HStack(alignment: .firstTextBaseline) {
                    Text(payable.billingCycle.displayName)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(displayPrice)
                        .appAmountFont(.headline, weight: .semibold)
                        .foregroundStyle(.primary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Quick Add Category Sheet

struct QuickAddCategorySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedIcon = "folder.fill"
    @State private var selectedColorHex = "#007AFF"

    private let availableIcons = [
        "folder.fill", "sparkles", "film.fill", "bolt.fill", "house.fill",
        "cloud.fill", "heart.fill", "car.fill", "fork.knife", "graduationcap.fill",
        "bag.fill", "gamecontroller.fill", "airplane", "gift.fill", "briefcase.fill"
    ]

    private let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Category Name") {
                    TextField("e.g. Subscriptions, Utilities", text: $name)
                }

                Section("Icon") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 10)], spacing: 10) {
                        ForEach(availableIcons, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(selectedIcon == icon ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(selectedIcon == icon ? .white : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(availableIcons, id: \.self) { icon in
                                Button {
                                    selectedIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.title3)
                                        .frame(width: 44, height: 44)
                                        .background(selectedIcon == icon ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                        .foregroundStyle(selectedIcon == icon ? .white : .primary)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    #endif
                }

                Section("Color") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                        ForEach(availableColors, id: \.self) { hex in
                            Button {
                                selectedColorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if selectedColorHex == hex {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(availableColors, id: \.self) { hex in
                                Button {
                                    selectedColorHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 36, height: 36)
                                        .overlay {
                                            if selectedColorHex == hex {
                                                Image(systemName: "checkmark")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    #endif
                }
            }
            .nativeGroupedFormStyle()
            .navigationTitle("New Category")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let category = Category(name: trimmed, iconName: selectedIcon, hexColor: selectedColorHex)
                        modelContext.insert(category)
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }
}
