//
//  AddEditPayableSheet.swift
//  Payables
//

import SwiftUI
import SwiftData

enum PriceChangeEffectiveMode: String, CaseIterable, Identifiable, Hashable {
    case nextCycle = "Next Cycle"
    case currentCycle = "Current Cycle"
    case customDate = "Custom Date"
    case allPayments = "All Payments"

    var id: String { rawValue }
}

struct PriceChangeEffectiveOption: Identifiable, Hashable {
    let mode: PriceChangeEffectiveMode
    let title: String
    let subtitle: String
    let effectiveDate: Date?

    var id: PriceChangeEffectiveMode { mode }
}

struct AddEditPayableSheet: View {
    @Environment(\.modelContext) var modelContext
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme

    @Query(sort: \Category.name) var categories: [Category]
    @Query(sort: \PaymentMethod.name) var paymentMethods: [PaymentMethod]

    @AppStorage("defaultCurrency") var defaultCurrency = "USD"
    @AppStorage("notificationsEnabled") var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") var reminderDaysBefore = 1
    @AppStorage(BrandGeneratorProvider.storageKey)
    var brandGeneratorProviderRaw: String = BrandGeneratorProvider.theSVG.rawValue

    var activeBrandGenerator: BrandGeneratorProvider {
        BrandGeneratorProvider(rawValue: brandGeneratorProviderRaw) ?? .theSVG
    }
    @State var exchangeService = CurrencyExchangeService.shared

    var payableToEdit: Payable?
    var initialCategory: Category? = nil

    // MARK: - Form State

    @State var title: String = ""
    @State var amountString: String = ""
    @State var planDetails: String = ""
    @State var currencyCode: String = "USD"
    @State var isRecurring: Bool = true
    @State var billingCycle: BillingCycle = .monthly
    @State var startDate: Date = Date()
    @State var hasEndDate: Bool = false
    @State var endDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State var selectedCategory: Category?
    @State var selectedPaymentMethod: PaymentMethod?
    @State var selectedIcon: String = "creditcard.fill"
    @State var customIconFileName: String? = nil
    @State var brandColorHexes: [String] = []
    @State var showingCustomIconsSheet: Bool = false
    @State var showingCategoryManager: Bool = false
    @State var showingPaymentMethodManager: Bool = false
    @State var categoryIDsBeforeManage: Set<UUID> = []
    @State var paymentMethodIDsBeforeManage: Set<UUID> = []
    @State var selectedColorHex: String = "#007AFF"
    @State var customColor: Color = Color(hex: "#007AFF")
    @State var websiteURLString: String = ""
    @State var notes: String = ""

    // Auto Brand Logo Resolution (Apple Intelligence + Configured Provider)
    enum AutoBrandMatchStatus: Equatable {
        case idle
        case searching
        case matched(providerName: String, usedAI: Bool)
        case notFound
    }

    @State var autoBrandLookupTask: Task<Void, Never>? = nil
    @State var autoBrandMatchStatus: AutoBrandMatchStatus = .idle
    @State var hasManuallyCustomizedIcon: Bool = false
    @State var hasManuallyCustomizedColor: Bool = false
    @State var lastAutoAppliedIconFileName: String? = nil

    // Price change effective date (when editing recurring payable with past payments)
    @State var userSelectedPriceChangeMode: PriceChangeEffectiveMode? = nil
    @State var customEffectiveDate: Date = Date()
    @State var showingPriceChangePopup: Bool = false

    // Validation & Unsaved Changes
    @State var titleError: String?
    @State var amountError: String?
    @State var websiteError: String?
    @State var dateError: String?
    @State var showingDiscardDialog = false
    @State var hasLoadedInitialState = false
    @FocusState var focusedField: Field?

    enum Field: Hashable {
        case title
        case amount
        case plan
        case website
        case notes
    }

    // Snapshot for unsaved-changes detection
    @State var initialTitle: String = ""
    @State var initialAmountString: String = ""
    @State var initialPlanDetails: String = ""
    @State var initialCurrencyCode: String = "USD"
    @State var initialIsRecurring: Bool = true
    @State var initialBillingCycle: BillingCycle = .monthly
    @State var initialStartDate: Date = Date()
    @State var initialHasEndDate: Bool = false
    @State var initialEndDate: Date = Date()
    @State var initialCategoryID: UUID?
    @State var initialPaymentMethodID: UUID?
    @State var initialIcon: String = "creditcard.fill"
    @State var initialCustomIconFileName: String? = nil
    @State var initialColorHex: String = "#007AFF"
    @State var initialWebsite: String = ""
    @State var initialNotes: String = ""

    let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    let currencies = CurrencyOption.supported

