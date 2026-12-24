//
//  PaymentMethodManagerView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData

struct PaymentMethodManagerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PaymentMethod.name) private var paymentMethods: [PaymentMethod]

    @State private var showingAddMethod = false
    @State private var methodToEdit: PaymentMethod? = nil
    @State private var methodPendingDelete: PaymentMethod? = nil

    var body: some View {
        Group {
            #if os(macOS)
            macOSPaymentMethodsGrid
            #else
            List {
                Section("Payment Methods (\(paymentMethods.count))") {
                    ForEach(paymentMethods) { method in
                        Button {
                            methodToEdit = method
                        } label: {
                            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                                NativeIconBadge(systemName: method.iconName, tint: method.color)

                                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                    Text(method.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)

                                    if let digits = method.lastFourDigits, !digits.isEmpty {
                                        Text("Ending in ••\(digits)")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .nativeSeparatorAlignedToText()

                                Spacer(minLength: 8)

                                Text("\(method.payables?.count ?? 0)")
                                    .appAmountFont(.body, weight: .regular)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .appRowDensity()
                    }
                    .onDelete(perform: deleteMethods)
                }
                .nativeAdaptiveRowBackground()
            }
            .nativeGroupedListStyle()
            #endif
        }
        .navigationTitle("Payment Methods")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddMethod = true
                } label: {
                    Label("Add Method", systemImage: "plus")
                }
                .help("Add Payment Method")
            }
            .preferVerticalBarAxis()
        }
        .sheet(isPresented: $showingAddMethod) {
            PaymentMethodEditorSheet(editingMethod: nil)
                .macOSSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 500, idealHeight: 540)
        }
        .sheet(item: $methodToEdit) { method in
            PaymentMethodEditorSheet(editingMethod: method)
                .macOSSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 500, idealHeight: 540)
        }
        .alert(
            "Delete Payment Method",
            isPresented: Binding(
                get: { methodPendingDelete != nil },
                set: { if !$0 { methodPendingDelete = nil } }
            ),
            presenting: methodPendingDelete
        ) { method in
            Button("Delete", role: .destructive) {
                modelContext.delete(method)
                try? modelContext.save()
                methodPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                methodPendingDelete = nil
            }
        } message: { method in
            let count = method.payables?.count ?? 0
            if count > 0 {
                Text("Delete '\(method.name)'? \(count) linked payable\(count == 1 ? "" : "s") will have no payment method assigned.")
            } else {
                Text("Are you sure you want to delete '\(method.name)'?")
            }
        }
    }

    #if os(macOS)
    private var macOSPaymentMethodsGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DesktopSectionHeader(
                    title: "Payment Methods",
                    count: paymentMethods.count
                )

                if paymentMethods.isEmpty {
                    ContentUnavailableView(
                        "No Payment Methods Yet",
                        systemImage: "creditcard",
                        description: Text("Add cards, bank accounts, or wallets to track how your payables are charged.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 260, maximum: 370), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(paymentMethods) { method in
                            HStack(spacing: 12) {
                                NativeIconBadge(
                                    systemName: method.iconName,
                                    tint: method.color,
                                    size: 38,
                                    cornerRadius: 10,
                                    symbolSize: 18
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(method.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    HStack(spacing: 6) {
                                        if let digits = method.lastFourDigits, !digits.isEmpty {
                                            Text("••\(digits)")
                                                .monospacedDigit()
                                            Text("·")
                                        }
                                        let count = method.payables?.count ?? 0
                                        Text("\(count) \(count == 1 ? "payable" : "payables")")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 8)

                                HStack(spacing: 4) {
                                    Button {
                                        methodToEdit = method
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Edit Payment Method")

                                    Button(role: .destructive) {
                                        methodPendingDelete = method
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.red)
                                            .frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Delete Payment Method")
                                }
                            }
                            .padding(14)
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius, interactive: true)
                            .contextMenu {
                                Button {
                                    methodToEdit = method
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    methodPendingDelete = method
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(980)
        }
        .background(AppCanvasBackdropView())
    }
    #endif

    private func deleteMethods(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(paymentMethods[index])
        }
        try? modelContext.save()
    }
}

private struct PaymentMethodEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let editingMethod: PaymentMethod?

    @State private var methodName: String
    @State private var lastFourDigits: String
    @State private var selectedIcon: String
    @State private var selectedColorHex: String
    @State private var customColor: Color

    private let availableIcons = PaymentMethodIconCatalog.allIcons

    private let availableColors = [
        "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#FF3B30", "#FF9500",
        "#FFCC00", "#34C759", "#00C7BE", "#30B0C7", "#5AC8FA", "#1C1C1E"
    ]

    init(editingMethod: PaymentMethod?) {
        self.editingMethod = editingMethod
        let initialHex = editingMethod?.hexColor ?? "#007AFF"
        _methodName = State(initialValue: editingMethod?.name ?? "")
        _lastFourDigits = State(initialValue: editingMethod?.lastFourDigits ?? "")
        _selectedIcon = State(initialValue: editingMethod?.iconName ?? "creditcard.fill")
        _selectedColorHex = State(initialValue: initialHex)
        _customColor = State(initialValue: Color(hex: initialHex))
    }

    private var isCustomColorSelected: Bool {
        !availableColors.contains { $0.caseInsensitiveCompare(selectedColorHex) == .orderedSame }
    }

    private func savePaymentMethod() {
        let cleanDigits = String(lastFourDigits.filter { $0.isASCII && $0.isNumber }.prefix(4))
        let trimmedName = methodName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        if let editingMethod {
            editingMethod.name = trimmedName
            editingMethod.lastFourDigits = cleanDigits.isEmpty ? nil : cleanDigits
            editingMethod.iconName = selectedIcon
            editingMethod.hexColor = selectedColorHex
        } else {
            let method = PaymentMethod(
                name: trimmedName,
                lastFourDigits: cleanDigits.isEmpty ? nil : cleanDigits,
                iconName: selectedIcon,
                hexColor: selectedColorHex
            )
            modelContext.insert(method)
        }
        try? modelContext.save()
        dismiss()
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text(editingMethod == nil ? "New Payment Method" : "Edit Payment Method")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            paymentMethodEditorForm
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)

            Divider()

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .nativeSecondaryButton()
                .keyboardShortcut(.cancelAction)

                Button(editingMethod == nil ? "Add" : "Save") {
                    savePaymentMethod()
                }
                .buttonStyle(.borderedProminent)
                .disabled(methodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        #else
        NavigationStack {
            paymentMethodEditorForm
                .nativeGroupedFormStyle()
                .navigationTitle(editingMethod == nil ? "New Payment Method" : "Edit Payment Method")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(editingMethod == nil ? "Add" : "Save") {
                            savePaymentMethod()
                        }
                        .disabled(methodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                    }
                }
        }
        #endif
    }

    private var paymentMethodEditorForm: some View {
        Form {
            Section("Method Details") {
                    TextField("Method Name (e.g. Chase Sapphire, Apple Pay)", text: $methodName)
                    TextField("Last 4 digits (optional)", text: $lastFourDigits)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .onChange(of: lastFourDigits) { _, newValue in
                            let filtered = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(4))
                            if filtered != newValue {
                                lastFourDigits = filtered
                            }
                        }
                }

                Section("Icon") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 10)], spacing: 10) {
                        ForEach(availableIcons) { option in
                            let isSelected = selectedIcon == option.id
                            Button {
                                selectedIcon = option.id
                            } label: {
                                NativeSymbolImage(name: option.id, size: 18, weight: .semibold)
                                    .frame(width: 40, height: 40)
                                    .background(isSelected ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(isSelected ? Color(hex: selectedColorHex).contrastingForegroundColor : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(option.label)
                            .accessibilityLabel(option.label)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 12)], spacing: 12) {
                        ForEach(availableIcons) { option in
                            let isSelected = selectedIcon == option.id
                            Button {
                                selectedIcon = option.id
                            } label: {
                                NativeSymbolImage(name: option.id, size: 19, weight: .semibold)
                                    .frame(width: 44, height: 44)
                                    .background(isSelected ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(isSelected ? Color(hex: selectedColorHex).contrastingForegroundColor : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option.label)
                        }
                    }
                    .padding(.vertical, 4)
                    #endif
                }

                Section("Color") {
                    let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

                    LazyVGrid(columns: colorColumns, spacing: 12) {
                        ForEach(availableColors, id: \.self) { hex in
                            let swatchColor = Color(hex: hex)
                            let isSelected = selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    selectedColorHex = hex
                                    customColor = swatchColor
                                }
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(swatchColor.gradient)
                                        .frame(width: 32, height: 32)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                        )

                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(swatchColor.contrastingForegroundColor)

                                        Circle()
                                            .strokeBorder(swatchColor, lineWidth: 2.2)
                                            .frame(width: 38, height: 38)
                                    }
                                }
                                .frame(width: 38, height: 38)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Preset color \(hex)")
                        }
                    }
                    .padding(.vertical, 6)

                    ColorPicker(selection: $customColor, supportsOpacity: false) {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            ZStack {
                                let activeColor = Color(hex: selectedColorHex)
                                Circle()
                                    .fill(activeColor.gradient)
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                    )

                                Image(systemName: "eyedropper.halffull")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(activeColor.contrastingForegroundColor)
                            }

                            Text("Custom")
                                .font(.body)

                            Spacer(minLength: 8)

                            if isCustomColorSelected {
                                Text(selectedColorHex.uppercased())
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onChange(of: customColor) { _, newColor in
                        selectedColorHex = newColor.toHex()
                    }
                }
        }
    }
}
