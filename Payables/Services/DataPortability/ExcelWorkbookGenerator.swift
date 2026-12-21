//
//  ExcelWorkbookGenerator.swift
//  Payables
//
//  Apple-minimal OOXML Excel (.xlsx) workbook generator for both All Payables
//  and Single Payable exports. Zero third-party dependencies.
//

import Foundation

public nonisolated enum ExcelWorkbookGenerator {

    // MARK: - Style Indices (mapped 1:1 with stylesXML cellXfs)

    private enum CellStyle: Int {
        case standard = 0
        case bannerTitle = 1
        case bannerSubtitle = 2
        case tableHeader = 3
        case tableHeaderRight = 4
        case text = 5
        case textZebra = 6
        case textBold = 7
        case textBoldZebra = 8
        case number = 9
        case numberZebra = 10
        case percent = 11
        case percentZebra = 12
        case center = 13
        case centerZebra = 14
        case mutedCenter = 15
        case mutedCenterZebra = 16
        case totalLabel = 17
        case totalNumber = 18
        case totalCenter = 19
        case totalPercent = 20
        case statusActive = 21
        case statusPaused = 22
        case statusAlert = 23
        case statusNeutral = 24
        case sectionHeading = 25
    }

    // MARK: - Public API

    /// Generates a styled multi-sheet `.xlsx` workbook for all payables (`Payables`, `Summary`, and optional `Price History`).
    public static func generateAllPayablesWorkbook(from snapshot: AllPayablesExportSnapshot) -> Data {
        var sheets: [(name: String, xml: String)] = [
            ("Payables", buildAllPayablesSheetXML(snapshot)),
            ("Summary", buildAllPayablesSummarySheetXML(snapshot))
        ]
        if !snapshot.priceHistoryRows.isEmpty {
            sheets.append(("Price History", buildAllPayablesPriceHistorySheetXML(snapshot)))
        }
        return packageWorkbook(sheets: sheets, timestamp: snapshot.exportedAt)
    }

    /// Generates a styled 3-sheet `.xlsx` workbook for a single payable (`Overview`, `Payment List`, `Price History`).
    public static func generateSinglePayableWorkbook(from snapshot: SinglePayableExportSnapshot) -> Data {
        let sheets: [(name: String, xml: String)] = [
            ("Overview", buildSingleOverviewSheetXML(snapshot)),
            ("Payment List", buildSinglePaymentListSheetXML(snapshot)),
            ("Price History", buildSinglePriceHistorySheetXML(snapshot))
        ]
        let timestamp = Date(timeIntervalSince1970: Double(snapshot.payload.exportedAtMillis) / 1000.0)
        return packageWorkbook(sheets: sheets, timestamp: timestamp)
    }

    // MARK: - All Payables Sheets

    private static func buildAllPayablesSheetXML(_ snapshot: AllPayablesExportSnapshot) -> String {
        let main = snapshot.mainCurrency
        let headers: [(title: String, rightAligned: Bool, minWidth: Double, maxWidth: Double)] = [
            ("Title", false, 18, 34),
            ("Plan Details", false, 16, 28),
            ("Status", false, 12, 15),
            ("Type", false, 12, 15),
            ("Amount", true, 14, 18),
            ("Currency", false, 11, 13),
            ("Converted (\(main))", true, 17, 20),
            ("Monthly (\(main))", true, 16, 20),
            ("Yearly (\(main))", true, 16, 20),
            ("Billing Cycle", false, 14, 16),
            ("Start Date", false, 15, 18),
            ("Due / Status Date", false, 17, 20),
            ("End Date", false, 14, 18),
            ("Paid Through", false, 15, 18),
            ("Category", false, 16, 24),
            ("Payment Method", false, 18, 26),
            ("Website", false, 18, 34),
            ("Notes", false, 20, 42),
            ("Created", false, 14, 18)
        ]

        var colWidths = headers.map { max($0.minWidth, Double($0.title.count + 5)) }
        func fit(_ idx: Int, _ text: String) {
            let needed = min(headers[idx].maxWidth, Double(text.count + 4))
            if needed > colWidths[idx] { colWidths[idx] = needed }
        }

        for row in snapshot.rows {
            fit(0, row.title)
            fit(1, row.planDetails)
            fit(2, row.status)
            fit(3, row.isRecurring ? "Recurring" : "One-time")
            fit(4, formatPlainNumber(row.activeAmount))
            fit(5, row.activeCurrency)
            if let conv = row.convertedAmount { fit(6, formatPlainNumber(conv)) }
            fit(7, formatPlainNumber(row.monthlyMainEquivalent))
            fit(8, formatPlainNumber(row.yearlyMainEquivalent))
            fit(9, row.billingCycleDisplay)
            fit(10, row.startDateDisplay)
            fit(11, row.dueDateDisplay)
            if let end = row.endDateDisplay { fit(12, end) }
            if let paid = row.paidThroughDisplay { fit(13, paid) }
            fit(14, row.categoryName)
            fit(15, row.paymentMethodDisplay)
            fit(16, row.website)
            fit(17, row.notes)
            fit(18, row.createdAtDisplay)
        }

        let lastCol = columnLetter(headers.count - 1)
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView tabSelected="1" workbookViewId="0">
        <pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>
        </sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        """

        for (idx, width) in colWidths.enumerated() {
            let colNum = idx + 1
            xml += #"<col min="\#(colNum)" max="\#(colNum)" width="\#(String(format: "%.1f", width))" customWidth="1"/>"#
        }
        xml += "</cols><sheetData>"

        // Row 1: Apple-minimal title banner
        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "Payables Statement", style: .bannerTitle)
        for c in 1..<headers.count {
            xml += inlineStringCell("\(columnLetter(c))1", "", style: .bannerTitle)
        }
        xml += "</row>"

        // Row 2: Subtitle metadata
        let subtitle = "Exported \(snapshot.exportDateDisplay)  ·  Default Currency: \(main)  ·  \(snapshot.rows.count) Payables (\(snapshot.activeRows.count) Active)"
        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", subtitle, style: .bannerSubtitle)
        for c in 1..<headers.count {
            xml += inlineStringCell("\(columnLetter(c))2", "", style: .bannerSubtitle)
        }
        xml += "</row>"

        // Row 3: Breathing room spacer
        xml += #"<row r="3" ht="10" customHeight="1"/>"#

        // Row 4: Table header
        xml += #"<row r="4" ht="27" customHeight="1">"#
        for (idx, header) in headers.enumerated() {
            let style: CellStyle = header.rightAligned ? .tableHeaderRight : .tableHeader
            xml += inlineStringCell("\(columnLetter(idx))4", header.title, style: style)
        }
        xml += "</row>"

        // Data rows
        for (idx, row) in snapshot.rows.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            let textStyle: CellStyle = zebra ? .textZebra : .text
            let boldStyle: CellStyle = zebra ? .textBoldZebra : .textBold
            let numStyle: CellStyle = zebra ? .numberZebra : .number
            let centerStyle: CellStyle = zebra ? .centerZebra : .center
            let mutedStyle: CellStyle = zebra ? .mutedCenterZebra : .mutedCenter

            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(r)", row.title, style: boldStyle)
            xml += inlineStringCell("B\(r)", row.planDetails.isEmpty ? "—" : row.planDetails, style: row.planDetails.isEmpty ? mutedStyle : textStyle)
            xml += inlineStringCell("C\(r)", row.status, style: statusCellStyle(for: row.status))
            xml += inlineStringCell("D\(r)", row.isRecurring ? "Recurring" : "One-time", style: centerStyle)
            xml += numberCell("E\(r)", row.activeAmount, style: numStyle)
            xml += inlineStringCell("F\(r)", row.activeCurrency, style: centerStyle)
            if let conv = row.convertedAmount {
                xml += numberCell("G\(r)", conv, style: numStyle)
            } else {
                xml += inlineStringCell("G\(r)", "—", style: mutedStyle)
            }
            if row.statusBucket == .active && row.isRecurring {
                xml += numberCell("H\(r)", row.monthlyMainEquivalent, style: numStyle)
                xml += numberCell("I\(r)", row.yearlyMainEquivalent, style: numStyle)
            } else {
                xml += inlineStringCell("H\(r)", "—", style: mutedStyle)
                xml += inlineStringCell("I\(r)", "—", style: mutedStyle)
            }
            xml += inlineStringCell("J\(r)", row.billingCycleDisplay, style: centerStyle)
            xml += inlineStringCell("K\(r)", row.startDateDisplay, style: centerStyle)
            xml += inlineStringCell("L\(r)", row.dueDateDisplay, style: centerStyle)
            xml += inlineStringCell("M\(r)", row.endDateDisplay ?? "—", style: row.endDateDisplay == nil ? mutedStyle : centerStyle)
            xml += inlineStringCell("N\(r)", row.paidThroughDisplay ?? "—", style: row.paidThroughDisplay == nil ? mutedStyle : centerStyle)
            xml += inlineStringCell("O\(r)", row.categoryName, style: textStyle)
            xml += inlineStringCell("P\(r)", row.paymentMethodDisplay, style: textStyle)
            xml += inlineStringCell("Q\(r)", row.website.isEmpty ? "—" : row.website, style: row.website.isEmpty ? mutedStyle : textStyle)
            xml += inlineStringCell("R\(r)", row.notes.isEmpty ? "—" : row.notes, style: row.notes.isEmpty ? mutedStyle : textStyle)
            xml += inlineStringCell("S\(r)", row.createdAtDisplay, style: centerStyle)
            xml += "</row>"
        }

        // Totals footer row
        let totalRow = snapshot.rows.count + 6
        xml += #"<row r="\#(totalRow)" ht="27" customHeight="1">"#
        xml += inlineStringCell("A\(totalRow)", "Estimated Active Recurring Totals (\(main))", style: .totalLabel)
        for c in 1..<5 { xml += inlineStringCell("\(columnLetter(c))\(totalRow)", "", style: .totalLabel) }
        xml += inlineStringCell("F\(totalRow)", main, style: .totalCenter)
        xml += inlineStringCell("G\(totalRow)", "", style: .totalLabel)
        xml += numberCell("H\(totalRow)", snapshot.monthlyTotal, style: .totalNumber)
        xml += numberCell("I\(totalRow)", snapshot.yearlyTotal, style: .totalNumber)
        for c in 9..<headers.count { xml += inlineStringCell("\(columnLetter(c))\(totalRow)", "", style: .totalLabel) }
        xml += "</row>"

        xml += "</sheetData>"
        if !snapshot.rows.isEmpty {
            let lastDataRow = snapshot.rows.count + 4
            xml += #"<autoFilter ref="A4:\#(lastCol)\#(lastDataRow)"/>"#
        }
        xml += #"<mergeCells count="2"><mergeCell ref="A1:\#(lastCol)1"/><mergeCell ref="A2:\#(lastCol)2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    private static func buildAllPayablesSummarySheetXML(_ snapshot: AllPayablesExportSnapshot) -> String {
        let main = snapshot.mainCurrency
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView workbookViewId="0"/></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        <col min="1" max="1" width="32.0" customWidth="1"/>
        <col min="2" max="2" width="14.0" customWidth="1"/>
        <col min="3" max="3" width="22.0" customWidth="1"/>
        <col min="4" max="4" width="22.0" customWidth="1"/>
        <col min="5" max="5" width="16.0" customWidth="1"/>
        </cols>
        <sheetData>
        """

        // Banner
        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "Payables Executive Summary", style: .bannerTitle)
        for c in 1..<5 { xml += inlineStringCell("\(columnLetter(c))1", "", style: .bannerTitle) }
        xml += "</row>"

        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", "Exported \(snapshot.exportDateDisplay)  ·  Default Currency: \(main)", style: .bannerSubtitle)
        for c in 1..<5 { xml += inlineStringCell("\(columnLetter(c))2", "", style: .bannerSubtitle) }
        xml += "</row>"

        xml += #"<row r="3" ht="12" customHeight="1"/>"#

        // Overview Table
        xml += #"<row r="4" ht="26" customHeight="1">"#
        xml += inlineStringCell("A4", "Overview Metric", style: .tableHeader)
        xml += inlineStringCell("B4", "Value", style: .tableHeaderRight)
        xml += "</row>"

        let overviewItems: [(label: String, numeric: Double, isCurrency: Bool)] = [
            ("Total Payables", Double(snapshot.rows.count), false),
            ("Active Payables", Double(snapshot.activeRows.count), false),
            ("Paused Payables", Double(snapshot.pausedRows.count), false),
            ("Finished Payables", Double(snapshot.finishedRows.count), false),
            ("Estimated Monthly Spend (\(main))", snapshot.monthlyTotal, true),
            ("Estimated Yearly Spend (\(main))", snapshot.yearlyTotal, true)
        ]

        for (idx, item) in overviewItems.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            if item.isCurrency {
                xml += inlineStringCell("A\(r)", item.label, style: .totalLabel)
                xml += numberCell("B\(r)", item.numeric, style: .totalNumber)
            } else {
                xml += inlineStringCell("A\(r)", item.label, style: zebra ? .textZebra : .text)
                xml += inlineStringCell("B\(r)", "\(Int(item.numeric))", style: zebra ? .centerZebra : .center)
            }
            xml += "</row>"
        }

        // Category Breakdown Section
        var cursorRow = 13
        xml += #"<row r="\#(cursorRow)" ht="26" customHeight="1">"#
        xml += inlineStringCell("A\(cursorRow)", "Category (Active)", style: .tableHeader)
        xml += inlineStringCell("B\(cursorRow)", "Count", style: .tableHeader)
        xml += inlineStringCell("C\(cursorRow)", "Monthly (\(main))", style: .tableHeaderRight)
        xml += inlineStringCell("D\(cursorRow)", "Yearly (\(main))", style: .tableHeaderRight)
        xml += inlineStringCell("E\(cursorRow)", "Share", style: .tableHeaderRight)
        xml += "</row>"
        cursorRow += 1

        for (idx, cat) in snapshot.categoryBreakdown.enumerated() {
            let zebra = (idx % 2) == 1
            xml += #"<row r="\#(cursorRow)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(cursorRow)", cat.name, style: zebra ? .textBoldZebra : .textBold)
            xml += inlineStringCell("B\(cursorRow)", "\(cat.count)", style: zebra ? .centerZebra : .center)
            xml += numberCell("C\(cursorRow)", cat.monthlyTotal, style: zebra ? .numberZebra : .number)
            xml += numberCell("D\(cursorRow)", cat.yearlyTotal, style: zebra ? .numberZebra : .number)
            xml += numberCell("E\(cursorRow)", cat.sharePercentage, style: zebra ? .percentZebra : .percent)
            xml += "</row>"
            cursorRow += 1
        }

        xml += #"<row r="\#(cursorRow)" ht="26" customHeight="1">"#
        xml += inlineStringCell("A\(cursorRow)", "Total Active Recurring", style: .totalLabel)
        xml += inlineStringCell("B\(cursorRow)", "\(snapshot.activeRows.count)", style: .totalCenter)
        xml += numberCell("C\(cursorRow)", snapshot.monthlyTotal, style: .totalNumber)
        xml += numberCell("D\(cursorRow)", snapshot.yearlyTotal, style: .totalNumber)
        xml += numberCell("E\(cursorRow)", snapshot.monthlyTotal > 0 ? 100.0 : 0.0, style: .totalPercent)
        xml += "</row>"

        // Payment Method Breakdown Section
        cursorRow += 2
        xml += #"<row r="\#(cursorRow)" ht="26" customHeight="1">"#
        xml += inlineStringCell("A\(cursorRow)", "Payment Method (Active)", style: .tableHeader)
        xml += inlineStringCell("B\(cursorRow)", "Count", style: .tableHeader)
        xml += inlineStringCell("C\(cursorRow)", "Monthly (\(main))", style: .tableHeaderRight)
        xml += inlineStringCell("D\(cursorRow)", "Yearly (\(main))", style: .tableHeaderRight)
        xml += inlineStringCell("E\(cursorRow)", "Share", style: .tableHeaderRight)
        xml += "</row>"
        cursorRow += 1

        for (idx, method) in snapshot.paymentMethodBreakdown.enumerated() {
            let zebra = (idx % 2) == 1
            xml += #"<row r="\#(cursorRow)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(cursorRow)", method.name, style: zebra ? .textBoldZebra : .textBold)
            xml += inlineStringCell("B\(cursorRow)", "\(method.count)", style: zebra ? .centerZebra : .center)
            xml += numberCell("C\(cursorRow)", method.monthlyTotal, style: zebra ? .numberZebra : .number)
            xml += numberCell("D\(cursorRow)", method.yearlyTotal, style: zebra ? .numberZebra : .number)
            xml += numberCell("E\(cursorRow)", method.sharePercentage, style: zebra ? .percentZebra : .percent)
            xml += "</row>"
            cursorRow += 1
        }

        xml += "</sheetData>"
        xml += #"<mergeCells count="2"><mergeCell ref="A1:E1"/><mergeCell ref="A2:E2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    private static func buildAllPayablesPriceHistorySheetXML(_ snapshot: AllPayablesExportSnapshot) -> String {
        let main = snapshot.mainCurrency
        let headers = ["Payable", "Effective Date (ISO)", "Display Date", "Status", "Amount", "Currency", "Converted (\(main))"]
        let lastCol = columnLetter(headers.count - 1)

        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView workbookViewId="0">
        <pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>
        </sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        <col min="1" max="1" width="26.0" customWidth="1"/>
        <col min="2" max="2" width="20.0" customWidth="1"/>
        <col min="3" max="3" width="20.0" customWidth="1"/>
        <col min="4" max="4" width="15.0" customWidth="1"/>
        <col min="5" max="5" width="16.0" customWidth="1"/>
        <col min="6" max="6" width="12.0" customWidth="1"/>
        <col min="7" max="7" width="20.0" customWidth="1"/>
        </cols>
        <sheetData>
        """

        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "Price History Across Payables", style: .bannerTitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))1", "", style: .bannerTitle) }
        xml += "</row>"

        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", "Recorded Segments: \(snapshot.priceHistoryRows.count)  ·  Default Currency: \(main)", style: .bannerSubtitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))2", "", style: .bannerSubtitle) }
        xml += "</row>"

        xml += #"<row r="3" ht="10" customHeight="1"/>"#

        xml += #"<row r="4" ht="26" customHeight="1">"#
        for (idx, h) in headers.enumerated() {
            let style: CellStyle = (idx == 4 || idx == 6) ? .tableHeaderRight : .tableHeader
            xml += inlineStringCell("\(columnLetter(idx))4", h, style: style)
        }
        xml += "</row>"

        for (idx, item) in snapshot.priceHistoryRows.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(r)", item.payableTitle, style: zebra ? .textBoldZebra : .textBold)
            xml += inlineStringCell("B\(r)", item.effectiveDateIso, style: zebra ? .centerZebra : .center)
            xml += inlineStringCell("C\(r)", item.displayDate, style: zebra ? .textZebra : .text)
            xml += inlineStringCell("D\(r)", item.status, style: priceStatusStyle(item.status))
            xml += numberCell("E\(r)", item.amount, style: zebra ? .numberZebra : .number)
            xml += inlineStringCell("F\(r)", item.currency, style: zebra ? .centerZebra : .center)
            if let conv = item.convertedAmount {
                xml += numberCell("G\(r)", conv, style: zebra ? .numberZebra : .number)
            } else {
                xml += inlineStringCell("G\(r)", "—", style: zebra ? .mutedCenterZebra : .mutedCenter)
            }
            xml += "</row>"
        }

        xml += "</sheetData>"
        xml += #"<mergeCells count="2"><mergeCell ref="A1:\#(lastCol)1"/><mergeCell ref="A2:\#(lastCol)2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    // MARK: - Single Payable Sheets

    private enum OverviewValue {
        case text(String)
        case status(String)
        case number(Double)
        case count(Int)
        case emphasizedNumber(Double)
    }

    private static func buildSingleOverviewSheetXML(_ snapshot: SinglePayableExportSnapshot) -> String {
        let payload = snapshot.payload
        let p = payload.payable
        let s = payload.summary

        var rows: [(String, OverviewValue)] = [
            ("Title", .text(p.title)),
            ("Plan / Details", .text(p.planType)),
            ("Status", .status(p.status)),
            ("Billing Type", .text(p.isRecurring ? "Recurring" : "One-time")),
            ("Billing Cycle", .text(p.billingCycle)),
            ("Active Amount (\(p.activeCurrency))", .number(p.activeAmount)),
            ("Active Currency", .text(p.activeCurrency))
        ]

        if abs(p.configuredAmount - p.activeAmount) > 0.0001 || p.configuredCurrency != p.activeCurrency {
            rows.append(("Configured Base Amount (\(p.configuredCurrency))", .number(p.configuredAmount)))
            rows.append(("Configured Currency", .text(p.configuredCurrency)))
        }
        if let conv = p.convertedAmount, let main = p.mainCurrency {
            rows.append(("Converted Amount (\(main))", .number(conv)))
            if let rateDisplay = p.exchangeRateDisplay {
                rows.append(("Exchange Rate", .text(rateDisplay)))
            }
        }
        if let nextLabel = snapshot.nextScheduledPriceLabel, let nextVal = snapshot.nextScheduledPriceValue {
            rows.append(("Scheduled Price Change (\(nextLabel))", .text(nextVal)))
        }

        rows.append(("Start Date", .text(p.subscribedSinceDisplay)))
        rows.append((p.billingScheduleLabel, .text(p.billingScheduleValue)))
        rows.append(("End Date", .text(p.endDateDisplay)))
        if let paidThrough = p.paidThroughDateDisplay {
            rows.append(("Paid Through", .text(paidThrough)))
        }
        if let pausedOn = p.pausedOnDisplay {
            rows.append(("Paused On", .text(pausedOn)))
        }
        if let finishedOn = p.finishedOnDisplay {
            rows.append(("Finished On", .text(finishedOn)))
        }

        rows.append(("Category", .text(p.category)))
        rows.append(("Payment Method", .text(p.paymentMethod.displayLabel)))
        rows.append(("Website", .text(p.website.isEmpty ? "Not provided" : p.website)))
        rows.append(("Notes", .text(p.notes.isEmpty ? "No notes" : p.notes)))
        rows.append(("Created On", .text(p.createdAtDisplay)))
        rows.append(("Last Updated", .text(p.updatedAtDisplay)))

        rows.append(("Total Paid (\(s.totalPaidCurrency))", .emphasizedNumber(s.totalPaid)))
        rows.append(("Paid Payments Count", .count(s.paidCount)))
        if s.unpaidCount > 0 {
            rows.append(("Not Paid Payments Count", .count(s.unpaidCount)))
        }
        rows.append(("Scheduled Payments Count", .count(s.scheduledCount)))
        if s.scheduledCount > 0 || s.unpaidCount > 0 {
            rows.append(("Remaining Balance (\(s.remainingScheduledCurrency))", .number(s.remainingScheduledTotal)))
        }
        if let nativeMonthly = s.nativeMonthlyEquivalent, let nativeYearly = s.nativeYearlyEstimate {
            rows.append(("Monthly Equivalent (\(p.activeCurrency))", .number(nativeMonthly)))
            rows.append(("Yearly Estimate (\(p.activeCurrency))", .number(nativeYearly)))
        }
        if p.activeCurrency != payload.mainCurrency && p.isRecurring {
            rows.append(("Est. Monthly Spend (\(payload.mainCurrency))", .number(s.estimatedMonthlySpend)))
            rows.append(("Est. Yearly Spend (\(payload.mainCurrency))", .number(s.estimatedYearlySpend)))
        }

        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView tabSelected="1" workbookViewId="0"/></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        <col min="1" max="1" width="34.0" customWidth="1"/>
        <col min="2" max="2" width="46.0" customWidth="1"/>
        </cols>
        <sheetData>
        """

        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "\(p.title) — Payable Statement", style: .bannerTitle)
        xml += inlineStringCell("B1", "", style: .bannerTitle)
        xml += "</row>"

        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", "Exported \(snapshot.exportDateDisplay)  ·  Default Currency: \(payload.mainCurrency)", style: .bannerSubtitle)
        xml += inlineStringCell("B2", "", style: .bannerSubtitle)
        xml += "</row>"

        xml += #"<row r="3" ht="10" customHeight="1"/>"#

        xml += #"<row r="4" ht="26" customHeight="1">"#
        xml += inlineStringCell("A4", "Field", style: .tableHeader)
        xml += inlineStringCell("B4", "Value", style: .tableHeader)
        xml += "</row>"

        for (idx, (label, val)) in rows.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            let textStyle: CellStyle = zebra ? .textZebra : .text
            let numStyle: CellStyle = zebra ? .numberZebra : .number

            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            switch val {
            case .text(let str):
                xml += inlineStringCell("A\(r)", label, style: zebra ? .textBoldZebra : .textBold)
                xml += inlineStringCell("B\(r)", str, style: textStyle)
            case .status(let str):
                xml += inlineStringCell("A\(r)", label, style: zebra ? .textBoldZebra : .textBold)
                xml += inlineStringCell("B\(r)", str, style: statusCellStyle(for: str))
            case .number(let num):
                xml += inlineStringCell("A\(r)", label, style: zebra ? .textBoldZebra : .textBold)
                xml += numberCell("B\(r)", num, style: numStyle)
            case .count(let intVal):
                xml += inlineStringCell("A\(r)", label, style: zebra ? .textBoldZebra : .textBold)
                xml += inlineStringCell("B\(r)", "\(intVal)", style: zebra ? .centerZebra : .center)
            case .emphasizedNumber(let num):
                xml += inlineStringCell("A\(r)", label, style: .totalLabel)
                xml += numberCell("B\(r)", num, style: .totalNumber)
            }
            xml += "</row>"
        }

        xml += "</sheetData>"
        xml += #"<mergeCells count="2"><mergeCell ref="A1:B1"/><mergeCell ref="A2:B2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    private static func buildSinglePaymentListSheetXML(_ snapshot: SinglePayableExportSnapshot) -> String {
        let payload = snapshot.payload
        let items = payload.paymentList
        let s = payload.summary

        let headers = [
            "#",
            "Payment Date (ISO)",
            "Display Date",
            "Status",
            "Manual Override",
            "Amount",
            "Currency",
            "Converted (\(payload.mainCurrency))"
        ]
        let lastCol = columnLetter(headers.count - 1)

        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView workbookViewId="0">
        <pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>
        </sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        <col min="1" max="1" width="8.0" customWidth="1"/>
        <col min="2" max="2" width="19.0" customWidth="1"/>
        <col min="3" max="3" width="24.0" customWidth="1"/>
        <col min="4" max="4" width="14.0" customWidth="1"/>
        <col min="5" max="5" width="16.0" customWidth="1"/>
        <col min="6" max="6" width="16.0" customWidth="1"/>
        <col min="7" max="7" width="12.0" customWidth="1"/>
        <col min="8" max="8" width="20.0" customWidth="1"/>
        </cols>
        <sheetData>
        """

        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "\(payload.payable.title) — \(snapshot.planKind.sectionTitle)", style: .bannerTitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))1", "", style: .bannerTitle) }
        xml += "</row>"

        var metaParts = ["Entries: \(items.count)", "Paid: \(s.paidCount)"]
        if s.unpaidCount > 0 { metaParts.append("Not Paid: \(s.unpaidCount)") }
        if s.scheduledCount > 0 { metaParts.append("Scheduled: \(s.scheduledCount)") }
        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", metaParts.joined(separator: "  ·  "), style: .bannerSubtitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))2", "", style: .bannerSubtitle) }
        xml += "</row>"

        xml += #"<row r="3" ht="10" customHeight="1"/>"#

        xml += #"<row r="4" ht="26" customHeight="1">"#
        for (idx, h) in headers.enumerated() {
            let style: CellStyle = (idx == 5 || idx == 7) ? .tableHeaderRight : .tableHeader
            xml += inlineStringCell("\(columnLetter(idx))4", h, style: style)
        }
        xml += "</row>"

        for (idx, item) in items.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            let textStyle: CellStyle = zebra ? .textZebra : .text
            let numStyle: CellStyle = zebra ? .numberZebra : .number
            let centerStyle: CellStyle = zebra ? .centerZebra : .center
            let mutedStyle: CellStyle = zebra ? .mutedCenterZebra : .mutedCenter

            let statusStyle: CellStyle = {
                if item.isPaid { return .statusActive }
                if item.isUnpaid { return .statusAlert }
                return .statusNeutral
            }()

            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(r)", "\(item.installmentNumber)", style: centerStyle)
            xml += inlineStringCell("B\(r)", item.dateIso, style: centerStyle)
            xml += inlineStringCell("C\(r)", item.displayDate, style: textStyle)
            xml += inlineStringCell("D\(r)", item.status, style: statusStyle)
            xml += inlineStringCell("E\(r)", item.isManuallyOverridden ? "Yes" : "—", style: item.isManuallyOverridden ? centerStyle : mutedStyle)
            xml += numberCell("F\(r)", item.amount, style: numStyle)
            xml += inlineStringCell("G\(r)", item.currency, style: centerStyle)
            if let conv = item.convertedAmount {
                xml += numberCell("H\(r)", conv, style: numStyle)
            } else {
                xml += inlineStringCell("H\(r)", "—", style: mutedStyle)
            }
            xml += "</row>"
        }

        // Totals footer
        let totalPaidRow = items.count + 6
        xml += #"<row r="\#(totalPaidRow)" ht="26" customHeight="1">"#
        xml += inlineStringCell("A\(totalPaidRow)", "Total Paid (\(s.paidCount))", style: .totalLabel)
        xml += inlineStringCell("B\(totalPaidRow)", "", style: .totalLabel)
        xml += inlineStringCell("C\(totalPaidRow)", "", style: .totalLabel)
        xml += inlineStringCell("D\(totalPaidRow)", "Paid", style: .totalCenter)
        xml += inlineStringCell("E\(totalPaidRow)", "", style: .totalLabel)
        xml += numberCell("F\(totalPaidRow)", s.totalPaid, style: .totalNumber)
        xml += inlineStringCell("G\(totalPaidRow)", s.totalPaidCurrency, style: .totalCenter)
        xml += inlineStringCell("H\(totalPaidRow)", "", style: .totalLabel)
        xml += "</row>"

        if s.scheduledCount > 0 || s.unpaidCount > 0 {
            let remRow = totalPaidRow + 1
            let remCount = s.scheduledCount + s.unpaidCount
            xml += #"<row r="\#(remRow)" ht="25" customHeight="1">"#
            xml += inlineStringCell("A\(remRow)", "Remaining (\(remCount))", style: .totalLabel)
            xml += inlineStringCell("B\(remRow)", "", style: .totalLabel)
            xml += inlineStringCell("C\(remRow)", "", style: .totalLabel)
            xml += inlineStringCell("D\(remRow)", s.unpaidCount > 0 && s.scheduledCount == 0 ? "Not Paid" : "Remaining", style: .totalCenter)
            xml += inlineStringCell("E\(remRow)", "", style: .totalLabel)
            xml += numberCell("F\(remRow)", s.remainingScheduledTotal, style: .totalNumber)
            xml += inlineStringCell("G\(remRow)", s.remainingScheduledCurrency, style: .totalCenter)
            xml += inlineStringCell("H\(remRow)", "", style: .totalLabel)
            xml += "</row>"
        }

        xml += "</sheetData>"
        if !items.isEmpty {
            let lastDataRow = items.count + 4
            xml += #"<autoFilter ref="A4:\#(lastCol)\#(lastDataRow)"/>"#
        }
        xml += #"<mergeCells count="2"><mergeCell ref="A1:\#(lastCol)1"/><mergeCell ref="A2:\#(lastCol)2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    private static func buildSinglePriceHistorySheetXML(_ snapshot: SinglePayableExportSnapshot) -> String {
        let payload = snapshot.payload
        let items = payload.priceHistory
        let headers = [
            "Effective Date (ISO)",
            "Display Date",
            "Status",
            "Amount",
            "Currency",
            "Converted (\(payload.mainCurrency))",
            "Exchange Rate"
        ]
        let lastCol = columnLetter(headers.count - 1)

        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetViews><sheetView workbookViewId="0">
        <pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>
        </sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="22"/>
        <cols>
        <col min="1" max="1" width="20.0" customWidth="1"/>
        <col min="2" max="2" width="24.0" customWidth="1"/>
        <col min="3" max="3" width="15.0" customWidth="1"/>
        <col min="4" max="4" width="16.0" customWidth="1"/>
        <col min="5" max="5" width="12.0" customWidth="1"/>
        <col min="6" max="6" width="20.0" customWidth="1"/>
        <col min="7" max="7" width="18.0" customWidth="1"/>
        </cols>
        <sheetData>
        """

        xml += #"<row r="1" ht="32" customHeight="1">"#
        xml += inlineStringCell("A1", "\(payload.payable.title) — Price History", style: .bannerTitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))1", "", style: .bannerTitle) }
        xml += "</row>"

        xml += #"<row r="2" ht="21" customHeight="1">"#
        xml += inlineStringCell("A2", "Price Segments: \(items.count)  ·  Default Currency: \(payload.mainCurrency)", style: .bannerSubtitle)
        for c in 1..<headers.count { xml += inlineStringCell("\(columnLetter(c))2", "", style: .bannerSubtitle) }
        xml += "</row>"

        xml += #"<row r="3" ht="10" customHeight="1"/>"#

        xml += #"<row r="4" ht="26" customHeight="1">"#
        for (idx, h) in headers.enumerated() {
            let style: CellStyle = (idx == 3 || idx == 5) ? .tableHeaderRight : .tableHeader
            xml += inlineStringCell("\(columnLetter(idx))4", h, style: style)
        }
        xml += "</row>"

        for (idx, item) in items.enumerated() {
            let r = idx + 5
            let zebra = (idx % 2) == 1
            let textStyle: CellStyle = zebra ? .textZebra : .text
            let numStyle: CellStyle = zebra ? .numberZebra : .number
            let centerStyle: CellStyle = zebra ? .centerZebra : .center
            let mutedStyle: CellStyle = zebra ? .mutedCenterZebra : .mutedCenter

            xml += #"<row r="\#(r)" ht="23" customHeight="1">"#
            xml += inlineStringCell("A\(r)", item.effectiveDateIso, style: centerStyle)
            xml += inlineStringCell("B\(r)", item.displayDate, style: textStyle)
            xml += inlineStringCell("C\(r)", item.status, style: priceStatusStyle(item.status))
            xml += numberCell("D\(r)", item.amount, style: numStyle)
            xml += inlineStringCell("E\(r)", item.currency, style: centerStyle)
            if let conv = item.convertedAmount {
                xml += numberCell("F\(r)", conv, style: numStyle)
            } else {
                xml += inlineStringCell("F\(r)", "—", style: mutedStyle)
            }
            if let rate = item.exchangeRate {
                xml += inlineStringCell("G\(r)", String(format: "%.4f", rate), style: centerStyle)
            } else {
                xml += inlineStringCell("G\(r)", "—", style: mutedStyle)
            }
            xml += "</row>"
        }

        xml += "</sheetData>"
        xml += #"<mergeCells count="2"><mergeCell ref="A1:\#(lastCol)1"/><mergeCell ref="A2:\#(lastCol)2"/></mergeCells>"#
        xml += "</worksheet>"
        return xml
    }

    // MARK: - OOXML Packaging & Helpers

    private static func packageWorkbook(
        sheets: [(name: String, xml: String)],
        timestamp: Date
    ) -> Data {
        var entries: [ZipArchiveEntry] = [
            ZipArchiveEntry(path: "[Content_Types].xml", utf8String: buildContentTypesXML(sheetCount: sheets.count)),
            ZipArchiveEntry(path: "_rels/.rels", utf8String: rootRelsXML),
            ZipArchiveEntry(path: "xl/workbook.xml", utf8String: buildWorkbookXML(sheetNames: sheets.map(\.name))),
            ZipArchiveEntry(path: "xl/_rels/workbook.xml.rels", utf8String: buildWorkbookRelsXML(sheetCount: sheets.count)),
            ZipArchiveEntry(path: "xl/styles.xml", utf8String: stylesXML)
        ]

        for (index, sheet) in sheets.enumerated() {
            entries.append(
                ZipArchiveEntry(path: "xl/worksheets/sheet\(index + 1).xml", utf8String: sheet.xml)
            )
        }

        return MinimalZipWriter.buildArchive(entries: entries, timestamp: timestamp)
    }

    private static func statusCellStyle(for status: String) -> CellStyle {
        switch status {
        case "Active", "Paid": return .statusActive
        case "Paused": return .statusPaused
        case "Overdue", "Not Paid": return .statusAlert
        default: return .statusNeutral
        }
    }

    private static func priceStatusStyle(_ status: String) -> CellStyle {
        switch status {
        case "Current": return .statusActive
        case "Scheduled": return .statusPaused
        default: return .statusNeutral
        }
    }

    private static func columnLetter(_ zeroBasedIndex: Int) -> String {
        var n = zeroBasedIndex
        var chars: [Character] = []
        while n >= 0 {
            let scalar = UnicodeScalar(65 + (n % 26))!
            chars.append(Character(scalar))
            n = (n / 26) - 1
        }
        return String(chars.reversed())
    }

    private static func xmlEscape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result.append("&amp;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            case "\"": result.append("&quot;")
            case "'": result.append("&apos;")
            case "\n", "\r", "\t": result.append(" ")
            default:
                if scalar.value >= 0x20 {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    private static func inlineStringCell(_ ref: String, _ value: String, style: CellStyle) -> String {
        let escaped = xmlEscape(value)
        let preserve = (value.hasPrefix(" ") || value.hasSuffix(" ")) ? #" xml:space="preserve""# : ""
        return #"<c r="\#(ref)" s="\#(style.rawValue)" t="inlineStr"><is><t\#(preserve)>\#(escaped)</t></is></c>"#
    }

    private static func numberCell(_ ref: String, _ value: Double, style: CellStyle) -> String {
        let safe = value.isFinite ? value : 0.0
        return #"<c r="\#(ref)" s="\#(style.rawValue)" t="n"><v>\#(String(format: "%.2f", safe))</v></c>"#
    }

    private static func formatPlainNumber(_ value: Double) -> String {
        let safe = value.isFinite ? value : 0.0
        return String(format: "%.2f", safe)
    }

    private static func buildContentTypesXML(sheetCount: Int) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
        """
        for i in 1...sheetCount {
            xml += #"<Override PartName="/xl/worksheets/sheet\#(i).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
        }
        xml += "</Types>"
        return xml
    }

    private static let rootRelsXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
    </Relationships>
    """

    private static func buildWorkbookXML(sheetNames: [String]) -> String {
        let forbidden = CharacterSet(charactersIn: "\\/?*[]:")
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>
        """
        for (idx, rawName) in sheetNames.enumerated() {
            let cleaned = rawName
                .components(separatedBy: forbidden)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = cleaned.isEmpty ? "Sheet\(idx + 1)" : String(cleaned.prefix(31))
            let id = idx + 1
            xml += #"<sheet name="\#(xmlEscape(finalName))" sheetId="\#(id)" r:id="rId\#(id)"/>"#
        }
        xml += "</sheets></workbook>"
        return xml
    }

    private static func buildWorkbookRelsXML(sheetCount: Int) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        """
        for i in 1...sheetCount {
            xml += #"<Relationship Id="rId\#(i)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet\#(i).xml"/>"#
        }
        xml += #"<Relationship Id="rId\#(sheetCount + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>"#
        xml += "</Relationships>"
        return xml
    }

    /// Apple-minimal stylesheet: Helvetica Neue, Graphite headers, soft #F5F5F7 neutral bands,
    /// subtle #E5E5EA hairlines, and refined semantic status fills.
    private static let stylesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
    <numFmts count="2">
    <numFmt numFmtId="164" formatCode="#,##0.00"/>
    <numFmt numFmtId="165" formatCode="0.0&quot;%&quot;"/>
    </numFmts>
    <fonts count="10">
    <font><sz val="11"/><color rgb="FF1D1D1F"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="15"/><color rgb="FF1D1D1F"/><name val="Helvetica Neue"/></font>
    <font><sz val="10"/><color rgb="FF6E6E73"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="11"/><color rgb="FF1D1D1F"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="10"/><color rgb="FF147D3F"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="10"/><color rgb="FFB45309"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="10"/><color rgb="FFC81E1E"/><name val="Helvetica Neue"/></font>
    <font><b/><sz val="10"/><color rgb="FF48484A"/><name val="Helvetica Neue"/></font>
    <font><sz val="10"/><color rgb="FF8E8E93"/><name val="Helvetica Neue"/></font>
    </fonts>
    <fills count="9">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF1D1D1F"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFAFAFC"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF5F5F7"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE8F8EE"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFFF4E0"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEECEC"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF2F2F7"/><bgColor indexed="64"/></patternFill></fill>
    </fills>
    <borders count="4">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
    <left style="thin"><color rgb="FFE5E5EA"/></left>
    <right style="thin"><color rgb="FFE5E5EA"/></right>
    <top style="thin"><color rgb="FFE5E5EA"/></top>
    <bottom style="thin"><color rgb="FFE5E5EA"/></bottom>
    <diagonal/>
    </border>
    <border>
    <left/><right/>
    <top style="thin"><color rgb="FF1D1D1F"/></top>
    <bottom style="medium"><color rgb="FF1D1D1F"/></bottom>
    <diagonal/>
    </border>
    <border>
    <left/><right/><top/>
    <bottom style="thin"><color rgb="FFD1D1D6"/></bottom>
    <diagonal/>
    </border>
    </borders>
    <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
    <cellXfs count="26">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="2" fillId="4" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center" indent="1"/></xf>
    <xf numFmtId="0" fontId="3" fillId="4" borderId="3" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" indent="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1" indent="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="4" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="9" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="9" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="4" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="164" fontId="4" fillId="4" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="4" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="165" fontId="4" fillId="4" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="0" fontId="5" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="6" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="7" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="8" fillId="8" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    </cellXfs>
    </styleSheet>
    """
}
