//
//  AddEditPayableSheet.swift
//  Payables
//
//  Mirrors Android Payables' AddPayableScreen logic & fields with a live
//  Payable preview card at the top, Plan Details, Recurring/One-Time toggle,
//  Price Change effective-date options, custom ColorPicker, validation,
//  and unsaved-changes protection.
//

import SwiftUI
import SwiftData

private enum PriceChangeEffectiveMode: String, CaseIterable, Identifiable {
    case nextCycle = "Next Cycle"
    case currentCycle = "Current Cycle"
    case customDate = "Custom Date"
    case allPayments = "All Payments"

    var id: String { rawValue }
}

struct AddEditPayableSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage(BrandGeneratorProvider.storageKey)
    private var brandGeneratorProviderRaw: String = BrandGeneratorProvider.appleIntelligence.rawValue

    private var activeBrandGenerator: BrandGeneratorProvider {
        BrandGeneratorProvider(rawValue: brandGeneratorProviderRaw) ?? .appleIntelligence
    }
    @State private var exchangeService = CurrencyExchangeService.shared

    var payableToEdit: Payable?
    var initialCategory: Category? = nil

    // MARK: - Form State

    @State private var title: String = ""
    @State private var amountString: String = ""
    @State private var planDetails: String = ""
    @State private var currencyCode: String = "USD"
    @State private var isRecurring: Bool = true
    @State private var billingCycle: BillingCycle = .monthly
    @State private var startDate: Date = Date()
    @State private var hasEndDate: Bool = false
    @State private var endDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var selectedCategory: Category?
    @State private var selectedPaymentMethod: PaymentMethod?
    @State private var selectedIcon: String = "creditcard.fill"
    @State private var customIconFileName: String? = nil
    @State private var brandColorHexes: [String] = []
    @State private var showingCustomIconsSheet: Bool = false
    @State private var showingCategoryManager: Bool = false
    @State private var showingPaymentMethodManager: Bool = false
    @State private var categoryIDsBeforeManage: Set<UUID> = []
    @State private var paymentMethodIDsBeforeManage: Set<UUID> = []
    @State private var selectedColorHex: String = "#007AFF"
    @State private var customColor: Color = Color(hex: "#007AFF")
    @State private var websiteURLString: String = ""
    @State private var notes: String = ""

    // Price change effective date (when editing recurring payable with past payments)
    @State private var priceChangeMode: PriceChangeEffectiveMode = .nextCycle
    @State private var customEffectiveDate: Date = Date()

    // Validation & Unsaved Changes
    @State private var titleError: String?
    @State private var amountError: String?
    @State private var websiteError: String?
    @State private var dateError: String?
    @State private var showingDiscardDialog = false
    @State private var hasLoadedInitialState = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case title
        case amount
        case plan
        case website
        case notes
    }

    // Snapshot for unsaved-changes detection
    @State private var initialTitle: String = ""
    @State private var initialAmountString: String = ""
    @State private var initialPlanDetails: String = ""
    @State private var initialCurrencyCode: String = "USD"
    @State private var initialIsRecurring: Bool = true
    @State private var initialBillingCycle: BillingCycle = .monthly
    @State private var initialStartDate: Date = Date()
    @State private var initialHasEndDate: Bool = false
    @State private var initialEndDate: Date = Date()
    @State private var initialCategoryID: UUID?
    @State private var initialPaymentMethodID: UUID?
    @State private var initialIcon: String = "creditcard.fill"
    @State private var initialCustomIconFileName: String? = nil
    @State private var initialColorHex: String = "#007AFF"
    @State private var initialWebsite: String = ""
    @State private var initialNotes: String = ""

    private let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    private let currencies = CurrencyOption.supported

    var isEditing: Bool {
        payableToEdit != nil
    }

    // MARK: - Derived Preview & Validation Helpers

    private var parsedAmount: Decimal {
        parseDecimalAmount(amountString) ?? 0
    }

    private var currencySymbol: String {
        currencies.first(where: { $0.code == currencyCode })?.symbol ?? currencyCode
    }

    private var previewNextDueDate: Date {
        isRecurring ? billingCycle.calculateNextDueDate(from: startDate) : startDate
    }

    private var previewDueBadgeText: String {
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

    private var previewSubtitleText: String {
        let trimmedPlan = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPlan.isEmpty {
            return trimmedPlan
        }
        return isRecurring ? billingCycle.displayName : ""
    }

    private var showPriceChangeOptions: Bool {
        guard let existing = payableToEdit, isRecurring else { return false }
        let amountChanged = parsedAmount != existing.amount
        let currencyChanged = currencyCode != existing.currencyCode
        let hasPastPayments = Calendar.current.startOfDay(for: startDate) <= Calendar.current.startOfDay(for: Date())
        return (amountChanged || currencyChanged) && hasPastPayments
    }

    private var canSave: Bool {
        let hasTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasValidAmount = (parseDecimalAmount(amountString) ?? 0) > 0
        return hasTitle && hasValidAmount
    }

    private var payableInfoErrorFooter: String? {
        if let titleError { return titleError }
        if let amountError { return amountError }
        return nil
    }

    private var hasUnsavedChanges: Bool {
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
        Form {
            // MARK: - Live Payable Preview Card (Top)
            Section {
                PayableLivePreviewCard(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (isEditing ? "Edit Payable" : "New Payable")
                        : title,
                    subtitle: previewSubtitleText,
                    dueBadge: previewDueBadgeText,
                    amount: parsedAmount,
                    currencyCode: currencyCode,
                    defaultCurrency: defaultCurrency,
                    rateTable: exchangeService.rateTable,
                    iconName: selectedIcon,
                    customIconFileName: customIconFileName,
                    billingCycleLabel: isRecurring ? billingCycle.displayName : "One-time",
                    backgroundColor: Color(hex: selectedColorHex)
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
                    .onChange(of: title) { _, _ in
                        if titleError != nil { titleError = nil }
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

            // MARK: - Price Change Effective Date (Edit Mode Only)
            if showPriceChangeOptions {
                Section {
                    Picker("Apply New Price From", selection: $priceChangeMode) {
                        ForEach(PriceChangeEffectiveMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    if priceChangeMode == .customDate {
                        DatePicker(
                            "Effective Date",
                            selection: $customEffectiveDate,
                            in: startDate...,
                            displayedComponents: .date
                        )
                    }
                } header: {
                    Text("Price Change Effective Date")
                } footer: {
                    Text(priceChangeFooterText)
                }
            }

            // MARK: - Payment Type (Recurring vs One-Time)
            Section {
                Picker("Payment Type", selection: $isRecurring) {
                    Text("Recurring").tag(true)
                    Text("One-Time").tag(false)
                }
                .pickerStyle(.segmented)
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
                    if dateError != nil { dateError = nil }
                }

                if isRecurring {
                    Picker("Billing Cycle", selection: $billingCycle) {
                        ForEach(BillingCycle.allCases) { cycle in
                            Text(cycle.displayName).tag(cycle)
                        }
                    }

                    Toggle("End Date", isOn: $hasEndDate)

                    if hasEndDate {
                        DatePicker(
                            "Ends On",
                            selection: $endDate,
                            in: startDate...,
                            displayedComponents: .date
                        )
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
                            Label(method.displayTitle, systemImage: method.iconName)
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

                            Image(systemName: selectedPaymentMethod?.iconName ?? "creditcard")
                                .font(.system(size: 16, weight: .semibold))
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
                                Text(customIconFileName != nil ? "Custom Brand Icon" : "Brand Generator")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(
                                    customIconFileName != nil
                                        ? "Tap to change via Brand Generator or Photos"
                                        : (activeBrandGenerator == .appleIntelligence
                                            ? "Generate icon & colors with Apple Intelligence"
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

                        #if os(macOS)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                            ForEach(brandColorHexes, id: \.self) { hex in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        selectedColorHex = hex
                                        customColor = Color(hex: hex)
                                    }
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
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
                        #else
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(brandColorHexes, id: \.self) { hex in
                                    Button {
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
                        #endif
                    }
                }

                // Merged Preset Swatches & Custom Color Picker
                VStack(alignment: .leading, spacing: 6) {
                    Text("Color")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    #if os(macOS)
                    HStack(alignment: .center, spacing: 10) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                            ForEach(availableColors, id: \.self) { hex in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        selectedColorHex = hex
                                        customColor = Color(hex: hex)
                                    }
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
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

                        Divider()
                            .frame(height: 28)

                        ColorPicker("Custom Color", selection: $customColor, supportsOpacity: false)
                            .labelsHidden()
                            .onChange(of: customColor) { _, newColor in
                                selectedColorHex = newColor.toHex()
                            }
                    }
                    .padding(.vertical, 4)
                    #else
                    HStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(availableColors, id: \.self) { hex in
                                    Button {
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
                                selectedColorHex = newColor.toHex()
                            }
                    }
                    #endif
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
        .interactiveDismissDisabled(hasUnsavedChanges)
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
        .onAppear {
            if !hasLoadedInitialState {
                populateInitialState()
                hasLoadedInitialState = true
            }
        }
    }

    // MARK: - Helpers

    private func paymentMethodBadgeColors(for method: PaymentMethod?) -> (foreground: Color, background: Color) {
        guard let method else {
            return (.secondary, Color.secondary.opacity(0.15))
        }
        let baseColor = method.color
        let isAppleLogo = method.iconName == "apple.logo"
        let isTooDarkInDarkMode = colorScheme == .dark && baseColor.relativeLuminance < 0.045
        let isTooLightInLightMode = colorScheme == .light && baseColor.relativeLuminance > 0.86

        if isAppleLogo || isTooDarkInDarkMode || isTooLightInLightMode {
            return (
                foreground: .primary,
                background: Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
            )
        }
        return (baseColor, baseColor.opacity(0.15))
    }

    private func openCategoryManager() {
        focusedField = nil
        categoryIDsBeforeManage = Set(categories.map(\.id))
        showingCategoryManager = true
    }

    private func openPaymentMethodManager() {
        focusedField = nil
        paymentMethodIDsBeforeManage = Set(paymentMethods.map(\.id))
        showingPaymentMethodManager = true
    }

    private func syncSelectionAfterCategoryManage() {
        if let current = selectedCategory, !categories.contains(where: { $0.id == current.id }) {
            selectedCategory = nil
        }
        if let newlyAdded = categories.first(where: { !categoryIDsBeforeManage.contains($0.id) }) {
            selectedCategory = newlyAdded
        }
    }

    private func syncSelectionAfterPaymentMethodManage() {
        if let current = selectedPaymentMethod, !paymentMethods.contains(where: { $0.id == current.id }) {
            selectedPaymentMethod = nil
        }
        if let newlyAdded = paymentMethods
            .filter({ !paymentMethodIDsBeforeManage.contains($0.id) })
            .max(by: { $0.createdAt < $1.createdAt }) {
            selectedPaymentMethod = newlyAdded
        }
    }

    private var priceChangeFooterText: String {
        switch priceChangeMode {
        case .nextCycle:
            return "Records the previous price in history and applies the new price starting \(previewNextDueDate.formatted(date: .abbreviated, time: .omitted))."
        case .currentCycle:
            return "Records the previous price in history and applies the new price from today."
        case .customDate:
            return "Applies the new price starting \(customEffectiveDate.formatted(date: .abbreviated, time: .omitted))."
        case .allPayments:
            return "Updates the price across all past and future cycles without adding a price-change history entry."
        }
    }

    private func parseDecimalAmount(_ text: String) -> Decimal? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Decimal(string: cleaned)
    }

    private func normalizedWebsiteURL(_ raw: String) -> (valid: Bool, normalized: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (true, "") }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let host = url.host,
              host.contains(".") else {
            return (false, trimmed)
        }
        return (true, candidate)
    }

    private func populateInitialState() {
        if let payable = payableToEdit {
            title = payable.title
            amountString = "\(payable.amount)"
            planDetails = payable.planDetails
            currencyCode = payable.currencyCode
            isRecurring = payable.isRecurring
            billingCycle = payable.billingCycle
            startDate = payable.startDate
            if let end = payable.endDate {
                hasEndDate = true
                endDate = end
            } else {
                hasEndDate = false
            }
            selectedCategory = payable.category
            selectedPaymentMethod = payable.paymentMethod
            selectedIcon = payable.iconName
            customIconFileName = payable.customIconFileName
            brandColorHexes = payable.brandColorHexes
            selectedColorHex = payable.hexColor
            customColor = Color(hex: payable.hexColor)
            websiteURLString = payable.websiteURLString
            notes = payable.notes
        } else {
            currencyCode = defaultCurrency
            selectedCategory = initialCategory ?? categories.first
            selectedPaymentMethod = paymentMethods.first
            customColor = Color(hex: selectedColorHex)
        }

        // Capture initial snapshot
        initialTitle = title
        initialAmountString = amountString
        initialPlanDetails = planDetails
        initialCurrencyCode = currencyCode
        initialIsRecurring = isRecurring
        initialBillingCycle = billingCycle
        initialStartDate = startDate
        initialHasEndDate = hasEndDate
        initialEndDate = endDate
        initialCategoryID = selectedCategory?.id
        initialPaymentMethodID = selectedPaymentMethod?.id
        initialIcon = selectedIcon
        initialCustomIconFileName = customIconFileName
        initialColorHex = selectedColorHex
        initialWebsite = websiteURLString
        initialNotes = notes
    }

    private func validateAndSave() {
        titleError = nil
        amountError = nil
        websiteError = nil
        dateError = nil

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            titleError = "Please enter a name for this payable."
        }

        let validAmount = parseDecimalAmount(amountString)
        if validAmount == nil || (validAmount ?? 0) <= 0 {
            amountError = "Please enter a valid amount greater than 0."
        }

        let websiteCheck = normalizedWebsiteURL(websiteURLString)
        if !websiteCheck.valid {
            websiteError = "Please enter a valid website URL (e.g. netflix.com)."
        }

        let effectiveEndDate: Date? = (isRecurring && hasEndDate) ? endDate : nil
        if let end = effectiveEndDate,
           Calendar.current.startOfDay(for: end) < Calendar.current.startOfDay(for: startDate) {
            dateError = "End date cannot be before the start date."
        }

        guard titleError == nil, amountError == nil, websiteError == nil, dateError == nil,
              let finalAmount = validAmount else {
            return
        }

        let trimmedPlan = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        let savedPayable: Payable
        if let payable = payableToEdit {
            // Record price history if editing a recurring payable's price/currency
            if showPriceChangeOptions && priceChangeMode != .allPayments {
                var history = payable.priceHistory
                if history.isEmpty {
                    history.append(
                        PayablePriceHistoryEntry(
                            effectiveDate: payable.startDate,
                            amount: payable.amount,
                            currencyCode: payable.currencyCode
                        )
                    )
                }
                let effectiveDate: Date
                switch priceChangeMode {
                case .nextCycle: effectiveDate = previewNextDueDate
                case .currentCycle: effectiveDate = Date()
                case .customDate: effectiveDate = customEffectiveDate
                case .allPayments: effectiveDate = startDate
                }
                history.append(
                    PayablePriceHistoryEntry(
                        effectiveDate: effectiveDate,
                        amount: finalAmount,
                        currencyCode: currencyCode
                    )
                )
                payable.priceHistory = history
            }

            payable.title = trimmedTitle
            payable.planDetails = trimmedPlan
            payable.amount = finalAmount
            payable.currencyCode = currencyCode
            payable.billingCycle = billingCycle
            payable.startDate = startDate
            payable.endDate = effectiveEndDate
            payable.isRecurring = isRecurring
            payable.category = selectedCategory
            payable.paymentMethod = selectedPaymentMethod
            payable.iconName = selectedIcon
            payable.customIconFileName = customIconFileName
            payable.customIconData = CustomIconsStore.shared.loadPNGData(fileName: customIconFileName)
            payable.brandColorHexes = brandColorHexes
            payable.hexColor = selectedColorHex
            payable.websiteURLString = websiteCheck.normalized
            payable.notes = trimmedNotes
            payable.updatedAt = Date()
            payable.nextDueDate = isRecurring ? billingCycle.calculateNextDueDate(from: startDate) : startDate
            savedPayable = payable
        } else {
            let newPayable = Payable(
                title: trimmedTitle,
                planDetails: trimmedPlan,
                amount: finalAmount,
                currencyCode: currencyCode,
                billingCycle: billingCycle,
                startDate: startDate,
                endDate: effectiveEndDate,
                isRecurring: isRecurring,
                notes: trimmedNotes,
                websiteURLString: websiteCheck.normalized,
                iconName: selectedIcon,
                customIconFileName: customIconFileName,
                brandColorsCSV: brandColorHexes.isEmpty ? nil : brandColorHexes.joined(separator: ","),
                hexColor: selectedColorHex,
                category: selectedCategory,
                paymentMethod: selectedPaymentMethod,
                createdAt: Date(),
                updatedAt: Date()
            )
            modelContext.insert(newPayable)
            savedPayable = newPayable
        }

        if notificationsEnabled && savedPayable.isActive {
            NotificationManager.shared.scheduleNotification(for: savedPayable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: savedPayable)
        }

        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Live Payable Preview Card (Matches NativePayableRow)

private struct PayableLivePreviewCard: View {
    let title: String
    let subtitle: String
    let dueBadge: String
    let amount: Decimal
    let currencyCode: String
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?
    let iconName: String
    let customIconFileName: String?
    let billingCycleLabel: String
    let backgroundColor: Color

    private var hasDifferentCurrency: Bool {
        currencyCode.uppercased() != defaultCurrency.uppercased()
    }

    private var convertedAmount: Decimal? {
        guard hasDifferentCurrency else { return nil }
        return CurrencyConverter.convertDecimalIfAvailable(
            amount: amount,
            from: currencyCode,
            to: defaultCurrency,
            rateTable: rateTable
        )
    }

    private var formattedPrimaryAmount: String {
        if let convertedAmount {
            return convertedAmount.formatted(.currency(code: defaultCurrency))
        }
        return amount.formatted(.currency(code: currencyCode))
    }

    private var formattedOriginalAmount: String {
        amount.formatted(.currency(code: currencyCode))
    }

    var body: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativePayableIconBadge(
                iconName: iconName,
                customIconFileName: customIconFileName,
                tint: backgroundColor
            )
            .animation(.easeInOut(duration: 0.2), value: backgroundColor)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle.isEmpty ? dueBadge : "\(subtitle) · \(dueBadge)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(formattedPrimaryAmount)
                    .font(.body)
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                if convertedAmount != nil {
                    Text(formattedOriginalAmount)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text(billingCycleLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
