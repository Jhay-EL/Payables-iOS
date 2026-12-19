//
//  DataSeedHelper.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData

@MainActor
struct DataSeedHelper {
    static func seedDefaultCategoriesIfNeeded(modelContext: ModelContext) {
        // Self-heal any duplicate categories or payment methods from earlier restores
        BackupManager.deduplicateCategories(in: modelContext)
        BackupManager.deduplicatePaymentMethods(in: modelContext)

        var descriptor = FetchDescriptor<Category>()
        descriptor.fetchLimit = 1

        let existingCategoriesCount = (try? modelContext.fetchCount(descriptor)) ?? 0
        guard existingCategoriesCount == 0 else { return }

        let defaults: [(name: String, icon: String, color: String)] = [
            ("Subscriptions", "sparkles", "#007AFF"),
            ("Entertainment", "film.fill", "#FF2D55"),
            ("Utilities", "bolt.fill", "#FF9500"),
            ("Housing", "house.fill", "#5856D6"),
            ("Cloud & Tech", "cloud.fill", "#5AC8FA"),
            ("Health & Fitness", "heart.fill", "#FF3B30"),
            ("Transportation", "car.fill", "#34C759"),
            ("Food & Dining", "fork.knife", "#FF9500"),
            ("Education", "graduationcap.fill", "#AF52DE")
        ]

        for item in defaults {
            let category = Category(
                name: item.name,
                iconName: item.icon,
                hexColor: item.color,
                isDefault: true
            )
            modelContext.insert(category)
        }

        // Seed default payment methods if empty
        var methodDescriptor = FetchDescriptor<PaymentMethod>()
        methodDescriptor.fetchLimit = 1
        let existingMethodsCount = (try? modelContext.fetchCount(methodDescriptor)) ?? 0
        if existingMethodsCount == 0 {
            let methods: [(name: String, digits: String?, icon: String, color: String)] = [
                ("Apple Pay", nil, "apple.logo", "#1C1C1E"),
                ("Credit Card", "4242", "creditcard.fill", "#007AFF"),
                ("Bank Account", "9876", "building.columns.fill", "#34C759")
            ]
            for method in methods {
                let pm = PaymentMethod(
                    name: method.name,
                    lastFourDigits: method.digits,
                    iconName: method.icon,
                    hexColor: method.color,
                    isDefault: true
                )
                modelContext.insert(pm)
            }
        }

        try? modelContext.save()
    }

    /// Seeds realistic sample payables for SwiftUI previews or testing.
    static func seedSamplePayables(modelContext: ModelContext) {
        seedDefaultCategoriesIfNeeded(modelContext: modelContext)

        let categories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        let methods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []

        let subCat = categories.first { $0.name == "Subscriptions" }
        let entCat = categories.first { $0.name == "Entertainment" }
        let utilCat = categories.first { $0.name == "Utilities" }
        let cloudCat = categories.first { $0.name == "Cloud & Tech" }

        let creditCard = methods.first { $0.name == "Credit Card" }
        let applePay = methods.first { $0.name == "Apple Pay" }

        let sampleItems: [Payable] = [
            Payable(
                title: "Netflix Premium",
                amount: 19.99,
                currencyCode: "USD",
                billingCycle: .monthly,
                startDate: Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date(),
                notes: "Family 4K UHD tier",
                websiteURLString: "https://netflix.com",
                iconName: "film.fill",
                hexColor: "#E50914",
                category: entCat,
                paymentMethod: creditCard
            ),
            Payable(
                title: "iCloud+ 2TB",
                amount: 9.99,
                currencyCode: "USD",
                billingCycle: .monthly,
                startDate: Calendar.current.date(byAdding: .day, value: 12, to: Date()) ?? Date(),
                notes: "Includes Apple Family Sharing",
                websiteURLString: "https://apple.com",
                iconName: "cloud.fill",
                hexColor: "#007AFF",
                category: cloudCat,
                paymentMethod: applePay
            ),
            Payable(
                title: "Spotify Duo",
                amount: 14.99,
                currencyCode: "USD",
                billingCycle: .monthly,
                startDate: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(),
                websiteURLString: "https://spotify.com",
                iconName: "music.note",
                hexColor: "#1DB954",
                category: subCat,
                paymentMethod: creditCard
            ),
            Payable(
                title: "Home Internet (Fiber)",
                amount: 70.00,
                currencyCode: "USD",
                billingCycle: .monthly,
                startDate: Calendar.current.date(byAdding: .day, value: 18, to: Date()) ?? Date(),
                iconName: "wifi",
                hexColor: "#FF9500",
                category: utilCat,
                paymentMethod: creditCard
            )
        ]

        for item in sampleItems {
            modelContext.insert(item)
        }

        try? modelContext.save()
    }
}
