//
//  WidgetTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct WidgetTests {

    @Test func widgetDueTextFormattingMatchesAndroid() {
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: -2) == "Overdue")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: -1, withDuePrefix: true) == "Overdue")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 0) == "Today")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 0, withDuePrefix: true) == "Due today")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 1) == "Tomorrow")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 1, withDuePrefix: true) == "Due tomorrow")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 3) == "3 days")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 3, capitalizeUnit: true) == "3 Days")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 3, withDuePrefix: true) == "Due in 3 days")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 7) == "1 week")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 10, capitalizeUnit: true) == "1 Week")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 10, withDuePrefix: true) == "Due in 1 week")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 21) == "3 weeks")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 21, capitalizeUnit: true) == "3 Weeks")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 21, withDuePrefix: true) == "Due in 3 weeks")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 35) == "1 month")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 35, capitalizeUnit: true) == "1 Month")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 35, withDuePrefix: true) == "Due in 1 month")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 65) == "2 months")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 65, capitalizeUnit: true) == "2 Months")
        #expect(WidgetSummaryCalculator.formatDueText(daysUntil: 65, withDuePrefix: true) == "Due in 2 months")
    }

    @Test func widgetSortingAndFilteringBoundaries() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)

        let overdue = WidgetPayableItem(
            id: UUID(),
            title: "Overdue Bill",
            amount: 50,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 8),
            categoryHexColor: "#FF3B30",
            payableHexColor: "#FF3B30"
        )
        let sameDayB = WidgetPayableItem(
            id: UUID(),
            title: "Zebra Cloud",
            amount: 10,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 12),
            categoryHexColor: "#007AFF",
            payableHexColor: "#007AFF"
        )
        let sameDayA = WidgetPayableItem(
            id: UUID(),
            title: "Apple Music",
            amount: 11,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 12),
            categoryHexColor: "#FF2D55",
            payableHexColor: "#FF2D55"
        )
        let endOfWeek = WidgetPayableItem(
            id: UUID(),
            title: "Day Six",
            amount: 15,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 16),
            categoryHexColor: "#34C759",
            payableHexColor: "#34C759"
        )
        let laterThisMonth = WidgetPayableItem(
            id: UUID(),
            title: "Rent",
            amount: 1200,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 31),
            categoryHexColor: "#FF9500",
            payableHexColor: "#FF9500"
        )
        let nextMonth = WidgetPayableItem(
            id: UUID(),
            title: "Insurance",
            amount: 180,
            currencyCode: "USD",
            nextDueDate: utcDate(2027, 1, 5),
            categoryHexColor: "#AF52DE",
            payableHexColor: "#AF52DE"
        )

        let sorted = WidgetSummaryCalculator.sortPayablesByDueDate(
            [nextMonth, sameDayB, laterThisMonth, overdue, endOfWeek, sameDayA],
            calendar: cal
        )
        #expect(sorted.map(\.title) == ["Overdue Bill", "Apple Music", "Zebra Cloud", "Day Six", "Rent", "Insurance"])

        let allFiltered = WidgetSummaryCalculator.filterPayables(sorted, filter: .all, today: today, calendar: cal)
        #expect(allFiltered.count == 6)

        let weekFiltered = WidgetSummaryCalculator.filterPayables(sorted, filter: .thisWeek, today: today, calendar: cal)
        #expect(weekFiltered.map(\.title) == ["Apple Music", "Zebra Cloud", "Day Six"])

        let monthFiltered = WidgetSummaryCalculator.filterPayables(sorted, filter: .thisMonth, today: today, calendar: cal)
        #expect(monthFiltered.map(\.title) == ["Apple Music", "Zebra Cloud", "Day Six", "Rent"])
    }

    @Test func widgetMediumAndNextDueSummariesWithMultiCurrency() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 10)
        let usLocale = Locale(identifier: "en_US")

        let eurSub = WidgetPayableItem(
            id: UUID(),
            title: "European Cloud",
            amount: 10.0,
            currencyCode: "EUR",
            nextDueDate: utcDate(2026, 12, 11),
            categoryHexColor: "#007AFF",
            payableHexColor: "#007AFF"
        )
        let usdSub = WidgetPayableItem(
            id: UUID(),
            title: "Streaming",
            amount: 20.0,
            currencyCode: "USD",
            nextDueDate: utcDate(2026, 12, 15),
            categoryHexColor: "#FF3B30",
            payableHexColor: "#FF3B30"
        )
        let unknownSub = WidgetPayableItem(
            id: UUID(),
            title: "Exotic",
            amount: 500.0,
            currencyCode: "XYZ",
            nextDueDate: utcDate(2026, 12, 20),
            categoryHexColor: "#34C759",
            payableHexColor: "#34C759"
        )

        let snapshot = WidgetSnapshot(
            generatedAt: today,
            defaultCurrency: "USD",
            liveRatesPerUSD: ["USD": 1.0, "EUR": 0.5], // 1 EUR = 2 USD
            items: [usdSub, unknownSub, eurSub]
        )

        // Small / Lock Screen Next Due summary picks earliest item (EUR 10 -> USD 20)
        let nextDue = WidgetSummaryCalculator.buildNextDueSummary(
            snapshot: snapshot,
            today: today,
            calendar: cal,
            locale: usLocale
        )
        #expect(nextDue.item?.title == "European Cloud")
        #expect(nextDue.daysUntil == 1)
        #expect(nextDue.formattedAmount == "$20.00")

        // Medium summary in showTomorrow = true mode ("Next Due")
        let nextDueMedium = WidgetSummaryCalculator.buildMediumSummary(
            snapshot: snapshot,
            config: WidgetAppearanceConfig(payablesFilter: .all, showTomorrow: true),
            today: today,
            calendar: cal,
            locale: usLocale
        )
        #expect(nextDueMedium.primaryLabel == "Next Due")
        #expect(nextDueMedium.formattedAmount == "$20.00")
        #expect(nextDueMedium.count == 3)
        #expect(nextDueMedium.countLabel == "Total Active")

        // Medium summary in showTomorrow = false mode ("Period Total", excludes unconverted XYZ safely)
        let monthTotalMedium = WidgetSummaryCalculator.buildMediumSummary(
            snapshot: snapshot,
            config: WidgetAppearanceConfig(payablesFilter: .thisMonth, showTomorrow: false),
            today: today,
            calendar: cal,
            locale: usLocale
        )
        #expect(monthTotalMedium.primaryLabel == "December 2026")
        #expect(monthTotalMedium.formattedAmount == "$40.00") // 20 + 20 + 0 (XYZ)
        #expect(monthTotalMedium.count == 3)
        #expect(monthTotalMedium.countLabel == "Due Soon")
    }

    @Test func widgetDeepLinkAndAppearanceConfigRoundTrip() throws {
        let sampleID = UUID()
        let payableURL = WidgetDeepLink.payable(id: sampleID).url
        #expect(WidgetDeepLink.parse(payableURL) == .payable(id: sampleID))

        let allURL = WidgetDeepLink.allPayables.url
        #expect(WidgetDeepLink.parse(allURL) == .allPayables)

        #expect(WidgetDeepLink.parse(URL(string: "https://example.com")!) == nil)

        let defaultConfig = WidgetAppearanceConfig.default
        #expect(!defaultConfig.isCustomized)

        var custom = defaultConfig
        custom.backgroundStyle = .tinted
        custom.tintColorHex = "#0A66C2"
        custom.tintTone = .soft
        custom.payablesFilter = .thisWeek
        custom.showTomorrow = false
        #expect(custom.isCustomized)

        let encoded = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(WidgetAppearanceConfig.self, from: encoded)
        #expect(decoded == custom)
    }

}
