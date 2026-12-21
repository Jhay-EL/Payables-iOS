//
//  PayableExportTests.swift
//  PayablesTests
//
//  Verifies PDF Statement, Excel Workbook (.xlsx), ZIP packaging, and JSON export
//  for both Single Payable and All Payables scopes.
//

import Compression
import Foundation
import PDFKit
import SwiftData
import Testing
@testable import Payables

struct PayableExportTests {

    // MARK: - Filename & ZIP Integrity

    @Test func filenameSanitizationAndFormatting() {
        let fixedDate = Date(timeIntervalSince1970: 1_766_275_200) // 2025-12-21 UTC
        let filename = ExportFileUtilities.makeFilename(
            baseName: "AT&T Fiber / Café (Home)!",
            suffix: "Statement",
            extension: ".PDF",
            date: fixedDate
        )
        #expect(filename.hasPrefix("AT-T-Fiber-Cafe-Home-Statement-"))
        #expect(filename.hasSuffix(".pdf"))
        #expect(!filename.contains(" "))
        #expect(!filename.contains("/"))
    }

    @Test func crc32MatchesStandardVectorAndZipRoundTrips() throws {
        // Standard IEEE 802.3 CRC-32 test vector: ASCII "123456789" == 0xCBF43926
        let checkVector = MinimalZipWriter.computeCRC32(Data("123456789".utf8))
        #expect(checkVector == 0xCBF4_3926)

        let textPayload = String(repeating: "<row><c>Payables Test &amp; Check</c></row>", count: 25)
        let entries = [
            ZipArchiveEntry(path: "hello.txt", utf8String: "Hi"),
            ZipArchiveEntry(path: "xl/sheet1.xml", utf8String: textPayload)
        ]

        let zipData = MinimalZipWriter.buildArchive(entries: entries)
        let extracted = try extractZipEntries(from: zipData)
        #expect(extracted.count == 2)
        #expect(String(data: try #require(extracted["hello.txt"]), encoding: .utf8) == "Hi")
        #expect(String(data: try #require(extracted["xl/sheet1.xml"]), encoding: .utf8) == textPayload)
    }

    // MARK: - Single Payable Exports (PDF, Excel, JSON)

