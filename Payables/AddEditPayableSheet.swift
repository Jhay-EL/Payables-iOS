//
//  AddEditPayableSheet.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData

struct AddEditPayableSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    var payableToEdit: Payable?
    var initialCategory: Category? = nil

    @State private var title: String = ""
    @State private var amount: Decimal = 0.0
    @State private var amountString: String = ""
    @State private var currencyCode: String = "USD"
    @State private var billingCycle: BillingCycle = .monthly
    @State private var startDate: Date = Date()
    @State private var hasEndDate: Bool = false
    @State private var endDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var isRecurring: Bool = true
    @State private var selectedCategory: Category?
    @State private var selectedPaymentMethod: PaymentMethod?
    @State private var selectedIcon: String = "creditcard.fill"
    @State private var selectedColorHex: String = "#007AFF"
    @State private var websiteURLString: String = ""
    @State private var notes: String = ""

    private let availableIcons = [
        "creditcard.fill", "film.fill", "music.note", "tv.fill", "gamecontroller.fill",
        "cloud.fill", "wifi", "bolt.fill", "house.fill", "car.fill",
        "cart.fill", "fork.knife", "heart.fill", "graduationcap.fill", "sparkles",
        "app.badge.fill", "newspaper.fill", "bag.fill", "lock.shield.fill", "shippingbox.fill"
    ]

    private let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    private let currencies = ["USD", "EUR", "GBP", "CAD", "AUD", "JPY", "CHF", "INR"]

    var isEditing: Bool {
        payableToEdit != nil
    }

    var body: some View {
        Form {
            Section("General Information") {
                TextField("Subscription / Bill Name", text: $title)

                HStack {
                    TextField("Amount", text: $amountString)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif

                    Picker("Currency", selection: $currencyCode) {
                        ForEach(currencies, id: \.self) { code in
                            Text(code).tag(code)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            Section("Billing Cycle & Schedule") {
                Toggle("Recurring Payment", isOn: $isRecurring)

                if isRecurring {
                    Picker("Billing Interval", selection: $billingCycle) {
                        ForEach(BillingCycle.allCases) { cycle in
                            Label(cycle.displayName, systemImage: cycle.systemImageName).tag(cycle)
                        }
                    }
                }

                DatePicker("Start / First Due Date", selection: $startDate, displayedComponents: .date)

                Toggle("Set End / Cancellation Date", isOn: $hasEndDate)

                if hasEndDate {
                    DatePicker("End Date", selection: $endDate, in: startDate..., displayedComponents: .date)
                }
            }

            Section("Category & Payment Method") {
                Picker("Category", selection: $selectedCategory) {
                    Text("None").tag(nil as Category?)
                    ForEach(categories) { category in
                        Label(category.name, systemImage: category.iconName)
                            .tag(category as Category?)
                    }
                }

                Picker("Payment Method", selection: $selectedPaymentMethod) {
                    Text("None").tag(nil as PaymentMethod?)
                    ForEach(paymentMethods) { method in
                        Label(method.displayTitle, systemImage: method.iconName)
                            .tag(method as PaymentMethod?)
                    }
                }
            }

            Section("Icon & Appearance") {
                // Icon Selector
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
                    .padding(.vertical, 6)
                }

                // Color Palette Selector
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
                    .padding(.vertical, 6)
                }
            }

            Section("Additional Details") {
                TextField("Website URL (optional)", text: $websiteURLString)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif

                TextField("Notes (e.g., account details, cancellation policy)", text: $notes, axis: .vertical)
                    .lineLimit(3...5)
            }
        }
        .navigationTitle(isEditing ? "Edit Payable" : "New Payable")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || (Decimal(string: amountString) ?? 0) <= 0)
            }
        }
        .onAppear {
            populateIfEditing()
        }
    }

    private func populateIfEditing() {
        guard let payable = payableToEdit else {
            // Default currency and pre-selected category/method
            currencyCode = defaultCurrency
            selectedCategory = initialCategory ?? categories.first
            selectedPaymentMethod = paymentMethods.first
            return
        }

        title = payable.title
        amount = payable.amount
        amountString = "\(payable.amount)"
        currencyCode = payable.currencyCode
        billingCycle = payable.billingCycle
        startDate = payable.startDate
        if let end = payable.endDate {
            hasEndDate = true
            endDate = end
        }
        isRecurring = payable.isRecurring
        selectedCategory = payable.category
        selectedPaymentMethod = payable.paymentMethod
        selectedIcon = payable.iconName
        selectedColorHex = payable.hexColor
        websiteURLString = payable.websiteURLString
        notes = payable.notes
    }

    private func save() {
        let parsedAmount = Decimal(string: amountString) ?? 0.0

        if let payable = payableToEdit {
            payable.title = title
            payable.amount = parsedAmount
            payable.currencyCode = currencyCode
            payable.billingCycle = billingCycle
            payable.startDate = startDate
            payable.endDate = hasEndDate ? endDate : nil
            payable.isRecurring = isRecurring
            payable.category = selectedCategory
            payable.paymentMethod = selectedPaymentMethod
            payable.iconName = selectedIcon
            payable.hexColor = selectedColorHex
            payable.websiteURLString = websiteURLString
            payable.notes = notes
            payable.updatedAt = Date()
            payable.nextDueDate = billingCycle.calculateNextDueDate(from: startDate)
        } else {
            let newPayable = Payable(
                title: title,
                amount: parsedAmount,
                currencyCode: currencyCode,
                billingCycle: billingCycle,
                startDate: startDate,
                endDate: hasEndDate ? endDate : nil,
                isRecurring: isRecurring,
                notes: notes,
                websiteURLString: websiteURLString,
                iconName: selectedIcon,
                hexColor: selectedColorHex,
                category: selectedCategory,
                paymentMethod: selectedPaymentMethod,
                createdAt: Date(),
                updatedAt: Date()
            )
            modelContext.insert(newPayable)
        }

        try? modelContext.save()
        dismiss()
    }
}
