//
//  DashboardView.swift
//  Payables
//

import SwiftUI
import SwiftData

enum DashboardRoute: Hashable {
    case payables(PayableFilter)
    case payableDetail(Payable)
    case insights
    case aiAdvisor
    case priceTracker
    case categoryManager
}

struct DashboardView: View {
    @Environment(\.modelContext) var modelContext
    @Environment(\.appAppearance) var appearance
    @Environment(\.colorScheme) var colorScheme
    #if os(iOS)
    @Environment(\.hasVerticalSideBar) var hasVerticalSideBar
    @Environment(\.isLockedLeftPane) var isLockedLeftPane
    #endif

    @AppStorage("defaultCurrency") var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") var notificationsEnabled = true
    @AppStorage("dashboardHideUpcoming") var hideUpcomingPayments = false
    @AppStorage("dashboardHideCategories") var hideCategories = false
    @AppStorage("dashboardHideInsights") var hideInsights = false
    @AppStorage("dashboardHidePausedFinished") var hidePausedFinished = false

    @Query(sort: \Payable.nextDueDate) var allPayables: [Payable]
    @Query(sort: \Category.name) var categories: [Category]

    /// Optional callbacks used when embedded in a NavigationSplitView (iPad / Foldable / macOS).
    var selectedFilter: PayableFilter? = nil
    var selectedFeatureRoute: DashboardRoute? = nil
    var onSelectFilter: ((PayableFilter) -> Void)? = nil
    var onOpenInsights: (() -> Void)? = nil
    var onOpenAiAdvisor: (() -> Void)? = nil
    var onOpenPriceTracker: (() -> Void)? = nil
    var onManageCategories: (() -> Void)? = nil
    var showAddToolbarButton: Bool = true
    var isPadSidebar: Bool = false
    var resetNavigationTrigger: Int = 0
    var externalNavigationPath: Binding<NavigationPath>? = nil

    @State var priceTrackerService = PriceIncreaseTrackerService.shared
    @State var exchangeService = CurrencyExchangeService.shared
    @State var internalNavigationPath = NavigationPath()
    @State var selectedPayableForDetail: Payable?
    @State var payableToEdit: Payable?
    @State var showingAddPayableSheet = false
    @State var showingAddCategorySheet = false
    @State var showingEmailScannerSheet = false
    #if os(macOS)
    @State var macContainerWidth: CGFloat = 920
    #endif

    var activeNavigationPath: Binding<NavigationPath> {
        externalNavigationPath ?? $internalNavigationPath
    }

    func pushRoute(_ route: DashboardRoute) {
        activeNavigationPath.wrappedValue.append(route)
    }

    init(
        selectedFilter: PayableFilter? = nil,
        selectedFeatureRoute: DashboardRoute? = nil,
        onSelectFilter: ((PayableFilter) -> Void)? = nil,
        onOpenInsights: (() -> Void)? = nil,
        onOpenAiAdvisor: (() -> Void)? = nil,
        onOpenPriceTracker: (() -> Void)? = nil,
        onManageCategories: (() -> Void)? = nil,
        showAddToolbarButton: Bool = true,
        isPadSidebar: Bool = false,
        resetNavigationTrigger: Int = 0,
        navigationPath: Binding<NavigationPath>? = nil
    ) {
        self.selectedFilter = selectedFilter
        self.selectedFeatureRoute = selectedFeatureRoute
        self.onSelectFilter = onSelectFilter
        self.onOpenInsights = onOpenInsights
        self.onOpenAiAdvisor = onOpenAiAdvisor
        self.onOpenPriceTracker = onOpenPriceTracker
        self.onManageCategories = onManageCategories
        self.showAddToolbarButton = showAddToolbarButton
        self.isPadSidebar = isPadSidebar
        self.resetNavigationTrigger = resetNavigationTrigger
        self.externalNavigationPath = navigationPath
    }

    // MARK: - Derived Data (Matching Android Dashboard Logic)

