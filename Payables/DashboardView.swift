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

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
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

    @State private var priceTrackerService = PriceIncreaseTrackerService.shared
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var navigationFilter: PayableFilter?
    @State private var selectedPayableForDetail: Payable?
    @State private var showingInsightsPush = false
    @State private var showingAiAdvisorPush = false
    @State private var showingPriceTrackerPush = false
    @State private var showingAddPayableSheet = false
    @State private var showingAddCategorySheet = false
    @State private var showingCustomizeSheet = false
    @State private var showingCategoryManager = false
    @State private var categoryToDelete: Category?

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
        .sheet(isPresented: $showingAddPayableSheet) {
            NavigationStack {
                AddEditPayableSheet()
            }
        }
        .sheet(isPresented: $showingAddCategorySheet) {
            QuickAddCategorySheet()
        }
        .sheet(isPresented: $showingCustomizeSheet) {
            CustomizeDashboardSheet(
                hideUpcomingPayments: $hideUpcomingPayments,
                hideCategories: $hideCategories,
                hideInsights: $hideInsights,
                hidePausedFinished: $hidePausedFinished
            )
        }
        .alert(
            "Delete Category",
            isPresented: Binding(
                get: { categoryToDelete != nil },
                set: { if !$0 { categoryToDelete = nil } }
            ),
            presenting: categoryToDelete
        ) { category in
            Button("Delete", role: .destructive) {
                withAnimation {
                    modelContext.delete(category)
                    try? modelContext.save()
                }
                categoryToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                categoryToDelete = nil
            }
        } message: { category in
            Text("Delete '\(category.name)'? Payables in this category won't be deleted.")
        }
    }

    // MARK: - Main Scroll Content

    private var dashboardScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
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
            .padding(.vertical, 12)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
        .navigationTitle("Payables")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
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
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }

            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Button {
                        showingCustomizeSheet = true
                    } label: {
                        Label("Customize Dashboard", systemImage: "slider.horizontal.3")
                    }

                    Button {
                        showingCategoryManager = true
                    } label: {
                        Label("Manage Categories", systemImage: "folder")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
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
        }
    }

    // MARK: - 1. Overview Section

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Overview")

            groupedCardContainer {
                DashboardGroupRow(
                    title: "All",
                    subtitle: "View all payables",
                    count: activePayables.count,
                    iconName: "square.grid.2x2.fill",
                    tint: .accentColor,
                    isSelected: selectedFilter == .all
                ) {
                    openFilter(.all)
                }

                rowDivider

                DashboardGroupRow(
                    title: "This Week",
                    subtitle: "Due this week",
                    count: payablesDueThisWeek.count,
                    iconName: "calendar.badge.clock",
                    tint: .indigo,
                    isSelected: selectedFilter == .thisWeek
                ) {
                    openFilter(.thisWeek)
                }

                rowDivider

                DashboardGroupRow(
                    title: "This Month",
                    subtitle: "Due this month",
                    count: payablesDueThisMonth.count,
                    iconName: "calendar",
                    tint: .teal,
                    isSelected: selectedFilter == .thisMonth
                ) {
                    openFilter(.thisMonth)
                }
            }
        }
    }

    // MARK: - 2. Upcoming Payments Carousel

    private var upcomingPaymentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Upcoming Payments")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if !upcomingPayments.isEmpty {
                    Text("\(upcomingPayments.count) upcoming")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 20)

            if upcomingPayments.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("No upcoming payments due this month")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
                .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(upcomingPayments) { payable in
                            UpcomingPaymentCardView(
                                payable: payable,
                                defaultCurrency: defaultCurrency
                            ) {
                                selectedPayableForDetail = payable
                            }
                            .frame(width: 214, height: 152)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }

    // MARK: - 3. Categories Section

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Categories")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if onSelectFilter == nil {
                    Button("Manage") {
                        showingCategoryManager = true
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
            .padding(.horizontal, 20)

            if categories.isEmpty {
                groupedCardContainer {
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
                    .padding(16)
                }
            } else {
                groupedCardContainer {
                    ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                        let filter = PayableFilter.category(id: category.id, name: category.name)
                        DashboardGroupRow(
                            title: category.name,
                            subtitle: nil,
                            count: activeCount(for: category),
                            iconName: category.iconName,
                            tint: category.color,
                            isSelected: selectedFilter == filter
                        ) {
                            openFilter(filter)
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                categoryToDelete = category
                            } label: {
                                Label("Delete Category", systemImage: "trash")
                            }
                        }

                        if index < categories.count - 1 {
                            rowDivider
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Insights, AI Savings Advisor & Price Increase Tracker Section

    private var insightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Insights")

            groupedCardContainer {
                // Row 1: Spending Insights
                DashboardFeatureRow(
                    title: "Spending Insights",
                    subtitle: insightsSubtitle,
                    iconName: "chart.bar.xaxis",
                    tint: .accentColor
                ) {
                    if let onOpenInsights {
                        onOpenInsights()
                    } else {
                        showingInsightsPush = true
                    }
                }

                rowDivider

                // Row 2: AI Savings Advisor
                DashboardFeatureRow(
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

                rowDivider

                // Row 3: Price Increase Tracker
                let alertCount = priceTrackerService.activeAlertCount
                DashboardFeatureRow(
                    title: "Price Increase Tracker",
                    subtitle: priceTrackerSubtitle(alertCount: alertCount),
                    subtitleColor: alertCount > 0 ? .red : .secondary,
                    iconName: "chart.line.uptrend.xyaxis",
                    tint: alertCount > 0 ? .red : .teal,
                    badgeCount: alertCount > 0 ? alertCount : nil,
                    badgeTint: .red
                ) {
                    if let onOpenPriceTracker {
                        onOpenPriceTracker()
                    } else {
                        showingPriceTrackerPush = true
                    }
                }
            }
        }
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
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Paused & Finished")

            groupedCardContainer {
                DashboardGroupRow(
                    title: "Paused",
                    subtitle: "Temporarily suspended",
                    count: pausedPayables.count,
                    iconName: "pause.circle.fill",
                    tint: .orange,
                    isSelected: selectedFilter == .paused
                ) {
                    openFilter(.paused)
                }

                rowDivider

                DashboardGroupRow(
                    title: "Finished",
                    subtitle: "Completed payments",
                    count: finishedPayables.count,
                    iconName: "checkmark.circle.fill",
                    tint: .green,
                    isSelected: selectedFilter == .finished
                ) {
                    openFilter(.finished)
                }
            }
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 20)
    }

    private func groupedCardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 68)
    }
}

