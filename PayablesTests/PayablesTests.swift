//
//  PayablesTests.swift
//  PayablesTests
//
//  Created by Jhay EL on 06/07/2026.
//

import Foundation
import SwiftUI
import Testing
@testable import Payables

struct PayablesTests {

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

    @Test @MainActor func backupPayloadEncodingDecoding() throws {
        let catId = UUID()
        let methId = UUID()
        let payId = UUID()
        let fixedDate = Date(timeIntervalSince1970: 1700000000)

        let categoryDTO = CategoryDTO(
            id: catId,
            name: "Cloud",
            iconName: "cloud.fill",
            hexColor: "#007AFF",
            isDefault: true
        )

        let methodDTO = PaymentMethodDTO(
            id: methId,
            name: "Apple Pay",
            lastFourDigits: nil,
            iconName: "apple.logo",
            hexColor: "#000000",
            isDefault: true
        )

        let payableDTO = PayableDTO(
            id: payId,
            title: "iCloud Storage",
            planDetails: "200GB",
            amount: 2.99,
            currencyCode: "USD",
            billingCycleRaw: "Monthly",
            startDate: fixedDate,
            nextDueDate: fixedDate,
            endDate: nil,
            isRecurring: true,
            isPaused: false,
            isFinished: false,
            notes: "200GB tier",
            websiteURLString: "https://apple.com",
            iconName: "cloud.fill",
            customIconFileName: "apple_12345.png",
            brandColorsCSV: "#007AFF,#000000",
            hexColor: "#007AFF",
            categoryId: catId,
            paymentMethodId: methId
        )

        let payload = BackupPayload(
            version: 1,
            appName: "Payables",
            exportedAt: fixedDate,
            categories: [categoryDTO],
            paymentMethods: [methodDTO],
            payables: [payableDTO]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        #expect(!data.isEmpty)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedPayload = try decoder.decode(BackupPayload.self, from: data)

        #expect(decodedPayload.version == 1)
        #expect(decodedPayload.payables.count == 1)
        #expect(decodedPayload.payables.first?.title == "iCloud Storage")
        #expect(decodedPayload.payables.first?.customIconFileName == "apple_12345.png")
        #expect(decodedPayload.payables.first?.brandColorsCSV == "#007AFF,#000000")
        #expect(decodedPayload.categories.first?.name == "Cloud")
        #expect(decodedPayload.paymentMethods.first?.name == "Apple Pay")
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

    @MainActor
    @Test func csvExporterGeneration() {
        let item = Payable(
            title: "Netflix, Inc.",
            amount: 19.99,
            currencyCode: "USD",
            billingCycle: .monthly,
            notes: "Family \"Special\" Plan"
        )

        let csv = CSVExporter.generateCSV(from: [item])
        #expect(csv.contains("Title,Amount,Currency,Billing Cycle"))
        // Check escaping of commas and quotes
        #expect(csv.contains("\"Netflix, Inc.\""))
        #expect(csv.contains("\"Family \"\"Special\"\" Plan\""))
    }

    @Test func brandfetchDomainNormalizationAndSanitization() {
        #expect(BrandfetchService.normalizeDomain("Apple") == "apple.com")
        #expect(BrandfetchService.normalizeDomain("https://www.netflix.com/browse?track=1") == "netflix.com")
        #expect(BrandfetchService.normalizeDomain("http://spotify.com/") == "spotify.com")
        #expect(BrandfetchService.normalizeDomain("   ") == "")
        #expect(BrandfetchService.sanitizeApiKey(" bf-key-123 \n\t ") == "bf-key-123")
    }

    @Test func brandfetchJsonParsingPrefersRasterFormatsAndExtractsColors() {
        let json = """
        {
          "name": "Netflix",
          "domain": "netflix.com",
          "logos": [
            {
              "type": "icon",
              "theme": "dark",
              "formats": [
                { "src": "https://cdn.brandfetch.io/netflix/icon.svg", "format": "svg" },
                { "src": "https://cdn.brandfetch.io/netflix/icon.png", "format": "png" }
              ]
            }
          ],
          "colors": [
            { "hex": "#E50914", "type": "accent" },
            { "hex": "#221F1F", "type": "dark" }
          ]
        }
        """

        let parsed = BrandfetchService.parseBrandData(Data(json.utf8))
        #expect(parsed != nil)
        #expect(parsed?.name == "Netflix")
        #expect(parsed?.domain == "netflix.com")
        #expect(parsed?.logos.count == 1)
        #expect(parsed?.logos.first?.formats.count == 1)
        #expect(parsed?.logos.first?.formats.first?.format == "png")
        #expect(parsed?.colors.map(\.hex) == ["#E50914", "#221F1F"])
    }
}
