//
//  BackupManager.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import CryptoKit
import SwiftData
import UniformTypeIdentifiers
import SwiftUI

// MARK: - Restore Result & Errors

public nonisolated enum BackupSourceFormat: String, Sendable {
    case ios = "iOS"
    case android = "Android"
}

public nonisolated struct BackupRestoreResult: Sendable {
    public let sourceFormat: BackupSourceFormat
    public let payablesCount: Int
    public let categoriesCount: Int
    public let paymentMethodsCount: Int
    public let restoredIconsCount: Int
}

public nonisolated enum BackupImportError: LocalizedError, Sendable {
    case unsupportedFormat
    case emptyBackup

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "This file is not a valid iOS or Android Payables JSON backup."
        case .emptyBackup:
            return "The selected backup file does not contain any data to restore."
        }
    }
}

// MARK: - Android Backup DTOs

private nonisolated struct AndroidPriceHistoryDTO: Decodable, Sendable {
    let effectiveDateMillis: Int64?
    let amount: String?
    let currency: String?
}

private nonisolated struct AndroidPayableDTO: Decodable, Sendable {
    let id: String
    let title: String?
    let amount: String?
    let description: String?
    let isRecurring: Bool?
    let billingDateMillis: Int64?
    let endDateMillis: Int64?
    let billingCycle: String?
    let currency: String?
    let category: String?
    let paymentMethod: String?
    let website: String?
    let notes: String?
    let iconName: String?
    let customIconUri: String?
    let colorValue: Int64?
    let iconColorValue: Int64?
    let isPaused: Bool?
    let pausedAtMillis: Int64?
    let isFinished: Bool?
    let finishedAtMillis: Int64?
    let createdAt: Int64?
    let updatedAt: Int64?
    let brandColors: String?
    let priceHistory: [AndroidPriceHistoryDTO]?
    let paidThroughMillis: Int64?
}

private nonisolated struct AndroidCategoryDTO: Decodable, Sendable {
    let id: String
    let name: String
    let colorValue: Int64?
    let iconName: String?
    let isDefault: Bool?
}

private nonisolated struct AndroidCustomPaymentMethodDTO: Decodable, Sendable {
    let id: String
    let name: String
    let lastFourDigits: String?
    let iconName: String?
    let customIconUri: String?
    let colorValue: Int64?
}

