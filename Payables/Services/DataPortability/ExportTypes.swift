//
//  ExportTypes.swift
//  Payables
//
//  Shared export format/destination types, UTType registration for .xlsx,
//  FileDocument wrapper, and safe filename/temp-file helpers.
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - UTType Extensions

public extension UTType {
    /// OpenXML Excel Workbook (`.xlsx`).
    nonisolated static var payablesXLSX: UTType {
        UTType("org.openxmlformats.spreadsheetml.sheet")
            ?? UTType(filenameExtension: "xlsx", conformingTo: .data)
            ?? .data
    }
}

// MARK: - Format & Destination Enums

public nonisolated enum PayableExportFormat: String, CaseIterable, Identifiable, Hashable, Sendable {
    case pdf
    case excel
    case json

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pdf: return "PDF Statement"
        case .excel: return "Excel Workbook"
        case .json: return "JSON File"
        }
    }

    public var settingsTitle: String {
        switch self {
        case .pdf: return "Export PDF Statement…"
        case .excel: return "Export Excel Workbook…"
        case .json: return "Export JSON Backup…"
        }
    }

    public var singlePayableSubtitle: String {
        switch self {
        case .pdf: return "Minimal formatted statement with details & payment history"
        case .excel: return "Multi-sheet .xlsx with Overview, Payment List & Price History"
        case .json: return "Complete structured data with schedule & price history"
        }
    }

    public var allPayablesSubtitle: String {
        switch self {
        case .pdf: return "Minimal modern financial statement of all payables"
        case .excel: return "Multi-sheet .xlsx workbook with Payables & Summary"
        case .json: return "Full restorable backup including categories & methods"
        }
    }

    public var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .excel: return "xlsx"
        case .json: return "json"
        }
    }

    public var utType: UTType {
        switch self {
        case .pdf: return .pdf
        case .excel: return .payablesXLSX
        case .json: return .json
        }
    }

    public var systemImage: String {
        switch self {
        case .pdf: return "doc.richtext.fill"
        case .excel: return "tablecells.fill"
        case .json: return "curlybraces"
        }
    }

    public var badgeTint: Color {
        switch self {
        case .pdf: return .red
        case .excel: return .green
        case .json: return .blue
        }
    }
}

public nonisolated enum PayableExportDestination: String, CaseIterable, Identifiable, Hashable, Sendable {
    case saveToFiles
    case share

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .saveToFiles:
            #if os(macOS)
            return "Save to Disk"
            #else
            return "Save to Files"
            #endif
        case .share:
            return "Share"
        }
    }

    public var systemImage: String {
        switch self {
        case .saveToFiles: return "folder"
        case .share: return "square.and.arrow.up"
        }
    }
}

// MARK: - Unified Binary FileDocument for SwiftUI fileExporter

public nonisolated struct ExportedBinaryDocument: FileDocument, Sendable {
    public static var readableContentTypes: [UTType] {
        [.pdf, .payablesXLSX, .json]
    }

    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Filename & Temporary Share File Utilities

public nonisolated enum ExportFileUtilities {
    private static let tempExportsFolderName = "PayablesExports"
    private static let staleAgeSeconds: TimeInterval = 24 * 60 * 60

    /// Builds a clean, filesystem-safe filename such as `Spotify-Statement-2026-12-21.pdf`.
    public static func makeFilename(
        baseName: String,
        suffix: String? = nil,
        extension ext: String,
        date: Date = Date()
    ) -> String {
        let slug = sanitizeFilenameSegment(baseName, fallback: "Payable", maxLength: 36)
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let datePart = dateFormatter.string(from: date)

        let cleanExt = ext
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()

        if let suffix, !suffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleanSuffix = sanitizeFilenameSegment(suffix, fallback: "", maxLength: 24)
            if !cleanSuffix.isEmpty {
                return "\(slug)-\(cleanSuffix)-\(datePart).\(cleanExt)"
            }
        }
        return "\(slug)-\(datePart).\(cleanExt)"
    }

    /// Writes exported bytes to a scoped temporary file ready for native Share Sheet / Quick Look.
    public static func writeTemporaryShareFile(data: Data, filename: String) throws -> URL {
        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(tempExportsFolderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: baseDir.path) {
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        }
        pruneStaleTempFiles(in: baseDir)

        let destination = baseDir.appendingPathComponent(filename, isDirectory: false)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    public static func isUserCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == CocoaError.userCancelled.rawValue
    }

    private static func sanitizeFilenameSegment(_ raw: String, fallback: String, maxLength: Int) -> String {
        let folded = raw
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var result = ""
        var previousWasDash = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                previousWasDash = false
            } else if !previousWasDash && !result.isEmpty {
                result.append("-")
                previousWasDash = true
            }
        }

        let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if trimmed.isEmpty {
            return fallback
        }
        return String(trimmed.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static func pruneStaleTempFiles(in directory: URL) {
        let cutoff = Date().addingTimeInterval(-staleAgeSeconds)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for url in urls {
            if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let modified = values.contentModificationDate,
               modified < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
