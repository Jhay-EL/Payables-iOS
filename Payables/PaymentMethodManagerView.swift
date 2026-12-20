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
    @State private var newMethodName = ""
    @State private var lastFourDigits = ""
    @State private var selectedIcon = "creditcard.fill"
    @State private var selectedColorHex = "#007AFF"

    private let availableIcons = [
        "creditcard.fill", "apple.logo", "building.columns.fill",
        "banknote.fill", "dollarsign.circle.fill", "wallet.pass.fill"
    ]

    private let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#1C1C1E", "#5AC8FA", "#AF52DE"
    ]

    var body: some View {
        Group {
            #if os(macOS)
            macOSPaymentMethodsGrid
            #else
            List {
                Section("Payment Methods (\(paymentMethods.count))") {
                    ForEach(paymentMethods) { method in
                        Button {
                            prepareEdit(method)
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
                    prepareNewMethod()
                    showingAddMethod = true
                } label: {
                    Label("Add Method", systemImage: "plus")
                }
                .help("Add Payment Method")
            }
        }
        .sheet(isPresented: $showingAddMethod) {
            methodEditorSheet(editingMethod: nil)
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 430, idealHeight: 470)
        }
        .sheet(item: $methodToEdit) { method in
            methodEditorSheet(editingMethod: method)
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 430, idealHeight: 470)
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
                    count: paymentMethods.count,
                    trailingActionTitle: "Add Method",
                    trailingAction: {
                        prepareNewMethod()
                        showingAddMethod = true
                    }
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
                                        prepareEdit(method)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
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
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                            .desktopHoverCard(cornerRadius: NativeMetrics.cardCornerRadius)
                            .contextMenu {
                                Button {
                                    prepareEdit(method)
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

    private func methodEditorSheet(editingMethod: PaymentMethod?) -> some View {
        NavigationStack {
            Form {
                Section("Method Details") {
                    TextField("Method Name (e.g. Chase Sapphire, Apple Pay)", text: $newMethodName)
                    TextField("Last 4 digits (optional)", text: $lastFourDigits)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }

                Section("Icon") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 10)], spacing: 10) {
                        ForEach(availableIcons, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(selectedIcon == icon ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(selectedIcon == icon ? .white : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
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
                    #endif
                }

                Section("Color") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                        ForEach(availableColors, id: \.self) { hex in
                            Button {
                                selectedColorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 32, height: 32)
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
                    #else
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
                    #endif
                }
            }
            .nativeGroupedFormStyle()
            .navigationTitle(editingMethod == nil ? "New Payment Method" : "Edit Payment Method")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showingAddMethod = false
                        methodToEdit = nil
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingMethod == nil ? "Add" : "Save") {
                        let cleanDigits = lastFourDigits.trimmingCharacters(in: .whitespaces)
                        let trimmedName = newMethodName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmedName.isEmpty else { return }
                        if let editingMethod {
                            editingMethod.name = trimmedName
                            editingMethod.lastFourDigits = cleanDigits.isEmpty ? nil : cleanDigits
                            editingMethod.iconName = selectedIcon
                            editingMethod.hexColor = selectedColorHex
                            methodToEdit = nil
                        } else {
                            let method = PaymentMethod(
                                name: trimmedName,
                                lastFourDigits: cleanDigits.isEmpty ? nil : cleanDigits,
                                iconName: selectedIcon,
                                hexColor: selectedColorHex
                            )
                            modelContext.insert(method)
                            showingAddMethod = false
                        }
                        try? modelContext.save()
                        newMethodName = ""
                        lastFourDigits = ""
                    }
                    .disabled(newMethodName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }

    private func prepareNewMethod() {
        newMethodName = ""
        lastFourDigits = ""
        selectedIcon = "creditcard.fill"
        selectedColorHex = "#007AFF"
    }

    private func prepareEdit(_ method: PaymentMethod) {
        newMethodName = method.name
        lastFourDigits = method.lastFourDigits ?? ""
        selectedIcon = method.iconName
        selectedColorHex = method.hexColor
        methodToEdit = method
    }

    private func deleteMethods(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(paymentMethods[index])
        }
        try? modelContext.save()
    }
}
