//
//  PayablesListView.swift
//  Payables
//
//  Redesigned to match Android Payables' PayableScreen (Hero Total + Vibrant Stacked Cards,
//  Sort/Filter/Search, and Mark-as-Paid confirmation), crafted natively for iOS/iPadOS/macOS.
//

import SwiftUI
import SwiftData

struct PayablesListView: View {
    @Environment(\.modelContext) private var modelContext

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @State private var exchangeService = CurrencyExchangeService.shared

    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]
    @Query(sort: \Category.name) private var categories: [Category]

    var filter: PayableFilter = .all
    var embedInNavigationStack: Bool = true
    var onBack: (() -> Void)? = nil

    @State private var searchText: String = ""
    @State private var selectedBillingCycle: BillingCycle? = nil
    @State private var selectedPaymentMethodIDs: Set<UUID> = []
    @State private var sortOption: SortOption = .dueDate
    @State private var sortDirection: SortDirection = .ascending

    @State private var showingAddSheet = false
    @State private var showingFilterSheet = false
    @State private var payableToEdit: Payable?
    @State private var payablePendingMarkPaid: Payable?
    @State private var payablePendingDelete: Payable?
    @State private var paymentHapticTrigger = 0
    #if os(macOS)
    @State private var selectedPayableID: UUID? = nil
    @State private var isInspectorPresented: Bool = false
    @State private var macSortOrder: [KeyPathComparator<Payable>] = [
        KeyPathComparator(\Payable.nextDueDate, order: .forward)
    ]
    #endif

    enum SortOption: String, CaseIterable, Identifiable {
        case dueDate = "Due Date"
        case amount = "Amount"
        case name = "Name"
        case dateAdded = "Date Added"

        var id: String { rawValue }
    }

    enum SortDirection: String, CaseIterable {
        case ascending = "Ascending"
        case descending = "Descending"
    }

    // MARK: - Derived Filtered & Sorted Payables

    private var scopedPayables: [Payable] {
        filter.apply(to: allPayables)
    }

    private var availablePaymentMethods: [PaymentMethod] {
        var seen = Set<UUID>()
        var methods: [PaymentMethod] = []
        for payable in scopedPayables {
            if let method = payable.paymentMethod, !seen.contains(method.id) {
                seen.insert(method.id)
                methods.append(method)
            }
        }
        return methods.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var hasFilterCriteria: Bool {
        selectedBillingCycle != nil || !selectedPaymentMethodIDs.isEmpty
    }

    private var hasActiveInternalFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasFilterCriteria
    }

    private var displayedPayables: [Payable] {
        var list = scopedPayables

        // Internal filter sheet criteria
        if let cycle = selectedBillingCycle {
            list = list.filter { $0.billingCycle == cycle }
        }
        if !selectedPaymentMethodIDs.isEmpty {
            list = list.filter { payable in
                guard let id = payable.paymentMethod?.id else { return false }
                return selectedPaymentMethodIDs.contains(id)
            }
        }

        // Search query
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(trimmedQuery) ||
                $0.planDetails.localizedCaseInsensitiveContains(trimmedQuery) ||
                ($0.category?.name.localizedCaseInsensitiveContains(trimmedQuery) ?? false) ||
                $0.notes.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }

        // Sort (matching Android's SortOption + SortDirection)
        list.sort { lhs, rhs in
            let ascendingResult: Bool
            switch sortOption {
            case .name:
                ascendingResult = lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .amount:
                let lhsVal = lhs.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? lhs.amount
                let rhsVal = rhs.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable) ?? rhs.amount
                ascendingResult = lhsVal < rhsVal
            case .dueDate:
                if filter.isFinishedList {
                    ascendingResult = (lhs.finishedAt ?? lhs.createdAt) > (rhs.finishedAt ?? rhs.createdAt)
                } else if filter.isPausedList {
                    ascendingResult = (lhs.pausedAt ?? lhs.createdAt) > (rhs.pausedAt ?? rhs.createdAt)
                } else {
                    ascendingResult = lhs.nextDueDate < rhs.nextDueDate
                }
            case .dateAdded:
                ascendingResult = lhs.createdAt < rhs.createdAt
            }
            return sortDirection == .ascending ? ascendingResult : !ascendingResult
        }

        return list
    }

    /// Total displayed amount in the user's default currency (excludes unconverted foreign entries).
    private var totalDisplayAmount: Decimal {
        displayedPayables.reduce(Decimal(0)) { partial, payable in
            switch filter {
            case .all, .category, .paused, .finished:
                let converted = payable.convertedMonthlyEquivalentIfAvailable(
                    targetCurrency: defaultCurrency,
                    rateTable: exchangeService.rateTable
                ) ?? 0
                return partial + converted
            case .thisWeek, .thisMonth:
                let converted = payable.convertedAmountIfAvailable(
                    targetCurrency: defaultCurrency,
                    rateTable: exchangeService.rateTable
                ) ?? 0
                return partial + converted
            }
        }
    }

    private var totalSubtitle: String {
        hasActiveInternalFilters ? "Filtered total" : filter.defaultTotalSubtitle
    }

    private var initialCategoryForNewPayable: Category? {
        guard let catID = filter.categoryID else { return nil }
        return categories.first { $0.id == catID }
    }

    private var effectiveNavigationTitle: String {
        #if os(macOS)
        if case .all = filter { return "All Payables" }
        #endif
        return filter.title
    }

    #if os(macOS)
    private var selectedPayable: Payable? {
        guard let selectedPayableID else { return nil }
        return displayedPayables.first { $0.id == selectedPayableID }
            ?? allPayables.first { $0.id == selectedPayableID }
    }

    private var overdueActiveCount: Int {
        displayedPayables.filter { $0.isActive && $0.isOverdue }.count
    }

    private func syncSortFromMacTable(_ order: [KeyPathComparator<Payable>]) {
        guard let first = order.first else { return }
        let ascending = first.order == .forward
        switch first.keyPath {
        case \Payable.title:
            sortOption = .name
        case \Payable.amount:
            sortOption = .amount
        case \Payable.createdAt:
            sortOption = .dateAdded
        default:
            sortOption = .dueDate
        }
        sortDirection = ascending ? .ascending : .descending
    }

    private func syncMacTableSortFromOption() {
        let order: SortOrder = sortDirection == .ascending ? .forward : .reverse
        switch sortOption {
        case .name:
            macSortOrder = [KeyPathComparator(\Payable.title, order: order)]
        case .amount:
            macSortOrder = [KeyPathComparator(\Payable.amount, order: order)]
        case .dueDate:
            macSortOrder = [KeyPathComparator(\Payable.nextDueDate, order: order)]
        case .dateAdded:
            macSortOrder = [KeyPathComparator(\Payable.createdAt, order: order)]
        }
    }
    #endif

    // MARK: - Body

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    listContent
                }
            } else {
                listContent
            }
        }
        .task(id: "\(defaultCurrency)-\(allPayables.contains { $0.currencyCode.uppercased() != defaultCurrency.uppercased() })") {
            let hasForeign = allPayables.contains { $0.currencyCode.uppercased() != defaultCurrency.uppercased() }
            if hasForeign {
                await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: true)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            NavigationStack {
                AddEditPayableSheet(initialCategory: initialCategoryForNewPayable)
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 590, minHeight: 600, idealHeight: 690)
        }
        .sheet(item: $payableToEdit) { payable in
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 590, minHeight: 600, idealHeight: 690)
        }
        #if os(iOS)
        .sheet(isPresented: $showingFilterSheet) {
            PayablesFilterSheet(
                selectedBillingCycle: $selectedBillingCycle,
                selectedPaymentMethodIDs: $selectedPaymentMethodIDs,
                availablePaymentMethods: availablePaymentMethods
            )
        }
        #endif
        .alert(
            "Delete Payable",
            isPresented: Binding(
                get: { payablePendingDelete != nil },
                set: { if !$0 { payablePendingDelete = nil } }
            ),
            presenting: payablePendingDelete
        ) { payable in
            Button("Delete", role: .destructive) {
                deletePayable(payable)
                payablePendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                payablePendingDelete = nil
            }
        } message: { payable in
            Text("Are you sure you want to delete '\(payable.title)'? This cannot be undone.")
        }
        .alert(
            "Mark as Paid?",
            isPresented: Binding(
                get: { payablePendingMarkPaid != nil },
                set: { if !$0 { payablePendingMarkPaid = nil } }
            ),
            presenting: payablePendingMarkPaid
        ) { payable in
            Button("Mark Paid") {
                confirmMarkAsPaid(payable)
                payablePendingMarkPaid = nil
            }
            Button("Cancel", role: .cancel) {
                payablePendingMarkPaid = nil
            }
        } message: { payable in
            if let nextDate = payable.previewNextDueDateAfterPayment() {
                Text("'\(payable.title)' will advance to its next due date on \(nextDate.formatted(date: .long, time: .omitted)).")
            } else {
                Text("This will mark '\(payable.title)' as completed.")
            }
        }
    }

    // MARK: - List Content

    private var listContent: some View {
        Group {
            #if os(macOS)
            macOSContent
            #else
            iOSListContent
            #endif
        }
        .adaptiveSearchable(text: $searchText, prompt: "Search payables")
        .navigationTitle(effectiveNavigationTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.success, trigger: paymentHapticTrigger)
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .automatic) {
                Menu {
                    Picker("Sort By", selection: $sortOption) {
                        ForEach(SortOption.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }

                    Divider()

                    Picker("Direction", selection: $sortDirection) {
                        Label("Ascending", systemImage: "arrow.up").tag(SortDirection.ascending)
                        Label("Descending", systemImage: "arrow.down").tag(SortDirection.descending)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort Payables")
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    showingFilterSheet.toggle()
                } label: {
                    Label(
                        hasFilterCriteria ? "Filter (Active)" : "Filter",
                        systemImage: hasFilterCriteria
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle"
                    )
                }
                .help("Filter by Cycle or Payment Method")
                .popover(isPresented: $showingFilterSheet, arrowEdge: .bottom) {
                    PayablesFilterPopoverContent(
                        selectedBillingCycle: $selectedBillingCycle,
                        selectedPaymentMethodIDs: $selectedPaymentMethodIDs,
                        availablePaymentMethods: availablePaymentMethods,
                        onClose: { showingFilterSheet = false }
                    )
                }
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isInspectorPresented.toggle()
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Details Inspector")
            }

            if !filter.isPausedList && !filter.isFinishedList {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("New Payable", systemImage: "plus")
                    }
                    .help("New Payable (⌘N)")
                }
            }
            #else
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

            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !filter.isPausedList && !filter.isFinishedList {
                        Button {
                            showingAddSheet = true
                        } label: {
                            Label("Add Payable", systemImage: "plus")
                        }
                    }

                    Button {
                        showingFilterSheet = true
                    } label: {
                        Label(
                            hasFilterCriteria ? "Filter (Active)" : "Filter",
                            systemImage: hasFilterCriteria
                                ? "line.3.horizontal.decrease.circle.fill"
                                : "line.3.horizontal.decrease.circle"
                        )
                    }

                    Menu {
                        Picker("Sort By", selection: $sortOption) {
                            ForEach(SortOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }

                        Divider()

                        Picker("Direction", selection: $sortDirection) {
                            Label("Ascending", systemImage: "arrow.up").tag(SortDirection.ascending)
                            Label("Descending", systemImage: "arrow.down").tag(SortDirection.descending)
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                } label: {
                    Label(
                        "Options",
                        systemImage: hasFilterCriteria ? "ellipsis.circle.fill" : "ellipsis"
                    )
                }
                .accessibilityLabel("Payables Options")
            }
            #endif
        }
    }

    private var iOSListContent: some View {
        List {
            // Hero Total Summary
            Section {
                heroTotalHeader
            }
            .nativeAdaptiveRowBackground()

            // Active Filter Chips Summary (if filter sheet has criteria)
            if hasFilterCriteria {
                Section {
                    activeFiltersBar
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            // Native Payable Rows or Empty State
            if displayedPayables.isEmpty {
                Section {
                    emptyStateView
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
            } else {
                Section("\(displayedPayables.count) \(displayedPayables.count == 1 ? "Payable" : "Payables")") {
                    ForEach(displayedPayables) { payable in
                        NavigationLink {
                            PayableDetailView(payable: payable)
                        } label: {
                            NativePayableRow(
                                payable: payable,
                                defaultCurrency: defaultCurrency,
                                rateTable: exchangeService.rateTable
                            )
                        }
                        .appRowDensity()
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if payable.isActive {
                                Button {
                                    confirmMarkAsPaid(payable)
                                } label: {
                                    Label("Mark Paid", systemImage: "checkmark.circle.fill")
                                }
                                .tint(.green)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                withAnimation(.spring) {
                                    payable.toggleFinished()
                                    updateNotification(for: payable)
                                    try? modelContext.save()
                                }
                            } label: {
                                Label(
                                    payable.isFinished ? "Reactivate" : "Finish",
                                    systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "flag.checkered.circle.fill"
                                )
                            }
                            .tint(payable.isFinished ? .blue : .indigo)

                            if !payable.isFinished {
                                Button {
                                    withAnimation(.spring) {
                                        payable.togglePause()
                                        updateNotification(for: payable)
                                        try? modelContext.save()
                                    }
                                } label: {
                                    Label(
                                        payable.isPaused ? "Resume" : "Pause",
                                        systemImage: payable.isPaused ? "play.circle.fill" : "pause.circle.fill"
                                    )
                                }
                                .tint(.orange)
                            }
                        }
                        .contextMenu {
                            payableContextMenuItems(for: payable)
                        }
                    }
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedListStyle()
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: displayedPayables.map(\.id))
    }

    #if os(macOS)
    private var macOSContent: some View {
        VStack(spacing: 14) {
            // Compact Summary Header Bar
            macSummaryHeaderBar
                .padding(.horizontal, 20)
                .padding(.top, 16)

            if hasFilterCriteria {
                activeFiltersBar
                    .padding(.horizontal, 20)
            }

            if displayedPayables.isEmpty {
                Spacer(minLength: 20)
                emptyStateView
                    .padding(.horizontal, 24)
                Spacer(minLength: 40)
            } else {
                Table(displayedPayables, selection: $selectedPayableID, sortOrder: $macSortOrder) {
                    TableColumn("Payable", value: \.title) { payable in
                        HStack(spacing: 10) {
                            NativePayableIconBadge(
                                iconName: payable.iconName,
                                customIconFileName: payable.customIconFileName,
                                customIconData: payable.customIconData,
                                tint: payable.color,
                                size: 28,
                                cornerRadius: 7
                            )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(payable.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                let plan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !plan.isEmpty {
                                    Text(plan)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .width(min: 170, ideal: 230)

                    TableColumn("Category") { payable in
                        if let category = payable.category {
                            HStack(spacing: 6) {
                                Image(systemName: category.iconName)
                                    .font(.caption)
                                    .foregroundStyle(category.color)
                                Text(category.name)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("—")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 100, ideal: 140)

                    TableColumn("Payment Method") { payable in
                        if let method = payable.paymentMethod {
                            HStack(spacing: 6) {
                                Image(systemName: method.iconName)
                                    .font(.caption)
                                    .foregroundStyle(method.color)
                                Text(method.displayTitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("—")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 95, ideal: 135)

                    TableColumn("Cycle") { payable in
                        Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .width(min: 72, ideal: 88)

                    TableColumn("Next Due", value: \.nextDueDate) { payable in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(payable.relativeDueDateString)
                                .font(.subheadline)
                                .foregroundStyle(payable.isOverdue && payable.isActive ? Color.red : Color.primary)
                                .lineLimit(1)

                            Text(payable.nextDueDate.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .width(min: 98, ideal: 120)

                    TableColumn("Amount", value: \.amount) { payable in
                        let hasDiff = payable.currencyCode.uppercased() != defaultCurrency.uppercased()
                        let converted = hasDiff
                            ? payable.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: exchangeService.rateTable)
                            : payable.amount
                        let primaryText = (converted ?? payable.amount).formatted(
                            .currency(code: converted != nil ? defaultCurrency : payable.currencyCode)
                        )

                        VStack(alignment: .trailing, spacing: 1) {
                            Text(primaryText)
                                .appAmountFont(.subheadline, weight: .semibold)
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if hasDiff && converted != nil {
                                Text(payable.formattedAmount)
                                    .appAmountFont(.caption2, weight: .regular)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 90, ideal: 112)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: true))
                .scrollContentBackground(.hidden)
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if let firstID = ids.first,
                       let payable = displayedPayables.first(where: { $0.id == firstID }) {
                        payableContextMenuItems(for: payable, includeInspectorOption: true)
                    }
                } primaryAction: { ids in
                    if let firstID = ids.first,
                       let payable = displayedPayables.first(where: { $0.id == firstID }) {
                        selectedPayableID = payable.id
                        isInspectorPresented = true
                        payableToEdit = payable
                    }
                }
                .onChange(of: macSortOrder) { _, newOrder in
                    syncSortFromMacTable(newOrder)
                }
                .onChange(of: sortOption) { _, _ in
                    syncMacTableSortFromOption()
                }
                .onChange(of: sortDirection) { _, _ in
                    syncMacTableSortFromOption()
                }
                .onChange(of: selectedPayableID) { _, newID in
                    if newID != nil && !isInspectorPresented {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isInspectorPresented = true
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .background(AppCanvasBackdropView())
        .inspector(isPresented: $isInspectorPresented) {
            Group {
                if let selectedPayable {
                    PayableDetailView(
                        payable: selectedPayable,
                        presentationStyle: .inspector,
                        onDeleted: {
                            selectedPayableID = nil
                            isInspectorPresented = false
                        }
                    )
                    .id(selectedPayable.id)
                } else {
                    ContentUnavailableView(
                        "No Selection",
                        systemImage: "sidebar.right",
                        description: Text("Select a payable from the table to inspect its schedule, details, and quick actions.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppCanvasBackdropView())
                }
            }
            .inspectorColumnWidth(min: 310, ideal: 345, max: 420)
        }
    }

    private var macSummaryHeaderBar: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(filter.totalHeaderTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Text(totalDisplayAmount.formatted(.currency(code: defaultCurrency)))
                    .appAmountFont(.title, weight: .bold)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                Text(totalSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 16)

            HStack(spacing: 18) {
                macSummaryStat(
                    label: displayedPayables.count == 1 ? "Payable" : "Payables",
                    value: "\(displayedPayables.count)",
                    tint: .primary
                )

                if overdueActiveCount > 0 {
                    Divider().frame(height: 30)
                    macSummaryStat(
                        label: "Overdue",
                        value: "\(overdueActiveCount)",
                        tint: .red
                    )
                }

                Divider().frame(height: 30)
                macSummaryStat(
                    label: "Currency",
                    value: defaultCurrency,
                    tint: .secondary
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
    }

    private func macSummaryStat(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value)
                .appAmountFont(.title3, weight: .semibold)
                .foregroundStyle(tint)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
    #endif

    @ViewBuilder
    private func payableContextMenuItems(for payable: Payable, includeInspectorOption: Bool = false) -> some View {
        #if os(macOS)
        if includeInspectorOption {
            Button {
                selectedPayableID = payable.id
                isInspectorPresented = true
            } label: {
                Label("Inspect Details", systemImage: "sidebar.right")
            }
        }
        #endif

        if payable.isActive {
            Button {
                payablePendingMarkPaid = payable
            } label: {
                Label("Mark as Paid", systemImage: "checkmark.circle.fill")
            }
        }

        if !payable.isFinished {
            Button {
                withAnimation(.spring) {
                    payable.togglePause()
                    updateNotification(for: payable)
                    try? modelContext.save()
                }
            } label: {
                Label(
                    payable.isPaused ? "Resume" : "Pause",
                    systemImage: payable.isPaused ? "play.circle.fill" : "pause.circle.fill"
                )
            }
        }

        Button {
            withAnimation(.spring) {
                payable.toggleFinished()
                updateNotification(for: payable)
                try? modelContext.save()
            }
        } label: {
            Label(
                payable.isFinished ? "Reactivate" : "Finish",
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "flag.checkered.circle.fill"
            )
        }

        Button {
            payableToEdit = payable
        } label: {
            Label("Edit", systemImage: "pencil")
        }

        Divider()

        Button(role: .destructive) {
            payablePendingDelete = payable
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Subviews

    private var heroTotalHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(filter.totalHeaderTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text(totalDisplayAmount.formatted(.currency(code: defaultCurrency)))
                .appAmountFont(.largeTitle, weight: .bold)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())

            Text(totalSubtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private var activeFiltersBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let cycle = selectedBillingCycle {
                    FilterActiveChip(label: cycle.displayName) {
                        selectedBillingCycle = nil
                    }
                }
                ForEach(availablePaymentMethods.filter { selectedPaymentMethodIDs.contains($0.id) }) { method in
                    FilterActiveChip(label: method.name) {
                        selectedPaymentMethodIDs.remove(method.id)
                    }
                }
                Button("Clear All") {
                    withAnimation {
                        selectedBillingCycle = nil
                        selectedPaymentMethodIDs.removeAll()
                    }
                }
                .font(.caption.weight(.semibold))
                .padding(.leading, 4)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if hasActiveInternalFilters {
            ContentUnavailableView {
                Label("No Matching Payables", systemImage: "magnifyingglass")
            } description: {
                Text("Try adjusting your search or active filters.")
            } actions: {
                Button("Clear Filters") {
                    withAnimation(.snappy) {
                        searchText = ""
                        selectedBillingCycle = nil
                        selectedPaymentMethodIDs.removeAll()
                    }
                }
                #if os(visionOS)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                #else
                .buttonStyle(.glass)
                #endif
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        } else {
            ContentUnavailableView {
                Label(
                    filter.isPausedList ? "No Paused Payables" :
                        (filter.isFinishedList ? "No Finished Payables" : "No Payables Yet"),
                    systemImage: filter.isPausedList ? "pause.circle" :
                        (filter.isFinishedList ? "checkmark.circle" : "creditcard")
                )
            } description: {
                Text(
                    filter.isPausedList ? "Paused subscriptions and bills will appear here." :
                        (filter.isFinishedList ? "Completed subscriptions and bills will appear here." :
                            "Add your subscriptions and recurring bills to track them here.")
                )
            } actions: {
                if !filter.isPausedList && !filter.isFinishedList {
                    Button {
                        showingAddSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.body.weight(.semibold))
                            Text("Add Payable")
                                .font(.body.weight(.semibold))
                        }
                        .padding(.horizontal, 8)
                    }
                    #if os(visionOS)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    #else
                    .buttonStyle(.glassProminent)
                    #endif
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        }
    }

    // MARK: - Actions

    private func confirmMarkAsPaid(_ payable: Payable) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            payable.markAsPaid()
            updateNotification(for: payable)
            try? modelContext.save()
            paymentHapticTrigger += 1
        }
    }

    private func deletePayable(_ payable: Payable) {
        withAnimation(.spring) {
            #if os(macOS)
            if selectedPayableID == payable.id {
                selectedPayableID = nil
                isInspectorPresented = false
            }
            #endif
            NotificationManager.shared.cancelNotification(for: payable)
            modelContext.delete(payable)
            try? modelContext.save()
        }
    }

    private func updateNotification(for payable: Payable) {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
}

// MARK: - Native Apple-Styled Payable Row

private struct NativePayableRow: View {
    let payable: Payable
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?

    private var subtitleText: String {
        let trimmedPlan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPlan.isEmpty {
            return trimmedPlan
        }
        if let catName = payable.category?.name, !catName.isEmpty {
            return catName
        }
        return payable.isRecurring ? payable.billingCycle.displayName : "One-time"
    }

    private var hasDifferentCurrency: Bool {
        payable.currencyCode.uppercased() != defaultCurrency.uppercased()
    }

    private var convertedAmount: Decimal? {
        guard hasDifferentCurrency else { return nil }
        return payable.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: rateTable)
    }

    private var primaryAmountText: String {
        if let convertedAmount {
            return convertedAmount.formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    var body: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                customIconData: payable.customIconData,
                tint: payable.color
            )

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(payable.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(subtitleText) · \(payable.relativeDueDateString)")
                    .font(.footnote)
                    .foregroundStyle(payable.isOverdue && payable.isActive ? Color.red : Color.secondary)
                    .lineLimit(1)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(primaryAmountText)
                    .appAmountFont(.body, weight: .medium)
                    .foregroundStyle(.primary)

                if convertedAmount != nil {
                    Text(payable.formattedAmount)
                        .appAmountFont(.caption, weight: .regular)
                        .foregroundStyle(.secondary)
                } else {
                    Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // Snap row content to an exact integer point height so consecutive insetGrouped
        // List cells never develop 1-pixel subpixel gaps on 3× Retina displays.
        .frame(minHeight: 42)
    }
}

// MARK: - Active Filter Chip

private struct FilterActiveChip: View {
    @Environment(\.appAppearance) private var appearance
    let label: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.caption.weight(.medium))
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(appearance.effectiveAccentColor.opacity(0.15))
        .foregroundStyle(appearance.effectiveAccentColor)
        .clipShape(Capsule())
    }
}

// MARK: - Filter Options Popover (macOS) & Sheet (iOS)

#if os(macOS)
private struct PayablesFilterPopoverContent: View {
    @Environment(\.appAppearance) private var appearance

    @Binding var selectedBillingCycle: BillingCycle?
    @Binding var selectedPaymentMethodIDs: Set<UUID>
    let availablePaymentMethods: [PaymentMethod]
    let onClose: () -> Void

    private var hasAnyFilter: Bool {
        selectedBillingCycle != nil || !selectedPaymentMethodIDs.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Filter Payables")
                    .font(.headline)
                Spacer()
                if hasAnyFilter {
                    Button("Clear") {
                        selectedBillingCycle = nil
                        selectedPaymentMethodIDs.removeAll()
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Billing Cycle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(BillingCycle.allCases) { cycle in
                    Button {
                        selectedBillingCycle = selectedBillingCycle == cycle ? nil : cycle
                    } label: {
                        HStack(spacing: 8) {
                            Label(cycle.displayName, systemImage: cycle.systemImageName)
                                .foregroundStyle(.primary)
                            Spacer()
                            if selectedBillingCycle == cycle {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(appearance.effectiveAccentColor)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .desktopHoverCard(cornerRadius: 7)
                }
            }

            if !availablePaymentMethods.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Payment Methods")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(availablePaymentMethods) { method in
                        Button {
                            if selectedPaymentMethodIDs.contains(method.id) {
                                selectedPaymentMethodIDs.remove(method.id)
                            } else {
                                selectedPaymentMethodIDs.insert(method.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Label(method.displayTitle, systemImage: method.iconName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedPaymentMethodIDs.contains(method.id) {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(appearance.effectiveAccentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .desktopHoverCard(cornerRadius: 7)
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}
#endif

private struct PayablesFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAppearance) private var appearance

    @Binding var selectedBillingCycle: BillingCycle?
    @Binding var selectedPaymentMethodIDs: Set<UUID>
    let availablePaymentMethods: [PaymentMethod]

    private var hasAnyFilter: Bool {
        selectedBillingCycle != nil || !selectedPaymentMethodIDs.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Billing Cycle") {
                    ForEach(BillingCycle.allCases) { cycle in
                        Button {
                            if selectedBillingCycle == cycle {
                                selectedBillingCycle = nil
                            } else {
                                selectedBillingCycle = cycle
                            }
                        } label: {
                            HStack {
                                Label(cycle.displayName, systemImage: cycle.systemImageName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedBillingCycle == cycle {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(appearance.effectiveAccentColor)
                                }
                            }
                        }
                    }
                }

                if !availablePaymentMethods.isEmpty {
                    Section("Payment Methods") {
                        ForEach(availablePaymentMethods) { method in
                            Button {
                                if selectedPaymentMethodIDs.contains(method.id) {
                                    selectedPaymentMethodIDs.remove(method.id)
                                } else {
                                    selectedPaymentMethodIDs.insert(method.id)
                                }
                            } label: {
                                HStack {
                                    Label(method.displayTitle, systemImage: method.iconName)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedPaymentMethodIDs.contains(method.id) {
                                        Image(systemName: "checkmark")
                                            .fontWeight(.semibold)
                                            .foregroundStyle(appearance.effectiveAccentColor)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Filter Payables")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if hasAnyFilter {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            selectedBillingCycle = nil
                            selectedPaymentMethodIDs.removeAll()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
