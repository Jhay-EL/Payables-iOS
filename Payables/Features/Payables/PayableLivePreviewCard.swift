//
//  PayableLivePreviewCard.swift
//  Payables
//

import SwiftUI

// MARK: - Live Payable Preview Card (Matches NativePayableRow)

struct PayableLivePreviewCard: View {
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
    var scheduledPriceNote: String? = nil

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

                if let scheduledPriceNote {
                    Text(scheduledPriceNote)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                } else if convertedAmount != nil {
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
