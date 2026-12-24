//
//  PayablesFilterViews.swift
//  Payables
//

import SwiftUI
import SwiftData

// MARK: - Active Filter Chip

struct FilterActiveChip: View {
    @Environment(\.appAppearance) private var appearance
    let label: String
    let onRemove: () -> Void

    var body: some View {
        let accent = appearance.effectiveAccentColor
        let foreground = accent.contrastingForegroundColor

        HStack(spacing: 5) {
            Text(label)
                .font(.caption.weight(.semibold))
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(accent, in: Capsule())
    }
}

// MARK: - Filter Options Popover (macOS) & Sheet (iOS)

#if os(macOS)
struct PayablesFilterPopoverContent: View {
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

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                            ForEach(availablePaymentMethods, id: \.id) { method in
                                Button {
                                    if selectedPaymentMethodIDs.contains(method.id) {
                                        selectedPaymentMethodIDs.remove(method.id)
                                    } else {
                                        selectedPaymentMethodIDs.insert(method.id)
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        PaymentMethodLabel(title: method.displayTitle, iconName: method.iconName)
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
                }
            }
            .frame(maxHeight: 380)

            Divider()

            HStack {
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}
#endif

struct PayablesFilterSheet: View {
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
                        ForEach(availablePaymentMethods, id: \.id) { method in
                            Button {
                                if selectedPaymentMethodIDs.contains(method.id) {
                                    selectedPaymentMethodIDs.remove(method.id)
                                } else {
                                    selectedPaymentMethodIDs.insert(method.id)
                                }
                            } label: {
                                HStack {
                                    PaymentMethodLabel(title: method.displayTitle, iconName: method.iconName)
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
        .presentationDetents([.large])
    }
}
