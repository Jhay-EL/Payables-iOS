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