    var activePayables: [Payable] {
        allPayables.filter { $0.isActive }
    }

    var pausedPayables: [Payable] {
        allPayables.filter { $0.isPaused && !$0.isFinished }
    }

    var finishedPayables: [Payable] {
        allPayables.filter { $0.isFinished }
    }

    var payablesDueThisWeek: [Payable] {
        activePayables.filter { $0.isDueThisWeek() }
    }

    var payablesDueThisMonth: [Payable] {
        activePayables.filter { $0.isDueThisMonth() }
    }

    var upcomingPayments: [Payable] {
        payablesDueThisMonth.sorted { $0.nextDueDate < $1.nextDueDate }
    }

    var dashboardInsightsSummary: DashboardInsightsSummary {
        let rates = exchangeService.ratesPerUSD.isEmpty ? nil : exchangeService.ratesPerUSD
        return SpendingInsightsCalculator.summarizeForDashboard(
            activePayables: activePayables,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: rates
        )
    }

    func activeCount(for category: Category) -> Int {
        activePayables.filter { $0.category?.id == category.id }.count
    }

    func openFilter(_ filter: PayableFilter) {
        if let onSelectFilter {
            onSelectFilter(filter)
        } else {
            pushRoute(.payables(filter))
        }
    }

    // MARK: - Body

