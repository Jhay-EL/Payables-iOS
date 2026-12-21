//
//  AndroidBackupConverter.swift
//  Payables
//

import Foundation
import CryptoKit
import SwiftData

// MARK: - Android Backup DTOs

nonisolated struct AndroidPriceHistoryDTO: Decodable, Sendable {
    let effectiveDateMillis: Int64?
    let amount: String?
    let currency: String?
}

nonisolated struct AndroidPayableDTO: Decodable, Sendable {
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

nonisolated struct AndroidCategoryDTO: Decodable, Sendable {
    let id: String
    let name: String
    let colorValue: Int64?
    let iconName: String?
    let isDefault: Bool?
}

nonisolated struct AndroidCustomPaymentMethodDTO: Decodable, Sendable {
    let id: String
    let name: String
    let lastFourDigits: String?
    let iconName: String?
    let customIconUri: String?
    let colorValue: Int64?
}

nonisolated struct AndroidBackupPayload: Decodable, Sendable {
    let payables: [AndroidPayableDTO]?
    let categories: [AndroidCategoryDTO]?
    let customPaymentMethods: [AndroidCustomPaymentMethodDTO]?
    let iconFiles: [String: String]?
    let importedIconsList: [String]?
}


// MARK: - Android Backup Restore & Conversion

extension BackupManager {
    static func restoreAndroidBackup(_ payload: AndroidBackupPayload, modelContext: ModelContext) throws -> BackupRestoreResult {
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
            let paidThroughDate = payDTO.paidThroughMillis.map { dateFromAndroidDayMillis($0) }

            var computedNextDue = isRecurring ? cycle.calculateNextDueDate(from: startDate, calendar: calendar) : startDate
            if isRecurring, let paidThroughDate {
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
                existing.paidThroughDate = paidThroughDate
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
                    paidThroughDate: paidThroughDate,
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