    @Test @MainActor func singlePayablePDFExcelAndJSONExportFullDetails() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15)))
        let priceChangeDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 15)))
        let futurePriceDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 15)))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15)))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 20)))
        let unpaidDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 15)))

        let category = Payables.Category(name: "Entertainment & Media", iconName: "film.fill", hexColor: "#E50914")
        let method = PaymentMethod(name: "Apple Card", lastFourDigits: "4242", iconName: "creditcard.fill", hexColor: "#1D1D1F")

        let payable = Payable(
            title: "Spotify & Co <Family>",
            planDetails: "Premium Duo \"HD\"",
            amount: Decimal(string: "14.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: start,
            endDate: end,
            isRecurring: true,
            notes: "Shared with household.\nIncludes audiobooks & lossless audio.",
            websiteURLString: "https://www.spotify.com",
            iconName: "music.note",
            hexColor: "#1DB954",
            category: category,
            paymentMethod: method
        )
        payable.nextDueDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 15)))
        payable.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: start, amount: Decimal(string: "11.99")!, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: priceChangeDate, amount: Decimal(string: "14.99")!, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: futurePriceDate, amount: Decimal(string: "16.99")!, currencyCode: "EUR")
        ]
        payable.setPaymentStatus(.unpaid, for: unpaidDate, calendar: calendar)

        let rateTable = CachedExchangeRateTable(
            baseCurrency: "USD",
            rates: ["USD": 1.0, "EUR": 0.92],
            lastUpdatedAt: today,
            source: .frankfurter
        )

        let snapshot = PayableExportSnapshotBuilder.buildSingleSnapshot(
            for: payable,
            defaultCurrency: "USD",
            rateTable: rateTable,
            now: today,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        #expect(snapshot.planKind == .paymentPlan)
        #expect(snapshot.hasForeignConversion == true)
        #expect(snapshot.payload.summary.paidCount == 5)
        #expect(snapshot.payload.summary.unpaidCount == 1)
        #expect(snapshot.payload.summary.scheduledCount == 6)
        #expect(snapshot.payload.priceHistory.count == 3)
        #expect(snapshot.nextScheduledPriceValue != nil)

        // 1. Verify PDF Statement
        let pdfData = PDFStatementGenerator.generateSinglePayablePDF(from: snapshot)
        #expect(pdfData.starts(with: Data("%PDF-".utf8)))
        let pdfDoc = try #require(PDFDocument(data: pdfData))
        #expect(pdfDoc.pageCount >= 1)
        let pdfText = pdfDoc.string ?? ""
        #expect(pdfText.contains("Spotify & Co <Family>"))
        #expect(pdfText.contains("Entertainment & Media"))
        #expect(pdfText.contains("Apple Card"))
        #expect(pdfText.contains("4242"))
        #expect(pdfText.contains("Includes audiobooks"))
        #expect(pdfText.contains("Price History"))
        #expect(pdfText.contains("Not Paid"))
        #expect(pdfText.contains("Page 1 of \(pdfDoc.pageCount)"))

        // 2. Verify Excel Workbook (.xlsx)
        let xlsxData = ExcelWorkbookGenerator.generateSinglePayableWorkbook(from: snapshot)
        let xlsxEntries = try extractZipEntries(from: xlsxData)
        #expect(xlsxEntries["[Content_Types].xml"] != nil)
        #expect(xlsxEntries["_rels/.rels"] != nil)
        #expect(xlsxEntries["xl/workbook.xml"] != nil)
        #expect(xlsxEntries["xl/_rels/workbook.xml.rels"] != nil)
        #expect(xlsxEntries["xl/styles.xml"] != nil)
        #expect(xlsxEntries["xl/worksheets/sheet1.xml"] != nil)
        #expect(xlsxEntries["xl/worksheets/sheet2.xml"] != nil)
        #expect(xlsxEntries["xl/worksheets/sheet3.xml"] != nil)

        // Ensure every single XML part in the .xlsx parses strictly with XMLParser
        for (path, data) in xlsxEntries {
            #expect(isValidXML(data), "Invalid XML in \(path)")
        }

        let workbookXML = String(decoding: try #require(xlsxEntries["xl/workbook.xml"]), as: UTF8.self)
        #expect(workbookXML.contains("Overview"))
        #expect(workbookXML.contains("Payment List"))
        #expect(workbookXML.contains("Price History"))

        let overviewXML = String(decoding: try #require(xlsxEntries["xl/worksheets/sheet1.xml"]), as: UTF8.self)
        #expect(overviewXML.contains("Spotify &amp; Co &lt;Family&gt;"))
        #expect(overviewXML.contains("Entertainment &amp; Media"))

        let paymentSheetXML = String(decoding: try #require(xlsxEntries["xl/worksheets/sheet2.xml"]), as: UTF8.self)
        #expect(paymentSheetXML.contains("Not Paid"))
        #expect(paymentSheetXML.contains("Scheduled"))
        #expect(paymentSheetXML.contains("Paid"))

        // 3. Verify JSON Export & Restore Round-Trip
        let jsonData = try SinglePayableJSONGenerator.generateJSONData(from: snapshot)
        let decoded = try JSONDecoder().decode(SinglePayableExportPayload.self, from: jsonData)
        #expect(decoded == snapshot.payload)

        // Restore the single-payable JSON into a clean in-memory SwiftData store
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let restoreResult = try BackupManager.restoreFromJSONData(jsonData, modelContext: context)
        #expect(restoreResult.sourceFormat == .singlePayable)
        #expect(restoreResult.payablesCount == 1)

        let restoredPayables = try context.fetch(FetchDescriptor<Payable>())
        let restored = try #require(restoredPayables.first)
        #expect(restored.title == "Spotify & Co <Family>")
        #expect(restored.planDetails == "Premium Duo \"HD\"")
        #expect(restored.category?.name == "Entertainment & Media")
        #expect(restored.paymentMethod?.name == "Apple Card")
        #expect(restored.paymentMethod?.lastFourDigits == "4242")
        #expect(restored.priceHistory.count == 3)
        #expect(restored.paymentStatusOverrides["2026-05-15"] == .unpaid)
    }

    @Test @MainActor func singlePayablePDFPaginatesCleanlyForLongSchedule() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(calendar.date(from: DateComponents(year: 2022, month: 1, day: 1)))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1)))

        let payable = Payable(
            title: "iCloud+",
            planDetails: "2 TB Storage",
            amount: Decimal(string: "9.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: start,
            isRecurring: true
        )
        payable.nextDueDate = today

        let snapshot = PayableExportSnapshotBuilder.buildSingleSnapshot(
            for: payable,
            defaultCurrency: "USD",
            rateTable: nil,
            now: today,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        #expect(snapshot.payload.paymentList.count >= 50)
        let pdfData = PDFStatementGenerator.generateSinglePayablePDF(from: snapshot)
        let doc = try #require(PDFDocument(data: pdfData))
        #expect(doc.pageCount >= 2)
        let lastPageText = doc.page(at: doc.pageCount - 1)?.string ?? ""
        #expect(lastPageText.contains("Page \(doc.pageCount) of \(doc.pageCount)"))
    }

    // MARK: - All Payables Exports (PDF, Excel, Enriched Backup JSON)

    @Test @MainActor func allPayablesPDFAndExcelExportMultiPageAndMultiSheet() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21)))
        let catCloud = Payables.Category(name: "Cloud & Tech", iconName: "cloud.fill", hexColor: "#5AC8FA")
        let catEnt = Payables.Category(name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55")
        let visa = PaymentMethod(name: "Chase Sapphire", lastFourDigits: "9012")

        var payables: [Payable] = []
        for idx in 1...42 {
            let p = Payable(
                title: "Service #\(idx)",
                planDetails: idx % 3 == 0 ? "Annual Tier" : "Standard Plan",
                amount: Decimal(10 + idx),
                currencyCode: idx % 4 == 0 ? "EUR" : "USD",
                billingCycle: idx % 3 == 0 ? .yearly : .monthly,
                startDate: now,
                isRecurring: true,
                isPaused: idx == 40,
                isFinished: idx >= 41,
                notes: idx % 5 == 0 ? "Auto-renews every cycle" : "",
                websiteURLString: idx % 4 == 0 ? "https://example\(idx).com" : "",
                category: idx % 2 == 0 ? catCloud : catEnt,
                paymentMethod: visa
            )
            if idx == 1 {
                p.priceHistory = [
                    PayablePriceHistoryEntry(effectiveDate: now.addingTimeInterval(-86400 * 60), amount: 9, currencyCode: "USD"),
                    PayablePriceHistoryEntry(effectiveDate: now, amount: 11, currencyCode: "USD")
                ]
            }
            payables.append(p)
        }

        let rateTable = CachedExchangeRateTable(
            baseCurrency: "USD",
            rates: ["USD": 1.0, "EUR": 0.90],
            lastUpdatedAt: now,
            source: .frankfurter
        )

        let snapshot = PayableExportSnapshotBuilder.buildAllPayablesSnapshot(
            payables: payables,
            defaultCurrency: "USD",
            rateTable: rateTable,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        #expect(snapshot.rows.count == 42)
        #expect(snapshot.activeRows.count == 39)
        #expect(snapshot.pausedRows.count == 1)
        #expect(snapshot.finishedRows.count == 2)
        #expect(snapshot.categoryBreakdown.count == 2)
        #expect(snapshot.priceHistoryRows.count == 2)

        // 1. All-Payables PDF Statement
        let pdfData = PDFStatementGenerator.generateAllPayablesPDF(from: snapshot)
        let pdfDoc = try #require(PDFDocument(data: pdfData))
        #expect(pdfDoc.pageCount >= 2)
        let fullText = pdfDoc.string ?? ""
        #expect(fullText.contains("Payables Statement"))
        #expect(fullText.contains("Monthly Spend by Category"))
        #expect(fullText.contains("Active (39)"))
        #expect(fullText.contains("Paused (1)"))
        #expect(fullText.contains("Finished (2)"))
        #expect(fullText.contains("Page 1 of \(pdfDoc.pageCount)"))
        #expect(fullText.contains("Page \(pdfDoc.pageCount) of \(pdfDoc.pageCount)"))

        // 2. All-Payables Excel Workbook (.xlsx)
        let xlsxData = ExcelWorkbookGenerator.generateAllPayablesWorkbook(from: snapshot)
        let entries = try extractZipEntries(from: xlsxData)
        #expect(entries["xl/worksheets/sheet1.xml"] != nil)
        #expect(entries["xl/worksheets/sheet2.xml"] != nil)
        #expect(entries["xl/worksheets/sheet3.xml"] != nil)

        for (path, xmlData) in entries {
            #expect(isValidXML(xmlData), "Invalid XML in \(path)")
        }

        let workbookXML = String(decoding: try #require(entries["xl/workbook.xml"]), as: UTF8.self)
        #expect(workbookXML.contains("Payables"))
        #expect(workbookXML.contains("Summary"))
        #expect(workbookXML.contains("Price History"))
    }

    @Test @MainActor func fullBackupRoundTripsPriceHistoryAndStatusOverrides() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let sourceContainer = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let sourceContext = sourceContainer.mainContext

        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let paidThrough = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let unpaidDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 1)))

        let payable = Payable(
            title: "GitHub Pro",
            planDetails: "Individual",
            amount: 4,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: start,
            paidThroughDate: paidThrough
        )
        payable.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: start, amount: 4, currencyCode: "USD"),
            PayablePriceHistoryEntry(effectiveDate: paidThrough, amount: 6, currencyCode: "USD")
        ]
        payable.setPaymentStatus(.unpaid, for: unpaidDate, calendar: calendar)
        sourceContext.insert(payable)
        try sourceContext.save()

        let backupPayload = try BackupManager.createBackup(modelContext: sourceContext)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(backupPayload)

        let targetContainer = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let targetContext = targetContainer.mainContext

        let result = try BackupManager.restoreFromJSONData(data, modelContext: targetContext)
        #expect(result.sourceFormat == .ios)
        #expect(result.payablesCount == 1)

        let restored = try #require(try targetContext.fetch(FetchDescriptor<Payable>()).first)
        #expect(restored.priceHistory.count == 2)
        #expect(restored.paymentStatusOverrides["2026-02-01"] == .unpaid)
        #expect(restored.paidThroughDate != nil)
    }

    // MARK: - Test Helpers (ZIP Extractor & Strict XML Validator)

    private func isValidXML(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        return parser.parse() && parser.parserError == nil
    }

    /// Minimal ZIP reader used in tests to verify PKZIP headers, CRC-32 checksums, and raw DEFLATE decompression.
    private func extractZipEntries(from data: Data) throws -> [String: Data] {
        var offset = 0
        var results: [String: Data] = [:]

        while offset + 4 <= data.count {
            let sig = readUInt32LE(data, at: offset)
            if sig == 0x0201_4B50 || sig == 0x0605_4B50 {
                break // Reached Central Directory / EOCD
            }
            #expect(sig == 0x0403_4B50, "Expected Local File Header signature at offset \(offset)")
            let method = readUInt16LE(data, at: offset + 8)
            let expectedCRC = readUInt32LE(data, at: offset + 14)
            let compSize = Int(readUInt32LE(data, at: offset + 18))
            let uncompSize = Int(readUInt32LE(data, at: offset + 22))
            let nameLen = Int(readUInt16LE(data, at: offset + 26))
            let extraLen = Int(readUInt16LE(data, at: offset + 28))

            let nameStart = offset + 30
            let nameEnd = nameStart + nameLen
            let name = String(decoding: data[nameStart..<nameEnd], as: UTF8.self)
            let payloadStart = nameEnd + extraLen
            let payloadEnd = payloadStart + compSize
            let compressed = data.subdata(in: payloadStart..<payloadEnd)

            let inflated: Data
            if method == 0 {
                inflated = compressed
            } else if method == 8 {
                let dstCapacity = max(uncompSize + 64, 512)
                var dst = [UInt8](repeating: 0, count: dstCapacity)
                let decodedCount: Int = compressed.withUnsafeBytes { rawSrc in
                    guard let srcPtr = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return dst.withUnsafeMutableBufferPointer { dstPtr in
                        guard let base = dstPtr.baseAddress else { return 0 }
                        return compression_decode_buffer(
                            base,
                            dstCapacity,
                            srcPtr,
                            compressed.count,
                            nil,
                            COMPRESSION_ZLIB
                        )
                    }
                }
                #expect(decodedCount == uncompSize)
                inflated = Data(dst.prefix(decodedCount))
            } else {
                Issue.record("Unexpected ZIP compression method \(method)")
                break
            }

            #expect(MinimalZipWriter.computeCRC32(inflated) == expectedCRC)
            results[name] = inflated
            offset = payloadEnd
        }

        return results
    }

    private func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
