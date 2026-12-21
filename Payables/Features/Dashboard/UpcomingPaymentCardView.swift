//
//  UpcomingPaymentCardView.swift
//  Payables
//

import SwiftUI

// MARK: - Upcoming Payment Card (Native Apple Grouped Surface)

struct UpcomingPaymentCardView: View {
    @Environment(\.appAppearance) private var appearance

    let payable: Payable
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?
    let onTap: () -> Void

    private var dayString: String {
        payable.nextDueDate.formatted(.dateTime.day(.twoDigits))
    }

    private var monthString: String {
        payable.nextDueDate.formatted(.dateTime.month(.abbreviated)).uppercased()
    }

    private var displayPrice: String {
        if payable.activeCurrencyCode.uppercased() != defaultCurrency.uppercased(),
           let converted = payable.convertedAmountIfAvailable(targetCurrency: defaultCurrency, rateTable: rateTable) {
            return converted.formatted(.currency(code: defaultCurrency))
        }
        return payable.formattedAmount
    }

    @ViewBuilder
    private var dateBadge: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        switch appearance.badgeStyle {
        case .gradient:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(payable.color.contrastingForegroundColor)

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(payable.color.secondaryContrastingForegroundColor)
            }
            .frame(width: 42, height: 44)
            .background(payable.color.gradient)
            .clipShape(shape)

        case .tintedGlass:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(payable.color)

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(payable.color.opacity(0.85))
            }
            .frame(width: 42, height: 44)
            .background(shape.fill(payable.color.opacity(0.16)))
            .overlay(shape.strokeBorder(payable.color.opacity(0.32), lineWidth: 0.75))

        case .monochrome:
            VStack(spacing: 0) {
                Text(dayString)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(.primary.opacity(0.88))

                Text(monthString)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 42, height: 44)
            .background(shape.fill(Color.primary.opacity(0.09)))
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Top Row: Date Badge + Title & Relative Due Date
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    dateBadge

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text(payable.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(payable.relativeDueDateString)
                            .font(.footnote)
                            .foregroundStyle(payable.isOverdue ? .red : .secondary)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 8)

                // Bottom Row: Billing Cycle + Converted Price
                HStack(alignment: .firstTextBaseline) {
                    Text(payable.billingCycle.displayName)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(displayPrice)
                        .appAmountFont(.headline, weight: .semibold)
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, NativeMetrics.listRowHorizontalInset)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

