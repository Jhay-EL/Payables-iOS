//
//  ExportSnapshotModels.swift
//  Payables
//
//  Thread-safe Sendable snapshots and Codable JSON payloads built from SwiftData models
//  for PDF Statement, Excel Workbook (.xlsx), and JSON export generation.
//

import Foundation
import SwiftUI

// MARK: - Single Payable JSON Payload (Codable + Sendable)

public nonisolated struct SinglePayablePaymentMethodExport: Codable, Equatable, Sendable {
    public let name: String
    public let lastFourDigits: String?
    public let displayLabel: String
    public let isCustomMethod: Bool
}

public nonisolated struct SinglePayablePaymentExportItem: Codable, Equatable, Sendable {
    public let installmentNumber: Int
    public let dateIso: String
    public let displayDate: String
    public let status: String // "Paid", "Not Paid", "Scheduled"
    public let isUpcoming: Bool
    public let isPaid: Bool
    public let isUnpaid: Bool
    public let isManuallyOverridden: Bool
    public let amount: Double
    public let currency: String
    public let formattedAmount: String
    public let convertedAmount: Double?
    public let formattedConvertedAmount: String?
    public let mainCurrency: String?
}

public nonisolated struct SinglePayablePriceHistoryExportItem: Codable, Equatable, Sendable {
    public let effectiveDateIso: String
    public let displayDate: String
    public let status: String // "Historical", "Current", "Scheduled"
    public let amount: Double
    public let currency: String
    public let formattedAmount: String
    public let convertedAmount: Double?
    public let formattedConvertedAmount: String?
    public let mainCurrency: String?
    public let exchangeRate: Double?
}

public nonisolated struct SinglePayableExportSummary: Codable, Equatable, Sendable {
    public let totalPaid: Double
    public let totalPaidCurrency: String
    public let totalPaidFormatted: String
    public let paidCount: Int
    public let unpaidCount: Int
    public let scheduledCount: Int
    public let totalPaymentCount: Int
    public let remainingScheduledTotal: Double
    public let remainingScheduledCurrency: String
    public let remainingScheduledFormatted: String
    public let estimatedMonthlySpend: Double
    public let estimatedMonthlySpendFormatted: String
    public let estimatedYearlySpend: Double
    public let estimatedYearlySpendFormatted: String
    public let nativeMonthlyEquivalent: Double?
    public let nativeMonthlyEquivalentFormatted: String?
    public let nativeYearlyEstimate: Double?
    public let nativeYearlyEstimateFormatted: String?
}

public nonisolated struct SinglePayableDetailsExport: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String
    public let planType: String
    public let status: String // "Active", "Overdue", "Paused", "Finished"
    public let isRecurring: Bool
    public let billingCycle: String
    public let activeAmount: Double
    public let activeAmountFormatted: String
    public let activeCurrency: String
    public let configuredAmount: Double
    public let configuredAmountFormatted: String
    public let configuredCurrency: String
    public let convertedAmount: Double?
    public let convertedAmountFormatted: String?
    public let mainCurrency: String?
    public let exchangeRate: Double?
    public let exchangeRateDisplay: String?
    public let subscribedSinceIso: String
    public let subscribedSinceDisplay: String
    public let billingScheduleLabel: String
    public let billingScheduleValue: String
    public let nextBillingDateIso: String?
    public let nextBillingDateDisplay: String?
    public let endDateIso: String?
    public let endDateDisplay: String
    public let paidThroughDateIso: String?
    public let paidThroughDateDisplay: String?
    public let pausedOnIso: String?
    public let pausedOnDisplay: String?
    public let finishedOnIso: String?
    public let finishedOnDisplay: String?
    public let createdAtIso: String
    public let createdAtDisplay: String
    public let updatedAtIso: String
    public let updatedAtDisplay: String
    public let category: String
    public let paymentMethod: SinglePayablePaymentMethodExport
    public let website: String
    public let notes: String
    public let iconName: String
    public let customIconFileName: String?
    public let backgroundColorHex: String
    public let brandColors: [String]
}

public nonisolated struct SinglePayableExportPayload: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let appName: String
    public let exportedAtIso: String
    public let exportedAtMillis: Int64
    public let mainCurrency: String
    public let payable: SinglePayableDetailsExport
    public let summary: SinglePayableExportSummary
    public let priceHistory: [SinglePayablePriceHistoryExportItem]
    public let paymentList: [SinglePayablePaymentExportItem]
}

