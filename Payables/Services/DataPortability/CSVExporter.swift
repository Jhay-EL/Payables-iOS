//
//  CSVExporter.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import SwiftData
import UniformTypeIdentifiers
import SwiftUI

// MARK: - CSV Document for SwiftUI fileExporter

public struct CSVDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    public var csvString: String

    public init(csvString: String) {
        self.csvString = csvString
    }

    public init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let string = String(data: data, encoding: .utf8) {
            self.csvString = string
        } else {
            self.csvString = ""
        }
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(csvString.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - CSV Generation Engine

@MainActor
struct CSVExporter {
    static func generateCSV(from payables: [Payable]) -> String {
        let headers = [
            "Title",
            "Amount",
            "Currency",
            "Billing Cycle",
            "Next Due Date",
            "Start Date",
            "End Date",
            "Status",
            "Category",
            "Payment Method",
            "Monthly Spend (USD)",
            "Website",
            "Notes"
        ]

        var rows: [String] = [headers.joined(separator: ",")]

        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withFullDate]

        for payable in payables {
            let status: String
            if payable.isFinished {
                status = "Finished"
            } else if payable.isPaused {
                status = "Paused"
            } else if payable.isOverdue {
                status = "Overdue"
            } else {
                status = "Active"
            }

            let endDateString = payable.endDate != nil ? dateFormatter.string(from: payable.endDate!) : ""

            let fields = [
                escapeCSV(payable.title),
                "\(payable.amount)",
                escapeCSV(payable.currencyCode),
                escapeCSV(payable.billingCycle.displayName),
                dateFormatter.string(from: payable.nextDueDate),
                dateFormatter.string(from: payable.startDate),
                endDateString,
                status,
                escapeCSV(payable.category?.name ?? "None"),
                escapeCSV(payable.paymentMethod?.displayTitle ?? "None"),
                "\(payable.convertedMonthlyEquivalent(targetCurrency: "USD", rateTable: CurrencyExchangeService.loadCachedRateTable()))",
                escapeCSV(payable.websiteURLString),
                escapeCSV(payable.notes)
            ]

            rows.append(fields.joined(separator: ","))
        }

        return rows.joined(separator: "\n")
    }

    private static func escapeCSV(_ text: String) -> String {
        if text.contains(",") || text.contains("\"") || text.contains("\n") {
            let escaped = text.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return text
    }
}
