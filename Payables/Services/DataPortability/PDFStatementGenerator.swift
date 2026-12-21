//
//  PDFStatementGenerator.swift
//  Payables
//
//  Renders minimal, Apple-inspired editorial A4 PDF statements for both
//  All Payables (from Settings -> Backup & Restore) and a Single Payable
//  (from PayableDetailView).
//

import CoreGraphics
import Foundation

public nonisolated enum PDFStatementGenerator {

    // MARK: - Shared Typography Styles

    private static let mastheadWordmark = PDFTextStyle(size: 8.5, weight: .bold, color: .inkPrimary, tracking: 1.4)
    private static let mastheadSubtitle = PDFTextStyle(size: 8.5, weight: .medium, color: .inkMuted, tracking: 0.6)
    private static let mastheadRight = PDFTextStyle(size: 8.5, weight: .regular, color: .inkMuted, alignment: .right)

    private static let documentTitle = PDFTextStyle(size: 21, weight: .bold, color: .inkPrimary, tracking: -0.3)
    private static let documentSubtitle = PDFTextStyle(size: 9.5, weight: .regular, color: .inkSecondary)

    private static let kpiLabel = PDFTextStyle(size: 7.2, weight: .semibold, color: .inkMuted, tracking: 0.7)
    private static let kpiValue = PDFTextStyle(size: 13.5, weight: .bold, color: .inkPrimary, monospacedDigits: true)
    private static let kpiSub = PDFTextStyle(size: 7.8, weight: .regular, color: .inkMuted, monospacedDigits: true)

    private static let sectionTitle = PDFTextStyle(size: 11.5, weight: .semibold, color: .inkPrimary, tracking: -0.1)
    private static let sectionMetaRight = PDFTextStyle(size: 8.2, weight: .medium, color: .inkMuted, alignment: .right, monospacedDigits: true)

    private static let tableHeader = PDFTextStyle(size: 7.4, weight: .semibold, color: .inkSecondary, tracking: 0.5)
    private static let tableHeaderRight = PDFTextStyle(size: 7.4, weight: .semibold, color: .inkSecondary, alignment: .right, tracking: 0.5)

    private static let cellBold = PDFTextStyle(size: 9.0, weight: .semibold, color: .inkPrimary)
    private static let cellRegular = PDFTextStyle(size: 8.6, weight: .regular, color: .inkSecondary)
    private static let cellMuted = PDFTextStyle(size: 7.6, weight: .regular, color: .inkMuted)
    private static let cellAmountRight = PDFTextStyle(size: 9.0, weight: .semibold, color: .inkPrimary, alignment: .right, monospacedDigits: true)
    private static let cellSubRight = PDFTextStyle(size: 7.8, weight: .regular, color: .inkMuted, alignment: .right, monospacedDigits: true)

    private static let fieldLabel = PDFTextStyle(size: 7.2, weight: .semibold, color: .inkMuted, tracking: 0.6)
    private static let fieldValue = PDFTextStyle(size: 9.3, weight: .medium, color: .inkPrimary)
    private static let fieldAmountValue = PDFTextStyle(size: 9.3, weight: .medium, color: .inkPrimary, monospacedDigits: true)
    private static let bodyText = PDFTextStyle(size: 9.0, weight: .regular, color: .inkSecondary)

    private static let footerLeft = PDFTextStyle(size: 7.8, weight: .regular, color: .inkMuted)
    private static let footerRight = PDFTextStyle(size: 7.8, weight: .medium, color: .inkMuted, alignment: .right, monospacedDigits: true)

    // =========================================================================
    // MARK: - 1. All Payables PDF Statement
    // =========================================================================

    public static func generateAllPayablesPDF(from snapshot: AllPayablesExportSnapshot) -> Data {
        PDFStatementCanvas.render(
            title: "Payables Statement — \(snapshot.exportDateDisplay)",
            margin: 36,
            footer: { canvas, page, total in
                canvas.drawLine(
                    fromX: canvas.margin,
                    y: canvas.footerTopY,
                    toX: canvas.pageWidth - canvas.margin,
                    y: canvas.footerTopY
                )
                canvas.drawText(
                    "Payables  ·  Personal Finance Statement",
                    x: canvas.margin,
                    baselineY: canvas.footerTopY + 14,
                    style: footerLeft
                )
                canvas.drawText(
                    "Page \(page) of \(total)",
                    x: canvas.pageWidth - canvas.margin,
                    baselineY: canvas.footerTopY + 14,
                    style: footerRight
                )
            }
        ) { canvas in
            let margin = canvas.margin
            let contentW = canvas.contentWidth

            // 1. Minimal Editorial Masthead
            canvas.drawText("PAYABLES", x: margin, baselineY: canvas.cursorY + 9, style: mastheadWordmark)
            let wordmarkW = canvas.measureTextWidth("PAYABLES", style: mastheadWordmark)
            canvas.drawText("  ·  STATEMENT", x: margin + wordmarkW, baselineY: canvas.cursorY + 9, style: mastheadSubtitle)
            canvas.drawText(snapshot.exportDateDisplay, x: margin + contentW, baselineY: canvas.cursorY + 9, style: mastheadRight)
            canvas.cursorY += 16
            canvas.drawLine(fromX: margin, y: canvas.cursorY, toX: margin + contentW, y: canvas.cursorY, color: .inkPrimary, lineWidth: 1.0)
            canvas.cursorY += 20

            // Title & Meta
            canvas.drawText("Payables Statement", x: margin, baselineY: canvas.cursorY + 15, style: documentTitle)
            canvas.cursorY += 25
            let metaLine = "Default Currency: \(snapshot.mainCurrency)  ·  \(snapshot.rows.count) \(snapshot.rows.count == 1 ? "Payable" : "Payables") (\(snapshot.activeRows.count) Active, \(snapshot.pausedRows.count) Paused, \(snapshot.finishedRows.count) Finished)"
            canvas.drawText(metaLine, x: margin, baselineY: canvas.cursorY + 8, style: documentSubtitle)
            canvas.cursorY += 24

            // 2. Executive KPI Cards (4-across minimal Apple cards)
            let kpiGap: CGFloat = 9
            let kpiW = (contentW - (kpiGap * 3)) / 4.0
            let kpiH: CGFloat = 56
            let activeShareSub = snapshot.pausedRows.isEmpty && snapshot.finishedRows.isEmpty
                ? "All active"
                : "\(snapshot.pausedRows.count) paused · \(snapshot.finishedRows.count) finished"

            let kpis: [(label: String, value: String, sub: String)] = [
                ("TOTAL PAYABLES", "\(snapshot.rows.count)", "\(snapshot.categoryBreakdown.count) active categories"),
                ("ACTIVE", "\(snapshot.activeRows.count)", activeShareSub),
                ("EST. MONTHLY", snapshot.formattedMonthlyTotal, "Active recurring (\(snapshot.mainCurrency))"),
                ("EST. YEARLY", snapshot.formattedYearlyTotal, "12-month projection")
            ]

            for (idx, kpi) in kpis.enumerated() {
                let left = margin + CGFloat(idx) * (kpiW + kpiGap)
                let rect = CGRect(x: left, y: canvas.cursorY, width: kpiW, height: kpiH)
                canvas.drawCard(rect, radius: 9, fill: .surfaceSoft, stroke: .hairline, lineWidth: 0.6)
                canvas.drawText(kpi.label, x: left + 10, baselineY: canvas.cursorY + 15, style: kpiLabel, maxWidth: kpiW - 20)
                canvas.drawText(kpi.value, x: left + 10, baselineY: canvas.cursorY + 34, style: kpiValue, maxWidth: kpiW - 20)
                canvas.drawText(kpi.sub, x: left + 10, baselineY: canvas.cursorY + 47, style: kpiSub, maxWidth: kpiW - 20)
            }
            canvas.cursorY += kpiH + 22

            // 3. Spending by Category Overview (when active recurring spend exists)
            let activeCategories = snapshot.categoryBreakdown.filter { $0.monthlyTotal > 0.001 }
            if !activeCategories.isEmpty {
                let shownCategories = Array(activeCategories.prefix(6))
                let rowH: CGFloat = 20
                let cardH = 14 + CGFloat(shownCategories.count) * rowH + 8
                canvas.ensureSpace(cardH + 26)

                canvas.drawText("Monthly Spend by Category", x: margin, baselineY: canvas.cursorY + 10, style: sectionTitle)
                canvas.drawText(
                    "\(snapshot.formattedMonthlyTotal) / mo",
                    x: margin + contentW,
                    baselineY: canvas.cursorY + 10,
                    style: sectionMetaRight
                )
                canvas.cursorY += 18

                let boxRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: cardH)
                canvas.drawCard(boxRect, radius: 9, fill: .white, stroke: .hairline, lineWidth: 0.65)

                var rowY = canvas.cursorY + 11
                let nameColW: CGFloat = 135
                let barStartX = margin + 12 + nameColW + 8
                let barMaxW: CGFloat = 195
                let amountRightX = margin + contentW - 56
                let pctRightX = margin + contentW - 12

                for cat in shownCategories {
                    let barY = rowY + 3
                    let fraction = max(0.03, min(1.0, CGFloat(cat.sharePercentage / 100.0)))
                    canvas.drawText(
                        "\(cat.name) (\(cat.count))",
                        x: margin + 12,
                        baselineY: rowY + 9,
                        style: cellRegular,
                        maxWidth: nameColW
                    )
                    // Track + fill bar
                    canvas.fillRoundedRect(
                        CGRect(x: barStartX, y: barY, width: barMaxW, height: 6),
                        radius: 3,
                        color: .surfaceSoft
                    )
                    canvas.fillRoundedRect(
                        CGRect(x: barStartX, y: barY, width: max(6, barMaxW * fraction), height: 6),
                        radius: 3,
                        color: .inkPrimary
                    )
                    canvas.drawText(cat.formattedMonthlyTotal, x: amountRightX, baselineY: rowY + 9, style: cellAmountRight, maxWidth: 96)
                    canvas.drawText(
                        String(format: "%.0f%%", cat.sharePercentage),
                        x: pctRightX,
                        baselineY: rowY + 9,
                        style: cellSubRight,
                        maxWidth: 40
                    )
                    rowY += rowH
                }

                canvas.cursorY += cardH + 22
            }

            // 4. Grouped Payables Directory Tables
            // Geometry across 523pt contentWidth (595 - 72):
            let colPayableW: CGFloat = 152
            let colAmountW: CGFloat = 72
            let colCycleW: CGFloat = 52
            let colDueW: CGFloat = 70
            let colCategoryW: CGFloat = 84
            let colMethodW = contentW - colPayableW - colAmountW - colCycleW - colDueW - colCategoryW // 93pt

            let colAmountRightX = margin + colPayableW + colAmountW - 6
            let colCycleX = margin + colPayableW + colAmountW + 6
            let colDueX = colCycleX + colCycleW
            let colCategoryX = colDueX + colDueW
            let colMethodX = colCategoryX + colCategoryW

            func drawDirectoryTableHeader(_ c: PDFStatementCanvas) {
                let headerH: CGFloat = 22
                c.fillRoundedRect(CGRect(x: margin, y: c.cursorY, width: contentW, height: headerH), radius: 5, color: .surfaceSoft)
                let ty = c.cursorY + 13.5
                c.drawText("PAYABLE", x: margin + 8, baselineY: ty, style: tableHeader)
                c.drawText("AMOUNT", x: colAmountRightX, baselineY: ty, style: tableHeaderRight)
                c.drawText("CYCLE", x: colCycleX, baselineY: ty, style: tableHeader)
                c.drawText("DUE / DATE", x: colDueX, baselineY: ty, style: tableHeader)
                c.drawText("CATEGORY", x: colCategoryX, baselineY: ty, style: tableHeader)
                c.drawText("METHOD", x: colMethodX, baselineY: ty, style: tableHeader)
                c.drawLine(fromX: margin, y: c.cursorY + headerH, toX: margin + contentW, y: c.cursorY + headerH, color: .hairline, lineWidth: 0.75)
                c.cursorY += headerH + 2
            }

            func drawStatusGroup(title: String, dotColor: PDFColor, rows: [AllPayablesExportRow], monthlySubtotalFormatted: String?) {
                guard !rows.isEmpty else { return }
                canvas.ensureSpace(64)

                canvas.drawCircle(centerX: margin + 4.5, centerY: canvas.cursorY + 6.5, radius: 3.5, color: dotColor)
                canvas.drawText("\(title) (\(rows.count))", x: margin + 14, baselineY: canvas.cursorY + 10.5, style: sectionTitle)

                if let monthlySubtotalFormatted {
                    canvas.drawText("\(monthlySubtotalFormatted) / mo", x: margin + contentW, baselineY: canvas.cursorY + 10.5, style: sectionMetaRight)
                }
                canvas.cursorY += 18

                drawDirectoryTableHeader(canvas)

                for (idx, row) in rows.enumerated() {
                    var metaParts: [String] = []
                    if row.status == "Overdue" { metaParts.append("Overdue") }
                    if !row.planDetails.isEmpty { metaParts.append(row.planDetails) }
                    if let end = row.endDateDisplay { metaParts.append("Ends \(end)") }
                    if !row.website.isEmpty { metaParts.append(row.website) }
                    if !row.notes.isEmpty { metaParts.append("Note: \(row.notes)") }
                    let subLine = metaParts.joined(separator: "  ·  ")
                    let hasSubLine = !subLine.isEmpty || row.formattedConvertedAmount != nil
                    let rowH: CGFloat = hasSubLine ? 34 : 23

                    canvas.ensureSpace(rowH + 2, onNewPage: drawDirectoryTableHeader)

                    if (idx % 2) == 1 {
                        canvas.fillRect(CGRect(x: margin, y: canvas.cursorY, width: contentW, height: rowH), color: .surfaceZebra)
                    }

                    let primaryY = canvas.cursorY + 14.5
                    let titleStyle = row.status == "Overdue"
                        ? PDFTextStyle(size: 9.0, weight: .semibold, color: .alertFg)
                        : cellBold
                    let dueStyle = row.status == "Overdue"
                        ? PDFTextStyle(size: 8.4, weight: .semibold, color: .alertFg)
                        : cellRegular

                    canvas.drawText(row.title, x: margin + 8, baselineY: primaryY, style: titleStyle, maxWidth: colPayableW - 12)
                    canvas.drawText(row.formattedAmount, x: colAmountRightX, baselineY: primaryY, style: cellAmountRight, maxWidth: colAmountW - 6)
                    canvas.drawText(row.billingCycleDisplay, x: colCycleX, baselineY: primaryY, style: cellRegular, maxWidth: colCycleW - 5)
                    canvas.drawText(row.dueDateDisplay, x: colDueX, baselineY: primaryY, style: dueStyle, maxWidth: colDueW - 5)
                    canvas.drawText(row.categoryName, x: colCategoryX, baselineY: primaryY, style: cellRegular, maxWidth: colCategoryW - 5)
                    canvas.drawText(row.paymentMethodDisplay, x: colMethodX, baselineY: primaryY, style: cellRegular, maxWidth: colMethodW - 4)

                    if hasSubLine {
                        let subY = canvas.cursorY + 26.5
                        if !subLine.isEmpty {
                            canvas.drawText(
                                subLine,
                                x: margin + 8,
                                baselineY: subY,
                                style: cellMuted,
                                maxWidth: row.formattedConvertedAmount != nil ? (colPayableW - 12) : (contentW - 16)
                            )
                        }
                        if let conv = row.formattedConvertedAmount {
                            canvas.drawText("≈ \(conv)", x: colAmountRightX, baselineY: subY, style: cellSubRight, maxWidth: colAmountW - 6)
                        }
                    }

                    canvas.drawLine(
                        fromX: margin,
                        y: canvas.cursorY + rowH,
                        toX: margin + contentW,
                        y: canvas.cursorY + rowH,
                        color: .hairline,
                        lineWidth: 0.55
                    )
                    canvas.cursorY += rowH
                }

                canvas.cursorY += 20
            }

            if snapshot.rows.isEmpty {
                let emptyRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: 48)
                canvas.drawCard(emptyRect, radius: 9, fill: .surfaceSoft, stroke: .hairline)
                canvas.drawText("No payables recorded yet.", x: margin + 14, baselineY: canvas.cursorY + 27, style: bodyText)
            } else {
                drawStatusGroup(
                    title: "Active",
                    dotColor: .activeFg,
                    rows: snapshot.activeRows,
                    monthlySubtotalFormatted: snapshot.monthlyTotal > 0.001 ? snapshot.formattedMonthlyTotal : nil
                )
                drawStatusGroup(title: "Paused", dotColor: .pausedFg, rows: snapshot.pausedRows, monthlySubtotalFormatted: nil)
                drawStatusGroup(title: "Finished", dotColor: .neutralFg, rows: snapshot.finishedRows, monthlySubtotalFormatted: nil)
            }
        }
    }

    // =========================================================================
    // MARK: - 2. Single Payable PDF Statement
    // =========================================================================

    public static func generateSinglePayablePDF(from snapshot: SinglePayableExportSnapshot) -> Data {
        let payload = snapshot.payload
        let p = payload.payable
        let summary = payload.summary
        let rawBrand = PDFColor(hex: snapshot.accentHex)
        let brandAccent = rawBrand.printLegibleAccent

        return PDFStatementCanvas.render(
            title: "\(p.title) — Payables Statement",
            footer: { canvas, page, total in
                canvas.drawLine(
                    fromX: canvas.margin,
                    y: canvas.footerTopY,
                    toX: canvas.pageWidth - canvas.margin,
                    y: canvas.footerTopY
                )
                canvas.drawText(
                    "Payables  ·  \(p.title) Statement",
                    x: canvas.margin,
                    baselineY: canvas.footerTopY + 14,
                    style: footerLeft,
                    maxWidth: canvas.contentWidth - 110
                )
                canvas.drawText(
                    "Page \(page) of \(total)",
                    x: canvas.pageWidth - canvas.margin,
                    baselineY: canvas.footerTopY + 14,
                    style: footerRight
                )
            }
        ) { canvas in
            let margin = canvas.margin
            let contentW = canvas.contentWidth

            // 1. Minimal Top Editorial Masthead
            canvas.drawText("PAYABLES", x: margin, baselineY: canvas.cursorY + 9, style: mastheadWordmark)
            let wordmarkW = canvas.measureTextWidth("PAYABLES", style: mastheadWordmark)
            canvas.drawText("  ·  PAYABLE STATEMENT", x: margin + wordmarkW, baselineY: canvas.cursorY + 9, style: mastheadSubtitle)
            canvas.drawText("Exported \(snapshot.exportDateDisplay)", x: margin + contentW, baselineY: canvas.cursorY + 9, style: mastheadRight)
            canvas.cursorY += 16
            canvas.drawLine(fromX: margin, y: canvas.cursorY, toX: margin + contentW, y: canvas.cursorY, color: brandAccent, lineWidth: 1.2)
            canvas.cursorY += 18

            // 2. Hero Identity Card
            let heroH: CGFloat = 84
            let heroRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: heroH)
            canvas.drawCard(heroRect, radius: 12, fill: .surfaceSoft, stroke: .hairline, lineWidth: 0.65)

            // Icon badge on left
            let badgeSize: CGFloat = 50
            let badgeRect = CGRect(
                x: margin + 16,
                y: canvas.cursorY + (heroH - badgeSize) / 2.0,
                width: badgeSize,
                height: badgeSize
            )
            canvas.drawPayableBadge(
                in: badgeRect,
                accentColor: rawBrand,
                customPNGData: snapshot.customIconPNGData,
                visualMetrics: snapshot.iconVisualMetrics,
                symbolName: snapshot.iconName,
                fallbackInitials: snapshot.iconInitials
            )

            // Right side: Big active price + converted equivalent + status pill
            let rightEdge = margin + contentW - 16
            let heroPriceStyle = PDFTextStyle(size: 20, weight: .bold, color: .inkPrimary, alignment: .right, monospacedDigits: true)
            canvas.drawText(p.activeAmountFormatted, x: rightEdge, baselineY: canvas.cursorY + 34, style: heroPriceStyle, maxWidth: 170)

            let priceSub: String = {
                if let conv = p.convertedAmountFormatted, let main = p.mainCurrency {
                    return "≈ \(conv) \(main)"
                }
                return p.isRecurring ? "\(p.billingCycle) billing" : "One-time payment"
            }()
            canvas.drawText(priceSub, x: rightEdge, baselineY: canvas.cursorY + 48, style: cellSubRight, maxWidth: 170)

            let (statusBg, statusFg) = statusColors(for: p.status)
            canvas.drawPill(p.status, rightX: rightEdge, centerY: canvas.cursorY + 66, background: statusBg, foreground: statusFg)

            // Left-center: Title, plan details, category
            let textX = badgeRect.maxX + 14
            let titleMaxW = (rightEdge - 172) - textX
            let heroTitleStyle = PDFTextStyle(size: 18, weight: .bold, color: .inkPrimary, tracking: -0.2)
            canvas.drawText(p.title, x: textX, baselineY: canvas.cursorY + 34, style: heroTitleStyle, maxWidth: max(120, titleMaxW))

            var subParts: [String] = []
            if !p.description.isEmpty { subParts.append(p.description) }
            if p.category != "Not set" { subParts.append(p.category) }
            if subParts.isEmpty { subParts.append(p.planType) }
            canvas.drawText(
                subParts.joined(separator: "  ·  "),
                x: textX,
                baselineY: canvas.cursorY + 51,
                style: documentSubtitle,
                maxWidth: max(120, titleMaxW)
            )
            canvas.drawText(
                p.paymentMethod.displayLabel == "Not set" ? p.billingCycle : "\(p.billingCycle)  ·  \(p.paymentMethod.displayLabel)",
                x: textX,
                baselineY: canvas.cursorY + 66,
                style: cellMuted,
                maxWidth: max(120, titleMaxW)
            )

            canvas.cursorY += heroH + 14

            // 3. KPI Summary Strip (3 balanced cards)
            let kpiGap: CGFloat = 10
            let kpiW = (contentW - (kpiGap * 2)) / 3.0
            let kpiH: CGFloat = 58

            let paidSubText: String = {
                var parts = ["\(summary.paidCount) paid"]
                if summary.unpaidCount > 0 { parts.append("\(summary.unpaidCount) not paid") }
                if summary.scheduledCount > 0 { parts.append("\(summary.scheduledCount) upcoming") }
                return parts.joined(separator: " · ")
            }()

            let thirdCard: (label: String, value: String, sub: String) = {
                if snapshot.planKind == .paymentPlan && (summary.scheduledCount > 0 || summary.unpaidCount > 0) {
                    return ("REMAINING", summary.remainingScheduledFormatted, "\(summary.paidCount) of \(summary.totalPaymentCount) installments paid")
                } else if p.isRecurring, let yearly = summary.nativeYearlyEstimateFormatted {
                    return ("YEARLY ESTIMATE", yearly, summary.nativeMonthlyEquivalentFormatted.map { "\($0) / month" } ?? p.billingCycle)
                } else {
                    return (p.billingScheduleLabel.uppercased(), p.billingScheduleValue, p.isRecurring ? "Cycle: \(p.billingCycle)" : "One-time payment")
                }
            }()

            let kpis: [(label: String, value: String, sub: String)] = [
                ("TOTAL PAID", summary.totalPaidFormatted, paidSubText),
                (p.billingScheduleLabel.uppercased(), p.billingScheduleValue, p.isRecurring ? "Started \(p.subscribedSinceDisplay)" : "One-time"),
                thirdCard
            ]

            for (idx, item) in kpis.enumerated() {
                let left = margin + CGFloat(idx) * (kpiW + kpiGap)
                let rect = CGRect(x: left, y: canvas.cursorY, width: kpiW, height: kpiH)
                canvas.drawCard(rect, radius: 9, fill: .white, stroke: .hairline, lineWidth: 0.65)
                canvas.drawText(item.label, x: left + 11, baselineY: canvas.cursorY + 15.5, style: kpiLabel, maxWidth: kpiW - 22)
                canvas.drawText(item.value, x: left + 11, baselineY: canvas.cursorY + 35, style: kpiValue, maxWidth: kpiW - 22)
                canvas.drawText(item.sub, x: left + 11, baselineY: canvas.cursorY + 48.5, style: kpiSub, maxWidth: kpiW - 22)
            }
            canvas.cursorY += kpiH + 14

            // Apple Card-style slim completion progress bar for fixed-term Payment Plans
            if snapshot.planKind == .paymentPlan && summary.totalPaymentCount > 0 {
                let progCardH: CGFloat = 38
                let progRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: progCardH)
                canvas.drawCard(progRect, radius: 9, fill: .surfaceSoft, stroke: .hairline, lineWidth: 0.6)

                let pctInt = Int((snapshot.completionProgress * 100.0).rounded())
                canvas.drawText(
                    "Payment Plan Progress",
                    x: margin + 12,
                    baselineY: canvas.cursorY + 14,
                    style: PDFTextStyle(size: 8.2, weight: .semibold, color: .inkPrimary)
                )
                canvas.drawText(
                    "\(summary.paidCount) of \(summary.totalPaymentCount) paid (\(pctInt)%)",
                    x: margin + contentW - 12,
                    baselineY: canvas.cursorY + 14,
                    style: sectionMetaRight
                )

                let trackRect = CGRect(x: margin + 12, y: canvas.cursorY + 23, width: contentW - 24, height: 6)
                canvas.fillRoundedRect(trackRect, radius: 3, color: .hairline)
                if summary.paidCount > 0 {
                    let fillW = max(8, trackRect.width * CGFloat(snapshot.completionProgress))
                    canvas.fillRoundedRect(
                        CGRect(x: trackRect.minX, y: trackRect.minY, width: min(trackRect.width, fillW), height: 6),
                        radius: 3,
                        color: brandAccent
                    )
                }

                canvas.cursorY += progCardH + 16
            }

            // 4. Full Details Grid (Clean 2-Column Apple Grouped Card)
            var detailPairs: [(label: String, value: String, isNumeric: Bool)] = [
                ("Billing Type", p.isRecurring ? "Recurring" : "One-time", false),
                ("Billing Cycle", p.billingCycle, false),
                ("Start Date", p.subscribedSinceDisplay, false),
                ("End Date", p.endDateDisplay, false),
                ("Category", p.category, false),
                ("Payment Method", p.paymentMethod.displayLabel, false)
            ]

            if let paidThrough = p.paidThroughDateDisplay {
                detailPairs.append(("Paid Through", paidThrough, false))
            }
            if let pausedOn = p.pausedOnDisplay {
                detailPairs.append(("Paused On", pausedOn, false))
            }
            if let finishedOn = p.finishedOnDisplay {
                detailPairs.append(("Finished On", finishedOn, false))
            }
            if let monthly = summary.nativeMonthlyEquivalentFormatted {
                detailPairs.append(("Monthly Equivalent", monthly, true))
            }
            if let yearly = summary.nativeYearlyEstimateFormatted {
                detailPairs.append(("Yearly Estimate", yearly, true))
            }
            if let conv = p.convertedAmountFormatted, let main = p.mainCurrency {
                detailPairs.append(("Converted (\(main))", conv, true))
            }
            if let rate = p.exchangeRateDisplay {
                detailPairs.append(("Exchange Rate", rate, true))
            }
            if let nextLabel = snapshot.nextScheduledPriceLabel, let nextVal = snapshot.nextScheduledPriceValue {
                detailPairs.append(("Scheduled Price (\(nextLabel))", nextVal, true))
            }
            if !p.website.isEmpty {
                detailPairs.append(("Website", p.website, false))
            }
            detailPairs.append(("Created On", p.createdAtDisplay, false))
            detailPairs.append(("Last Updated", p.updatedAtDisplay, false))

            let pairRowCount = (detailPairs.count + 1) / 2
            let pairRowH: CGFloat = 31
            let detailsCardH = CGFloat(pairRowCount) * pairRowH + 10

            canvas.ensureSpace(detailsCardH + 26)
            canvas.drawText("Payable Details", x: margin, baselineY: canvas.cursorY + 11, style: sectionTitle)
            canvas.cursorY += 18

            let detailsRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: detailsCardH)
            canvas.drawCard(detailsRect, radius: 10, fill: .white, stroke: .hairline, lineWidth: 0.65)

            let halfW = (contentW - 36) / 2.0
            let leftColX = margin + 14
            let rightColX = margin + 14 + halfW + 12

            var detailY = canvas.cursorY + 18
            for rowIndex in 0..<pairRowCount {
                let leftItem = detailPairs[rowIndex * 2]
                canvas.drawText(leftItem.label.uppercased(), x: leftColX, baselineY: detailY, style: fieldLabel, maxWidth: halfW - 4)
                canvas.drawText(
                    leftItem.value,
                    x: leftColX,
                    baselineY: detailY + 13,
                    style: leftItem.isNumeric ? fieldAmountValue : fieldValue,
                    maxWidth: halfW - 4
                )

                let rightIndex = rowIndex * 2 + 1
                if rightIndex < detailPairs.count {
                    let rightItem = detailPairs[rightIndex]
                    canvas.drawText(rightItem.label.uppercased(), x: rightColX, baselineY: detailY, style: fieldLabel, maxWidth: halfW - 4)
                    canvas.drawText(
                        rightItem.value,
                        x: rightColX,
                        baselineY: detailY + 13,
                        style: rightItem.isNumeric ? fieldAmountValue : fieldValue,
                        maxWidth: halfW - 4
                    )
                }

                if rowIndex < pairRowCount - 1 {
                    let ruleY = detailY + 21
                    canvas.drawLine(fromX: margin + 12, y: ruleY, toX: margin + contentW - 12, y: ruleY, color: .hairline, lineWidth: 0.5)
                }
                detailY += pairRowH
            }
            canvas.cursorY += detailsCardH + 18

            // 5. Notes Section (shown when notes exist)
            if !p.notes.isEmpty {
                let wrapped = canvas.wrapLines(p.notes, style: bodyText, maxWidth: contentW - 28)
                let lineH: CGFloat = 13.5
                let boxH = max(32, CGFloat(wrapped.count) * lineH + 18)

                canvas.ensureSpace(min(boxH, 90) + 28)
                canvas.drawText("Notes", x: margin, baselineY: canvas.cursorY + 11, style: sectionTitle)
                canvas.cursorY += 18

                if (canvas.cursorY + boxH) <= canvas.contentBottomLimit {
                    canvas.drawCard(
                        CGRect(x: margin, y: canvas.cursorY, width: contentW, height: boxH),
                        radius: 9,
                        fill: .surfaceSoft,
                        stroke: .hairline,
                        lineWidth: 0.6
                    )
                    var ty = canvas.cursorY + 19
                    for line in wrapped {
                        canvas.drawText(line, x: margin + 14, baselineY: ty, style: bodyText)
                        ty += lineH
                    }
                    canvas.cursorY += boxH + 18
                } else {
                    for line in wrapped {
                        canvas.ensureSpace(lineH + 4)
                        canvas.drawText(line, x: margin + 6, baselineY: canvas.cursorY + 10, style: bodyText)
                        canvas.cursorY += lineH
                    }
                    canvas.cursorY += 14
                }
            }

            // 6. Price History Section (when multiple segments exist or explicitly recorded)
            if payload.priceHistory.count > 1 {
                let showConv = snapshot.hasForeignConversion
                canvas.ensureSpace(74)
                canvas.drawText("Price History (\(payload.priceHistory.count))", x: margin, baselineY: canvas.cursorY + 11, style: sectionTitle)
                canvas.cursorY += 18

                let phHeaderH: CGFloat = 22
                canvas.fillRoundedRect(CGRect(x: margin, y: canvas.cursorY, width: contentW, height: phHeaderH), radius: 5, color: .surfaceSoft)
                let hy = canvas.cursorY + 13.5
                canvas.drawText("EFFECTIVE DATE", x: margin + 10, baselineY: hy, style: tableHeader)
                canvas.drawText("AMOUNT", x: margin + 270, baselineY: hy, style: tableHeaderRight)
                if showConv {
                    canvas.drawText("IN \(payload.mainCurrency)", x: margin + 382, baselineY: hy, style: tableHeaderRight)
                }
                canvas.drawText("STATUS", x: margin + contentW - 10, baselineY: hy, style: tableHeaderRight)
                canvas.drawLine(fromX: margin, y: canvas.cursorY + phHeaderH, toX: margin + contentW, y: canvas.cursorY + phHeaderH, color: .hairline, lineWidth: 0.75)
                canvas.cursorY += phHeaderH + 2

                for (idx, seg) in payload.priceHistory.enumerated() {
                    let rowH: CGFloat = 23
                    canvas.ensureSpace(rowH + 2)
                    if (idx % 2) == 1 {
                        canvas.fillRect(CGRect(x: margin, y: canvas.cursorY, width: contentW, height: rowH), color: .surfaceZebra)
                    }
                    let ty = canvas.cursorY + 14.5
                    canvas.drawText(seg.displayDate, x: margin + 10, baselineY: ty, style: cellBold, maxWidth: 165)
                    canvas.drawText(seg.formattedAmount, x: margin + 270, baselineY: ty, style: cellAmountRight, maxWidth: 96)
                    if showConv {
                        canvas.drawText(seg.formattedConvertedAmount ?? "—", x: margin + 382, baselineY: ty, style: cellSubRight, maxWidth: 96)
                    }
                    let (pBg, pFg): (PDFColor, PDFColor) = {
                        switch seg.status {
                        case "Current": return (.activeBg, .activeFg)
                        case "Scheduled": return (.infoBg, .infoFg)
                        default: return (.neutralBg, .neutralFg)
                        }
                    }()
                    canvas.drawPill(seg.status, rightX: margin + contentW - 8, centerY: canvas.cursorY + rowH / 2.0, background: pBg, foreground: pFg, fontSize: 7.2)
                    canvas.drawLine(fromX: margin, y: canvas.cursorY + rowH, toX: margin + contentW, y: canvas.cursorY + rowH, color: .hairline, lineWidth: 0.5)
                    canvas.cursorY += rowH
                }
                canvas.cursorY += 18
            }

            // 7. Full Payment Plan / Payment History Table (Paginated with repeated headers)
            let showConvCol = snapshot.hasForeignConversion
            let colNumW: CGFloat = 34
            let colDateW: CGFloat = showConvCol ? 175 : 250
            let colAmountW: CGFloat = 104
            let colConvW: CGFloat = showConvCol ? 104 : 0

            let colDateX = margin + colNumW
            let colAmountRightX = colDateX + colDateW + colAmountW - 8
            let colConvRightX = colAmountRightX + colConvW
            let statusRightX = margin + contentW - 8

            func drawPaymentTableHeader(_ c: PDFStatementCanvas) {
                let h: CGFloat = 22
                c.fillRoundedRect(CGRect(x: margin, y: c.cursorY, width: contentW, height: h), radius: 5, color: .surfaceSoft)
                let ty = c.cursorY + 13.5
                c.drawText("#", x: margin + 10, baselineY: ty, style: tableHeader)
                c.drawText("PAYMENT DATE", x: colDateX, baselineY: ty, style: tableHeader)
                c.drawText("AMOUNT", x: colAmountRightX, baselineY: ty, style: tableHeaderRight)
                if showConvCol {
                    c.drawText("IN \(payload.mainCurrency)", x: colConvRightX, baselineY: ty, style: tableHeaderRight)
                }
                c.drawText("STATUS", x: statusRightX, baselineY: ty, style: tableHeaderRight)
                c.drawLine(fromX: margin, y: c.cursorY + h, toX: margin + contentW, y: c.cursorY + h, color: .hairline, lineWidth: 0.75)
                c.cursorY += h + 2
            }

            canvas.ensureSpace(74)
            canvas.drawText(
                "\(snapshot.planKind.sectionTitle) (\(payload.paymentList.count))",
                x: margin,
                baselineY: canvas.cursorY + 11,
                style: sectionTitle
            )
            var listMetaParts = ["\(summary.paidCount) paid"]
            if summary.unpaidCount > 0 { listMetaParts.append("\(summary.unpaidCount) not paid") }
            if summary.scheduledCount > 0 { listMetaParts.append("\(summary.scheduledCount) scheduled") }
            if let banner = snapshot.statusBannerText { listMetaParts.append(banner) }
            canvas.drawText(
                listMetaParts.joined(separator: "  ·  "),
                x: margin + contentW,
                baselineY: canvas.cursorY + 11,
                style: sectionMetaRight,
                maxWidth: contentW * 0.62
            )
            canvas.cursorY += 18

            if payload.paymentList.isEmpty {
                let emptyRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: 38)
                canvas.drawCard(emptyRect, radius: 9, fill: .surfaceSoft, stroke: .hairline)
                canvas.drawText("No payment dates recorded yet.", x: margin + 14, baselineY: canvas.cursorY + 22, style: bodyText)
                canvas.cursorY += 46
            } else {
                drawPaymentTableHeader(canvas)
                let rowH: CGFloat = 24

                for (idx, item) in payload.paymentList.enumerated() {
                    canvas.ensureSpace(rowH + 2, onNewPage: drawPaymentTableHeader)

                    if (idx % 2) == 1 {
                        canvas.fillRect(CGRect(x: margin, y: canvas.cursorY, width: contentW, height: rowH), color: .surfaceZebra)
                    }

                    let ty = canvas.cursorY + 15
                    canvas.drawText("\(item.installmentNumber)", x: margin + 10, baselineY: ty, style: cellRegular)
                    canvas.drawText(item.displayDate, x: colDateX, baselineY: ty, style: cellBold, maxWidth: colDateW - 8)
                    canvas.drawText(item.formattedAmount, x: colAmountRightX, baselineY: ty, style: cellAmountRight, maxWidth: colAmountW - 10)
                    if showConvCol {
                        canvas.drawText(
                            item.formattedConvertedAmount ?? "—",
                            x: colConvRightX,
                            baselineY: ty,
                            style: cellSubRight,
                            maxWidth: colConvW - 10
                        )
                    }

                    let (pillBg, pillFg): (PDFColor, PDFColor) = {
                        if item.isPaid { return (.activeBg, .activeFg) }
                        if item.isUnpaid { return (.alertBg, .alertFg) }
                        return (.neutralBg, .neutralFg)
                    }()
                    canvas.drawPill(
                        item.status,
                        rightX: statusRightX,
                        centerY: canvas.cursorY + (rowH / 2.0),
                        background: pillBg,
                        foreground: pillFg,
                        fontSize: 7.4
                    )

                    canvas.drawLine(fromX: margin, y: canvas.cursorY + rowH, toX: margin + contentW, y: canvas.cursorY + rowH, color: .hairline, lineWidth: 0.5)
                    canvas.cursorY += rowH
                }

                // Totals Footer Card
                let hasRemaining = summary.scheduledCount > 0 || summary.unpaidCount > 0
                let summaryH: CGFloat = hasRemaining ? 48 : 30
                canvas.ensureSpace(summaryH + 12)
                canvas.cursorY += 8

                let totRect = CGRect(x: margin, y: canvas.cursorY, width: contentW, height: summaryH)
                canvas.drawCard(totRect, radius: 9, fill: .surfaceSoft, stroke: .hairline, lineWidth: 0.7)

                canvas.drawText("Total Paid (\(summary.paidCount))", x: margin + 14, baselineY: canvas.cursorY + 19, style: cellBold)
                canvas.drawText(summary.totalPaidFormatted, x: margin + contentW - 14, baselineY: canvas.cursorY + 19, style: cellAmountRight)

                if hasRemaining {
                    let remCount = summary.scheduledCount + summary.unpaidCount
                    let remLabel = summary.unpaidCount > 0 && summary.scheduledCount == 0
                        ? "Unpaid Balance (\(remCount))"
                        : "Remaining Balance (\(remCount))"
                    canvas.drawText(remLabel, x: margin + 14, baselineY: canvas.cursorY + 37, style: cellRegular)
                    canvas.drawText(summary.remainingScheduledFormatted, x: margin + contentW - 14, baselineY: canvas.cursorY + 37, style: cellAmountRight)
                }

                canvas.cursorY += summaryH + 12
            }
        }
    }

    // MARK: - Helpers

    private static func statusColors(for status: String) -> (background: PDFColor, foreground: PDFColor) {
        switch status {
        case "Active": return (.activeBg, .activeFg)
        case "Paused": return (.pausedBg, .pausedFg)
        case "Overdue": return (.alertBg, .alertFg)
        default: return (.neutralBg, .neutralFg)
        }
    }
}