// MARK: - Single Payable Visual Export Snapshot (PDF + Excel + JSON)

public nonisolated struct SinglePayableExportSnapshot: Sendable {
    public enum PlanKind: String, Sendable {
        case paymentPlan
        case paymentHistory
        case oneTime

        public var sectionTitle: String {
            switch self {
            case .paymentPlan: return "Payment Plan"
            case .paymentHistory: return "Payment History"
            case .oneTime: return "Payment"
            }
        }
    }

    public let payload: SinglePayableExportPayload
    public let exportDateDisplay: String
    public let accentHex: String
    public let iconName: String
    public let customIconPNGData: Data?
    public let iconVisualMetrics: CustomIconVisualMetrics?
    public let iconInitials: String
    public let hasForeignConversion: Bool
    public let nextScheduledPriceLabel: String?
    public let nextScheduledPriceValue: String?
    public let planKind: PlanKind
    public let completionProgress: Double
    public let statusBannerText: String?
}

// MARK: - All Payables Export Snapshot (PDF + Excel)

public nonisolated struct AllPayablesExportRow: Sendable {
    public let id: String
    public let title: String
    public let planDetails: String
    public let status: String // "Active", "Overdue", "Paused", "Finished"
    public let statusBucket: StatusBucket
    public let isRecurring: Bool
    public let billingCycleDisplay: String
    public let activeAmount: Double
    public let activeCurrency: String
    public let formattedAmount: String
    public let convertedAmount: Double?
    public let formattedConvertedAmount: String?
    public let monthlyMainEquivalent: Double
    public let yearlyMainEquivalent: Double
    public let startDateIso: String
    public let startDateDisplay: String
    public let dueDateDisplay: String
    public let endDateDisplay: String?
    public let paidThroughDisplay: String?
    public let categoryName: String
    public let paymentMethodDisplay: String
    public let website: String
    public let notes: String
    public let createdAtDisplay: String
    public let priceHistoryCount: Int

    public enum StatusBucket: Int, Sendable, Comparable {
        case active = 0
        case paused = 1
        case finished = 2

        public static func < (lhs: StatusBucket, rhs: StatusBucket) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }
}

public nonisolated struct ExportBreakdownRow: Sendable {
    public let name: String
    public let count: Int
    public let monthlyTotal: Double
    public let yearlyTotal: Double
    public let formattedMonthlyTotal: String
    public let sharePercentage: Double
}

public nonisolated struct AllPayablesPriceHistoryRow: Sendable {
    public let payableTitle: String
    public let effectiveDateIso: String
    public let displayDate: String
    public let status: String
    public let amount: Double
    public let currency: String
    public let formattedAmount: String
    public let convertedAmount: Double?
}

public nonisolated struct AllPayablesExportSnapshot: Sendable {
    public let exportedAt: Date
    public let exportDateDisplay: String
    public let mainCurrency: String
    public let rows: [AllPayablesExportRow]
    public let activeRows: [AllPayablesExportRow]
    public let pausedRows: [AllPayablesExportRow]
    public let finishedRows: [AllPayablesExportRow]
    public let monthlyTotal: Double
    public let yearlyTotal: Double
    public let formattedMonthlyTotal: String
    public let formattedYearlyTotal: String
    public let categoryBreakdown: [ExportBreakdownRow]
    public let paymentMethodBreakdown: [ExportBreakdownRow]
    public let priceHistoryRows: [AllPayablesPriceHistoryRow]
}

// MARK: - MainActor Snapshot Builder

@MainActor
enum PayableExportSnapshotBuilder {