    var isEditing: Bool {
        payableToEdit != nil
    }


    init(payableToEdit: Payable? = nil, initialCategory: Category? = nil) {
        self.payableToEdit = payableToEdit
        self.initialCategory = initialCategory
    }

    // MARK: - Derived Preview & Validation Helpers

    var parsedAmount: Decimal {
        parseDecimalAmount(amountString) ?? 0
    }

    var currencySymbol: String {
        currencies.first(where: { $0.code == currencyCode })?.symbol ?? currencyCode
    }

    var effectiveEndDate: Date? {
        (isRecurring && hasEndDate) ? endDate : nil
    }

    var preservedPaidThroughDate: Date? {
        guard let existing = payableToEdit,
              let rawPaidThrough = existing.paidThroughDate,
              isRecurring,
              existing.isRecurring else {
            return nil
        }
        let calendar = Calendar.current
        guard calendar.startOfDay(for: startDate) <= calendar.startOfDay(for: rawPaidThrough) else {
            return nil
        }
        return rawPaidThrough
    }

    var previewNextDueDate: Date {
        Payable.resolveDisplayDueDate(
            startDate: startDate,
            cycle: billingCycle,
            isRecurring: isRecurring,
            endDate: effectiveEndDate,
            paidThroughDate: preservedPaidThroughDate
        )
    }

    var previewDueBadgeText: String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let due = calendar.startOfDay(for: previewNextDueDate)
        let days = calendar.dateComponents([.day], from: today, to: due).day ?? 0

        if !isRecurring {
            if days == 0 { return "One-time · Today" }
            if days == 1 { return "One-time · Tomorrow" }
            return "One-time · \(previewNextDueDate.formatted(date: .abbreviated, time: .omitted))"
        }

