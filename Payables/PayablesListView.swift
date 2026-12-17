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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Hero Total Header (matching Android PayableScreen)
                heroTotalHeader

                // Active Filter Chips Summary (if filter sheet has criteria)
                if hasFilterCriteria {
                    activeFiltersBar
                }

                // Stacked Brand-Colored Payable Cards or Empty State
                if displayedPayables.isEmpty {
                    emptyStateView
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(displayedPayables.enumerated()), id: \.element.id) { index, payable in
                            let isFirst = index == 0
                            let isLast = index == displayedPayables.count - 1

                            NavigationLink {
                                PayableDetailView(payable: payable)
                            } label: {
                                BrandPayableCard(
                                    payable: payable,
                                    defaultCurrency: defaultCurrency,
                                    isFirst: isFirst,
                                    isLast: isLast
                                )
                            }
                            .buttonStyle(.plain)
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
                    .padding(.horizontal, 16)
                    .animation(.spring(response: 0.42, dampingFraction: 0.82), value: displayedPayables.map(\.id))
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
        .navigationTitle(filter.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $searchText, prompt: "Search payables")
        .sensoryFeedback(.success, trigger: paymentHapticTrigger)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showingFilterSheet = true
                } label: {
                    Image(systemName: hasFilterCriteria
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Filter Payables")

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

                if !filter.isPausedList && !filter.isFinishedList {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("Add Payable", systemImage: "plus")
                    }
                }
            }
        }
    }

    // MARK: - Subviews

    private var heroTotalHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(filter.totalHeaderTitle)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)

            Text(totalDisplayAmount.formatted(.currency(code: defaultCurrency)))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(.numericText())

            Text(totalSubtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 4)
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
            .padding(.horizontal, 20)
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
            .padding(.top, 48)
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
            .padding(.top, 36)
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

// MARK: - Vibrant Brand-Colored Stacked Payable Card

private struct BrandPayableCard: View {
    let payable: Payable
    let defaultCurrency: String
    let isFirst: Bool
    let isLast: Bool

    private var primaryTextColor: Color {
        payable.color.contrastingForegroundColor
    }

    private var secondaryTextColor: Color {
        payable.color.secondaryContrastingForegroundColor
    }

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

    private var statusIconName: String {
        if payable.isFinished { return "checkmark.circle" }
        if payable.isPaused { return "pause.circle" }
        return "calendar"
    }

    private var hasDifferentCurrency: Bool {
        payable.currencyCode != defaultCurrency
    }

    private var pillAmountText: String {
        if hasDifferentCurrency {
            return payable.convertedAmount(targetCurrency: defaultCurrency)
                .formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    private var cardShape: UnevenRoundedRectangle {
        let outer: CGFloat = 22
        let inner: CGFloat = 8
        return UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? outer : inner,
            bottomLeadingRadius: isLast ? outer : inner,
            bottomTrailingRadius: isLast ? outer : inner,
            topTrailingRadius: isFirst ? outer : inner,
            style: .continuous
        )
    }

    var body: some View {
        HStack(spacing: 14) {
            // Brand / Service Icon
            PayableIconView(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                size: 44,
                symbolFontSize: 26,
                foregroundColor: primaryTextColor,
                cornerRadius: 10
            )

            // Service Details
            VStack(alignment: .leading, spacing: 3) {
                Text(payable.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(primaryTextColor)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.subheadline)
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Image(systemName: statusIconName)
                        .font(.caption2.weight(.semibold))
                    Text(payable.relativeDueDateString)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(secondaryTextColor)
                .padding(.top, 3)
            }

            Spacer(minLength: 8)

            // Amount Pill (Converted in main currency + original below if different)
            VStack(alignment: .trailing, spacing: 3) {
                Text(pillAmountText)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(primaryTextColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(primaryTextColor.opacity(0.16))
                    .clipShape(Capsule())

                if hasDifferentCurrency {
                    Text(payable.formattedAmount)
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(secondaryTextColor)
                        .padding(.trailing, 4)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(payable.color)
        .clipShape(cardShape)
        .contentShape(cardShape)
    }
}

// MARK: - Active Filter Chip

private struct FilterActiveChip: View {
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
        .background(Color.accentColor.opacity(0.15))
        .foregroundStyle(Color.accentColor)
        .clipShape(Capsule())
    }
}

// MARK: - Filter Options Sheet

private struct PayablesFilterSheet: View {
    @Environment(\.dismiss) private var dismiss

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
                                        .foregroundStyle(Color.accentColor)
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
                                            .foregroundStyle(Color.accentColor)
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