    /// Builds a complete, thread-safe snapshot for a single `Payable`.
    static func buildSingleSnapshot(
        for payable: Payable,
        defaultCurrency: String,
        rateTable: CachedExchangeRateTable?,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> SinglePayableExportSnapshot {
        let resolvedMainCurrency = normalizedCurrency(defaultCurrency, fallback: payable.activeCurrencyCode)
        let activeEntry = payable.activePriceEntry(on: now, calendar: calendar)
        let activeCurrency = normalizedCurrency(activeEntry.currencyCode, fallback: "USD")
        let configuredCurrency = normalizedCurrency(payable.currencyCode, fallback: activeCurrency)

        let activeAmountDouble = decimalToDouble(activeEntry.amount)
        let configuredAmountDouble = decimalToDouble(payable.amount)

        let activeFormatted = formatCurrency(activeEntry.amount, code: activeCurrency, locale: locale)
        let configuredFormatted = formatCurrency(payable.amount, code: configuredCurrency, locale: locale)

        let isForeign = activeCurrency != resolvedMainCurrency
        let conversion: CurrencyConverter.CurrencyConversion? = isForeign
            ? CurrencyConverter.resolveConversion(
                amount: activeAmountDouble,
                from: activeCurrency,
                to: resolvedMainCurrency,
                rateTable: rateTable
            )
            : nil

        let convertedAmountDouble: Double? = {
            guard isForeign else { return nil }
            if let live = conversion {
                return live.convertedPrice
            }
            return CurrencyConverter.convertIfAvailable(
                amount: activeAmountDouble,
                from: activeCurrency,
                to: resolvedMainCurrency,
                rateTable: rateTable
            )
        }()

        let convertedFormatted = convertedAmountDouble.map {
            formatCurrency(Decimal($0), code: resolvedMainCurrency, locale: locale)
        }

        let displayRate: Double? = {
            guard isForeign else { return nil }
            if let live = conversion {
                return live.displayRate
            }
            return CurrencyConverter.convertIfAvailable(
                amount: 1.0,
                from: activeCurrency,
                to: resolvedMainCurrency,
                rateTable: rateTable
            )
        }()

        let exchangeRateDisplay: String? = displayRate.flatMap {
            CurrencyConverter.formatExchangeRate(
                payableCurrency: activeCurrency,
                mainCurrency: resolvedMainCurrency,
                displayRate: $0,
                locale: locale
            )
        }

        let planSummary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: resolvedMainCurrency,
            rateTable: rateTable,
            today: now,
            calendar: calendar
        )

        let statusText: String = {
            if payable.isFinished { return "Finished" }
            if payable.isPaused { return "Paused" }
            if payable.isOverdue { return "Overdue" }
            return "Active"
        }()

        let resolvedDueDate = Payable.resolveDisplayDueDate(
            startDate: payable.startDate,
            cycle: payable.billingCycle,
            isRecurring: payable.isRecurring,
            endDate: payable.endDate,
            today: now,
            paidThroughDate: payable.paidThroughDate,
            calendar: calendar
        )

        let (scheduleLabel, scheduleValue): (String, String) = {
            if payable.isFinished {
                if let finishedAt = payable.finishedAt {
                    return ("Finished On", formatLongDate(finishedAt, locale: locale))
                }
                return ("Status", "Finished")
            } else if payable.isPaused {
                if let pausedAt = payable.pausedAt {
                    return ("Paused On", formatLongDate(pausedAt, locale: locale))
                }
                return ("Status", "Paused")
            } else {
                let label = payable.isRecurring ? "Next Due Date" : "Due Date"
                return (label, formatLongDate(resolvedDueDate, locale: locale))
            }
        }()

        let isInactive = payable.isPaused || payable.isFinished

        // Payment list items
        let paymentItems: [SinglePayablePaymentExportItem] = planSummary.items.map { item in
            let itemCurrency = normalizedCurrency(item.currencyCode, fallback: activeCurrency)
            let itemAmount = decimalToDouble(item.amount)
            let itemConverted: Double? = itemCurrency != resolvedMainCurrency
                ? CurrencyConverter.convertIfAvailable(
                    amount: itemAmount,
                    from: itemCurrency,
                    to: resolvedMainCurrency,
                    rateTable: rateTable
                )
                : nil

            let statusLabel: String
            switch item.status {
            case .paid: statusLabel = "Paid"
            case .unpaid: statusLabel = "Not Paid"
            case .scheduled: statusLabel = "Scheduled"
            }

            return SinglePayablePaymentExportItem(
                installmentNumber: item.installmentNumber,
                dateIso: formatISODate(item.date, calendar: calendar),
                displayDate: formatLongDate(item.date, locale: locale),
                status: statusLabel,
                isUpcoming: item.isUpcoming,
                isPaid: item.isPaid,
                isUnpaid: item.isUnpaid,
                isManuallyOverridden: item.isManuallyOverridden,
                amount: itemAmount,
                currency: itemCurrency,
                formattedAmount: formatCurrency(item.amount, code: itemCurrency, locale: locale),
                convertedAmount: itemConverted,
                formattedConvertedAmount: itemConverted.map {
                    formatCurrency(Decimal($0), code: resolvedMainCurrency, locale: locale)
                },
                mainCurrency: itemConverted != nil ? resolvedMainCurrency : nil
            )
        }

        // Price history entries
        let todayDay = calendar.startOfDay(for: now)
        let activeDay = calendar.startOfDay(for: activeEntry.effectiveDate)
        let rawHistory = Payable.normalizePriceHistory(payable.priceHistory, calendar: calendar)
        let effectiveHistory: [PayablePriceHistoryEntry] = rawHistory.isEmpty
            ? [PayablePriceHistoryEntry(effectiveDate: payable.startDate, amount: payable.amount, currencyCode: configuredCurrency)]
            : rawHistory

        let priceHistoryItems: [SinglePayablePriceHistoryExportItem] = effectiveHistory.map { entry in
            let entryDay = calendar.startOfDay(for: entry.effectiveDate)
            let entryCurrency = normalizedCurrency(entry.currencyCode, fallback: activeCurrency)
            let entryAmount = decimalToDouble(entry.amount)
            let entryConverted: Double? = entryCurrency != resolvedMainCurrency
                ? CurrencyConverter.convertIfAvailable(
                    amount: entryAmount,
                    from: entryCurrency,
                    to: resolvedMainCurrency,
                    rateTable: rateTable
                )
                : nil
            let entryRate: Double? = entryCurrency != resolvedMainCurrency
                ? CurrencyConverter.convertIfAvailable(
                    amount: 1.0,
                    from: entryCurrency,
                    to: resolvedMainCurrency,
                    rateTable: rateTable
                )
                : nil

            let segmentStatus: String
            if entryDay > todayDay {
                segmentStatus = "Scheduled"
            } else if !isInactive && entryDay == activeDay {
                segmentStatus = "Current"
            } else {
                segmentStatus = "Historical"
            }

            return SinglePayablePriceHistoryExportItem(
                effectiveDateIso: formatISODate(entry.effectiveDate, calendar: calendar),
                displayDate: formatLongDate(entry.effectiveDate, locale: locale),
                status: segmentStatus,
                amount: entryAmount,
                currency: entryCurrency,
                formattedAmount: formatCurrency(entry.amount, code: entryCurrency, locale: locale),
                convertedAmount: entryConverted,
                formattedConvertedAmount: entryConverted.map {
                    formatCurrency(Decimal($0), code: resolvedMainCurrency, locale: locale)
                },
                mainCurrency: entryConverted != nil ? resolvedMainCurrency : nil,
                exchangeRate: entryRate
            )
        }

        // Next scheduled future price change
        let nextScheduled = payable.nextScheduledPriceChange(after: now, calendar: calendar)
        let nextScheduledLabel = nextScheduled.map { "From \(formatLongDate($0.effectiveDate, locale: locale))" }
        let nextScheduledValue = nextScheduled.map { formatCurrency($0.amount, code: $0.currencyCode, locale: locale) }

        // Monthly / yearly estimates
        let mainEquivalentForActive: Double = {
            if !isForeign { return activeAmountDouble }
            return convertedAmountDouble ?? 0
        }()
        let estimatedMonthlyMain: Double = (!isInactive && payable.isRecurring && mainEquivalentForActive > 0)
            ? decimalToDouble(payable.billingCycle.monthlyEquivalent(for: Decimal(mainEquivalentForActive)))
            : 0
        let estimatedYearlyMain = estimatedMonthlyMain * 12.0

        let nativeMonthlyDecimal: Decimal? = payable.isRecurring ? payable.billingCycle.monthlyEquivalent(for: activeEntry.amount) : nil
        let nativeYearlyDecimal: Decimal? = nativeMonthlyDecimal.map { $0 * 12 }

        let paymentMethodExport: SinglePayablePaymentMethodExport = {
            if let method = payable.paymentMethod {
                return SinglePayablePaymentMethodExport(
                    name: method.name,
                    lastFourDigits: method.lastFourDigits,
                    displayLabel: method.displayTitle,
                    isCustomMethod: !method.isDefault
                )
            }
            return SinglePayablePaymentMethodExport(
                name: "Not set",
                lastFourDigits: nil,
                displayLabel: "Not set",
                isCustomMethod: false
            )
        }()

        let trimmedPlan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let planTypeDisplay = trimmedPlan.isEmpty
            ? (payable.isRecurring ? "\(payable.billingCycle.displayName) Plan" : "One-time Payment")
            : trimmedPlan

        let categoryName = payable.category?.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCategory = (categoryName?.isEmpty == false) ? categoryName! : "Not set"

        let detailsExport = SinglePayableDetailsExport(
            id: payable.id.uuidString,
            title: payable.title,
            description: trimmedPlan,
            planType: planTypeDisplay,
            status: statusText,
            isRecurring: payable.isRecurring,
            billingCycle: payable.isRecurring ? payable.billingCycle.displayName : "One-time",
            activeAmount: activeAmountDouble,
            activeAmountFormatted: activeFormatted,
            activeCurrency: activeCurrency,
            configuredAmount: configuredAmountDouble,
            configuredAmountFormatted: configuredFormatted,
            configuredCurrency: configuredCurrency,
            convertedAmount: convertedAmountDouble,
            convertedAmountFormatted: convertedFormatted,
            mainCurrency: isForeign ? resolvedMainCurrency : nil,
            exchangeRate: displayRate,
            exchangeRateDisplay: exchangeRateDisplay,
            subscribedSinceIso: formatISODate(payable.startDate, calendar: calendar),
            subscribedSinceDisplay: formatLongDate(payable.startDate, locale: locale),
            billingScheduleLabel: scheduleLabel,
            billingScheduleValue: scheduleValue,
            nextBillingDateIso: isInactive ? nil : formatISODate(resolvedDueDate, calendar: calendar),
            nextBillingDateDisplay: isInactive ? nil : formatLongDate(resolvedDueDate, locale: locale),
            endDateIso: payable.endDate.map { formatISODate($0, calendar: calendar) },
            endDateDisplay: payable.endDate.map { formatLongDate($0, locale: locale) } ?? (payable.isRecurring ? "Ongoing" : "N/A"),
            paidThroughDateIso: payable.paidThroughDate.map { formatISODate($0, calendar: calendar) },
            paidThroughDateDisplay: payable.paidThroughDate.map { formatLongDate($0, locale: locale) },
            pausedOnIso: payable.pausedAt.map { formatISODate($0, calendar: calendar) },
            pausedOnDisplay: payable.pausedAt.map { formatLongDate($0, locale: locale) },
            finishedOnIso: payable.finishedAt.map { formatISODate($0, calendar: calendar) },
            finishedOnDisplay: payable.finishedAt.map { formatLongDate($0, locale: locale) },
            createdAtIso: formatISODate(payable.createdAt, calendar: calendar),
            createdAtDisplay: formatLongDate(payable.createdAt, locale: locale),
            updatedAtIso: formatISODate(payable.updatedAt, calendar: calendar),
            updatedAtDisplay: formatLongDate(payable.updatedAt, locale: locale),
            category: resolvedCategory,
            paymentMethod: paymentMethodExport,
            website: payable.websiteURLString.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: payable.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            iconName: payable.iconName,
            customIconFileName: payable.customIconFileName,
            backgroundColorHex: payable.hexColor,
            brandColors: payable.brandColorHexes
        )

        let summaryExport = SinglePayableExportSummary(
            totalPaid: decimalToDouble(planSummary.totalPaidAmount),
            totalPaidCurrency: planSummary.totalPaidCurrencyCode,
            totalPaidFormatted: formatCurrency(planSummary.totalPaidAmount, code: planSummary.totalPaidCurrencyCode, locale: locale),
            paidCount: planSummary.paidCount,
            unpaidCount: planSummary.unpaidCount,
            scheduledCount: planSummary.scheduledCount,
            totalPaymentCount: planSummary.items.count,
            remainingScheduledTotal: decimalToDouble(planSummary.remainingScheduledAmount),
            remainingScheduledCurrency: planSummary.remainingScheduledCurrencyCode,
            remainingScheduledFormatted: formatCurrency(planSummary.remainingScheduledAmount, code: planSummary.remainingScheduledCurrencyCode, locale: locale),
            estimatedMonthlySpend: estimatedMonthlyMain,
            estimatedMonthlySpendFormatted: formatCurrency(Decimal(estimatedMonthlyMain), code: resolvedMainCurrency, locale: locale),
            estimatedYearlySpend: estimatedYearlyMain,
            estimatedYearlySpendFormatted: formatCurrency(Decimal(estimatedYearlyMain), code: resolvedMainCurrency, locale: locale),
            nativeMonthlyEquivalent: nativeMonthlyDecimal.map { decimalToDouble($0) },
            nativeMonthlyEquivalentFormatted: nativeMonthlyDecimal.map { formatCurrency($0, code: activeCurrency, locale: locale) },
            nativeYearlyEstimate: nativeYearlyDecimal.map { decimalToDouble($0) },
            nativeYearlyEstimateFormatted: nativeYearlyDecimal.map { formatCurrency($0, code: activeCurrency, locale: locale) }
        )

        let isoTimestampFormatter = ISO8601DateFormatter()
        isoTimestampFormatter.formatOptions = [.withInternetDateTime]

        let payload = SinglePayableExportPayload(
            schemaVersion: 1,
            appName: "Payables",
            exportedAtIso: isoTimestampFormatter.string(from: now),
            exportedAtMillis: Int64((now.timeIntervalSince1970 * 1000.0).rounded()),
            mainCurrency: resolvedMainCurrency,
            payable: detailsExport,
            summary: summaryExport,
            priceHistory: priceHistoryItems,
            paymentList: paymentItems
        )

        // Resolve icon PNG bytes & visual metrics while on MainActor
        let iconData: Data? = CustomIconsStore.shared.loadPNGData(fileName: payable.customIconFileName)
            ?? payable.customIconData
        let iconMetrics: CustomIconVisualMetrics? = {
            if let img = CustomIconsStore.shared.loadImage(fileName: payable.customIconFileName) {
                return CustomIconsStore.shared.visualMetrics(for: payable.customIconFileName, fallbackImage: img)
            }
            if let data = iconData, let img = PlatformImage(data: data) {
                return CustomIconsStore.analyzeImage(img)
            }
            return nil
        }()

        let initials = payable.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .first(where: { $0.isLetter || $0.isNumber })
            .map { String($0).uppercased() } ?? "P"

        let mappedKind: SinglePayableExportSnapshot.PlanKind = {
            switch planSummary.kind {
            case .paymentPlan: return .paymentPlan
            case .paymentHistory: return .paymentHistory
            case .oneTime: return .oneTime
            }
        }()

        let hasForeign = isForeign || paymentItems.contains { $0.convertedAmount != nil }

        return SinglePayableExportSnapshot(
            payload: payload,
            exportDateDisplay: formatLongDate(now, locale: locale),
            accentHex: payable.hexColor,
            iconName: payable.iconName,
            customIconPNGData: iconData,
            iconVisualMetrics: iconMetrics,
            iconInitials: initials,
            hasForeignConversion: hasForeign,
            nextScheduledPriceLabel: nextScheduledLabel,
            nextScheduledPriceValue: nextScheduledValue,
            planKind: mappedKind,
            completionProgress: planSummary.completionProgress,
            statusBannerText: planSummary.statusBannerText
        )
    }