private nonisolated struct AndroidBackupPayload: Decodable, Sendable {
    let payables: [AndroidPayableDTO]?
    let categories: [AndroidCategoryDTO]?
    let customPaymentMethods: [AndroidCustomPaymentMethodDTO]?
    let iconFiles: [String: String]?
    let importedIconsList: [String]?
}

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

    /// Merges any duplicate categories sharing the same case-insensitive name, preserving all payable links.
    /// Uses `persistentModelID` so even identical-UUID records created concurrently on separate CloudKit
    /// devices converge cleanly onto a single canonical keeper.
    @discardableResult
    public static func deduplicateCategories(in modelContext: ModelContext) -> Int {
        let allCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        guard allCategories.count > 1 else { return 0 }

        let allPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        var payableCountByModelID: [PersistentIdentifier: Int] = [:]
        for payable in allPayables {
            if let catModelID = payable.category?.persistentModelID {
                payableCountByModelID[catModelID, default: 0] += 1
            }
        }

        let grouped = Dictionary(grouping: allCategories) {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        var removedCount = 0
        for (key, group) in grouped where !key.isEmpty && group.count > 1 {
            // Deterministic keeper order so multiple CloudKit devices converge on the exact same record:
            // 1. Most payables attached
            // 2. Canonical default UUID (if seeded via DataSeedHelper)
            // 3. Non-default (user-customized) over default
            // 4. Earliest createdAt
            // 5. Lowest UUID string
            let sorted = group.sorted { lhs, rhs in
                let lhsCount = payableCountByModelID[lhs.persistentModelID, default: 0]
                let rhsCount = payableCountByModelID[rhs.persistentModelID, default: 0]
                if lhsCount != rhsCount { return lhsCount > rhsCount }

                let lhsCanonical = DataSeedHelper.defaultCategoryIDs.contains(lhs.id)
                let rhsCanonical = DataSeedHelper.defaultCategoryIDs.contains(rhs.id)
                if lhsCanonical != rhsCanonical { return lhsCanonical }

                if lhs.isDefault != rhs.isDefault { return !lhs.isDefault }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }

            guard let keeper = sorted.first else { continue }
            let duplicates = sorted.dropFirst()
            let duplicateModelIDs = Set(duplicates.map(\.persistentModelID))

            for payable in allPayables where payable.category.map({ duplicateModelIDs.contains($0.persistentModelID) }) == true {
                payable.category = keeper
            }

            for dup in duplicates {
                modelContext.delete(dup)
                removedCount += 1
            }
        }

        if removedCount > 0 {
            try? modelContext.save()
        }
        return removedCount
    }

    /// Merges any duplicate payment methods sharing the same case-insensitive name, preserving all payable links.
    /// Uses `persistentModelID` so even identical-UUID records created concurrently on separate CloudKit
    /// devices converge cleanly onto a single canonical keeper.
    @discardableResult
    public static func deduplicatePaymentMethods(in modelContext: ModelContext) -> Int {
        let allMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
        guard allMethods.count > 1 else { return 0 }

        let allPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        var payableCountByModelID: [PersistentIdentifier: Int] = [:]
        for payable in allPayables {
            if let methodModelID = payable.paymentMethod?.persistentModelID {
                payableCountByModelID[methodModelID, default: 0] += 1
            }
        }

        let grouped = Dictionary(grouping: allMethods) {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        var removedCount = 0
        for (key, group) in grouped where !key.isEmpty && group.count > 1 {
            let sorted = group.sorted { lhs, rhs in
                let lhsCount = payableCountByModelID[lhs.persistentModelID, default: 0]
                let rhsCount = payableCountByModelID[rhs.persistentModelID, default: 0]
                if lhsCount != rhsCount { return lhsCount > rhsCount }

                let lhsCanonical = DataSeedHelper.defaultPaymentMethodIDs.contains(lhs.id)
                let rhsCanonical = DataSeedHelper.defaultPaymentMethodIDs.contains(rhs.id)
                if lhsCanonical != rhsCanonical { return lhsCanonical }

                if lhs.isDefault != rhs.isDefault { return !lhs.isDefault }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }

            guard let keeper = sorted.first else { continue }
            let duplicates = sorted.dropFirst()
            let duplicateModelIDs = Set(duplicates.map(\.persistentModelID))

            for payable in allPayables where payable.paymentMethod.map({ duplicateModelIDs.contains($0.persistentModelID) }) == true {
                payable.paymentMethod = keeper
            }

            for dup in duplicates {
                modelContext.delete(dup)
                removedCount += 1
            }
        }

        if removedCount > 0 {
            try? modelContext.save()
        }
        return removedCount
    }

    /// Restores database models from a BackupPayload.
    public static func restoreBackup(_ payload: BackupPayload, modelContext: ModelContext) throws {
        // Clean up any pre-existing duplicate categories or payment methods first
        deduplicateCategories(in: modelContext)
        deduplicatePaymentMethods(in: modelContext)

        // Build maps of existing categories by both ID and case-insensitive name to prevent duplicates
        var categoryMap: [UUID: Category] = [:]
        var categoryByLowerName: [String: Category] = [:]
        let existingCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        for cat in existingCategories {
            categoryMap[cat.id] = cat
            let key = cat.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                categoryByLowerName[key] = cat
            }
        }

        for catDTO in payload.categories {
            let trimmedName = catDTO.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { continue }
            let lowerName = trimmedName.lowercased()

            if let existing = categoryMap[catDTO.id] ?? categoryByLowerName[lowerName] {
                existing.name = trimmedName
                existing.iconName = catDTO.iconName
                existing.hexColor = catDTO.hexColor
                categoryMap[catDTO.id] = existing
                categoryByLowerName[lowerName] = existing
            } else {
                let newCat = Category(
                    id: catDTO.id,
                    name: trimmedName,
                    iconName: catDTO.iconName,
                    hexColor: catDTO.hexColor,
                    isDefault: catDTO.isDefault
                )
                modelContext.insert(newCat)
                categoryMap[catDTO.id] = newCat
                categoryByLowerName[lowerName] = newCat
            }
        }

        // Build maps of existing payment methods by both ID and case-insensitive name
        var methodMap: [UUID: PaymentMethod] = [:]
        var methodByLowerName: [String: PaymentMethod] = [:]
        let existingMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
        for meth in existingMethods {
            methodMap[meth.id] = meth
            let key = meth.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                methodByLowerName[key] = meth
            }
        }

        for methDTO in payload.paymentMethods {
            let trimmedName = methDTO.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { continue }
            let lowerName = trimmedName.lowercased()

            if let existing = methodMap[methDTO.id] ?? methodByLowerName[lowerName] {
                existing.name = trimmedName
                existing.lastFourDigits = methDTO.lastFourDigits
                existing.iconName = methDTO.iconName
                existing.hexColor = methDTO.hexColor
                methodMap[methDTO.id] = existing
                methodByLowerName[lowerName] = existing
            } else {
                let newMeth = PaymentMethod(
                    id: methDTO.id,
                    name: trimmedName,
                    lastFourDigits: methDTO.lastFourDigits,
                    iconName: methDTO.iconName,
                    hexColor: methDTO.hexColor,
                    isDefault: methDTO.isDefault
                )
                modelContext.insert(newMeth)
                methodMap[methDTO.id] = newMeth
                methodByLowerName[lowerName] = newMeth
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
                existing.customIconData = CustomIconsStore.shared.loadPNGData(fileName: payDTO.customIconFileName)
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

    // MARK: - Unified iOS & Android JSON Restore

    /// Detects whether JSON data is a native iOS backup or an Android Payables backup and restores it.
    @discardableResult
    public static func restoreFromJSONData(_ data: Data, modelContext: ModelContext) throws -> BackupRestoreResult {
        guard let rootObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BackupImportError.unsupportedFormat
        }

        // Native iOS backup check
        if rootObject["version"] != nil && rootObject["appName"] != nil && rootObject["payables"] != nil {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let payload = try decoder.decode(BackupPayload.self, from: data)
            try restoreBackup(payload, modelContext: modelContext)
            return BackupRestoreResult(
                sourceFormat: .ios,
                payablesCount: payload.payables.count,
                categoriesCount: payload.categories.count,
                paymentMethodsCount: payload.paymentMethods.count,
                restoredIconsCount: 0
            )
        }

        // Android backup check
        let androidKeys: Set<String> = ["payables", "categories", "customPaymentMethods", "iconFiles", "importedIconsList"]
        guard !Set(rootObject.keys).isDisjoint(with: androidKeys) else {
            throw BackupImportError.unsupportedFormat
        }

        let payload = try JSONDecoder().decode(AndroidBackupPayload.self, from: data)
        return try restoreAndroidBackup(payload, modelContext: modelContext)
    }

    private static func restoreAndroidBackup(_ payload: AndroidBackupPayload, modelContext: ModelContext) throws -> BackupRestoreResult {
        let androidPayables = payload.payables ?? []
        let androidCategories = payload.categories ?? []
        let androidPaymentMethods = payload.customPaymentMethods ?? []
        let androidIconFiles = payload.iconFiles ?? [:]

        if androidPayables.isEmpty && androidCategories.isEmpty && androidPaymentMethods.isEmpty && androidIconFiles.isEmpty {
            throw BackupImportError.emptyBackup
        }

        // 1. Restore icon files from Base64 map first so payables can link customIconFileName
        var iconMetadataByFileName: [String: (brandName: String, brandColors: [String])] = [:]
        for dto in androidPayables {
            guard let fileName = extractFileName(fromURI: dto.customIconUri) else { continue }
            let brandName = (dto.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let colors = (dto.brandColors ?? "")
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if iconMetadataByFileName[fileName] == nil {
                iconMetadataByFileName[fileName] = (brandName, colors)
            }
        }

        var restoredFileMap: [String: String] = [:]
        var restoredIconsCount = 0
        for (rawFileName, base64String) in androidIconFiles {
            guard let imageData = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters),
                  !imageData.isEmpty else {
                continue
            }
            let meta = iconMetadataByFileName[rawFileName]
            let fallbackName = inferBrandName(fromFileName: rawFileName)
            let resolvedBrandName = (meta?.brandName.isEmpty == false) ? (meta?.brandName ?? fallbackName) : fallbackName
            if let savedName = CustomIconsStore.shared.saveRestoredImageData(
                imageData,
                preferredFileName: rawFileName,
                brandName: resolvedBrandName,
                brandColorHexes: meta?.brandColors ?? []
            ) {
                restoredFileMap[rawFileName] = savedName
                restoredIconsCount += 1
            }
        }

        // 2. Clean up any pre-existing duplicates & index existing Categories & PaymentMethods
        deduplicateCategories(in: modelContext)
        deduplicatePaymentMethods(in: modelContext)

        var categoryByID: [UUID: Category] = [:]
        var categoryByLowerName: [String: Category] = [:]
        let existingCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        for cat in existingCategories {
            categoryByID[cat.id] = cat
            categoryByLowerName[cat.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = cat
        }

        var touchedCategoryIDs: Set<UUID> = []

        for catDTO in androidCategories {
            let trimmedName = catDTO.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, trimmedName.lowercased() != "not set" else { continue }
            let catUUID = deterministicUUID(from: catDTO.id)
            let icon = sfSymbol(forAndroidIconName: catDTO.iconName)
            let hex = catDTO.colorValue.map { hexColor(fromAndroidColorValue: $0) }
                ?? defaultCategoryAppearance(for: trimmedName).hex

            if let existing = categoryByID[catUUID] ?? categoryByLowerName[trimmedName.lowercased()] {
                existing.name = trimmedName
                existing.iconName = icon
                existing.hexColor = hex
                touchedCategoryIDs.insert(existing.id)
            } else {
                let newCat = Category(
                    id: catUUID,
                    name: trimmedName,
                    iconName: icon,
                    hexColor: hex,
                    isDefault: catDTO.isDefault ?? false
                )
                modelContext.insert(newCat)
                categoryByID[newCat.id] = newCat
                categoryByLowerName[trimmedName.lowercased()] = newCat
                touchedCategoryIDs.insert(newCat.id)
            }
        }

        var methodByID: [UUID: PaymentMethod] = [:]
        var methodByLowerName: [String: PaymentMethod] = [:]
        let existingMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
        for meth in existingMethods {
            methodByID[meth.id] = meth
            methodByLowerName[meth.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = meth
        }

        var touchedMethodIDs: Set<UUID> = []

        for methDTO in androidPaymentMethods {
            let trimmedName = methDTO.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, trimmedName.lowercased() != "not set" else { continue }
            let methUUID = deterministicUUID(from: methDTO.id)
            let icon = sfSymbol(forAndroidIconName: methDTO.iconName)
            let hex = methDTO.colorValue.map { hexColor(fromAndroidColorValue: $0) }
                ?? defaultPaymentMethodAppearance(for: trimmedName).hex
            let digits = methDTO.lastFourDigits?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanDigits = (digits?.isEmpty == false) ? digits : nil

            if let existing = methodByID[methUUID] ?? methodByLowerName[trimmedName.lowercased()] {
                existing.name = trimmedName
                if let cleanDigits { existing.lastFourDigits = cleanDigits }
                existing.iconName = icon
                existing.hexColor = hex
                touchedMethodIDs.insert(existing.id)
            } else {
                let newMethod = PaymentMethod(
                    id: methUUID,
                    name: trimmedName,
                    lastFourDigits: cleanDigits,
                    iconName: icon,
                    hexColor: hex,
                    isDefault: false
                )
                modelContext.insert(newMethod)
                methodByID[newMethod.id] = newMethod
                methodByLowerName[trimmedName.lowercased()] = newMethod
                touchedMethodIDs.insert(newMethod.id)
            }
        }

        // 3. Index existing Payables & upsert Android Payables
        var payableByID: [UUID: Payable] = [:]
        let existingPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        for pay in existingPayables {
            payableByID[pay.id] = pay
        }

        let calendar = Calendar.current
        for payDTO in androidPayables {
            let payUUID = deterministicUUID(from: payDTO.id)
            let resolvedTitle = (payDTO.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = resolvedTitle.isEmpty ? "Untitled Payable" : resolvedTitle
            let resolvedAmount = parseDecimal(payDTO.amount)
            let resolvedPlan = (payDTO.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCurrency = (payDTO.currency ?? "EUR").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let finalCurrency = resolvedCurrency.isEmpty ? "EUR" : resolvedCurrency
            let isRecurring = payDTO.isRecurring ?? true
            let cycle = billingCycle(fromAndroidString: payDTO.billingCycle)
            let startDate = payDTO.billingDateMillis.map { dateFromAndroidDayMillis($0) } ?? Date()
            let endDate = isRecurring ? payDTO.endDateMillis.map { dateFromAndroidDayMillis($0) } : nil

            var computedNextDue = isRecurring ? cycle.calculateNextDueDate(from: startDate, calendar: calendar) : startDate
            if isRecurring, let paidThroughMillis = payDTO.paidThroughMillis {
                let paidThroughDate = dateFromAndroidDayMillis(paidThroughMillis)
                let paidStartOfDay = calendar.startOfDay(for: paidThroughDate)
                var guardCounter = 0
                while calendar.startOfDay(for: computedNextDue) <= paidStartOfDay && guardCounter < 500 {
                    computedNextDue = cycle.advance(date: computedNextDue, calendar: calendar)
                    guardCounter += 1
                }
            }

            // Resolve Category by name
            let categoryName = (payDTO.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedCategory: Category? = nil
            if !categoryName.isEmpty && categoryName.lowercased() != "not set" {
                let key = categoryName.lowercased()
                if let existingCat = categoryByLowerName[key] {
                    resolvedCategory = existingCat
                } else {
                    let appearance = defaultCategoryAppearance(for: categoryName)
                    let newCat = Category(
                        name: categoryName,
                        iconName: appearance.icon,
                        hexColor: appearance.hex,
                        isDefault: false
                    )
                    modelContext.insert(newCat)
                    categoryByID[newCat.id] = newCat
                    categoryByLowerName[key] = newCat
                    resolvedCategory = newCat
                }
                if let catID = resolvedCategory?.id {
                    touchedCategoryIDs.insert(catID)
                }
            }

            // Resolve PaymentMethod by name
            let methodName = (payDTO.paymentMethod ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedMethod: PaymentMethod? = nil
            if !methodName.isEmpty && methodName.lowercased() != "not set" {
                let key = methodName.lowercased()
                if let existingMethod = methodByLowerName[key] {
                    resolvedMethod = existingMethod
                } else {
                    let appearance = defaultPaymentMethodAppearance(for: methodName)
                    let newMethod = PaymentMethod(
                        name: methodName,
                        lastFourDigits: nil,
                        iconName: appearance.icon,
                        hexColor: appearance.hex,
                        isDefault: false
                    )
                    modelContext.insert(newMethod)
                    methodByID[newMethod.id] = newMethod
                    methodByLowerName[key] = newMethod
                    resolvedMethod = newMethod
                }
                if let methID = resolvedMethod?.id {
                    touchedMethodIDs.insert(methID)
                }
            }

            // Resolve custom icon & brand colors
            let originalIconFile = extractFileName(fromURI: payDTO.customIconUri)
            let resolvedCustomIconFile = originalIconFile.flatMap { restoredFileMap[$0] ?? $0 }
            let cleanBrandColors = payDTO.brandColors?.trimmingCharacters(in: .whitespacesAndNewlines)
            let brandColorsCSV = (cleanBrandColors?.isEmpty == false) ? cleanBrandColors : nil
            let resolvedHex = payDTO.colorValue.map { hexColor(fromAndroidColorValue: $0) } ?? "#007AFF"
            let resolvedSymbol = sfSymbol(forAndroidIconName: payDTO.iconName)
            let resolvedWebsite = normalizeWebsite(payDTO.website)
            let resolvedNotes = (payDTO.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let createdAt = payDTO.createdAt.map { Date(timeIntervalSince1970: Double($0) / 1000.0) } ?? Date()
            let updatedAt = payDTO.updatedAt.map { Date(timeIntervalSince1970: Double($0) / 1000.0) } ?? Date()
            let pausedAt = payDTO.pausedAtMillis.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }
            let finishedAt = payDTO.finishedAtMillis.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }

            let mappedHistory: [PayablePriceHistoryEntry] = (payDTO.priceHistory ?? []).compactMap { entry in
                guard let millis = entry.effectiveDateMillis else { return nil }
                let entryAmount = parseDecimal(entry.amount)
                let entryCurrency = (entry.currency ?? finalCurrency).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                return PayablePriceHistoryEntry(
                    effectiveDate: dateFromAndroidDayMillis(millis),
                    amount: entryAmount,
                    currencyCode: entryCurrency.isEmpty ? finalCurrency : entryCurrency
                )
            }
            let encodedHistoryData = mappedHistory.isEmpty ? nil : (try? JSONEncoder().encode(mappedHistory.sorted { $0.effectiveDate < $1.effectiveDate }))

            if let existing = payableByID[payUUID] {
                existing.title = finalTitle
                existing.planDetails = resolvedPlan
                existing.amount = resolvedAmount
                existing.currencyCode = finalCurrency
                existing.billingCycle = cycle
                existing.startDate = startDate
                existing.nextDueDate = computedNextDue
                existing.endDate = endDate
                existing.isRecurring = isRecurring
                existing.isPaused = payDTO.isPaused ?? false
                existing.pausedAt = pausedAt
                existing.isFinished = payDTO.isFinished ?? false
                existing.finishedAt = finishedAt
                existing.notes = resolvedNotes
                existing.websiteURLString = resolvedWebsite
                existing.iconName = resolvedSymbol
                existing.customIconFileName = resolvedCustomIconFile
                existing.customIconData = CustomIconsStore.shared.loadPNGData(fileName: resolvedCustomIconFile)
                existing.brandColorsCSV = brandColorsCSV
                existing.hexColor = resolvedHex
                existing.priceHistoryData = encodedHistoryData
                existing.category = resolvedCategory
                existing.paymentMethod = resolvedMethod
                existing.updatedAt = updatedAt
            } else {
                let newPayable = Payable(
                    id: payUUID,
                    title: finalTitle,
                    planDetails: resolvedPlan,
                    amount: resolvedAmount,
                    currencyCode: finalCurrency,
                    billingCycle: cycle,
                    startDate: startDate,
                    endDate: endDate,
                    isRecurring: isRecurring,
                    isPaused: payDTO.isPaused ?? false,
                    isFinished: payDTO.isFinished ?? false,
                    notes: resolvedNotes,
                    websiteURLString: resolvedWebsite,
                    iconName: resolvedSymbol,
                    customIconFileName: resolvedCustomIconFile,
                    brandColorsCSV: brandColorsCSV,
                    hexColor: resolvedHex,
                    priceHistoryData: encodedHistoryData,
                    category: resolvedCategory,
                    paymentMethod: resolvedMethod,
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
                newPayable.nextDueDate = computedNextDue
                newPayable.pausedAt = pausedAt
                newPayable.finishedAt = finishedAt
                modelContext.insert(newPayable)
                payableByID[payUUID] = newPayable
            }
        }

        // 4. Prune unused iOS-seeded default categories when the Android backup supplied its own categories
        if !touchedCategoryIDs.isEmpty {
            let allPayablesAfterRestore = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
            let referencedCategoryIDs = Set(allPayablesAfterRestore.compactMap { $0.category?.id })
            let allCategoriesAfterRestore = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
            for cat in allCategoriesAfterRestore {
                if cat.isDefault && !touchedCategoryIDs.contains(cat.id) && !referencedCategoryIDs.contains(cat.id) {
                    modelContext.delete(cat)
                }
            }
        }

        try modelContext.save()

        return BackupRestoreResult(
            sourceFormat: .android,
            payablesCount: androidPayables.count,
            categoriesCount: touchedCategoryIDs.count,
            paymentMethodsCount: touchedMethodIDs.count,
            restoredIconsCount: restoredIconsCount
        )
    }

    // MARK: - Android Conversion Helpers

    /// Decodes Android's persisted `Long` color value (either Compose 64-bit `Color.value` or 32-bit ARGB) into a `#RRGGBB` hex string.
    public nonisolated static func hexColor(fromAndroidColorValue stored: Int64) -> String {
        let unsigned = UInt64(bitPattern: stored)
        let upper32 = unsigned >> 32
        let argb: UInt32
        if upper32 == 0 {
            argb = UInt32(truncatingIfNeeded: unsigned)
        } else if upper32 == 0xFFFF_FFFF && (stored & 0xFFFF_FFC0) != 0 {
            argb = UInt32(truncatingIfNeeded: unsigned)
        } else {
            argb = UInt32(truncatingIfNeeded: upper32)
        }

        let r = (argb >> 16) & 0xFF
        let g = (argb >> 8) & 0xFF
        let b = argb & 0xFF
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Maps Android Material icon keys to SF Symbols.
    public nonisolated static func sfSymbol(forAndroidIconName name: String?) -> String {
        let key = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch key {
        case "AccountBalance": return "building.columns.fill"
        case "AccountBalanceWallet", "PayPal": return "wallet.pass.fill"
        case "Movie", "PlayArrow", "Subscriptions": return "film.fill"
        case "Cloud", "Storage": return "cloud.fill"
        case "FitnessCenter", "MedicalServices", "Spa", "Favorite": return "heart.fill"
        case "Restaurant", "Fast food", "Fastfood", "LocalCafe": return "fork.knife"
        case "ShoppingCart", "ShoppingBag": return "cart.fill"
        case "Security", "Lock": return "lock.shield.fill"
        case "MusicNote", "Headphones": return "music.note"
        case "Tv": return "tv.fill"
        case "SportsEsports": return "gamecontroller.fill"
        case "Wifi": return "wifi"
        case "Bolt": return "bolt.fill"
        case "Home": return "house.fill"
        case "DirectionsCar", "DirectionsBus", "LocalGasStation": return "car.fill"
        case "School", "Book": return "graduationcap.fill"
        case "Work", "Business": return "briefcase.fill"
        case "Savings", "Money", "LocalAtm": return "banknote.fill"
        case "Computer", "Smartphone", "Code", "SmartToy": return "desktopcomputer"
        case "Newspaper": return "newspaper.fill"
        case "Flight", "Hotel": return "airplane"
        case "CreditCard", "Debit Card", "Payment", "Payments": return "creditcard.fill"
        default: return "creditcard.fill"
        }
    }

    private static func defaultCategoryAppearance(for name: String) -> (icon: String, hex: String) {
        let lower = name.lowercased()
        if lower.contains("entertain") || lower.contains("media") || lower.contains("stream") {
            return ("film.fill", "#FF2D55")
        } else if lower.contains("software") || lower.contains("productiv") || lower.contains("cloud") || lower.contains("tech") {
            return ("cloud.fill", "#5AC8FA")
        } else if lower.contains("retail") || lower.contains("e-commerce") || lower.contains("shop") {
            return ("cart.fill", "#FF9500")
        } else if lower.contains("health") || lower.contains("wellness") || lower.contains("fitness") {
            return ("heart.fill", "#FF3B30")
        } else if lower.contains("food") || lower.contains("drink") || lower.contains("dining") {
            return ("fork.knife", "#FF9500")
        } else if lower.contains("util") || lower.contains("bill") {
            return ("bolt.fill", "#FFCC00")
        } else if lower.contains("hous") || lower.contains("home") || lower.contains("rent") {
            return ("house.fill", "#5856D6")
        } else if lower.contains("transport") || lower.contains("auto") || lower.contains("travel") {
            return ("car.fill", "#34C759")
        } else if lower.contains("educat") {
            return ("graduationcap.fill", "#AF52DE")
        } else if lower.contains("financ") || lower.contains("bank") {
            return ("banknote.fill", "#34C759")
        }
        return ("folder.fill", "#007AFF")
    }

    private static func defaultPaymentMethodAppearance(for name: String) -> (icon: String, hex: String) {
        let lower = name.lowercased()
        if lower.contains("paypal") {
            return ("wallet.pass.fill", "#0070BA")
        } else if lower.contains("apple") {
            return ("apple.logo", "#1C1C1E")
        } else if lower.contains("bank") || lower.contains("transfer") {
            return ("building.columns.fill", "#34C759")
        } else if lower.contains("cash") {
            return ("banknote.fill", "#34C759")
        }
        return ("creditcard.fill", "#5856D6")
    }

    private static func billingCycle(fromAndroidString raw: String?) -> BillingCycle {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "weekly": return .weekly
        case "monthly": return .monthly
        case "quarterly": return .quarterly
        case "yearly", "annual", "annually": return .yearly
        default: return .monthly
        }
    }

    private static func parseDecimal(_ raw: String?) -> Decimal {
        let cleaned = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Decimal(string: cleaned) ?? 0
    }

    private static func normalizeWebsite(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    }

    private static func dateFromAndroidDayMillis(_ millis: Int64) -> Date {
        let utcDate = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let components = utcCalendar.dateComponents([.year, .month, .day], from: utcDate)
        return Calendar.current.date(from: components) ?? utcDate
    }

    private static func extractFileName(fromURI uri: String?) -> String? {
        let trimmed = (uri ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = URL(string: trimmed), !parsed.lastPathComponent.isEmpty {
            return parsed.lastPathComponent
        }
        let last = trimmed.split(separator: "/").last.map(String.init)
        return (last?.isEmpty == false) ? last : nil
    }

    private static func inferBrandName(fromFileName fileName: String) -> String {
        let withoutExt = (fileName as NSString).deletingPathExtension
        let parts = withoutExt.split(separator: "_")
        let baseParts: [Substring]
        if parts.count > 1, let last = parts.last, last.allSatisfy(\.isNumber) {
            baseParts = Array(parts.dropLast())
        } else {
            baseParts = parts
        }
        let joined = baseParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "Imported Logo" : joined.localizedCapitalized
    }

    private static func deterministicUUID(from rawID: String) -> UUID {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: trimmed) {
            return uuid
        }
        let digest = SHA256.hash(data: Data(trimmed.utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
