//
//  PaymentMethod.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class PaymentMethod {
    var id: UUID = UUID()
    var name: String = ""
    var lastFourDigits: String? = nil
    var iconName: String = "creditcard.fill"
    var hexColor: String = "#5856D6"
    var isDefault: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Payable.paymentMethod)
    var payables: [Payable]? = []

    init(
        id: UUID = UUID(),
        name: String,
        lastFourDigits: String? = nil,
        iconName: String = "creditcard.fill",
        hexColor: String = "#5856D6",
        isDefault: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.lastFourDigits = lastFourDigits
        self.iconName = iconName
        self.hexColor = hexColor
        self.isDefault = isDefault
        self.createdAt = createdAt
    }

    var color: Color {
        Color(hex: hexColor)
    }

    var displayTitle: String {
        if let digits = lastFourDigits, !digits.isEmpty {
            return "\(name) (••\(digits))"
        }
        return name
    }
}
