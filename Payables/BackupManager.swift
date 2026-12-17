//
//  BackupManager.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData
import UniformTypeIdentifiers
import SwiftUI

// MARK: - Codable Data Transfer Objects

public nonisolated struct CategoryDTO: Codable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let iconName: String
    public let hexColor: String
    public let isDefault: Bool
}

public nonisolated struct PaymentMethodDTO: Codable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let lastFourDigits: String?
    public let iconName: String
    public let hexColor: String
    public let isDefault: Bool
}

public nonisolated struct PayableDTO: Codable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let planDetails: String?
    public let amount: Decimal
    public let currencyCode: String
    public let billingCycleRaw: String
    public let startDate: Date
    public let nextDueDate: Date
    public let endDate: Date?
    public let isRecurring: Bool
    public let isPaused: Bool
    public let isFinished: Bool
    public let notes: String
    public let websiteURLString: String
    public let iconName: String
    public let customIconFileName: String?
    public let brandColorsCSV: String?
    public let hexColor: String
    public let categoryId: UUID?
    public let paymentMethodId: UUID?
}

public nonisolated struct BackupPayload: Codable, Sendable {
    public let version: Int
    public let appName: String
    public let exportedAt: Date
    public let categories: [CategoryDTO]
    public let paymentMethods: [PaymentMethodDTO]
    public let payables: [PayableDTO]
}

// MARK: - Backup Document for SwiftUI fileExporter / fileImporter

