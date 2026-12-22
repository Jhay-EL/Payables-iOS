//
//  PaymentMethodIcon.swift
//  Payables
//

import SwiftUI

struct PaymentMethodIconOption: Identifiable, Hashable {
    let id: String
    let label: String

    var isCustomAsset: Bool {
        PaymentMethodIconCatalog.isCustomAsset(id)
    }
}

enum PaymentMethodIconCatalog {
    static let customAssetPrefix = "pm_"

    static func isCustomAsset(_ iconName: String) -> Bool {
        iconName.hasPrefix(customAssetPrefix)
    }

    static let generalIcons: [PaymentMethodIconOption] = [
        PaymentMethodIconOption(id: "creditcard.fill", label: "Card"),
        PaymentMethodIconOption(id: "building.columns.fill", label: "Bank"),
        PaymentMethodIconOption(id: "banknote.fill", label: "Cash"),
        PaymentMethodIconOption(id: "dollarsign.circle.fill", label: "Account"),
        PaymentMethodIconOption(id: "wallet.pass.fill", label: "Wallet"),
        PaymentMethodIconOption(id: "bitcoinsign.circle.fill", label: "Crypto")
    ]

    static let brandIcons: [PaymentMethodIconOption] = [
        PaymentMethodIconOption(id: "pm_visa", label: "Visa"),
        PaymentMethodIconOption(id: "pm_mastercard", label: "Mastercard"),
        PaymentMethodIconOption(id: "pm_amex", label: "Amex"),
        PaymentMethodIconOption(id: "pm_paypal", label: "PayPal"),
        PaymentMethodIconOption(id: "apple.logo", label: "Apple Pay"),
        PaymentMethodIconOption(id: "pm_gpay", label: "Google Pay"),
        PaymentMethodIconOption(id: "pm_discover", label: "Discover"),
        PaymentMethodIconOption(id: "pm_venmo", label: "Venmo"),
        PaymentMethodIconOption(id: "pm_cashapp", label: "Cash App"),
        PaymentMethodIconOption(id: "pm_zelle", label: "Zelle"),
        PaymentMethodIconOption(id: "pm_klarna", label: "Klarna"),
        PaymentMethodIconOption(id: "pm_stripe", label: "Stripe"),
        PaymentMethodIconOption(id: "pm_wise", label: "Wise")
    ]

    static let allIcons: [PaymentMethodIconOption] = brandIcons + generalIcons
}

/// Renders either an SF Symbol or a monochrome template asset icon (such as `pm_visa`)
/// with consistent optical sizing and foreground tinting.
struct NativeSymbolImage: View {
    let name: String
    let size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        if PaymentMethodIconCatalog.isCustomAsset(name) {
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size * 1.25, height: size * 1.25)
        } else {
            Image(systemName: name)
                .font(.system(size: size, weight: weight))
        }
    }
}

/// Renders a SwiftUI `Label` supporting both SF Symbols and custom monochrome template assets.
struct PaymentMethodLabel: View {
    let title: String
    let iconName: String

    var body: some View {
        if PaymentMethodIconCatalog.isCustomAsset(iconName) {
            Label(title, image: iconName)
        } else {
            Label(title, systemImage: iconName)
        }
    }
}