// MARK: - Dashboard Group Row

private struct DashboardGroupRow: View {
    let title: String
    let subtitle: String?
    let count: Int
    let iconName: String
    let tint: Color
    var isSelected: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .frame(width: 40, height: 40)

                    Image(systemName: iconName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text("\(count)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(tint.opacity(0.14))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(isSelected ? tint.opacity(0.10) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dashboard Feature Row (Insights, AI Advisor, Price Tracker)

private struct DashboardFeatureRow: View {
    let title: String
    let subtitle: String
    var subtitleColor: Color = .secondary
    let iconName: String
    let tint: Color
    var badgeCount: Int? = nil
    var badgeTint: Color = .red
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .frame(width: 40, height: 40)

                    Image(systemName: iconName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.subheadline)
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
                        .background(badgeTint)
                        .clipShape(Capsule())
                }

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Upcoming Payment Card (Android Date-Badge Style Adapted for iOS)

private struct UpcomingPaymentCardView: View {
    let payable: Payable
    let defaultCurrency: String
    let onTap: () -> Void

    private var dayString: String {
        payable.nextDueDate.formatted(.dateTime.day(.twoDigits))
    }

    private var monthString: String {
        payable.nextDueDate.formatted(.dateTime.month(.abbreviated)).uppercased()
    }

    private var displayPrice: String {
        if payable.currencyCode != defaultCurrency {
            let converted = payable.convertedAmount(targetCurrency: defaultCurrency)
            return converted.formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Top Row: Date Badge + Title & Relative Due Date
                HStack(alignment: .top, spacing: 11) {
                    // Calendar Date Badge in Payable's Brand Color
                    VStack(spacing: 1) {
                        Text(dayString)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(payable.color.contrastingForegroundColor)

                        Text(monthString)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(payable.color.secondaryContrastingForegroundColor)
                    }
                    .frame(width: 48, height: 50)
                    .background(payable.color)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(payable.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(payable.relativeDueDateString)
                            .font(.caption)
                            .foregroundStyle(payable.isOverdue ? .red : .secondary)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 12)

                // Bottom Row: Billing Cycle Chip + Converted Price
                HStack(alignment: .bottom) {
                    Text(payable.billingCycle.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(payable.color.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Spacer()

                    Text(displayPrice)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Customize Dashboard Sheet (Hide / Show Panels)

private struct CustomizeDashboardSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var hideUpcomingPayments: Bool
    @Binding var hideCategories: Bool
    @Binding var hideInsights: Bool
    @Binding var hidePausedFinished: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Show Upcoming Payments", isOn: Binding(
                        get: { !hideUpcomingPayments },
                        set: { hideUpcomingPayments = !$0 }
                    ))

                    Toggle("Show Categories", isOn: Binding(
                        get: { !hideCategories },
                        set: { hideCategories = !$0 }
                    ))

                    Toggle("Show Insights", isOn: Binding(
                        get: { !hideInsights },
                        set: { hideInsights = !$0 }
                    ))

                    Toggle("Show Paused & Finished", isOn: Binding(
                        get: { !hidePausedFinished },
                        set: { hidePausedFinished = !$0 }
                    ))
                } header: {
                    Text("Dashboard Panels")
                } footer: {
                    Text("Choose which sections appear on your Payables dashboard.")
                }
            }
            .navigationTitle("Customize Dashboard")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Quick Add Category Sheet

private struct QuickAddCategorySheet: View {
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
                }

                Section("Color") {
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
                }
            }
            .navigationTitle("New Category")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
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
                }
            }
        }
        .presentationDetents([.medium])
    }
}
