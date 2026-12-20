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
}