    var body: some View {
        Group {
            if onSelectFilter != nil {
                dashboardScrollContent
            } else {
                NavigationStack(path: activeNavigationPath) {
                    dashboardScrollContent
                        .navigationDestination(for: DashboardRoute.self) { route in
                            switch route {
                            case .payables(let filter):
                                PayablesListView(filter: filter, embedInNavigationStack: false)
                            case .payableDetail(let payable):
                                PayableDetailView(payable: payable)
                            case .insights:
                                #if os(iOS)
                                InsightsView(
                                    embedInNavigationStack: false,
                                    onAddPayable: hasVerticalSideBar ? { showingAddPayableSheet = true } : nil,
                                    onAddCategory: hasVerticalSideBar ? { showingAddCategorySheet = true } : nil
                                )
                                #else
                                InsightsView(embedInNavigationStack: false)
                                #endif
                            case .aiAdvisor:
                                #if os(iOS)
                                AiAdvisorView(
                                    embedInNavigationStack: false,
                                    onAddPayable: hasVerticalSideBar ? { showingAddPayableSheet = true } : nil,
                                    onAddCategory: hasVerticalSideBar ? { showingAddCategorySheet = true } : nil
                                )
                                #else
                                AiAdvisorView(embedInNavigationStack: false)
                                #endif
                            case .priceTracker:
                                #if os(iOS)
                                PriceIncreaseTrackerView(
                                    embedInNavigationStack: false,
                                    onAddPayable: hasVerticalSideBar ? { showingAddPayableSheet = true } : nil,
                                    onAddCategory: hasVerticalSideBar ? { showingAddCategorySheet = true } : nil
                                )
                                #else
                                PriceIncreaseTrackerView(embedInNavigationStack: false)
                                #endif
                            case .categoryManager:
                                CategoryManagerView()
                            }
                        }
                }
            }
        }
        .task(id: "\(defaultCurrency)-\(activePayables.contains { $0.activeCurrencyCode.uppercased() != defaultCurrency.uppercased() })") {
            let hasForeign = activePayables.contains { $0.activeCurrencyCode.uppercased() != defaultCurrency.uppercased() }
            if hasForeign {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .sheet(isPresented: $showingAddPayableSheet) {
            #if os(macOS)
            AddEditPayableSheet()
                .macOSSheetFrame(minWidth: 560, idealWidth: 600, minHeight: 580, idealHeight: 680)
            #else
            NavigationStack {
                AddEditPayableSheet()
            }
            #endif
        }
        .sheet(item: $payableToEdit) { payable in
            #if os(macOS)
            AddEditPayableSheet(payableToEdit: payable)
                .macOSSheetFrame(minWidth: 560, idealWidth: 600, minHeight: 580, idealHeight: 680)
            #else
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
            #endif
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
            if !activeNavigationPath.wrappedValue.isEmpty {
                activeNavigationPath.wrappedValue = NavigationPath()
            }
            selectedPayableForDetail = nil
        }
    }

    // MARK: - Main Scroll Content

    var dashboardScrollContent: some View {
        Group {
            #if os(macOS)
            macOSDashboardContent
            #else
            iOSDashboardListContent
            #endif
        }
        #if os(macOS)
        .navigationTitle("Dashboard")
        #else
        .navigationTitle("Payables")
        #endif
        #if os(iOS)
        .navigationBarTitleDisplayMode(isPadSidebar ? .inline : .large)
        #endif
        .toolbar {
            #if os(iOS)
            if isPadSidebar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("Payables")
                        .font(.title2.bold())
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .padding(.leading, 6)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .principal) {
                    Color.clear
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
            }
            #endif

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
            if showAddToolbarButton {
                ToolbarItem(placement: .primaryAction) {
                    SideBarAddControl(
                        onAddPayable: { showingAddPayableSheet = true },
                        onAddCategory: { showingAddCategorySheet = true }
                    )
                }
                .preferVerticalBarAxis()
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

    var iOSDashboardListContent: some View {
        let list = List {
            #if os(iOS)
            if isLockedLeftPane && !isPadSidebar {
                Section {
                    Text("Payables")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.primary)
                        .listRowInsets(EdgeInsets(top: 28, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listSectionMargins(.horizontal, 0)
            }
            #endif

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

        return Group {
            #if os(iOS)
            if isPadSidebar {
                list
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
            } else {
                list
                    .nativeGroupedListStyle()
            }
            #else
            list
                .nativeGroupedListStyle()
            #endif
        }
    }

    #if os(macOS)
    var macThisWeekTotal: Decimal {
        payablesDueThisWeek.reduce(Decimal(0)) {
            $0 + ($1.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? 0)
        }
    }

    var macThisMonthTotal: Decimal {
        payablesDueThisMonth.reduce(Decimal(0)) {
            $0 + ($1.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? 0)
        }
    }

    var macOSDashboardContent: some View {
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
                            pushRoute(.insights)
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

    var macCategoriesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DesktopSectionHeader(
                title: "Categories",
                count: categories.isEmpty ? nil : categories.count,
                trailingActionTitle: "Manage",
                trailingAction: {
                    if let onManageCategories {
                        onManageCategories()
                    } else {
                        pushRoute(.categoryManager)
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
                        .nativeSecondaryButton()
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
                                    .appAmountFont(.caption, weight: .semibold)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color(white: colorScheme == .dark ? 0.44 : 0.42), in: Capsule())

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .desktopHoverCard(cornerRadius: 10)
                        .padding(.horizontal, 6)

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

    var macInsightsCard: some View {
        let alertCount = priceTrackerService.activeAlertCount

        return VStack(alignment: .leading, spacing: 12) {
            DesktopSectionHeader(title: "Insights & Tools")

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
                        pushRoute(.insights)
                    }
                }

                Divider().padding(.leading, 66)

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
                        pushRoute(.aiAdvisor)
                    }
                }

                Divider().padding(.leading, 66)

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
                        pushRoute(.priceTracker)
                    }
                }
            }
            .padding(.vertical, 4)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        }
    }

    func macFeatureCardRow(
        title: String,
        subtitle: String,
        subtitleColor: Color = .secondary,
        iconName: String,
        tint: Color,
        badgeCount: Int? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NativeMetrics.featureRowIconToLabelSpacing) {
                NativeIconBadge(
                    systemName: iconName,
                    tint: tint,
                    size: 36,
                    cornerRadius: 9,
                    symbolSize: 17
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
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .desktopHoverCard(cornerRadius: 10)
        .padding(.horizontal, 6)
    }

    var macPausedFinishedStrip: some View {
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

    func updateNotification(for payable: Payable) {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
    #endif

}