    /// Builds a complete, thread-safe snapshot for all payables in the user's library.
    static func buildAllPayablesSnapshot(
        payables: [Payable],
        defaultCurrency: String,
        rateTable: CachedExchangeRateTable?,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> AllPayablesExportSnapshot {
        let resolvedMainCurrency = normalizedCurrency(defaultCurrency, fallback: "USD")
        let todayDay = calendar.startOfDay(for: now)

        var builtRows: [AllPayablesExportRow] = []
        var priceHistoryRows: [AllPayablesPriceHistoryRow] = []
        builtRows.reserveCapacity(payables.count)

        for payable in payables {
            let bucket: AllPayablesExportRow.StatusBucket
            let statusLabel: String
            if payable.isFinished {
                bucket = .finished
                statusLabel = "Finished"
            } else if payable.isPaused {
                bucket = .paused
                statusLabel = "Paused"
            } else if payable.isOverdue {
                bucket = .active
                statusLabel = "Overdue"
            } else {
                bucket = .active
                statusLabel = "Active"
            }

            let activeEntry = payable.activePriceEntry(on: now, calendar: calendar)
            let activeCurrency = normalizedCurrency(activeEntry.currencyCode, fallback: "USD")
            let activeAmountDouble = decimalToDouble(activeEntry.amount)
            let formattedAmount = formatCurrency(activeEntry.amount, code: activeCurrency, locale: locale)

            let convertedDouble: Double? = {
                if activeCurrency == resolvedMainCurrency {
                    return activeAmountDouble
                }
                return CurrencyConverter.convertIfAvailable(
                    amount: activeAmountDouble,
                    from: activeCurrency,
                    to: resolvedMainCurrency,
                    rateTable: rateTable
                )
            }()

            let formattedConverted: String? = (activeCurrency != resolvedMainCurrency)
                ? convertedDouble.map { formatCurrency(Decimal($0), code: resolvedMainCurrency, locale: locale) }
                : nil

            let monthlyMain: Double = {
                guard bucket == .active, payable.isRecurring, let mainVal = convertedDouble else { return 0 }
                return decimalToDouble(payable.billingCycle.monthlyEquivalent(for: Decimal(mainVal)))
            }()

            let resolvedDueDate = Payable.resolveDisplayDueDate(
                startDate: payable.startDate,
                cycle: payable.billingCycle,
                isRecurring: payable.isRecurring,
                endDate: payable.endDate,
                today: now,
                paidThroughDate: payable.paidThroughDate,
                calendar: calendar
            )

            let dueDisplay: String = {
                if payable.isFinished {
                    return payable.finishedAt.map { formatMediumDate($0, locale: locale) } ?? "Finished"
                } else if payable.isPaused {
                    return payable.pausedAt.map { formatMediumDate($0, locale: locale) } ?? "Paused"
                } else {
                    return formatMediumDate(resolvedDueDate, locale: locale)
                }
            }()

            let rawHistory = Payable.normalizePriceHistory(payable.priceHistory, calendar: calendar)
            if !rawHistory.isEmpty {
                let activeDay = calendar.startOfDay(for: activeEntry.effectiveDate)
                let isInactive = payable.isPaused || payable.isFinished
                for entry in rawHistory {
                    let entryDay = calendar.startOfDay(for: entry.effectiveDate)
                    let entryCurrency = normalizedCurrency(entry.currencyCode, fallback: activeCurrency)
                    let entryAmount = decimalToDouble(entry.amount)
                    let entryConv: Double? = entryCurrency != resolvedMainCurrency
                        ? CurrencyConverter.convertIfAvailable(
                            amount: entryAmount,
                            from: entryCurrency,
                            to: resolvedMainCurrency,
                            rateTable: rateTable
                        )
                        : entryAmount
                    let segmentStatus: String
                    if entryDay > todayDay {
                        segmentStatus = "Scheduled"
                    } else if !isInactive && entryDay == activeDay {
                        segmentStatus = "Current"
                    } else {
                        segmentStatus = "Historical"
                    }
                    priceHistoryRows.append(
                        AllPayablesPriceHistoryRow(
                            payableTitle: payable.title,
                            effectiveDateIso: formatISODate(entry.effectiveDate, calendar: calendar),
                            displayDate: formatMediumDate(entry.effectiveDate, locale: locale),
                            status: segmentStatus,
                            amount: entryAmount,
                            currency: entryCurrency,
                            formattedAmount: formatCurrency(entry.amount, code: entryCurrency, locale: locale),
                            convertedAmount: entryConv
                        )
                    )
                }
            }

            let categoryName = payable.category?.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let methodDisplay = payable.paymentMethod?.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)

            builtRows.append(
                AllPayablesExportRow(
                    id: payable.id.uuidString,
                    title: payable.title,
                    planDetails: payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines),
                    status: statusLabel,
                    statusBucket: bucket,
                    isRecurring: payable.isRecurring,
                    billingCycleDisplay: payable.isRecurring ? payable.billingCycle.displayName : "One-time",
                    activeAmount: activeAmountDouble,
                    activeCurrency: activeCurrency,
                    formattedAmount: formattedAmount,
                    convertedAmount: convertedDouble,
                    formattedConvertedAmount: formattedConverted,
                    monthlyMainEquivalent: monthlyMain,
                    yearlyMainEquivalent: monthlyMain * 12.0,
                    startDateIso: formatISODate(payable.startDate, calendar: calendar),
                    startDateDisplay: formatMediumDate(payable.startDate, locale: locale),
                    dueDateDisplay: dueDisplay,
                    endDateDisplay: payable.endDate.map { formatMediumDate($0, locale: locale) },
                    paidThroughDisplay: payable.paidThroughDate.map { formatMediumDate($0, locale: locale) },
                    categoryName: (categoryName?.isEmpty == false) ? categoryName! : "Uncategorized",
                    paymentMethodDisplay: (methodDisplay?.isEmpty == false) ? methodDisplay! : "Not set",
                    website: payable.websiteURLString.trimmingCharacters(in: .whitespacesAndNewlines),
                    notes: payable.notes.trimmingCharacters(in: .whitespacesAndNewlines),
                    createdAtDisplay: formatMediumDate(payable.createdAt, locale: locale),
                    priceHistoryCount: rawHistory.count
                )
            )
        }