        if days < 0 {
            let absDays = abs(days)
            return absDays == 1 ? "1 day overdue" : "\(absDays) days overdue"
        } else if days == 0 {
            return "Today"
        } else if days == 1 {
            return "Tomorrow"
        } else if days < 7 {
            return "In \(days) days"
        } else if days < 14 {
            return "In 1 week"
        } else if days < 30 {
            return "In \(days / 7) weeks"
        } else if days < 60 {
            return "In 1 month"
        } else if days < 365 {
            return "In \(days / 30) months"
        } else {
            return previewNextDueDate.formatted(date: .abbreviated, time: .omitted)
        }
    }

    var previewSubtitleText: String {
        let trimmedPlan = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPlan.isEmpty {
            return trimmedPlan
        }
        return isRecurring ? billingCycle.displayName : ""
    }

    var showPriceChangeOptions: Bool {
        guard let existing = payableToEdit, isRecurring else { return false }
        let amountChanged = parsedAmount != existing.amount
        let currencyChanged = currencyCode.uppercased() != existing.currencyCode.uppercased()
        let hasPastPayments = Calendar.current.startOfDay(for: startDate) <= Calendar.current.startOfDay(for: Date())
        return (amountChanged || currencyChanged) && hasPastPayments
    }

    var priceChangeOptions: [PriceChangeEffectiveOption] {
        Self.buildPriceChangeOptions(
            startDate: startDate,
            billingCycle: billingCycle,
            isRecurring: isRecurring,
            endDate: effectiveEndDate,
            paidThroughDate: preservedPaidThroughDate,
            customEffectiveDate: customEffectiveDate
        )
    }

    var selectedPriceChangeOption: PriceChangeEffectiveOption? {
        if let mode = userSelectedPriceChangeMode,
           let matched = priceChangeOptions.first(where: { $0.mode == mode }) {
            return matched
        }
        return priceChangeOptions.first
    }

    var activeSelectedPriceChangeMode: PriceChangeEffectiveMode {
        selectedPriceChangeOption?.mode ?? .nextCycle
    }

    var previewDisplayPrice: (amount: Decimal, currencyCode: String, scheduledNote: String?) {
        let validAmount = parsedAmount
        guard let existing = payableToEdit else {
            return (validAmount, currencyCode, nil)
        }
        let calendar = Calendar.current
        let today = Date()
        let todayDay = calendar.startOfDay(for: today)
        let simulatedHistory = Payable.resolveUpdatedPriceHistoryOnSave(
            isRecurring: isRecurring,
            oldStartDate: existing.startDate,
            newStartDate: startDate,
            oldAmount: existing.amount,
            oldCurrencyCode: existing.currencyCode,
            existingPriceHistory: existing.priceHistory,
            newAmount: validAmount,
            newCurrencyCode: currencyCode,
            applyPriceChangeOption: showPriceChangeOptions,
            effectiveDate: selectedPriceChangeOption?.effectiveDate,
            endDate: effectiveEndDate,
            today: today,
            calendar: calendar
        )
        let lookupDate: Date = {
            if let end = effectiveEndDate, todayDay > calendar.startOfDay(for: end) {
                return calendar.startOfDay(for: end)
            }
            return todayDay
        }()
        let activeEntry = Payable.resolvePriceEntry(
            for: lookupDate,
            fallbackAmount: validAmount,
            fallbackCurrencyCode: currencyCode,
            priceHistory: simulatedHistory,
            calendar: calendar
        )
        let endDay = effectiveEndDate.map { calendar.startOfDay(for: $0) }
        let nextScheduled = simulatedHistory.first { entry in
            let entryDay = calendar.startOfDay(for: entry.effectiveDate)
            let withinEnd = endDay == nil || entryDay <= endDay!
            return entryDay > todayDay && withinEnd
        }
        let scheduledNote: String? = {
            guard !existing.isPaused,
                  !existing.isFinished,
                  let next = nextScheduled,
                  (next.amount != activeEntry.amount || next.currencyCode.uppercased() != activeEntry.currencyCode.uppercased()) else {
                return nil
            }
            let formattedPrice = next.amount.formatted(.currency(code: next.currencyCode))
            let formattedDate = next.effectiveDate.formatted(date: .abbreviated, time: .omitted)
            return "From \(formattedDate): \(formattedPrice)"
        }()
        return (activeEntry.amount, activeEntry.currencyCode, scheduledNote)
    }

    var canSave: Bool {
        let hasTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasValidAmount = (parseDecimalAmount(amountString) ?? 0) > 0
        return hasTitle && hasValidAmount
    }

    var payableInfoErrorFooter: String? {
        if let titleError { return titleError }
        if let amountError { return amountError }
        return nil
    }

    var hasUnsavedChanges: Bool {
        guard hasLoadedInitialState else { return false }
        return title != initialTitle ||
            amountString != initialAmountString ||
            planDetails != initialPlanDetails ||
            currencyCode != initialCurrencyCode ||
            isRecurring != initialIsRecurring ||
            billingCycle != initialBillingCycle ||
            !Calendar.current.isDate(startDate, inSameDayAs: initialStartDate) ||
            hasEndDate != initialHasEndDate ||
            (hasEndDate && !Calendar.current.isDate(endDate, inSameDayAs: initialEndDate)) ||
            selectedCategory?.id != initialCategoryID ||
            selectedPaymentMethod?.id != initialPaymentMethodID ||
            selectedIcon != initialIcon ||
            customIconFileName != initialCustomIconFileName ||
            selectedColorHex != initialColorHex ||
            websiteURLString != initialWebsite ||
            notes != initialNotes
    }

    // MARK: - Body

    var body: some View {
        Group {
            #if os(macOS)
            macOSBody
            #else
            iOSBody
            #endif
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .confirmationDialog(
            "Unsaved Changes",
            isPresented: $showingDiscardDialog,
            titleVisibility: .visible
        ) {
            if canSave {
                Button("Save") {
                    validateAndSave()
                }
            }
            Button("Discard Changes", role: .destructive) {
                dismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text(isEditing ? "Save your changes to this payable before leaving?" : "You have unsaved details for this new payable.")
        }
        .sheet(isPresented: $showingCustomIconsSheet) {
            CustomIconsPickerView(initialQuery: title) { fileName, colors in
                autoBrandLookupTask?.cancel()
                autoBrandLookupTask = nil
                hasManuallyCustomizedIcon = true
                lastAutoAppliedIconFileName = nil
                autoBrandMatchStatus = .idle
                withAnimation(.easeInOut(duration: 0.18)) {
                    customIconFileName = fileName
                    brandColorHexes = colors
                    if let firstHex = colors.first {
                        selectedColorHex = firstHex
                        customColor = Color(hex: firstHex)
                    }
                }
            }
            .macOSSheetFrame(minWidth: 640, idealWidth: 700, minHeight: 540, idealHeight: 600)
        }
        .sheet(isPresented: $showingCategoryManager, onDismiss: syncSelectionAfterCategoryManage) {
            NavigationStack {
                CategoryManagerView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showingCategoryManager = false
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 640, minHeight: 480, idealHeight: 560)
        }
        .sheet(isPresented: $showingPaymentMethodManager, onDismiss: syncSelectionAfterPaymentMethodManage) {
            NavigationStack {
                PaymentMethodManagerView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showingPaymentMethodManager = false
                            }
                        }
                    }
            }
            .macOSSheetFrame(minWidth: 560, idealWidth: 640, minHeight: 480, idealHeight: 560)
        }
        .sheet(isPresented: $showingPriceChangePopup) {
            applyPriceChangePopupSheet
        }
        .onChange(of: showPriceChangeOptions) { _, isShown in
            if !isShown {
                userSelectedPriceChangeMode = nil
            }
        }
        .onAppear {
            if !hasLoadedInitialState {
                populateInitialState()
                hasLoadedInitialState = true
            }
        }
        .onDisappear {
            autoBrandLookupTask?.cancel()
            autoBrandLookupTask = nil
        }
    }

    #if os(macOS)
    private var macOSBody: some View {
        VStack(spacing: 0) {
            // Native macOS Sheet Header
            HStack(alignment: .center, spacing: 12) {
                Text(isEditing ? "Edit Payable" : "New Payable")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if autoBrandMatchStatus == .searching {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Finding logo…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            // Native Grouped macOS Form
            Form {
                // Live Preview
                Section {
                    let previewPrice = previewDisplayPrice
                    PayableLivePreviewCard(
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? (isEditing ? "Edit Payable" : "New Payable")
                            : title,
                        subtitle: previewSubtitleText,
                        dueBadge: previewDueBadgeText,
                        amount: previewPrice.amount,
                        currencyCode: previewPrice.currencyCode,
                        defaultCurrency: defaultCurrency,
                        rateTable: exchangeService.rateTable,
                        iconName: selectedIcon,
                        customIconFileName: customIconFileName,
                        billingCycleLabel: isRecurring ? billingCycle.displayName : "One-time",
                        backgroundColor: Color(hex: selectedColorHex),
                        scheduledPriceNote: previewPrice.scheduledNote,
                        isSearchingBrandIcon: autoBrandMatchStatus == .searching,
                        onIconTap: {
                            focusedField = nil
                            showingCustomIconsSheet = true
                        }
                    )
                }

                // Payable Information
                Section {
                    TextField("Name", text: $title, prompt: Text("e.g. Netflix, Rent, iCloud+"))
                        .focused($focusedField, equals: .title)
                        .autocorrectionDisabled()
                        .onSubmit {
                            focusedField = .amount
                        }
                        .onChange(of: title) { _, newValue in
                            if titleError != nil { titleError = nil }
                            scheduleAutoBrandLogoLookup(for: newValue)
                        }

                    LabeledContent("Amount") {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(currencySymbol)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()

                                TextField("", text: $amountString, prompt: Text("0.00"))
                                    .labelsHidden()
                                    .textFieldStyle(.plain)
                                    .monospacedDigit()
                                    .multilineTextAlignment(.leading)
                                    .focused($focusedField, equals: .amount)
                                    .frame(width: 84)
                                    .onChange(of: amountString) { _, _ in
                                        if amountError != nil { amountError = nil }
                                    }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        focusedField == .amount
                                            ? Color.accentColor.opacity(0.85)
                                            : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.14),
                                        lineWidth: focusedField == .amount ? 1.5 : 0.75
                                    )
                            )

                            Picker("Currency", selection: $currencyCode) {
                                ForEach(currencies) { option in
                                    Text(option.code).tag(option.code)
                                }
                                if !CurrencyOption.isSupported(currencyCode) {
                                    Text(currencyCode).tag(currencyCode)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .fixedSize()
                            .onChange(of: currencyCode) { _, newCode in
                                if newCode.uppercased() != defaultCurrency.uppercased() {
                                    Task {
                                        await exchangeService.ensureRatesLoaded(
                                            mainCurrency: defaultCurrency,
                                            hasForeignPayables: true
                                        )
                                    }
                                }
                            }
                        }
                    }

                    TextField("Plan", text: $planDetails, prompt: Text("Optional"))
                        .focused($focusedField, equals: .plan)
                        .onSubmit {
                            focusedField = nil
                        }
                } header: {
                    Text("Payable")
                } footer: {
                    if let error = payableInfoErrorFooter {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                // Apply Price Change (Edit Mode Only)
                if showPriceChangeOptions && !priceChangeOptions.isEmpty {
                    Section {
                        ForEach(priceChangeOptions) { option in
                            let isSelected = activeSelectedPriceChangeMode == option.mode
                            Button {
                                withAnimation(.snappy(duration: 0.22)) {
                                    userSelectedPriceChangeMode = option.mode
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option.title)
                                            .font(isSelected ? .body.weight(.semibold) : .body)
                                            .foregroundStyle(.primary)

                                        Text(option.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer(minLength: 8)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if activeSelectedPriceChangeMode == .customDate {
                            customEffectiveDatePicker
                        }
                    } header: {
                        Text("Apply Price Change")
                    } footer: {
                        Text(priceChangeFooterText)
                    }
                }

                // Billing
                Section {
                    Picker("Type", selection: $isRecurring) {
                        Text("Recurring").tag(true)
                        Text("One-Time").tag(false)
                    }
                    .pickerStyle(.segmented)

                    DatePicker(
                        isRecurring ? "Start Date" : "Due Date",
                        selection: $startDate,
                        displayedComponents: .date
                    )
                    .onChange(of: startDate) { _, newStart in
                        if hasEndDate && endDate < newStart {
                            endDate = newStart
                        }
                        customEffectiveDate = Payable.clampEffectiveDate(
                            customEffectiveDate,
                            startDate: newStart,
                            endDate: effectiveEndDate
                        )
                        if dateError != nil { dateError = nil }
                    }

                    if isRecurring {
                        Picker("Billing Cycle", selection: $billingCycle) {
                            ForEach(BillingCycle.allCases) { cycle in
                                Text(cycle.displayName).tag(cycle)
                            }
                        }

                        Toggle("End Date", isOn: $hasEndDate)
                            .onChange(of: hasEndDate) { _, _ in
                                customEffectiveDate = Payable.clampEffectiveDate(
                                    customEffectiveDate,
                                    startDate: startDate,
                                    endDate: effectiveEndDate
                                )
                            }

                        if hasEndDate {
                            DatePicker(
                                "Ends On",
                                selection: $endDate,
                                in: startDate...,
                                displayedComponents: .date
                            )
                            .onChange(of: endDate) { _, newEnd in
                                customEffectiveDate = Payable.clampEffectiveDate(
                                    customEffectiveDate,
                                    startDate: startDate,
                                    endDate: newEnd
                                )
                            }
                        }
                    }
                } header: {
                    Text("Billing")
                } footer: {
                    if let dateError {
                        Text(dateError)
                            .foregroundStyle(.red)
                    }
                }

                // Category & Payment Method
                Section {
                    Picker("Category", selection: $selectedCategory) {
                        Text("Not set").tag(nil as Category?)
                        ForEach(categories) { category in
                            Text(category.name)
                                .tag(category as Category?)
                        }
                    }

                    Picker("Payment Method", selection: $selectedPaymentMethod) {
                        Text("Not set").tag(nil as PaymentMethod?)
                        ForEach(paymentMethods) { method in
                            PaymentMethodLabel(title: method.displayTitle, iconName: method.iconName)
                                .tag(method as PaymentMethod?)
                        }
                    }
                } header: {
                    HStack {
                        Text("Category & Payment")
                        Spacer()
                        Menu("Manage") {
                            Button {
                                openCategoryManager()
                            } label: {
                                Label("Manage Categories", systemImage: "folder")
                            }

                            Button {
                                openPaymentMethodManager()
                            } label: {
                                Label("Manage Payment Methods", systemImage: "creditcard")
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .font(.subheadline)
                    }
                }

                // Customization (Brand Logo & Colors)
                Section("Customization") {
                    HStack(spacing: 12) {
                        if let customIconFileName {
                            NativePayableIconBadge(
                                iconName: selectedIcon,
                                customIconFileName: customIconFileName,
                                tint: Color(hex: selectedColorHex),
                                size: 32,
                                cornerRadius: 8
                            )
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(hex: selectedColorHex).opacity(0.16))
                                    .frame(width: 32, height: 32)

                                Image(systemName: activeBrandGenerator.iconName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color(hex: selectedColorHex))
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(customIconFileName != nil ? "Custom Brand Icon" : "Brand Logo")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)

                            Text(
                                customIconFileName != nil
                                    ? "Catalog, Brandfetch, or Photos"
                                    : (activeBrandGenerator == .theSVG
                                        ? "8,150+ offline brand logos & colors"
                                        : "Official logos via Brandfetch")
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        if customIconFileName != nil {
                            Button(role: .destructive) {
                                autoBrandLookupTask?.cancel()
                                autoBrandLookupTask = nil
                                hasManuallyCustomizedIcon = true
                                lastAutoAppliedIconFileName = nil
                                autoBrandMatchStatus = .idle
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    customIconFileName = nil
                                    brandColorHexes = []
                                }
                            } label: {
                                Text("Remove")
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                        }

                        Button(customIconFileName != nil ? "Change…" : "Choose…") {
                            showingCustomIconsSheet = true
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)

                    if !brandColorHexes.isEmpty {
                        LabeledContent("Brand Colors") {
                            HStack(spacing: 8) {
                                ForEach(brandColorHexes.prefix(8), id: \.self) { hex in
                                    macColorSwatch(hex: hex, bordered: true)
                                }
                            }
                        }
                    }

                    LabeledContent("Color") {
                        HStack(spacing: 8) {
                            ForEach(availableColors, id: \.self) { hex in
                                macColorSwatch(hex: hex, bordered: false)
                            }

                            Divider()
                                .frame(height: 18)
                                .padding(.horizontal, 2)

                            ColorPicker("Custom Color", selection: $customColor, supportsOpacity: false)
                                .labelsHidden()
                                .fixedSize()
                                .help("Choose Custom Color")
                                .onChange(of: customColor) { _, newColor in
                                    let newHex = newColor.toHex()
                                    if newHex.uppercased() != selectedColorHex.uppercased() {
                                        hasManuallyCustomizedColor = true
                                        selectedColorHex = newHex
                                    }
                                }
                        }
                    }
                }

                // Additional Details
                Section {
                    TextField("Website", text: $websiteURLString, prompt: Text("https://example.com"))
                        .focused($focusedField, equals: .website)
                        .onSubmit {
                            focusedField = .notes
                        }
                        .onChange(of: websiteURLString) { _, _ in
                            if websiteError != nil { websiteError = nil }
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notes")
                            .font(.body)
                            .foregroundStyle(.primary)

                        TextField("", text: $notes, prompt: Text("Optional"), axis: .vertical)
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .notes)
                            .lineLimit(3...5)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        focusedField == .notes
                                            ? Color.accentColor.opacity(0.85)
                                            : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.14),
                                        lineWidth: focusedField == .notes ? 1.5 : 0.75
                                    )
                            )
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Additional Details")
                } footer: {
                    if let websiteError {
                        Text(websiteError)
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()

            // Native macOS Sheet Action Footer
            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    if hasUnsavedChanges {
                        showingDiscardDialog = true
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                .keyboardShortcut(.cancelAction)

                Button(isEditing ? "Save" : "Add Payable") {
                    focusedField = nil
                    validateAndSave()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        .toolbar(.hidden, for: .automatic)
    }

    private func macColorSwatch(hex: String, bordered: Bool) -> some View {
        let isSelected = selectedColorHex.uppercased() == hex.uppercased()
        let swatchColor = Color(hex: hex)

        return Button {
            hasManuallyCustomizedColor = true
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedColorHex = hex
                customColor = swatchColor
            }
        } label: {
            Circle()
                .fill(swatchColor)
                .frame(width: 22, height: 22)
                .overlay {
                    Circle()
                        .strokeBorder(
                            Color.primary.opacity(bordered || isSelected ? 0.24 : 0.12),
                            lineWidth: isSelected ? 1.25 : 0.75
                        )
                }
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(swatchColor.contrastingForegroundColor)
                    }
                }
        }
        .buttonStyle(.plain)
    }
    #endif

    private var iOSBody: some View {
        Form {
            // MARK: - Live Payable Preview Card (Top)
            Section {
                let previewPrice = previewDisplayPrice
                PayableLivePreviewCard(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (isEditing ? "Edit Payable" : "New Payable")
                        : title,
                    subtitle: previewSubtitleText,
                    dueBadge: previewDueBadgeText,
                    amount: previewPrice.amount,
                    currencyCode: previewPrice.currencyCode,
                    defaultCurrency: defaultCurrency,
                    rateTable: exchangeService.rateTable,
                    iconName: selectedIcon,
                    customIconFileName: customIconFileName,
                    billingCycleLabel: isRecurring ? billingCycle.displayName : "One-time",
                    backgroundColor: Color(hex: selectedColorHex),
                    scheduledPriceNote: previewPrice.scheduledNote,
                    isSearchingBrandIcon: autoBrandMatchStatus == .searching,
                    onIconTap: {
                        focusedField = nil
                        showingCustomIconsSheet = true
                    }
                )
            } header: {
                Text("Preview")
            }

            // MARK: - Payable Information
            Section {
                TextField("Name", text: $title)
                    .focused($focusedField, equals: .title)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.next)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        focusedField = .amount
                    }
                    .onChange(of: title) { _, newValue in
                        if titleError != nil { titleError = nil }
                        scheduleAutoBrandLogoLookup(for: newValue)
                    }

                HStack(spacing: 8) {
                    Text(currencySymbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField("Amount", text: $amountString)
                        .focused($focusedField, equals: .amount)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .onChange(of: amountString) { _, _ in
                            if amountError != nil { amountError = nil }
                        }

                    Picker("Currency", selection: $currencyCode) {
                        ForEach(currencies) { option in
                            Text(option.code).tag(option.code)
                        }
                        if !CurrencyOption.isSupported(currencyCode) {
                            Text(currencyCode).tag(currencyCode)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .onChange(of: currencyCode) { _, newCode in
                        if newCode.uppercased() != defaultCurrency.uppercased() {
                            Task {
                                await exchangeService.ensureRatesLoaded(
                                    mainCurrency: defaultCurrency,
                                    hasForeignPayables: true
                                )
                            }
                        }
                    }
                }

                TextField("Plan (Optional)", text: $planDetails)
                    .focused($focusedField, equals: .plan)
                    #if !os(macOS)
                    .submitLabel(.done)
                    #endif
                    .onSubmit {
                        focusedField = nil
                    }
            } header: {
                Text("Payable")
            } footer: {
                if let error = payableInfoErrorFooter {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            // MARK: - Apply Price Change (Edit Mode Only, Android Parity)
            if showPriceChangeOptions && !priceChangeOptions.isEmpty {
                Section {
                    ForEach(priceChangeOptions) { option in
                        let isSelected = activeSelectedPriceChangeMode == option.mode
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                userSelectedPriceChangeMode = option.mode
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .font(isSelected ? .body.weight(.semibold) : .body)
                                        .foregroundStyle(.primary)

                                    Text(option.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 8)
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if activeSelectedPriceChangeMode == .customDate {
                        customEffectiveDatePicker
                    }
                } header: {
                    Text("Apply Price Change")
                } footer: {
                    Text(priceChangeFooterText)
                }
            }

            // MARK: - Payment Type (Recurring vs One-Time)
            Section {
                NativeSegmentedControl(
                    "Payment Type",
                    selection: $isRecurring,
                    options: [
                        NativeSegmentedOption(value: true, title: "Recurring"),
                        NativeSegmentedOption(value: false, title: "One-Time"),
                    ],
                    placement: .standalone
                )
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }

            // MARK: - Billing
            Section {
                DatePicker(
                    isRecurring ? "Start Date" : "Due Date",
                    selection: $startDate,
                    displayedComponents: .date
                )
                .onChange(of: startDate) { _, newStart in
                    if hasEndDate && endDate < newStart {
                        endDate = newStart
                    }
                    customEffectiveDate = Payable.clampEffectiveDate(
                        customEffectiveDate,
                        startDate: newStart,
                        endDate: effectiveEndDate
                    )
                    if dateError != nil { dateError = nil }
                }

                if isRecurring {
                    Picker("Billing Cycle", selection: $billingCycle) {
                        ForEach(BillingCycle.allCases) { cycle in
                            Text(cycle.displayName).tag(cycle)
                        }
                    }

                    Toggle("End Date", isOn: $hasEndDate)
                        .onChange(of: hasEndDate) { _, _ in
                            customEffectiveDate = Payable.clampEffectiveDate(
                                customEffectiveDate,
                                startDate: startDate,
                                endDate: effectiveEndDate
                            )
                        }

                    if hasEndDate {
                        DatePicker(
                            "Ends On",
                            selection: $endDate,
                            in: startDate...,
                            displayedComponents: .date
                        )
                        .onChange(of: endDate) { _, newEnd in
                            customEffectiveDate = Payable.clampEffectiveDate(
                                customEffectiveDate,
                                startDate: startDate,
                                endDate: newEnd
                            )
                        }
                    }
                }
            } header: {
                Text("Billing")
            } footer: {
                if let dateError {
                    Text(dateError)
                        .foregroundStyle(.red)
                }
            }

            // MARK: - Category & Payment Method
            Section {
                Picker("Category", selection: $selectedCategory) {
                    Text("Not set").tag(nil as Category?)
                    ForEach(categories) { category in
                        Text(category.name)
                            .tag(category as Category?)
                    }
                }

                // Payment Method Dropdown Card
                Menu {
                    Picker("Payment Method", selection: $selectedPaymentMethod) {
                        Text("Not set").tag(nil as PaymentMethod?)
                        ForEach(paymentMethods) { method in
                            PaymentMethodLabel(title: method.displayTitle, iconName: method.iconName)
                                .tag(method as PaymentMethod?)
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            let badgeColors = paymentMethodBadgeColors(for: selectedPaymentMethod)
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(badgeColors.background)
                                .frame(width: 38, height: 38)

                            NativeSymbolImage(name: selectedPaymentMethod?.iconName ?? "creditcard", size: 16, weight: .semibold)
                                .foregroundStyle(badgeColors.foreground)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedPaymentMethod?.name ?? "Payment Method")
                                .font(.body.weight(.medium))
                                .foregroundStyle(selectedPaymentMethod != nil ? .primary : .secondary)
                                .lineLimit(1)

                            if let method = selectedPaymentMethod {
                                if let digits = method.lastFourDigits, !digits.isEmpty {
                                    Text("Payment Method · ••\(digits)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                } else {
                                    Text("Payment Method")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Not set")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        Spacer(minLength: 8)

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Payment Method")
                .accessibilityValue(selectedPaymentMethod?.displayTitle ?? "Not set")
            } header: {
                HStack {
                    Text("Category & Payment")
                    Spacer()
                    Menu("Manage") {
                        Button {
                            openCategoryManager()
                        } label: {
                            Label("Manage Categories", systemImage: "folder")
                        }

                        Button {
                            openPaymentMethodManager()
                        } label: {
                            Label("Manage Payment Methods", systemImage: "creditcard")
                        }
                    }
                    .font(.subheadline)
                    .textCase(nil)
                }
            }

            // MARK: - Customization (Color & Icon)
            Section("Customization") {
                // Brandfetch / Custom Icon Picker
                HStack(spacing: 12) {
                    Button {
                        showingCustomIconsSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            if let customIconFileName {
                                NativePayableIconBadge(
                                    iconName: selectedIcon,
                                    customIconFileName: customIconFileName,
                                    tint: Color(hex: selectedColorHex),
                                    size: 40,
                                    cornerRadius: 10
                                )
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(hex: selectedColorHex).opacity(0.16))
                                        .frame(width: 40, height: 40)

                                    Image(systemName: activeBrandGenerator.iconName)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(Color(hex: selectedColorHex))
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(customIconFileName != nil ? "Custom Brand Icon" : "Brand Logo")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(
                                    customIconFileName != nil
                                        ? "Tap to change from offline catalog, Brandfetch, or Photos"
                                        : (activeBrandGenerator == .theSVG
                                            ? "Search 8,150+ offline brand logos & colors"
                                            : "Fetch official logos via Brandfetch")
                                )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if customIconFileName != nil {
                        Button(role: .destructive) {
                            autoBrandLookupTask?.cancel()
                            autoBrandLookupTask = nil
                            hasManuallyCustomizedIcon = true
                            lastAutoAppliedIconFileName = nil
                            autoBrandMatchStatus = .idle
                            withAnimation(.easeInOut(duration: 0.18)) {
                                customIconFileName = nil
                                brandColorHexes = []
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove custom icon")
                    }
                }
                .padding(.vertical, 2)

                // Brandfetch Brand Colors (when available from selected brand logo)
                if !brandColorHexes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Brand Colors")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(brandColorHexes, id: \.self) { hex in
                                    Button {
                                        hasManuallyCustomizedColor = true
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            selectedColorHex = hex
                                            customColor = Color(hex: hex)
                                        }
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 34, height: 34)
                                            .overlay {
                                                Circle()
                                                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                            }
                                            .overlay {
                                                if selectedColorHex.uppercased() == hex.uppercased() {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption.bold())
                                                        .foregroundStyle(Color(hex: hex).contrastingForegroundColor)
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

                // Merged Preset Swatches & Custom Color Picker
                VStack(alignment: .leading, spacing: 6) {
                    Text("Color")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(availableColors, id: \.self) { hex in
                                    Button {
                                        hasManuallyCustomizedColor = true
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            selectedColorHex = hex
                                            customColor = Color(hex: hex)
                                        }
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 34, height: 34)
                                            .overlay {
                                                if selectedColorHex.uppercased() == hex.uppercased() {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption.bold())
                                                        .foregroundStyle(Color(hex: hex).contrastingForegroundColor)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        Divider()
                            .frame(height: 26)

                        ColorPicker("Custom Color", selection: $customColor, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityLabel("Custom Color")
                            .onChange(of: customColor) { _, newColor in
                                let newHex = newColor.toHex()
                                if newHex.uppercased() != selectedColorHex.uppercased() {
                                    hasManuallyCustomizedColor = true
                                    selectedColorHex = newHex
                                }
                            }
                    }
                }
            }

            // MARK: - Additional Details
            Section {
                TextField("Website (Optional)", text: $websiteURLString)
                    .focused($focusedField, equals: .website)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    #endif
                    .onSubmit {
                        focusedField = .notes
                    }
                    .onChange(of: websiteURLString) { _, _ in
                        if websiteError != nil { websiteError = nil }
                    }

                TextField("Notes", text: $notes, axis: .vertical)
                    .focused($focusedField, equals: .notes)
                    .lineLimit(3...6)
            } header: {
                Text("Additional Details")
            } footer: {
                if let websiteError {
                    Text(websiteError)
                        .foregroundStyle(.red)
                }
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle(isEditing ? "Edit Payable" : "New Payable")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if hasUnsavedChanges {
                        showingDiscardDialog = true
                    } else {
                        dismiss()
                    }
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    focusedField = nil
                    validateAndSave()
                }
                .fontWeight(.semibold)
                #if !os(visionOS)
                .buttonStyle(.glassProminent)
                #endif
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            #if os(iOS)
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
                .fontWeight(.semibold)
            }
            #endif
        }
    }

}
