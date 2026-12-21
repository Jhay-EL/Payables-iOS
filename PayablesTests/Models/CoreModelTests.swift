//
//  CoreModelTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct CoreModelTests {

    @Test func billingCycleAdvancement() {
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 15
        let baseDate = calendar.date(from: components)!

        let nextWeek = BillingCycle.weekly.advance(date: baseDate, calendar: calendar)
        #expect(calendar.component(.day, from: nextWeek) == 22)

        let nextMonth = BillingCycle.monthly.advance(date: baseDate, calendar: calendar)
        #expect(calendar.component(.month, from: nextMonth) == 2)
        #expect(calendar.component(.day, from: nextMonth) == 15)

        let nextQuarter = BillingCycle.quarterly.advance(date: baseDate, calendar: calendar)
        #expect(calendar.component(.month, from: nextQuarter) == 4)

        let nextYear = BillingCycle.yearly.advance(date: baseDate, calendar: calendar)
        #expect(calendar.component(.year, from: nextYear) == 2027)
    }

    @Test func monthlySpendNormalization() {
        let weeklySpend = BillingCycle.weekly.monthlyEquivalent(for: 120)
        #expect(weeklySpend == 520)

        let monthlySpend = BillingCycle.monthly.monthlyEquivalent(for: 15)
        #expect(monthlySpend == 15)

        let quarterlySpend = BillingCycle.quarterly.monthlyEquivalent(for: 30)
        #expect(quarterlySpend == 10)

        let yearlySpend = BillingCycle.yearly.monthlyEquivalent(for: 120)
        #expect(yearlySpend == 10)
    }

    @Test func payableDueDateCalculation() {
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        let pastStartDate = calendar.date(from: components)!

        var refComponents = DateComponents()
        refComponents.year = 2026
        refComponents.month = 2
        refComponents.day = 10
        let referenceDate = calendar.date(from: refComponents)!

        let nextDue = BillingCycle.monthly.calculateNextDueDate(from: pastStartDate, relativeTo: referenceDate, calendar: calendar)
        #expect(calendar.component(.month, from: nextDue) == 3)
        #expect(calendar.component(.day, from: nextDue) == 1)
    }

    @Test func payableMarkAsPaidAdvancesDueDate() {
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = 2026
        components.month = 3
        components.day = 15
        let startDate = calendar.date(from: components)!

        let payable = Payable(
            title: "Music Streaming",
            amount: 10.99,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: startDate
        )
        payable.nextDueDate = startDate

        payable.markAsPaid(currentDate: startDate, calendar: calendar)
        #expect(calendar.component(.month, from: payable.nextDueDate) == 4)
        #expect(calendar.component(.day, from: payable.nextDueDate) == 15)
        #expect(payable.isFinished == false)
    }

    @Test func payableNonRecurringFinishesOnPayment() {
        let startDate = Date()
        let payable = Payable(
            title: "Concert Ticket",
            amount: 75.00,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: startDate,
            isRecurring: false
        )

        payable.markAsPaid(currentDate: startDate)
        #expect(payable.isFinished == true)
        #expect(payable.finishedAt != nil)
    }

    @Test func payablePauseAndResume() {
        let payable = Payable(
            title: "Gym Membership",
            amount: 50.00,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: Date()
        )

        #expect(payable.isPaused == false)
        payable.togglePause()
        #expect(payable.isPaused == true)
        #expect(payable.relativeDueDateString == "Paused")

        payable.togglePause()
        #expect(payable.isPaused == false)
    }

    @Test func categoryAndPaymentAssociation() {
        let category = Category(name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55")
        let paymentMethod = PaymentMethod(name: "Apple Card", lastFourDigits: "1234", iconName: "creditcard.fill", hexColor: "#000000")

        let payable = Payable(
            title: "Movie Sub",
            amount: 15.00,
            currencyCode: "USD",
            billingCycle: .monthly,
            category: category,
            paymentMethod: paymentMethod
        )

        #expect(payable.category?.name == "Entertainment")
        #expect(payable.paymentMethod?.displayTitle == "Apple Card (••1234)")
    }

    @Test func colorHexParsing() {
        let colorBlue = Color(hex: "#007AFF")
        let hexString = colorBlue.toHex()
        #expect(hexString.hasPrefix("#"))
    }


    @Test func currencyConversion() {
        let sameAmount = CurrencyConverter.convert(amount: 100, from: "USD", to: "USD")
        #expect(sameAmount == 100)

        let eurToUsd = CurrencyConverter.convert(amount: 10, from: "EUR", to: "USD")
        #expect(eurToUsd == 10.80)

        let euroPayable = Payable(
            title: "Euro VPS",
            amount: 10,
            currencyCode: "EUR",
            billingCycle: .monthly
        )
        let converted = euroPayable.convertedMonthlyEquivalent(targetCurrency: "USD")
        #expect(converted == 10.80)
        #expect(euroPayable.convertedAmountString(targetCurrency: "USD") != nil)
        #expect(euroPayable.convertedAmountString(targetCurrency: "EUR") == nil)
    }

    // MARK: - Payment Plan & Payment History Tests (Android Parity)

    @Test func ongoingSubscriptionPaymentHistoryOrderAndEarlyMarkPaid() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }

        let start = makeDate(2026, 1, 25)
        let today = makeDate(2026, 4, 20)

        let payable = Payable(
            title: "Glovo",
            amount: 5.99,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: start
        )
        payable.nextDueDate = makeDate(2026, 4, 25)

        let summary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "EUR",
            today: today,
            calendar: calendar
        )

        #expect(summary.kind == .paymentHistory)
        #expect(summary.paidCount == 3) // Jan 25, Feb 25, Mar 25
        #expect(summary.scheduledCount == 0)
        #expect(summary.totalPaidAmount == Decimal(string: "17.97")!)
        // Paid items are ordered most recent first (Mar -> Feb -> Jan)
        #expect(calendar.component(.month, from: summary.paidItems[0].date) == 3)
        #expect(calendar.component(.month, from: summary.paidItems[2].date) == 1)

        // Marking April 25 paid early adds April 25 as paid at the top
        payable.markAsPaid(currentDate: today, calendar: calendar)
        #expect(payable.paidThroughDate != nil)

        let afterMarkPaid = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "EUR",
            today: today,
            calendar: calendar
        )
        #expect(afterMarkPaid.paidCount == 4)
        #expect(calendar.component(.month, from: afterMarkPaid.paidItems[0].date) == 4)
        #expect(afterMarkPaid.totalPaidAmount == Decimal(string: "23.96")!)
    }

    @Test func fixedTermPaymentPlanShowsPaidAndUpcomingInstallmentsWithProgress() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }

        let start = makeDate(2026, 1, 15)
        let end = makeDate(2026, 6, 15) // 6 monthly installments
        let today = makeDate(2026, 3, 20)

        let payable = Payable(
            title: "Phone Installment",
            amount: 50,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: start,
            endDate: end
        )
        payable.nextDueDate = makeDate(2026, 4, 15)

        let summary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "EUR",
            today: today,
            calendar: calendar
        )

        #expect(summary.kind == .paymentPlan)
        #expect(summary.totalExpectedCount == 6)
        #expect(summary.paidCount == 3)       // Jan, Feb, Mar
        #expect(summary.scheduledCount == 3)  // Apr, May, Jun
        #expect(summary.completionProgress == 0.5)
        #expect(summary.totalPaidAmount == 150)
        #expect(summary.remainingScheduledAmount == 150)

        // Paid items most recent first (Mar, Feb, Jan) then scheduled chronologically (Apr, May, Jun)
        #expect(summary.items.count == 6)
        #expect(calendar.component(.month, from: summary.items[0].date) == 3)
        #expect(summary.items[0].status == .paid)
        #expect(calendar.component(.month, from: summary.items[3].date) == 4)
        #expect(summary.items[3].status == .scheduled)
        #expect(calendar.component(.month, from: summary.items[5].date) == 6)
        #expect(summary.items[5].status == .scheduled)
    }

    @Test func paymentHistoryRespectsHistoricalPriceChangesAndPausedCutoff() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }

        let start = makeDate(2026, 1, 1)
        let priceChangeDate = makeDate(2026, 3, 1)
        let today = makeDate(2026, 4, 10)

        let payable = Payable(
            title: "Cloud Storage",
            amount: 12,
            currencyCode: "EUR",
            billingCycle: .monthly,
            startDate: start,
            endDate: makeDate(2026, 6, 1)
        )
        payable.nextDueDate = makeDate(2026, 5, 1)
        payable.priceHistory = [
            PayablePriceHistoryEntry(effectiveDate: start, amount: 10, currencyCode: "EUR"),
            PayablePriceHistoryEntry(effectiveDate: priceChangeDate, amount: 12, currencyCode: "EUR"),
        ]

        let activeSummary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "EUR",
            today: today,
            calendar: calendar
        )
        // Paid: Jan (10) + Feb (10) + Mar (12) + Apr (12) = 44
        #expect(activeSummary.paidCount == 4)
        #expect(activeSummary.totalPaidAmount == 44)
        // Scheduled: May (12) + Jun (12) = 24
        #expect(activeSummary.scheduledCount == 2)
        #expect(activeSummary.remainingScheduledAmount == 24)

        // Pausing on March 15 hides April, May, June and adds paused banner
        payable.isPaused = true
        payable.pausedAt = makeDate(2026, 3, 15)

        let pausedSummary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "EUR",
            today: today,
            calendar: calendar
        )
        #expect(pausedSummary.paidCount == 3)
        #expect(pausedSummary.scheduledCount == 0)
        #expect(pausedSummary.totalPaidAmount == 32)
        #expect(pausedSummary.statusBannerText == "Paused — no upcoming payments")
    }

    @Test func oneTimePayableScheduleAndCompletion() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }

        let dueDate = makeDate(2026, 5, 1)
        let today = makeDate(2026, 4, 15)

        let payable = Payable(
            title: "Annual License",
            amount: 99,
            currencyCode: "USD",
            billingCycle: .yearly,
            startDate: dueDate,
            isRecurring: false
        )

        let upcoming = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "USD",
            today: today,
            calendar: calendar
        )
        #expect(upcoming.kind == .oneTime)
        #expect(upcoming.paidCount == 0)
        #expect(upcoming.scheduledCount == 1)
        #expect(upcoming.totalPaidAmount == 0)
        #expect(upcoming.remainingScheduledAmount == 99)

        payable.markAsPaid(currentDate: today, calendar: calendar)
        let completed = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: "USD",
            today: today,
            calendar: calendar
        )
        #expect(completed.paidCount == 1)
        #expect(completed.scheduledCount == 0)
        #expect(completed.totalPaidAmount == 99)
        #expect(completed.statusBannerText == "Finished — no further payments")
    }
}
