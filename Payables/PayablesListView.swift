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
    @State private var paymentHapticTrigger = 0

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
                ascendingResult = lhs.convertedAmount(targetCurrency: defaultCurrency) < rhs.convertedAmount(targetCurrency: defaultCurrency)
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

    /// Total displayed amount in the user's default currency.
    private var totalDisplayAmount: Decimal {
        displayedPayables.reduce(Decimal(0)) { partial, payable in
            switch filter {
            case .all, .category, .paused, .finished:
                return partial + payable.convertedMonthlyEquivalent(targetCurrency: defaultCurrency)
            case .thisWeek, .thisMonth:
                return partial + payable.convertedAmount(targetCurrency: defaultCurrency)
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
        .sheet(isPresented: $showingAddSheet) {
            NavigationStack {
                AddEditPayableSheet(initialCategory: initialCategoryForNewPayable)
            }
        }
        .sheet(item: $payableToEdit) { payable in
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
        }
        .sheet(isPresented: $showingFilterSheet) {
            PayablesFilterSheet(
                selectedBillingCycle: $selectedBillingCycle,
                selectedPaymentMethodIDs: $selectedPaymentMethodIDs,
                availablePaymentMethods: availablePaymentMethods
            )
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
                }
            }

            // Native Payable Rows or Empty State
            if displayedPayables.isEmpty {
                Section {
                    emptyStateView
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else {
                Section("\(displayedPayables.count) \(displayedPayables.count == 1 ? "Payable" : "Payables")") {
                    ForEach(displayedPayables) { payable in
                        NavigationLink {
                            PayableDetailView(payable: payable)
                        } label: {
                            NativePayableRow(
                                payable: payable,
                                defaultCurrency: defaultCurrency
                            )
                            .appRowDensity()
                        }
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
                                    systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill"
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
                                        systemImage: payable.isPaused ? "play.fill" : "pause.fill"
                                    )
                                }
                                .tint(.orange)
                            }
                        }
                        .contextMenu {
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
                                        systemImage: payable.isPaused ? "play.fill" : "pause.fill"
                                    )
                                }
                            }

                            Button {
                                payableToEdit = payable
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }

                            Divider()

                            Button(role: .destructive) {
                                withAnimation(.spring) {
                                    NotificationManager.shared.cancelNotification(for: payable)
                                    modelContext.delete(payable)
                                    try? modelContext.save()
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedListStyle()
        .liquidGlassPullToSearch(text: $searchText, prompt: "Search payables")
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: displayedPayables.map(\.id))
        .navigationTitle(filter.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.success, trigger: paymentHapticTrigger)
        .toolbar {
            #if os(iOS)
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
            #endif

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
            ContentUnavailableView(
                "No Matching Payables",
                systemImage: "magnifyingglass",
                description: Text("Try adjusting your search or active filters.")
            )
            .padding(.vertical, 24)
        } else {
            VStack(spacing: 16) {
                ContentUnavailableView(
                    filter.isPausedList ? "No Paused Payables" :
                        (filter.isFinishedList ? "No Finished Payables" : "No Payables Yet"),
                    systemImage: filter.isPausedList ? "pause.circle" :
                        (filter.isFinishedList ? "checkmark.circle" : "creditcard"),
                    description: Text(
                        filter.isPausedList ? "Paused subscriptions and bills will appear here." :
                            (filter.isFinishedList ? "Completed subscriptions and bills will appear here." :
                                "Add your subscriptions and recurring bills to track them here.")
                    )
                )

                if !filter.isPausedList && !filter.isFinishedList {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("Add Payable", systemImage: "plus")
                            .font(.headline)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical, 20)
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
        payable.currencyCode != defaultCurrency
    }

    private var primaryAmountText: String {
        if hasDifferentCurrency {
            return payable.convertedAmount(targetCurrency: defaultCurrency)
                .formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    var body: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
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

                if hasDifferentCurrency {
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

// MARK: - Filter Options Sheet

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
