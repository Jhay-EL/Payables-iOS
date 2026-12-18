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
        Section("Overview") {
            filterRow(
                title: "All",
                count: activePayables.count,
                iconName: "square.grid.2x2.fill",
                tint: .accentColor,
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
                                defaultCurrency: defaultCurrency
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
                    .contextMenu {
                        Button(role: .destructive) {
                            categoryToDelete = category
                        } label: {
                            Label("Delete Category", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            categoryToDelete = category
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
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
    }

    // MARK: - 4. Insights, AI Savings Advisor & Price Increase Tracker Section

    private var insightsSection: some View {
        Section("Insights") {
            // Row 1: Spending Insights
            featureRow(
                title: "Spending Insights",
                subtitle: insightsSubtitle,
                iconName: "chart.bar.xaxis",
                tint: .accentColor,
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
                        .font(.body)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(isSelected ? tint.opacity(0.12) : nil)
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
                        .font(.body)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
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
        } else {
            NavigationLink {
                destination()
            } label: {
                rowContent
            }
        }
    }
}

// MARK: - Upcoming Payment Card (Native Apple Grouped Surface)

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
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    VStack(spacing: 0) {
                        Text(dayString)
                            .font(.headline.bold())
                            .monospacedDigit()
                            .foregroundStyle(payable.color.contrastingForegroundColor)

                        Text(monthString)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(payable.color.secondaryContrastingForegroundColor)
                    }
                    .frame(width: 42, height: 44)
                    .background(payable.color.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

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
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous))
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
