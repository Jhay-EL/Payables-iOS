//
//  BackupModels.swift
//  Payables
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Restore Result & Errors

public nonisolated enum BackupSourceFormat: String, Sendable {
    case ios = "iOS"
    case android = "Android"
    case singlePayable = "Single Payable"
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

public nonisolated struct PayablePriceHistoryDTO: Codable, Hashable, Sendable {
    public let effectiveDate: Date
    public let amount: Decimal
    public let currencyCode: String

    public init(effectiveDate: Date, amount: Decimal, currencyCode: String) {
        self.effectiveDate = effectiveDate
        self.amount = amount
        self.currencyCode = currencyCode
    }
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
    public let paidThroughDate: Date?
    public let isRecurring: Bool
    public let isPaused: Bool
    public let pausedAt: Date?
    public let isFinished: Bool
    public let finishedAt: Date?
    public let notes: String
    public let websiteURLString: String
    public let iconName: String
    public let customIconFileName: String?
    public let brandColorsCSV: String?
    public let hexColor: String
    public let categoryId: UUID?
    public let paymentMethodId: UUID?
    public let priceHistory: [PayablePriceHistoryDTO]?
    public let paymentStatusOverrides: [String: PayablePaymentStatusOverride]?
    public let createdAt: Date?
    public let updatedAt: Date?

    public init(
        id: UUID,
        title: String,
        planDetails: String?,
        amount: Decimal,
        currencyCode: String,
        billingCycleRaw: String,
        startDate: Date,
        nextDueDate: Date,
        endDate: Date?,
        paidThroughDate: Date? = nil,
        isRecurring: Bool,
        isPaused: Bool,
        pausedAt: Date? = nil,
        isFinished: Bool,
        finishedAt: Date? = nil,
        notes: String,
        websiteURLString: String,
        iconName: String,
        customIconFileName: String?,
        brandColorsCSV: String?,
        hexColor: String,
        categoryId: UUID?,
        paymentMethodId: UUID?,
        priceHistory: [PayablePriceHistoryDTO]? = nil,
        paymentStatusOverrides: [String: PayablePaymentStatusOverride]? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.planDetails = planDetails
        self.amount = amount
        self.currencyCode = currencyCode
        self.billingCycleRaw = billingCycleRaw
        self.startDate = startDate
        self.nextDueDate = nextDueDate
        self.endDate = endDate
        self.paidThroughDate = paidThroughDate
        self.isRecurring = isRecurring
        self.isPaused = isPaused
        self.pausedAt = pausedAt
        self.isFinished = isFinished
        self.finishedAt = finishedAt
        self.notes = notes
        self.websiteURLString = websiteURLString
        self.iconName = iconName
        self.customIconFileName = customIconFileName
        self.brandColorsCSV = brandColorsCSV
        self.hexColor = hexColor
        self.categoryId = categoryId
        self.paymentMethodId = paymentMethodId
        self.priceHistory = priceHistory
        self.paymentStatusOverrides = paymentStatusOverrides
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public nonisolated struct BackupPayload: Codable, Sendable {
    public let version: Int
    public let appName: String
    public let exportedAt: Date
    public let categories: [CategoryDTO]
    public let paymentMethods: [PaymentMethodDTO]
    public let payables: [PayableDTO]
    /// Optional map of `customIconFileName -> Base64-encoded PNG` so custom brand logos
    /// survive full JSON backup/restore onto fresh devices (omitted when empty).
    public let iconFiles: [String: String]?

    public init(
        version: Int,
        appName: String,
        exportedAt: Date,
        categories: [CategoryDTO],
        paymentMethods: [PaymentMethodDTO],
        payables: [PayableDTO],
        iconFiles: [String: String]? = nil
    ) {
        self.version = version
        self.appName = appName
        self.exportedAt = exportedAt
        self.categories = categories
        self.paymentMethods = paymentMethods
        self.payables = payables
        self.iconFiles = iconFiles
    }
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

