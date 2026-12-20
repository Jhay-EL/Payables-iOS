//
//  PayablesTests.swift
//  PayablesTests
//
//  Created by Jhay EL on 06/07/2026.
//

import Foundation
import SwiftData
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

    @Test func brandfetchColorSortingPrioritizesAccentOverNeutrals() {
        let json = """
        {
          "name": "Netflix",
          "domain": "netflix.com",
          "logos": [
            {
              "type": "symbol",
              "theme": "dark",
              "formats": [
                { "src": "https://cdn.brandfetch.io/netflix/symbol.png", "format": "png" }
              ]
            }
          ],
          "colors": [
            { "hex": "#000000", "type": "dark" },
            { "hex": "#FFFFFF", "type": "light" },
            { "hex": "#E50914", "type": "accent" }
          ]
        }
        """

        let parsed = BrandfetchService.parseBrandData(Data(json.utf8))
        #expect(parsed?.colors.first?.hex == "#E50914")
    }

    @Test func customIconVisualMetricsDetectsTransparentVsOpaqueAndMonochrome() {
        func makeTestImage(size: Int = 64, draw: (CGContext) -> Void) -> PlatformImage {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )!
            ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
            draw(ctx)
            let cgImage = ctx.makeImage()!
            #if canImport(UIKit)
            return UIImage(cgImage: cgImage)
            #elseif canImport(AppKit)
            return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
            #endif
        }

        // 1. Opaque full-bleed square (like Glovo)
        let opaqueIcon = makeTestImage { ctx in
            ctx.setFillColor(red: 1.0, green: 0.78, blue: 0.17, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let opaqueMetrics = CustomIconsStore.analyzeImage(opaqueIcon)
        #expect(opaqueMetrics.hasTransparentEdges == false)
        #expect(opaqueMetrics.needsLightBackingInDarkMode == false)

        // 2. Transparent colorful brand logo (like Netflix red N)
        let transparentRedLogo = makeTestImage { ctx in
            ctx.setFillColor(red: 0.90, green: 0.04, blue: 0.08, alpha: 1.0)
            ctx.fill(CGRect(x: 16, y: 8, width: 32, height: 48))
        }
        let redMetrics = CustomIconsStore.analyzeImage(transparentRedLogo)
        #expect(redMetrics.hasTransparentEdges == true)
        #expect(redMetrics.needsLightBackingInDarkMode == false)
        #expect(redMetrics.needsDarkBackingInLightMode == false)

        // 3. Transparent pure-black monochrome mark (needs light plate in Dark Mode)
        let transparentBlackLogo = makeTestImage { ctx in
            ctx.setFillColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1.0)
            ctx.fill(CGRect(x: 16, y: 16, width: 32, height: 32))
        }
        let blackMetrics = CustomIconsStore.analyzeImage(transparentBlackLogo)
        #expect(blackMetrics.hasTransparentEdges == true)
        #expect(blackMetrics.needsLightBackingInDarkMode == true)
    }

    @Test func androidColorValueConversion() {
        #expect(BackupManager.hexColor(fromAndroidColorValue: -63092859124842496) == "#1FD961")
        #expect(BackupManager.hexColor(fromAndroidColorValue: -69215098782089216) == "#0A193C")
        #expect(BackupManager.hexColor(fromAndroidColorValue: -62602949385256960) == "#2196F3")
        #expect(BackupManager.hexColor(fromAndroidColorValue: -72057594037927936) == "#000000")
        #expect(BackupManager.hexColor(fromAndroidColorValue: -4294967296) == "#FFFFFF")
        #expect(BackupManager.hexColor(fromAndroidColorValue: 0xFF1DB954) == "#1DB954")
    }

    @Test @MainActor func androidBackupRestoreIntoSwiftData() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Valid 1x1 transparent PNG base64
        let oneByOnePNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let testIconFile = "test_spotify_android_restore_999.png"
        defer {
            CustomIconsStore.shared.deleteIcons(fileNames: [testIconFile])
        }

        let json = """
        {
          "payables": [
            {
              "id": "ba3e8c11-9ae6-47b1-9cd5-4d7fc22185ba",
              "title": "Spotify",
              "amount": "11.99",
              "description": "Premium",
              "isRecurring": true,
              "billingDateMillis": 1531612800000,
              "endDateMillis": null,
              "billingCycle": "Monthly",
              "currency": "EUR",
              "category": "Entertainment",
              "paymentMethod": "Unicredit",
              "website": "www.spotify.com",
              "notes": "Family",
              "iconName": "Payment",
              "customIconUri": "file:///data/data/com.app.payables/files/brand_logos/\(testIconFile)",
              "colorValue": -63092859124842496,
              "iconColorValue": -63092859124842496,
              "isPaused": false,
              "pausedAtMillis": null,
              "isFinished": false,
              "finishedAtMillis": null,
              "createdAt": 1767383699336,
              "updatedAt": 1797086029992,
              "brandColors": "#1ED760,#191414,#FFFFFF",
              "priceHistory": [
                { "effectiveDateMillis": 1531612800000, "amount": "9.99", "currency": "EUR" },
                { "effectiveDateMillis": 1700006400000, "amount": "11.99", "currency": "EUR" }
              ],
              "paidThroughMillis": null
            }
          ],
          "categories": [],
          "customPaymentMethods": [
            {
              "id": "38b8e76b-0ecd-419b-ae6d-98178ba2cc3a",
              "name": "Unicredit",
              "lastFourDigits": "9999",
              "iconName": "AccountBalance",
              "customIconUri": null,
              "colorValue": -62602949385256960
            }
          ],
          "iconFiles": {
            "\(testIconFile)": "\(oneByOnePNG)"
          },
          "importedIconsList": []
        }
        """

        let result = try BackupManager.restoreFromJSONData(Data(json.utf8), modelContext: context)
        #expect(result.sourceFormat == .android)
        #expect(result.payablesCount == 1)
        #expect(result.categoriesCount == 1)
        #expect(result.paymentMethodsCount == 1)
        #expect(result.restoredIconsCount == 1)

        let payables = try context.fetch(FetchDescriptor<Payable>())
        #expect(payables.count == 1)
        let spotify = try #require(payables.first)
        #expect(spotify.title == "Spotify")
        #expect(spotify.planDetails == "Premium")
        #expect(spotify.amount == Decimal(string: "11.99"))
        #expect(spotify.currencyCode == "EUR")
        #expect(spotify.hexColor == "#1FD961")
        #expect(spotify.websiteURLString == "https://www.spotify.com")
        #expect(spotify.customIconFileName == testIconFile)
        #expect(spotify.brandColorsCSV == "#1ED760,#191414,#FFFFFF")
        #expect(spotify.priceHistory.count == 2)
        #expect(spotify.category?.name == "Entertainment")
        #expect(spotify.paymentMethod?.name == "Unicredit")
        #expect(spotify.paymentMethod?.lastFourDigits == "9999")
        #expect(spotify.paymentMethod?.hexColor == "#2196F3")
        #expect(spotify.paymentMethod?.iconName == "building.columns.fill")
        #expect(CustomIconsStore.shared.loadImage(fileName: testIconFile) != nil)

        // Verify idempotency when importing the same Android backup a second time
        let secondResult = try BackupManager.restoreFromJSONData(Data(json.utf8), modelContext: context)
        #expect(secondResult.payablesCount == 1)
        #expect((try context.fetch(FetchDescriptor<Payable>())).count == 1)
        #expect((try context.fetch(FetchDescriptor<Payables.Category>())).count == 1)
        #expect((try context.fetch(FetchDescriptor<PaymentMethod>())).count == 1)
    }

    @Test @MainActor func iosBackupRestoreDoesNotDuplicateSeededCategoriesOrPaymentMethods() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Simulate fresh install seeding default categories & payment methods with random UUIDs
        DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: context)
        let initialCategoryCount = try context.fetch(FetchDescriptor<Payables.Category>()).count
        let initialMethodCount = try context.fetch(FetchDescriptor<PaymentMethod>()).count
        #expect(initialCategoryCount == 9)
        #expect(initialMethodCount == 3)

        // Build an iOS backup with different UUIDs for the same category & payment method names
        let backupEntID = UUID()
        let backupCloudID = UUID()
        let backupCustomCatID = UUID()
        let backupCardID = UUID()
        let fixedDate = Date(timeIntervalSince1970: 1700000000)

        let payload = BackupPayload(
            version: 1,
            appName: "Payables Apple",
            exportedAt: fixedDate,
            categories: [
                CategoryDTO(id: backupEntID, name: "Entertainment", iconName: "tv.fill", hexColor: "#E50914", isDefault: true),
                CategoryDTO(id: backupCloudID, name: "cloud & tech", iconName: "cloud.fill", hexColor: "#5AC8FA", isDefault: true),
                CategoryDTO(id: backupCustomCatID, name: "Gaming", iconName: "gamecontroller.fill", hexColor: "#AF52DE", isDefault: false)
            ],
            paymentMethods: [
                PaymentMethodDTO(id: backupCardID, name: "Credit Card", lastFourDigits: "8888", iconName: "creditcard.fill", hexColor: "#007AFF", isDefault: true)
            ],
            payables: [
                PayableDTO(
                    id: UUID(),
                    title: "Netflix",
                    planDetails: "4K",
                    amount: 19.99,
                    currencyCode: "USD",
                    billingCycleRaw: "Monthly",
                    startDate: fixedDate,
                    nextDueDate: fixedDate,
                    endDate: nil,
                    isRecurring: true,
                    isPaused: false,
                    isFinished: false,
                    notes: "",
                    websiteURLString: "https://netflix.com",
                    iconName: "film.fill",
                    customIconFileName: nil,
                    brandColorsCSV: nil,
                    hexColor: "#E50914",
                    categoryId: backupEntID,
                    paymentMethodId: backupCardID
                )
            ]
        )

        try BackupManager.restoreBackup(payload, modelContext: context)

        let categoriesAfter = try context.fetch(FetchDescriptor<Payables.Category>())
        let methodsAfter = try context.fetch(FetchDescriptor<PaymentMethod>())
        let payablesAfter = try context.fetch(FetchDescriptor<Payable>())

        // 9 seeded + 1 new custom ("Gaming") = 10; NO duplicates of Entertainment or Cloud & Tech
        #expect(categoriesAfter.count == initialCategoryCount + 1)
        #expect(categoriesAfter.filter { $0.name.lowercased() == "entertainment" }.count == 1)
        #expect(categoriesAfter.filter { $0.name.lowercased() == "cloud & tech" }.count == 1)
        #expect(methodsAfter.count == initialMethodCount)
        #expect(payablesAfter.count == 1)
        #expect(payablesAfter.first?.category?.name == "Entertainment")
        #expect(payablesAfter.first?.paymentMethod?.name == "Credit Card")
        #expect(payablesAfter.first?.paymentMethod?.lastFourDigits == "8888")
    }

    @Test @MainActor func androidBackupRestorePrunesUnusedSeededDefaultCategories() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Simulate fresh install seeding 9 iOS default categories
        DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: context)
        #expect(try context.fetch(FetchDescriptor<Payables.Category>()).count == 9)

        let androidJSON = """
        {
          "payables": [
            {
              "id": "pay-1",
              "title": "Spotify",
              "amount": "10.99",
              "isRecurring": true,
              "billingCycle": "Monthly",
              "currency": "EUR",
              "category": "Entertainment"
            },
            {
              "id": "pay-2",
              "title": "HelloFresh",
              "amount": "49.99",
              "isRecurring": true,
              "billingCycle": "Weekly",
              "currency": "EUR",
              "category": "Food & Drink"
            }
          ],
          "categories": [
            { "id": "default_entertainment", "name": "Entertainment", "isDefault": true },
            { "id": "default_food_drink", "name": "Food & Drink", "isDefault": true }
          ],
          "customPaymentMethods": []
        }
        """

        _ = try BackupManager.restoreFromJSONData(Data(androidJSON.utf8), modelContext: context)

        let categoriesAfter = try context.fetch(FetchDescriptor<Payables.Category>())
        let names = Set(categoriesAfter.map(\.name))
        #expect(categoriesAfter.count == 2)
        #expect(names == Set(["Entertainment", "Food & Drink"]))
    }

    @Test @MainActor func deduplicateCategoriesMergesDuplicatesAndPreservesPayables() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let catA = Payables.Category(name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55", isDefault: true)
        let catB = Payables.Category(name: "entertainment", iconName: "tv.fill", hexColor: "#E50914", isDefault: false)
        context.insert(catA)
        context.insert(catB)

        let p1 = Payable(title: "Netflix", amount: 15.99, category: catA)
        let p2 = Payable(title: "Disney+", amount: 10.99, category: catB)
        context.insert(p1)
        context.insert(p2)
        try context.save()

        let removed = BackupManager.deduplicateCategories(in: context)
        #expect(removed == 1)

        let categories = try context.fetch(FetchDescriptor<Payables.Category>())
        #expect(categories.count == 1)
        let payables = try context.fetch(FetchDescriptor<Payable>())
        #expect(payables.count == 2)
        #expect(payables.allSatisfy { $0.category?.id == categories.first?.id })
    }

    @Test @MainActor func seededDefaultsUseDeterministicUUIDsAcrossInstalls() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])

        let containerA = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let containerB = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])

        DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: containerA.mainContext)
        DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: containerB.mainContext)

        let catsA = try containerA.mainContext.fetch(FetchDescriptor<Payables.Category>()).sorted { $0.name < $1.name }
        let catsB = try containerB.mainContext.fetch(FetchDescriptor<Payables.Category>()).sorted { $0.name < $1.name }
        #expect(catsA.count == DataSeedHelper.defaultCategories.count)
        #expect(catsA.map(\.id) == catsB.map(\.id))

        let methodsA = try containerA.mainContext.fetch(FetchDescriptor<PaymentMethod>()).sorted { $0.name < $1.name }
        let methodsB = try containerB.mainContext.fetch(FetchDescriptor<PaymentMethod>()).sorted { $0.name < $1.name }
        #expect(methodsA.count == DataSeedHelper.defaultPaymentMethods.count)
        #expect(methodsA.map(\.id) == methodsB.map(\.id))
    }

    @Test @MainActor func deduplicateCategoriesHandlesIdenticalUUIDCloudKitConflicts() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Simulate two devices concurrently seeding the exact same deterministic UUID before CloudKit sync
        let canonicalID = DataSeedHelper.defaultCategories[1].id // Entertainment
        let catFromDeviceA = Payables.Category(id: canonicalID, name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55", isDefault: true)
        let catFromDeviceB = Payables.Category(id: canonicalID, name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55", isDefault: true)
        context.insert(catFromDeviceA)
        context.insert(catFromDeviceB)

        let payable = Payable(title: "Apple TV+", amount: 9.99, category: catFromDeviceB)
        context.insert(payable)
        try context.save()

        let removed = BackupManager.deduplicateCategories(in: context)
        #expect(removed == 1)

        let remaining = try context.fetch(FetchDescriptor<Payables.Category>())
        #expect(remaining.count == 1)
        let fetchedPayables = try context.fetch(FetchDescriptor<Payable>())
        #expect(fetchedPayables.count == 1)
        #expect(fetchedPayables.first?.category?.persistentModelID == remaining.first?.persistentModelID)
    }

    @Test @MainActor func cloudKitCustomIconBackfillAndHydrationRoundTrip() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Valid 1x1 PNG
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = try #require(Data(base64Encoded: pngBase64))
        let testFileName = "test_cloudkit_sync_icon_999.png"

        let savedName = try #require(
            CustomIconsStore.shared.saveRestoredImageData(
                pngData,
                preferredFileName: testFileName,
                brandName: "CloudTest",
                brandColorHexes: ["#007AFF"]
            )
        )
        defer {
            CustomIconsStore.shared.deleteIcons(fileNames: [savedName])
        }

        // 1. Device A backfill: existing Payable with filename on disk but nil customIconData
        let payable = Payable(title: "CloudTest", amount: 5.99, customIconFileName: savedName)
        payable.customIconData = nil
        context.insert(payable)
        try context.save()

        let backfillResult = CloudKitSyncCoordinator.shared.syncCustomIconsWithDisk(in: context)
        #expect(backfillResult.backfilledCount == 1)
        #expect(backfillResult.hydratedCount == 0)
        #expect(payable.customIconData != nil)

        // 2. Device B hydration: local PNG does not exist yet, only CloudKit customIconData arrived
        CustomIconsStore.shared.deleteIcons(fileNames: [savedName])
        #expect(CustomIconsStore.shared.loadImage(fileName: savedName) == nil)

        let hydrateResult = CloudKitSyncCoordinator.shared.syncCustomIconsWithDisk(in: context)
        #expect(hydrateResult.backfilledCount == 0)
        #expect(hydrateResult.hydratedCount == 1)
        #expect(CustomIconsStore.shared.loadImage(fileName: savedName) != nil)
    }

    @Test @MainActor func cloudKitSyncCoordinatorLocalOnlyConfiguration() {
        let coordinator = CloudKitSyncCoordinator.shared
        let previousActive = coordinator.isCloudKitContainerActive
        let previousStatus = coordinator.status
        defer {
            if previousActive {
                coordinator.configure(cloudKitActive: true)
            } else if case .localOnly(let reason) = previousStatus {
                coordinator.configure(cloudKitActive: false, fallbackReason: reason)
            }
        }

        coordinator.configure(cloudKitActive: false, fallbackReason: "Unsigned simulator build")
        #expect(coordinator.isCloudKitContainerActive == false)
        #expect(coordinator.status == .localOnly(reason: "Unsigned simulator build"))
        #expect(coordinator.status.shortLabel == "Local Only")
    }

    // MARK: - Spending Insights Tests

    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        let cal = utcCalendar()
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return cal.date(from: comps)!
    }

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

    // MARK: - Home Screen & Lock Screen Widget Tests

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

    // MARK: - Appearance Customization & App Icon Tests

    @Test @MainActor func appAppearanceManagerPersistenceAndReset() {
        let suiteName = "PayablesAppearanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = AppAppearanceManager(defaults: defaults)
        #expect(manager.themeMode == .system)
        #expect(manager.accentMode == .systemDefault)
        #expect(manager.useMeshBackdrop == false)
        #expect(manager.surfaceStyle == .standard)
        #expect(manager.badgeStyle == .gradient)
        #expect(manager.numberFontDesign == .rounded)
        #expect(manager.listDensity == .comfortable)
        #expect(manager.defaultLaunchTab == .dashboard)
        #expect(!manager.isCustomized)

        manager.themeMode = .dark
        manager.selectPresetAccent(.violet)
        manager.useMeshBackdrop = true
        manager.gradientPreset = .aurora
        manager.surfaceStyle = .liquidGlass
        manager.badgeStyle = .tintedGlass
        manager.numberFontDesign = .monospaced
        manager.listDensity = .compact
        manager.defaultLaunchTab = .insights

        #expect(manager.isCustomized)
        #expect(manager.settingsSummaryLabel == "Dark · Violet")

        // Verify persistence across new manager instance backed by the same UserDefaults suite
        let reloaded = AppAppearanceManager(defaults: defaults)
        #expect(reloaded.themeMode == .dark)
        #expect(reloaded.accentMode == .preset)
        #expect(reloaded.accentPreset == .violet)
        #expect(reloaded.useMeshBackdrop == true)
        #expect(reloaded.gradientPreset == .aurora)
        #expect(reloaded.surfaceStyle == .liquidGlass)
        #expect(reloaded.badgeStyle == .tintedGlass)
        #expect(reloaded.numberFontDesign == .monospaced)
        #expect(reloaded.listDensity == .compact)
        #expect(reloaded.defaultLaunchTab == .insights)

        // Custom non-preset hex switches accentMode to .custom
        reloaded.selectCustomAccent(hex: "#123456")
        #expect(reloaded.accentMode == .custom)
        #expect(reloaded.activeAccentLabel == "#123456")

        // Selecting a hex that matches a curated preset maps cleanly to .preset
        reloaded.selectCustomAccent(hex: AppAccentPreset.emerald.hex)
        #expect(reloaded.accentMode == .preset)
        #expect(reloaded.accentPreset == .emerald)

        // Reset restores all defaults
        reloaded.resetToDefaults()
        #expect(!reloaded.isCustomized)
        #expect(reloaded.themeMode == .system)
        #expect(reloaded.accentMode == .systemDefault)
        #expect(reloaded.useMeshBackdrop == false)
        #expect(reloaded.surfaceStyle == .standard)
        #expect(reloaded.badgeStyle == .gradient)
        #expect(reloaded.numberFontDesign == .rounded)
        #expect(reloaded.listDensity == .comfortable)
        #expect(reloaded.defaultLaunchTab == .dashboard)
    }

    @Test func appGradientPresetMeshColorsProduceNineStops() {
        #expect(AppGradientPreset.meshPoints.count == 9)
        for preset in AppGradientPreset.allCases {
            let lightColors = preset.meshColors(for: .light, accentColor: .blue)
            let darkColors = preset.meshColors(for: .dark, accentColor: .purple)
            let darkSwatch = preset.meshColors(for: .dark, accentColor: .purple, forSwatchPreview: true)
            #expect(lightColors.count == 9)
            #expect(darkColors.count == 9)
            #expect(darkSwatch.count == 9)
        }
    }

    @Test func appIconCatalogIntegrityAndAccentPairing() {
        #expect(AppIconOption.allCases.count == 12)
        #expect(AppIconOption.default.alternateIconName == nil)

        let alternates = AppIconOption.allCases.compactMap(\.alternateIconName)
        #expect(alternates.count == 11)
        #expect(Set(alternates).count == 11)

        let previews = AppIconOption.allCases.map(\.previewAssetName)
        #expect(Set(previews).count == 12)

        #expect(AppIconOption.fromAlternateIconName(nil) == .default)
        #expect(AppIconOption.fromAlternateIconName("AppIconGlassDark") == .glassDark)
        #expect(AppIconOption.fromAlternateIconName("AppIconEmerald") == .emerald)
        #expect(AppIconOption.fromAlternateIconName("UnknownIcon") == .default)

        #expect(AppIconOption.recommendedIcon(for: .emerald, isDark: false) == .emerald)
        #expect(AppIconOption.recommendedIcon(for: .violet, isDark: true) == .violet)
        #expect(AppIconOption.recommendedIcon(for: .sunset, isDark: false) == .sunset)
        #expect(AppIconOption.recommendedIcon(for: .rose, isDark: true) == .productRedDark)
    }
}