        let sortedRows = builtRows.sorted { lhs, rhs in
            if lhs.statusBucket != rhs.statusBucket {
                return lhs.statusBucket < rhs.statusBucket
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        let activeRows = sortedRows.filter { $0.statusBucket == .active }
        let pausedRows = sortedRows.filter { $0.statusBucket == .paused }
        let finishedRows = sortedRows.filter { $0.statusBucket == .finished }

        let monthlyTotal = activeRows.reduce(0.0) { $0 + $1.monthlyMainEquivalent }
        let yearlyTotal = monthlyTotal * 12.0

        let categoryBreakdown = buildBreakdown(rows: activeRows, totalMonthly: monthlyTotal, currencyCode: resolvedMainCurrency, locale: locale) { $0.categoryName }
        let methodBreakdown = buildBreakdown(rows: activeRows, totalMonthly: monthlyTotal, currencyCode: resolvedMainCurrency, locale: locale) { $0.paymentMethodDisplay }

        let sortedPriceHistory = priceHistoryRows.sorted { lhs, rhs in
            let titleOrder = lhs.payableTitle.localizedCaseInsensitiveCompare(rhs.payableTitle)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.effectiveDateIso < rhs.effectiveDateIso
        }

        return AllPayablesExportSnapshot(
            exportedAt: now,
            exportDateDisplay: formatLongDate(now, locale: locale),
            mainCurrency: resolvedMainCurrency,
            rows: sortedRows,
            activeRows: activeRows,
            pausedRows: pausedRows,
            finishedRows: finishedRows,
            monthlyTotal: monthlyTotal,
            yearlyTotal: yearlyTotal,
            formattedMonthlyTotal: formatCurrency(Decimal(monthlyTotal), code: resolvedMainCurrency, locale: locale),
            formattedYearlyTotal: formatCurrency(Decimal(yearlyTotal), code: resolvedMainCurrency, locale: locale),
            categoryBreakdown: categoryBreakdown,
            paymentMethodBreakdown: methodBreakdown,
            priceHistoryRows: sortedPriceHistory
        )
    }

    // MARK: - Formatting Helpers

    private static func buildBreakdown(
        rows: [AllPayablesExportRow],
        totalMonthly: Double,
        currencyCode: String,
        locale: Locale,
        key: (AllPayablesExportRow) -> String
    ) -> [ExportBreakdownRow] {
        let grouped = Dictionary(grouping: rows, by: key)
        return grouped.map { name, group in
            let groupMonthly = group.reduce(0.0) { $0 + $1.monthlyMainEquivalent }
            let share = totalMonthly > 0.0001 ? (groupMonthly / totalMonthly) * 100.0 : 0.0
            return ExportBreakdownRow(
                name: name,
                count: group.count,
                monthlyTotal: groupMonthly,
                yearlyTotal: groupMonthly * 12.0,
                formattedMonthlyTotal: formatCurrency(Decimal(groupMonthly), code: currencyCode, locale: locale),
                sharePercentage: share
            )
        }
        .sorted { lhs, rhs in
            if abs(lhs.monthlyTotal - rhs.monthlyTotal) > 0.001 {
                return lhs.monthlyTotal > rhs.monthlyTotal
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static func normalizedCurrency(_ raw: String, fallback: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return cleaned.isEmpty ? fallback : cleaned
    }

    private static func decimalToDouble(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    private static func formatCurrency(_ amount: Decimal, code: String, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.locale = locale
        return formatter.string(from: NSDecimalNumber(decimal: amount))
            ?? amount.formatted(.currency(code: code))
    }

    private static func formatISODate(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    private static func formatLongDate(_ date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private static func formatMediumDate(_ date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