public struct PayablesBackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }

    public var payload: BackupPayload?

    public init(payload: BackupPayload) {
        self.payload = payload
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.payload = try decoder.decode(BackupPayload.self, from: data)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        return FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Backup Engine

@MainActor
public struct BackupManager {
    /// Serializes database models into a BackupPayload.
    public static func createBackup(modelContext: ModelContext) throws -> BackupPayload {
        let categoryDescriptor = FetchDescriptor<Category>()
        let categories = try modelContext.fetch(categoryDescriptor)

        let methodDescriptor = FetchDescriptor<PaymentMethod>()
        let methods = try modelContext.fetch(methodDescriptor)

        let payableDescriptor = FetchDescriptor<Payable>()
        let payables = try modelContext.fetch(payableDescriptor)

        let categoryDTOs = categories.map {
            CategoryDTO(id: $0.id, name: $0.name, iconName: $0.iconName, hexColor: $0.hexColor, isDefault: $0.isDefault)
        }

        let methodDTOs = methods.map {
            PaymentMethodDTO(id: $0.id, name: $0.name, lastFourDigits: $0.lastFourDigits, iconName: $0.iconName, hexColor: $0.hexColor, isDefault: $0.isDefault)
        }

        let payableDTOs = payables.map {
            PayableDTO(
                id: $0.id,
                title: $0.title,
                planDetails: $0.planDetails,
                amount: $0.amount,
                currencyCode: $0.currencyCode,
                billingCycleRaw: $0.billingCycleRaw,
                startDate: $0.startDate,
                nextDueDate: $0.nextDueDate,
                endDate: $0.endDate,
                isRecurring: $0.isRecurring,
                isPaused: $0.isPaused,
                isFinished: $0.isFinished,
                notes: $0.notes,
                websiteURLString: $0.websiteURLString,
                iconName: $0.iconName,
                customIconFileName: $0.customIconFileName,
                brandColorsCSV: $0.brandColorsCSV,
                hexColor: $0.hexColor,
                categoryId: $0.category?.id,
                paymentMethodId: $0.paymentMethod?.id
            )
        }

        return BackupPayload(
            version: 1,
            appName: "Payables Apple",
            exportedAt: Date(),
            categories: categoryDTOs,
            paymentMethods: methodDTOs,
            payables: payableDTOs
        )
    }

    /// Restores database models from a BackupPayload.
    public static func restoreBackup(_ payload: BackupPayload, modelContext: ModelContext) throws {
        // Build map of existing categories to prevent duplicates
        var categoryMap: [UUID: Category] = [:]
        let existingCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        for cat in existingCategories {
            categoryMap[cat.id] = cat
        }

        for catDTO in payload.categories {
            if let existing = categoryMap[catDTO.id] {
                existing.name = catDTO.name
                existing.iconName = catDTO.iconName
                existing.hexColor = catDTO.hexColor
            } else {
                let newCat = Category(
                    id: catDTO.id,
                    name: catDTO.name,
                    iconName: catDTO.iconName,
                    hexColor: catDTO.hexColor,
                    isDefault: catDTO.isDefault
                )
                modelContext.insert(newCat)
                categoryMap[catDTO.id] = newCat
            }
        }

        // Build map of existing payment methods
        var methodMap: [UUID: PaymentMethod] = [:]
        let existingMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
        for meth in existingMethods {
            methodMap[meth.id] = meth
        }

        for methDTO in payload.paymentMethods {
            if let existing = methodMap[methDTO.id] {
                existing.name = methDTO.name
                existing.lastFourDigits = methDTO.lastFourDigits
                existing.iconName = methDTO.iconName
                existing.hexColor = methDTO.hexColor
            } else {
                let newMeth = PaymentMethod(
                    id: methDTO.id,
                    name: methDTO.name,
                    lastFourDigits: methDTO.lastFourDigits,
                    iconName: methDTO.iconName,
                    hexColor: methDTO.hexColor,
                    isDefault: methDTO.isDefault
                )
                modelContext.insert(newMeth)
                methodMap[methDTO.id] = newMeth
            }
        }

        // Insert or update payables
        var payableMap: [UUID: Payable] = [:]
        let existingPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        for pay in existingPayables {
            payableMap[pay.id] = pay
        }

        for payDTO in payload.payables {
            let cat = payDTO.categoryId.flatMap { categoryMap[$0] }
            let meth = payDTO.paymentMethodId.flatMap { methodMap[$0] }

            if let existing = payableMap[payDTO.id] {
                existing.title = payDTO.title
                existing.planDetails = payDTO.planDetails ?? ""
                existing.amount = payDTO.amount
                existing.currencyCode = payDTO.currencyCode
                existing.billingCycleRaw = payDTO.billingCycleRaw
                existing.startDate = payDTO.startDate
                existing.nextDueDate = payDTO.nextDueDate
                existing.endDate = payDTO.endDate
                existing.isRecurring = payDTO.isRecurring
                existing.isPaused = payDTO.isPaused
                existing.isFinished = payDTO.isFinished
                existing.notes = payDTO.notes
                existing.websiteURLString = payDTO.websiteURLString
                existing.iconName = payDTO.iconName
                existing.customIconFileName = payDTO.customIconFileName
                existing.brandColorsCSV = payDTO.brandColorsCSV
                existing.hexColor = payDTO.hexColor
                existing.category = cat
                existing.paymentMethod = meth
                existing.updatedAt = Date()
            } else {
                let newPayable = Payable(
                    id: payDTO.id,
                    title: payDTO.title,
                    planDetails: payDTO.planDetails ?? "",
                    amount: payDTO.amount,
                    currencyCode: payDTO.currencyCode,
                    billingCycle: BillingCycle(rawValue: payDTO.billingCycleRaw) ?? .monthly,
                    startDate: payDTO.startDate,
                    endDate: payDTO.endDate,
                    isRecurring: payDTO.isRecurring,
                    isPaused: payDTO.isPaused,
                    isFinished: payDTO.isFinished,
                    notes: payDTO.notes,
                    websiteURLString: payDTO.websiteURLString,
                    iconName: payDTO.iconName,
                    customIconFileName: payDTO.customIconFileName,
                    brandColorsCSV: payDTO.brandColorsCSV,
                    hexColor: payDTO.hexColor,
                    category: cat,
                    paymentMethod: meth,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                newPayable.nextDueDate = payDTO.nextDueDate
                modelContext.insert(newPayable)
                payableMap[payDTO.id] = newPayable
            }
        }

        try modelContext.save()
    }
}
