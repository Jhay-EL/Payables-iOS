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
    var isSearchingBrandIcon: Bool = false
    var onIconTap: (() -> Void)? = nil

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

    @ViewBuilder
    private var previewIconView: some View {
        let badge = ZStack {
            NativePayableIconBadge(
                iconName: iconName,
                customIconFileName: customIconFileName,
                tint: backgroundColor
            )
            .opacity(isSearchingBrandIcon ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.2), value: backgroundColor)
            .animation(.easeInOut(duration: 0.2), value: isSearchingBrandIcon)

            if isSearchingBrandIcon {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if onIconTap != nil && !isSearchingBrandIcon && customIconFileName == nil {
                Image(systemName: "plus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.accentColor.contrastingForegroundColor)
                    .frame(width: 15, height: 15)
                    .background(Color.accentColor, in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Color(nsColorOrUIColor: .secondarySystemGroupedBackground), lineWidth: 1.5)
                    )
                    .offset(x: 4, y: 4)
                    .transition(.scale.combined(with: .opacity))
            }
        }

        if let onIconTap {
            Button {
                onIconTap()
            } label: {
                badge
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(customIconFileName != nil ? "Change Brand Icon" : "Choose Custom Icon")
            .accessibilityHint("Opens Custom Icons to select or import an icon")
            #if os(macOS)
            .help("Choose Custom Icon")
            #endif
        } else {
            badge
        }
    }

    var body: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            previewIconView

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
