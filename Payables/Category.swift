//
//  Category.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class Category {
    var id: UUID = UUID()
    var name: String = ""
    var iconName: String = "folder.fill"
    var hexColor: String = "#007AFF"
    var isDefault: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Payable.category)
    var payables: [Payable]? = []

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "folder.fill",
        hexColor: String = "#007AFF",
        isDefault: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.hexColor = hexColor
        self.isDefault = isDefault
        self.createdAt = createdAt
    }

    var color: Color {
        Color(hex: hexColor)
    }

    var activePayablesCount: Int {
        payables?.filter { !$0.isPaused && !$0.isFinished }.count ?? 0
    }
}
