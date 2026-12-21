//
//  NativePayableRow.swift
//  Payables
//

import SwiftUI

// MARK: - Native Apple-Styled Payable Row

struct NativePayableRow: View {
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
        payable.activeCurrencyCode.uppercased() != defaultCurrency.uppercased()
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

