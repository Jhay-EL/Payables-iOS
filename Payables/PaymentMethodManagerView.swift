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
        List {
            Section("Payment Methods (\(paymentMethods.count))") {
                ForEach(paymentMethods) { method in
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
                    .appRowDensity()
                }
                .onDelete(perform: deleteMethods)
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
        .navigationTitle("Payment Methods")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddMethod = true
                } label: {
                    Label("Add Method", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddMethod) {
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
                .navigationTitle("New Payment Method")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            showingAddMethod = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            let cleanDigits = lastFourDigits.trimmingCharacters(in: .whitespaces)
                            let method = PaymentMethod(
                                name: newMethodName,
                                lastFourDigits: cleanDigits.isEmpty ? nil : cleanDigits,
                                iconName: selectedIcon,
                                hexColor: selectedColorHex
                            )
                            modelContext.insert(method)
                            try? modelContext.save()
                            newMethodName = ""
                            lastFourDigits = ""
                            showingAddMethod = false
                        }
                        .disabled(newMethodName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func deleteMethods(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(paymentMethods[index])
        }
        try? modelContext.save()
    }
}
