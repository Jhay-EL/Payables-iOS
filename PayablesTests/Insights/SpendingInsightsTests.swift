//
//  SpendingInsightsTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct SpendingInsightsTests {

    @Test func insightsAverageCostAndBreakdownExcludeOneTimeAndConvertCurrencies() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)
        let entCategory = Payables.Category(name: "Entertainment")
        let travelCategory = Payables.Category(name: "Travel")

        let netflix = Payable(
            title: "Netflix",
            amount: 15,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true,
            category: entCategory
        )
        let usdTool = Payable(
            title: "Tool",
            amount: 10.80,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true
        )
        let flight = Payable(
            title: "Flight",
            amount: 500,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: false,
            category: travelCategory
        )

        // With live rate 1 USD = 0.90 EUR? Wait: standard fallback has 1 EUR = 1.08 USD -> 10.80 USD = 10.00 EUR
        let avgMonthly = SpendingInsightsCalculator.averageCost(
            activePayables: [netflix, usdTool, flight],
            timeframe: .monthly,
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(abs(avgMonthly - 25.0) < 0.01)

        let breakdown = SpendingInsightsCalculator.calculateBreakdown(
            activePayables: [netflix, usdTool, flight],
            dimension: .category,
            timeframe: .monthly,
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(abs((breakdown["Entertainment"] ?? 0) - 15.0) < 0.01)
        #expect(abs((breakdown["Not set"] ?? 0) - 10.0) < 0.01)
        #expect(breakdown["Travel"] == nil)

        // Verify liveRatesPerUSD overrides standard rates
        let liveRates = ["USD": 1.0, "EUR": 0.5] // 1 USD = 0.5 EUR -> 10.80 USD = 5.40 EUR
        let liveAvg = SpendingInsightsCalculator.averageCost(
            activePayables: [netflix, usdTool],
            timeframe: .monthly,
            mainCurrency: "EUR",
            today: today,
            calendar: cal,
            liveRatesPerUSD: liveRates
        )
        #expect(abs(liveAvg - 20.40) < 0.01)
    }

    @Test func insightsForecastRespectsEndDateOneTimeAndPriceHistory() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)

        let endingSoon = Payable(
            title: "Installment",
            amount: 20,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 11, 10),
            endDate: utcDate(2027, 1, 10),
            isRecurring: true
        )
        endingSoon.nextDueDate = utcDate(2026, 12, 10)

        let oneTimeUpcoming = Payable(
            title: "Dentist",
            amount: 50,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2027, 2, 1),
            isRecurring: false
        )
        oneTimeUpcoming.nextDueDate = utcDate(2027, 2, 1)

        let forecast = SpendingInsightsCalculator.calculateSpendingForecast(
            activePayables: [endingSoon, oneTimeUpcoming],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )

        #expect(abs(forecast.forecast3Months - 90.0) < 0.001)
        #expect(abs(forecast.forecast6Months - 90.0) < 0.001)
        #expect(abs(forecast.forecast1Year - 90.0) < 0.001)
        #expect(forecast.trend3Months == .up)
        #expect(forecast.trend6Months == .down)
        #expect(forecast.trend1Year == .down)

        // Scheduled future price hike via priceHistory
        let spotify = Payable(
            title: "Spotify",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 1, 10),
            isRecurring: true
        )
        spotify.nextDueDate = utcDate(2026, 12, 10)
        spotify.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: utcDate(2026, 1, 10), amount: 10, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: utcDate(2027, 1, 10), amount: 15, currencyCode: "EUR")
        ]

        let priceHikeForecast = SpendingInsightsCalculator.calculateSpendingForecast(
            activePayables: [spotify],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(abs(priceHikeForecast.forecast3Months - 40.0) < 0.001)
        #expect(abs(priceHikeForecast.forecast6Months - 85.0) < 0.001)
        #expect(abs(priceHikeForecast.forecast1Year - 175.0) < 0.001)
    }

    @Test func insightsForecastComputesRemainingThisMonthNextMonthAnd12MonthTimeline() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)

        let monthly = Payable(
            title: "Cloud",
            amount: 20,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 11, 10),
            isRecurring: true
        )
        monthly.nextDueDate = utcDate(2026, 12, 10)

        let yearlySpike = Payable(
            title: "Car Insurance",
            amount: 300,
            currencyCode: "EUR",
            billingCycle: .yearly,
            startDate: utcDate(2026, 3, 15),
            isRecurring: true
        )
        yearlySpike.nextDueDate = utcDate(2027, 3, 15)

        let forecast = SpendingInsightsCalculator.calculateSpendingForecast(
            activePayables: [monthly, yearlySpike],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )

        #expect(abs(forecast.dueRemainingThisMonth - 20.0) < 0.001)
        #expect(abs(forecast.dueNextMonth - 20.0) < 0.001)
        #expect(forecast.monthlyTimeline.count == 12)
        #expect(forecast.monthlyTimeline.first?.month == InsightsYearMonth(year: 2026, month: 12))

        let marchPoint = forecast.monthlyTimeline.first { $0.month == InsightsYearMonth(year: 2027, month: 3) }
        #expect(abs((marchPoint?.amount ?? 0) - 320.0) < 0.001)
        #expect(marchPoint?.paymentCount == 2)
    }

    @Test func insightsBreakdownGroupsByPaymentMethodAndCycleAndDrillsDown() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)
        let visa = PaymentMethod(name: "Visa")
        let cash = PaymentMethod(name: "Cash")

        let p1 = Payable(
            title: "Netflix",
            amount: 15,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true,
            paymentMethod: visa
        )
        let p2 = Payable(
            title: "Domain",
            amount: 12,
            currencyCode: "EUR",
            billingCycle: .yearly,
            startDate: today,
            isRecurring: true,
            paymentMethod: visa
        )
        let p3 = Payable(
            title: "Flight",
            amount: 400,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: false,
            paymentMethod: cash
        )

        let byPayment = SpendingInsightsCalculator.calculateBreakdown(
            activePayables: [p1, p2, p3],
            dimension: .paymentMethod,
            timeframe: .monthly,
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(byPayment.count == 1)
        #expect(abs((byPayment["Visa"] ?? 0) - 16.0) < 0.01)

        let byCycle = SpendingInsightsCalculator.calculateBreakdown(
            activePayables: [p1, p2, p3],
            dimension: .billingCycle,
            timeframe: .yearly,
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(abs((byCycle["Monthly"] ?? 0) - 180.0) < 0.01)
        #expect(abs((byCycle["Yearly"] ?? 0) - 12.0) < 0.01)

        let visaItems = SpendingInsightsCalculator.payablesMatchingBreakdownKey(
            activePayables: [p1, p2, p3],
            dimension: .paymentMethod,
            key: "Visa",
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(visaItems.map(\.title) == ["Netflix", "Domain"])
    }

    @Test func insightsTopExpensivePayablesRanking() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)

        let weeklyPlan = Payable(
            title: "Meal Box",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .weekly,
            startDate: cal.date(byAdding: .day, value: 2, to: today)!,
            isRecurring: true
        )
        weeklyPlan.nextDueDate = cal.date(byAdding: .day, value: 2, to: today)!

        let monthlyPlan = Payable(
            title: "Cloud",
            amount: 40,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: cal.date(byAdding: .day, value: 5, to: today)!,
            isRecurring: true
        )
        monthlyPlan.nextDueDate = cal.date(byAdding: .day, value: 5, to: today)!

        let oneTimeHigh = Payable(
            title: "Flight",
            amount: 500,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: cal.date(byAdding: .day, value: 10, to: today)!,
            isRecurring: false
        )
        oneTimeHigh.nextDueDate = cal.date(byAdding: .day, value: 10, to: today)!

        let dueTodayFinalEndDate = Payable(
            title: "Gym Promo",
            amount: 100,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            endDate: today,
            isRecurring: true
        )
        dueTodayFinalEndDate.nextDueDate = today

        let ranked = SpendingInsightsCalculator.topExpensivePayables(
            activePayables: [monthlyPlan, weeklyPlan, oneTimeHigh, dueTodayFinalEndDate],
            limit: 5,
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )

        #expect(ranked.map(\.payable.title) == ["Meal Box", "Flight", "Cloud", "Gym Promo"])
        #expect(ranked[0].costType == .annualized)
        #expect(ranked[1].costType == .oneTime)
        #expect(abs(ranked[1].rankedCost - 500.0) < 0.001)
        #expect(abs(ranked[2].rankedCost - 480.0) < 0.001)
        #expect(ranked[3].costType == .remaining)
        #expect(abs(ranked[3].rankedCost - 100.0) < 0.001)
    }

    @Test func insightsHistoricalSpendRespectsPausedFinishedEndDateAndPriceHistory() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)

        let active = Payable(
            title: "Music",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2026, 10, 1),
            isRecurring: true
        )

        let paused = Payable(
            title: "Gym",
            amount: 30,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2025, 11, 1),
            isRecurring: true,
            isPaused: true
        )
        paused.pausedAt = utcDate(2026, 1, 15)

        let oneTimePast = Payable(
            title: "Keyboard",
            amount: 100,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: utcDate(2025, 5, 1),
            isRecurring: false
        )

        let history = SpendingInsightsCalculator.calculateHistoricalSpend(
            allPayables: [active, paused, oneTimePast],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )

        #expect(abs(history.paidThisMonth - 10.0) < 0.001)
        #expect(abs(history.paidYearToDate - 60.0) < 0.001)
        #expect(abs(history.paidAllTime - 220.0) < 0.001)
        #expect(history.totalPaymentsCount == 7)
    }

    @Test func insightsRecentPriceChangesSortedDeltasAndSkipsNoOps() {
        let cal = utcCalendar()

        let olderChange = Payable(title: "Cloud", amount: 12, currencyCode: "EUR", billingCycle: .monthly)
        olderChange.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: utcDate(2025, 1, 1), amount: 10, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: utcDate(2026, 1, 1), amount: 12, currencyCode: "EUR")
        ]

        let newerDrop = Payable(title: "Streaming", amount: 8, currencyCode: "EUR", billingCycle: .monthly)
        newerDrop.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: utcDate(2025, 6, 1), amount: 11, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: utcDate(2026, 11, 1), amount: 8, currencyCode: "EUR")
        ]

        let noOp = Payable(title: "NoOp", amount: 9, currencyCode: "EUR", billingCycle: .monthly)
        noOp.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: utcDate(2025, 6, 1), amount: 9, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: utcDate(2026, 12, 1), amount: 9, currencyCode: "EUR")
        ]

        let changes = SpendingInsightsCalculator.extractRecentPriceChanges(
            allPayables: [olderChange, newerDrop, noOp],
            mainCurrency: "EUR",
            calendar: cal
        )

        #expect(changes.map(\.payable.title) == ["Streaming", "Cloud"])
        #expect(abs((changes[0].deltaInMainCurrency ?? 0) - (-3.0)) < 0.001)
        #expect(abs((changes[1].deltaInMainCurrency ?? 0) - 2.0) < 0.001)
    }

    @Test func insightsPausedAndExpiringSavingsAndHorizon() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)

        let paused = Payable(
            title: "Paused Sub",
            amount: 15,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true,
            isPaused: true
        )
        let expiringSoon = Payable(
            title: "Promo Plan",
            amount: 25,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            endDate: cal.date(byAdding: .day, value: 20, to: today)!,
            isRecurring: true
        )
        let expiringFar = Payable(
            title: "Long Plan",
            amount: 50,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            endDate: cal.date(byAdding: .day, value: 150, to: today)!,
            isRecurring: true
        )
        let finishedAndPaused = Payable(
            title: "Old Completed",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: today,
            isRecurring: true,
            isPaused: true,
            isFinished: true
        )

        let summary = SpendingInsightsCalculator.calculatePausedAndExpiring(
            allPayables: [paused, expiringSoon, expiringFar, finishedAndPaused],
            mainCurrency: "EUR",
            today: today,
            horizonDays: 90,
            calendar: cal
        )

        #expect(summary.pausedCount == 1)
        #expect(abs(summary.monthlySavedFromPaused - 15.0) < 0.001)
        #expect(abs(summary.yearlySavedFromPaused - 180.0) < 0.001)
        #expect(summary.expiringSoon.count == 1)
        #expect(summary.expiringSoon.first?.payable.title == "Promo Plan")
        #expect(summary.expiringSoon.first?.daysRemaining == 20)
    }

    @Test func insightsUnconvertedDetectionAndDashboardSummary() {
        let cal = utcCalendar()
        let today = utcDate(2026, 12, 4)
        let tech = Payables.Category(name: "Tech")
        let ent = Payables.Category(name: "Entertainment")

        let eur = Payable(title: "Cloud", amount: 120, currencyCode: "EUR", billingCycle: .yearly, startDate: today, category: tech)
        let usd = Payable(title: "Movie", amount: 21.60, currencyCode: "USD", billingCycle: .monthly, startDate: today, category: ent)
        let unknown = Payable(title: "Exotic", amount: 100, currencyCode: "XYZ", billingCycle: .monthly, startDate: today)
        let oneTime = Payable(title: "Gadget", amount: 999, currencyCode: "EUR", billingCycle: .monthly, startDate: today, isRecurring: false, category: tech)

        let unconverted = SpendingInsightsCalculator.countUnconvertedPayables(
            payables: [eur, usd, unknown],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        #expect(unconverted == 1)

        let dash = SpendingInsightsCalculator.summarizeForDashboard(
            activePayables: [eur, usd, unknown, oneTime],
            mainCurrency: "EUR",
            today: today,
            calendar: cal
        )
        // eur = 10/mo (Tech), usd = 20/mo (Entertainment), unknown excluded, oneTime excluded -> 30/mo, 3 recurring
        #expect(abs(dash.monthlyTotal - 30.0) < 0.01)
        #expect(dash.activeRecurringCount == 3)
        #expect(dash.topCategoryName == "Entertainment")
        #expect(abs(dash.topCategoryAmount - 20.0) < 0.01)
    }

    @Test func insightsCompactAxisLabelsShortenCleanlyAndAvoidCollisions() {
        let names = [
            "Software & Productivity",
            "Entertainment",
            "Health & Wellness",
            "Food & Drink",
            "Retail and E-commerce"
        ]
        let compact = SpendingInsightsCalculator.compactAxisLabels(for: names)
        #expect(compact["Software & Productivity"] == "Software")
        #expect(compact["Entertainment"] == "Entertainment")
        #expect(compact["Health & Wellness"] == "Health")
        #expect(compact["Food & Drink"] == "Food")
        #expect(compact["Retail and E-commerce"] == "Retail")

        // Colliding first words fall back to full distinct names
        let colliding = ["Apple Music", "Apple TV+", "Streaming & Media"]
        let resolvedColliding = SpendingInsightsCalculator.compactAxisLabels(for: colliding)
        #expect(resolvedColliding["Apple Music"] == "Apple Music")
        #expect(resolvedColliding["Apple TV+"] == "Apple TV+")
        #expect(resolvedColliding["Streaming & Media"] == "Streaming")
    }

}
