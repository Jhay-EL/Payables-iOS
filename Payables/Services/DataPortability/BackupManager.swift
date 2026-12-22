//
//  BackupManager.swift
//  Payables
//

import Foundation
import SwiftData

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

        let payableDTOs = payables.map { payable -> PayableDTO in
            let historyDTOs: [PayablePriceHistoryDTO]? = {
                let entries = payable.priceHistory
                guard !entries.isEmpty else { return nil }
                return entries.map {
                    PayablePriceHistoryDTO(
                        effectiveDate: $0.effectiveDate,
                        amount: $0.amount,
                        currencyCode: $0.currencyCode
                    )
                }
            }()
            let overrides = payable.paymentStatusOverrides
            return PayableDTO(
                id: payable.id,
                title: payable.title,
                planDetails: payable.planDetails,
                amount: payable.amount,
                currencyCode: payable.currencyCode,
                billingCycleRaw: payable.billingCycleRaw,
                startDate: payable.startDate,
                nextDueDate: payable.nextDueDate,
                endDate: payable.endDate,
                paidThroughDate: payable.paidThroughDate,
                isRecurring: payable.isRecurring,
                isPaused: payable.isPaused,
                pausedAt: payable.pausedAt,
                isFinished: payable.isFinished,
                finishedAt: payable.finishedAt,
                notes: payable.notes,
                websiteURLString: payable.websiteURLString,
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                brandColorsCSV: payable.brandColorsCSV,
                hexColor: payable.hexColor,
                categoryId: payable.category?.id,
                paymentMethodId: payable.paymentMethod?.id,
                priceHistory: historyDTOs,
                paymentStatusOverrides: overrides.isEmpty ? nil : overrides,
                createdAt: payable.createdAt,
                updatedAt: payable.updatedAt
            )
        }

        var iconFiles: [String: String] = [:]
        for payable in payables {
            guard let fileName = payable.customIconFileName, !fileName.isEmpty, iconFiles[fileName] == nil else {
                continue
            }
            if let pngData = payable.customIconData ?? CustomIconsStore.shared.loadPNGData(fileName: fileName),
               !pngData.isEmpty {
                iconFiles[fileName] = pngData.base64EncodedString()
            }
        }

        return BackupPayload(
            version: 1,
            appName: "Payables Apple",
            exportedAt: Date(),
            categories: categoryDTOs,
            paymentMethods: methodDTOs,
            payables: payableDTOs,
            iconFiles: iconFiles.isEmpty ? nil : iconFiles
        )
    }

    /// Merges any duplicate categories sharing the same `id: UUID` or case-insensitive name,
    /// preserving all payable links. Uses `persistentModelID` so even identical-UUID records
    /// created concurrently on separate CloudKit devices (including renamed defaults) converge cleanly.
    @discardableResult
    public static func deduplicateCategories(in modelContext: ModelContext) -> Int {
        var allCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        guard allCategories.count > 1 else { return 0 }

        let allPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        var payableCountByModelID: [PersistentIdentifier: Int] = [:]
        for payable in allPayables {
            if let catModelID = payable.category?.persistentModelID {
                payableCountByModelID[catModelID, default: 0] += 1
            }
        }

        func sortCategoryGroup(_ group: [Category], preferCustomizedFirst: Bool) -> [Category] {
            // Deterministic keeper order so multiple CloudKit devices converge on the exact same record:
            // When merging identical UUIDs (Pass 1), prefer user-customized (!isDefault) over auto-seeded default
            // so a renamed category on Device A is never overwritten by a fresh seed on Device B.
            group.sorted { lhs, rhs in
                if preferCustomizedFirst && lhs.isDefault != rhs.isDefault {
                    return !lhs.isDefault
                }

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
        }

        var removedCount = 0
        var deletedModelIDs: Set<PersistentIdentifier> = []

        func mergeGroup(_ group: [Category], preferCustomizedFirst: Bool) {
            let liveGroup = group.filter { !deletedModelIDs.contains($0.persistentModelID) }
            guard liveGroup.count > 1 else { return }
            let sorted = sortCategoryGroup(liveGroup, preferCustomizedFirst: preferCustomizedFirst)
            guard let keeper = sorted.first else { return }
            let duplicates = sorted.dropFirst()
            let duplicateModelIDs = Set(duplicates.map(\.persistentModelID))

            for payable in allPayables where payable.category.map({ duplicateModelIDs.contains($0.persistentModelID) }) == true {
                payable.category = keeper
                payableCountByModelID[keeper.persistentModelID, default: 0] += 1
            }

            for dup in duplicates {
                deletedModelIDs.insert(dup.persistentModelID)
                modelContext.delete(dup)
                removedCount += 1
            }
        }

        // Pass 1: Merge duplicate UUIDs (handles CloudKit conflict where a default was renamed on one device)
        let byUUID = Dictionary(grouping: allCategories, by: \.id)
        for (_, group) in byUUID where group.count > 1 {
            mergeGroup(group, preferCustomizedFirst: true)
        }

        // Pass 2: Merge duplicate case-insensitive names
        allCategories.removeAll { deletedModelIDs.contains($0.persistentModelID) }
        let byLowerName = Dictionary(grouping: allCategories) {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        for (key, group) in byLowerName where !key.isEmpty && group.count > 1 {
            mergeGroup(group, preferCustomizedFirst: false)
        }

        if removedCount > 0 {
            try? modelContext.save()
        }
        return removedCount
    }

    /// Merges any duplicate payment methods sharing the same `id: UUID` or case-insensitive name,
    /// preserving all payable links. Uses `persistentModelID` so even identical-UUID records
    /// created concurrently on separate CloudKit devices converge cleanly.
    @discardableResult
    public static func deduplicatePaymentMethods(in modelContext: ModelContext) -> Int {
        var allMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
        guard allMethods.count > 1 else { return 0 }

        let allPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        var payableCountByModelID: [PersistentIdentifier: Int] = [:]
        for payable in allPayables {
            if let methodModelID = payable.paymentMethod?.persistentModelID {
                payableCountByModelID[methodModelID, default: 0] += 1
            }
        }

        func sortMethodGroup(_ group: [PaymentMethod], preferCustomizedFirst: Bool) -> [PaymentMethod] {
            group.sorted { lhs, rhs in
                if preferCustomizedFirst && lhs.isDefault != rhs.isDefault {
                    return !lhs.isDefault
                }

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
        }

        var removedCount = 0
        var deletedModelIDs: Set<PersistentIdentifier> = []

        func mergeGroup(_ group: [PaymentMethod], preferCustomizedFirst: Bool) {
            let liveGroup = group.filter { !deletedModelIDs.contains($0.persistentModelID) }
            guard liveGroup.count > 1 else { return }
            let sorted = sortMethodGroup(liveGroup, preferCustomizedFirst: preferCustomizedFirst)
            guard let keeper = sorted.first else { return }
            let duplicates = sorted.dropFirst()
            let duplicateModelIDs = Set(duplicates.map(\.persistentModelID))

            for payable in allPayables where payable.paymentMethod.map({ duplicateModelIDs.contains($0.persistentModelID) }) == true {
                payable.paymentMethod = keeper
                payableCountByModelID[keeper.persistentModelID, default: 0] += 1
            }

            for dup in duplicates {
                deletedModelIDs.insert(dup.persistentModelID)
                modelContext.delete(dup)
                removedCount += 1
            }
        }

        // Pass 1: Merge duplicate UUIDs
        let byUUID = Dictionary(grouping: allMethods, by: \.id)
        for (_, group) in byUUID where group.count > 1 {
            mergeGroup(group, preferCustomizedFirst: true)
        }

        // Pass 2: Merge duplicate case-insensitive names
        allMethods.removeAll { deletedModelIDs.contains($0.persistentModelID) }
        let byLowerName = Dictionary(grouping: allMethods) {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        for (key, group) in byLowerName where !key.isEmpty && group.count > 1 {
            mergeGroup(group, preferCustomizedFirst: false)
        }

        if removedCount > 0 {
            try? modelContext.save()
        }
        return removedCount
    }

    /// Merges any duplicate `Payable` records sharing the exact same `id: UUID`
    /// (which can happen in CloudKit sync because `@Attribute(.unique)` is disallowed).
    /// Keeps the most recently updated record and backfills any missing binary/history blobs.
    @discardableResult
    public static func deduplicatePayables(in modelContext: ModelContext) -> Int {
        let allPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        guard allPayables.count > 1 else { return 0 }

        let grouped = Dictionary(grouping: allPayables, by: \.id)
        var removedCount = 0

        for (_, group) in grouped where group.count > 1 {
            let sorted = group.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return String(describing: lhs.persistentModelID) < String(describing: rhs.persistentModelID)
            }
            guard let keeper = sorted.first else { continue }
            for dup in sorted.dropFirst() {
                if keeper.customIconData == nil, let dupIconData = dup.customIconData {
                    keeper.customIconData = dupIconData
                    if keeper.customIconFileName == nil {
                        keeper.customIconFileName = dup.customIconFileName
                    }
                }
                if keeper.priceHistoryData == nil, let dupHistory = dup.priceHistoryData {
                    keeper.priceHistoryData = dupHistory
                }
                if keeper.paymentStatusOverridesData == nil, let dupOverrides = dup.paymentStatusOverridesData {
                    keeper.paymentStatusOverridesData = dupOverrides
                }
                if keeper.category == nil, let dupCat = dup.category {
                    keeper.category = dupCat
                }
                if keeper.paymentMethod == nil, let dupMethod = dup.paymentMethod {
                    keeper.paymentMethod = dupMethod
                }
                modelContext.delete(dup)
                removedCount += 1
            }
        }

        if removedCount > 0 {
            try? modelContext.save()
        }
        return removedCount
    }

    /// Restores database models (and any embedded custom brand icons) from a `BackupPayload`.
    /// Returns the number of custom brand icon files restored to disk.
    @discardableResult
    public static func restoreBackup(_ payload: BackupPayload, modelContext: ModelContext) throws -> Int {
        // Clean up any pre-existing duplicate categories, payment methods, or payables first
        deduplicateCategories(in: modelContext)
        deduplicatePaymentMethods(in: modelContext)
        deduplicatePayables(in: modelContext)

        // Restore any embedded Base64 custom icons first so payables can link & hydrate them
        var iconMetaByFileName: [String: (brandName: String, brandColors: [String])] = [:]
        for payDTO in payload.payables {
            guard let fileName = payDTO.customIconFileName, !fileName.isEmpty else { continue }
            if iconMetaByFileName[fileName] == nil {
                let colors = (payDTO.brandColorsCSV ?? "")
                    .split(separator: ",")
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                iconMetaByFileName[fileName] = (payDTO.title, colors)
            }
        }

        var restoredIconMap: [String: String] = [:]
        var restoredIconsCount = 0
        if let iconFiles = payload.iconFiles {
            for (rawFileName, base64String) in iconFiles {
                guard let imageData = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters),
                      !imageData.isEmpty else {
                    continue
                }
                let meta = iconMetaByFileName[rawFileName]
                let brandName = (meta?.brandName.isEmpty == false) ? (meta?.brandName ?? "Custom Icon") : "Custom Icon"
                if let savedName = CustomIconsStore.shared.saveRestoredImageData(
                    imageData,
                    preferredFileName: rawFileName,
                    brandName: brandName,
                    brandColorHexes: meta?.brandColors ?? []
                ) {
                    restoredIconMap[rawFileName] = savedName
                    restoredIconsCount += 1
                }
            }
        }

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

            let mappedHistory: [PayablePriceHistoryEntry] = (payDTO.priceHistory ?? []).map {
                PayablePriceHistoryEntry(
                    effectiveDate: $0.effectiveDate,
                    amount: $0.amount,
                    currencyCode: $0.currencyCode
                )
            }
            let encodedHistoryData = mappedHistory.isEmpty ? nil : (try? JSONEncoder().encode(mappedHistory.sorted { $0.effectiveDate < $1.effectiveDate }))
            let encodedOverridesData: Data? = {
                guard let overrides = payDTO.paymentStatusOverrides, !overrides.isEmpty else { return nil }
                return try? JSONEncoder().encode(overrides)
            }()

            let resolvedIconFileName = payDTO.customIconFileName.flatMap { restoredIconMap[$0] ?? $0 }

            if let existing = payableMap[payDTO.id] {
                let previousFileName = existing.customIconFileName
                let previousIconData = existing.customIconData
                existing.title = payDTO.title
                existing.planDetails = payDTO.planDetails ?? ""
                existing.amount = payDTO.amount
                existing.currencyCode = payDTO.currencyCode
                existing.billingCycleRaw = payDTO.billingCycleRaw
                existing.startDate = payDTO.startDate
                existing.nextDueDate = payDTO.nextDueDate
                existing.endDate = payDTO.endDate
                existing.paidThroughDate = payDTO.paidThroughDate
                existing.isRecurring = payDTO.isRecurring
                existing.isPaused = payDTO.isPaused
                existing.pausedAt = payDTO.pausedAt
                existing.isFinished = payDTO.isFinished
                existing.finishedAt = payDTO.finishedAt
                existing.notes = payDTO.notes
                existing.websiteURLString = payDTO.websiteURLString
                existing.iconName = payDTO.iconName
                existing.customIconFileName = resolvedIconFileName
                // Preserve existing CloudKit-synced icon bytes if the filename is unchanged and disk file is absent
                existing.customIconData = CustomIconsStore.shared.loadPNGData(fileName: resolvedIconFileName)
                    ?? (previousFileName == resolvedIconFileName ? previousIconData : nil)
                existing.brandColorsCSV = payDTO.brandColorsCSV
                existing.hexColor = payDTO.hexColor
                existing.priceHistoryData = encodedHistoryData
                existing.paymentStatusOverridesData = encodedOverridesData
                existing.category = cat
                existing.paymentMethod = meth
                if let createdAt = payDTO.createdAt { existing.createdAt = createdAt }
                existing.updatedAt = payDTO.updatedAt ?? Date()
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
                    paidThroughDate: payDTO.paidThroughDate,
                    isRecurring: payDTO.isRecurring,
                    isPaused: payDTO.isPaused,
                    isFinished: payDTO.isFinished,
                    notes: payDTO.notes,
                    websiteURLString: payDTO.websiteURLString,
                    iconName: payDTO.iconName,
                    customIconFileName: resolvedIconFileName,
                    brandColorsCSV: payDTO.brandColorsCSV,
                    hexColor: payDTO.hexColor,
                    priceHistoryData: encodedHistoryData,
                    paymentStatusOverridesData: encodedOverridesData,
                    category: cat,
                    paymentMethod: meth,
                    createdAt: payDTO.createdAt ?? Date(),
                    updatedAt: payDTO.updatedAt ?? Date()
                )
                newPayable.nextDueDate = payDTO.nextDueDate
                newPayable.pausedAt = payDTO.pausedAt
                newPayable.finishedAt = payDTO.finishedAt
                modelContext.insert(newPayable)
                payableMap[payDTO.id] = newPayable
            }
        }

        try modelContext.save()
        return restoredIconsCount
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
            let restoredIconsCount = try restoreBackup(payload, modelContext: modelContext)
            return BackupRestoreResult(
                sourceFormat: .ios,
                payablesCount: payload.payables.count,
                categoriesCount: payload.categories.count,
                paymentMethodsCount: payload.paymentMethods.count,
                restoredIconsCount: restoredIconsCount
            )
        }

        // Single-payable JSON export check (iOS / Android single-payable export)
        if rootObject["schemaVersion"] != nil && rootObject["payable"] != nil {
            let singlePayload = try JSONDecoder().decode(SinglePayableExportPayload.self, from: data)
            return try restoreSinglePayableExport(singlePayload, modelContext: modelContext)
        }

        // Android backup check
        let androidKeys: Set<String> = ["payables", "categories", "customPaymentMethods", "iconFiles", "importedIconsList"]
        guard !Set(rootObject.keys).isDisjoint(with: androidKeys) else {
            throw BackupImportError.unsupportedFormat
        }

        let payload = try JSONDecoder().decode(AndroidBackupPayload.self, from: data)
        return try restoreAndroidBackup(payload, modelContext: modelContext)
    }

    /// Restores a single exported payable JSON payload (`SinglePayableExportPayload`) safely into SwiftData.
    private static func restoreSinglePayableExport(
        _ payload: SinglePayableExportPayload,
        modelContext: ModelContext
    ) throws -> BackupRestoreResult {
        let p = payload.payable
        let calendar = Calendar.current

        func parseISODay(_ iso: String?) -> Date? {
            guard let iso, !iso.isEmpty else { return nil }
            let parts = iso.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }

        // Resolve or create category
        var resolvedCategory: Category?
        var categoriesTouched = 0
        let cleanCategory = p.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanCategory.isEmpty && cleanCategory.lowercased() != "not set" && cleanCategory.lowercased() != "uncategorized" {
            let existingCategories = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
            if let existing = existingCategories.first(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanCategory.lowercased()
            }) {
                resolvedCategory = existing
            } else {
                let newCat = Category(name: cleanCategory)
                modelContext.insert(newCat)
                resolvedCategory = newCat
                categoriesTouched = 1
            }
        }

        // Resolve or create payment method
        var resolvedMethod: PaymentMethod?
        var methodsTouched = 0
        let cleanMethod = p.paymentMethod.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMethod.isEmpty && cleanMethod.lowercased() != "not set" {
            let existingMethods = (try? modelContext.fetch(FetchDescriptor<PaymentMethod>())) ?? []
            if let existing = existingMethods.first(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanMethod.lowercased()
            }) {
                if let digits = p.paymentMethod.lastFourDigits, !digits.isEmpty {
                    existing.lastFourDigits = digits
                }
                resolvedMethod = existing
            } else {
                let newMethod = PaymentMethod(
                    name: cleanMethod,
                    lastFourDigits: p.paymentMethod.lastFourDigits
                )
                modelContext.insert(newMethod)
                resolvedMethod = newMethod
                methodsTouched = 1
            }
        }

        let payableID = UUID(uuidString: p.id) ?? UUID()
        let cycle = BillingCycle(rawValue: p.billingCycle) ?? .monthly
        let startDate = parseISODay(p.subscribedSinceIso) ?? Date()
        let endDate = p.isRecurring ? parseISODay(p.endDateIso) : nil
        let paidThroughDate = parseISODay(p.paidThroughDateIso)
        let nextDue = parseISODay(p.nextBillingDateIso) ?? (p.isRecurring ? cycle.calculateNextDueDate(from: startDate, calendar: calendar) : startDate)
        let pausedAt = parseISODay(p.pausedOnIso)
        let finishedAt = parseISODay(p.finishedOnIso)
        let createdAt = parseISODay(p.createdAtIso) ?? Date()
        let updatedAt = parseISODay(p.updatedAtIso) ?? Date()

        let historyEntries: [PayablePriceHistoryEntry] = payload.priceHistory.compactMap { item in
            guard let date = parseISODay(item.effectiveDateIso) else { return nil }
            return PayablePriceHistoryEntry(
                effectiveDate: date,
                amount: Decimal(string: "\(item.amount)") ?? Decimal(item.amount),
                currencyCode: item.currency
            )
        }
        let encodedHistory: Data? = historyEntries.count > 1
            ? (try? JSONEncoder().encode(historyEntries.sorted { $0.effectiveDate < $1.effectiveDate }))
            : nil

        var overrides: [String: PayablePaymentStatusOverride] = [:]
        for item in payload.paymentList where item.isManuallyOverridden {
            if item.isPaid {
                overrides[item.dateIso] = .paid
            } else if item.isUnpaid {
                overrides[item.dateIso] = .unpaid
            }
        }
        let encodedOverrides: Data? = overrides.isEmpty ? nil : (try? JSONEncoder().encode(overrides))

        let brandCSV = p.brandColors.isEmpty ? nil : p.brandColors.joined(separator: ",")
        let configuredDecimal = Decimal(string: "\(p.configuredAmount)") ?? Decimal(p.configuredAmount)
        let isPaused = (p.status == "Paused")
        let isFinished = (p.status == "Finished")

        let existingPayables = (try? modelContext.fetch(FetchDescriptor<Payable>())) ?? []
        if let existing = existingPayables.first(where: { $0.id == payableID }) {
            let previousFileName = existing.customIconFileName
            let previousIconData = existing.customIconData
            existing.title = p.title
            existing.planDetails = p.description
            existing.amount = configuredDecimal
            existing.currencyCode = p.configuredCurrency
            existing.billingCycle = cycle
            existing.startDate = startDate
            existing.nextDueDate = nextDue
            existing.endDate = endDate
            existing.paidThroughDate = paidThroughDate
            existing.isRecurring = p.isRecurring
            existing.isPaused = isPaused
            existing.pausedAt = pausedAt
            existing.isFinished = isFinished
            existing.finishedAt = finishedAt
            existing.notes = p.notes
            existing.websiteURLString = p.website
            existing.iconName = p.iconName
            existing.customIconFileName = p.customIconFileName
            existing.customIconData = CustomIconsStore.shared.loadPNGData(fileName: p.customIconFileName)
                ?? (previousFileName == p.customIconFileName ? previousIconData : nil)
            existing.brandColorsCSV = brandCSV
            existing.hexColor = p.backgroundColorHex
            existing.priceHistoryData = encodedHistory
            existing.paymentStatusOverridesData = encodedOverrides
            existing.category = resolvedCategory
            existing.paymentMethod = resolvedMethod
            existing.updatedAt = updatedAt
        } else {
            let newPayable = Payable(
                id: payableID,
                title: p.title,
                planDetails: p.description,
                amount: configuredDecimal,
                currencyCode: p.configuredCurrency,
                billingCycle: cycle,
                startDate: startDate,
                endDate: endDate,
                paidThroughDate: paidThroughDate,
                isRecurring: p.isRecurring,
                isPaused: isPaused,
                isFinished: isFinished,
                notes: p.notes,
                websiteURLString: p.website,
                iconName: p.iconName,
                customIconFileName: p.customIconFileName,
                brandColorsCSV: brandCSV,
                hexColor: p.backgroundColorHex,
                priceHistoryData: encodedHistory,
                paymentStatusOverridesData: encodedOverrides,
                category: resolvedCategory,
                paymentMethod: resolvedMethod,
                createdAt: createdAt,
                updatedAt: updatedAt
            )
            newPayable.nextDueDate = nextDue
            newPayable.pausedAt = pausedAt
            newPayable.finishedAt = finishedAt
            modelContext.insert(newPayable)
        }

        try modelContext.save()
        return BackupRestoreResult(
            sourceFormat: .singlePayable,
            payablesCount: 1,
            categoriesCount: categoriesTouched,
            paymentMethodsCount: methodsTouched,
            restoredIconsCount: 0
        )
    }

}
