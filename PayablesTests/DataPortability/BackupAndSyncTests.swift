//
//  BackupAndSyncTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct BackupAndSyncTests {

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

    @Test @MainActor func deduplicateCategoriesMergesRenamedCanonicalUUIDConflict() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Device A renamed Entertainment -> Streaming (keeping its canonical UUID);
        // Device B seeded default Entertainment with the same canonical UUID.
        let canonicalID = DataSeedHelper.defaultCategories[1].id
        let renamedCat = Payables.Category(id: canonicalID, name: "Streaming", iconName: "tv.fill", hexColor: "#FF2D55", isDefault: false)
        let freshlySeeded = Payables.Category(id: canonicalID, name: "Entertainment", iconName: "film.fill", hexColor: "#FF2D55", isDefault: true)
        context.insert(renamedCat)
        context.insert(freshlySeeded)

        let p1 = Payable(title: "Netflix", amount: 15.99, category: freshlySeeded)
        context.insert(p1)
        try context.save()

        let removed = BackupManager.deduplicateCategories(in: context)
        #expect(removed == 1)

        let remaining = try context.fetch(FetchDescriptor<Payables.Category>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.name == "Streaming")
        let payables = try context.fetch(FetchDescriptor<Payable>())
        #expect(payables.first?.category?.persistentModelID == remaining.first?.persistentModelID)
    }

    @Test @MainActor func deduplicatePayablesMergesIdenticalUUIDAndPreservesBlobs() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let sharedID = UUID()
        let olderDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newerDate = Date(timeIntervalSince1970: 1_700_010_000)
        let sampleIconBytes = Data([0x89, 0x50, 0x4E, 0x47])

        let older = Payable(
            id: sharedID,
            title: "Spotify Old",
            amount: 9.99,
            customIconFileName: "spotify.png",
            customIconData: sampleIconBytes,
            createdAt: olderDate,
            updatedAt: olderDate
        )
        let newer = Payable(
            id: sharedID,
            title: "Spotify New",
            amount: 11.99,
            createdAt: olderDate,
            updatedAt: newerDate
        )
        context.insert(older)
        context.insert(newer)
        try context.save()

        let removed = BackupManager.deduplicatePayables(in: context)
        #expect(removed == 1)

        let remaining = try context.fetch(FetchDescriptor<Payable>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.title == "Spotify New")
        #expect(remaining.first?.amount == Decimal(string: "11.99"))
        #expect(remaining.first?.customIconData == sampleIconBytes)
        #expect(remaining.first?.customIconFileName == "spotify.png")
    }

    @Test @MainActor func intentDataStoreFetchByIDsHandlesDuplicatePayableUUIDsSafely() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let suiteName = "BackupAndSyncIntentDupTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dupID = UUID()
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_050_000)
        context.insert(Payable(id: dupID, title: "Old Copy", amount: 5.00, createdAt: t1, updatedAt: t1))
        context.insert(Payable(id: dupID, title: "Latest Copy", amount: 7.50, createdAt: t1, updatedAt: t2))
        try context.save()

        let store = PayablesIntentDataStore(modelContainer: container, defaults: defaults, performSideEffects: false)
        let results = try store.fetchPayables(ids: [dupID])
        #expect(results.count == 1)
        #expect(results.first?.title == "Latest Copy")
    }

    @Test @MainActor func iosBackupEmbedsCustomIconsAndPreservesExistingIconData() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let sourceContainer = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        let targetContainer = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )

        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = try #require(Data(base64Encoded: pngBase64))
        let testFileName = "test_ios_backup_icon_998.png"
        let savedName = try #require(
            CustomIconsStore.shared.saveRestoredImageData(
                pngData,
                preferredFileName: testFileName,
                brandName: "IconTest",
                brandColorHexes: ["#007AFF"]
            )
        )
        defer {
            CustomIconsStore.shared.deleteIcons(fileNames: [savedName])
        }

        let payID = UUID()
        let payable = Payable(
            id: payID,
            title: "IconTest",
            amount: 12.99,
            customIconFileName: savedName,
            customIconData: pngData
        )
        sourceContainer.mainContext.insert(payable)
        try sourceContainer.mainContext.save()

        // Export backup and verify iconFiles is populated
        let payload = try BackupManager.createBackup(modelContext: sourceContainer.mainContext)
        #expect(payload.iconFiles?[savedName] != nil)

        // Encode to JSON, delete local disk icon to simulate restoring on a fresh device
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(payload)
        CustomIconsStore.shared.deleteIcons(fileNames: [savedName])
        #expect(CustomIconsStore.shared.loadImage(fileName: savedName) == nil)

        // Restore into clean target container
        let restoreResult = try BackupManager.restoreFromJSONData(jsonData, modelContext: targetContainer.mainContext)
        #expect(restoreResult.sourceFormat == .ios)
        #expect(restoreResult.restoredIconsCount == 1)
        #expect(CustomIconsStore.shared.loadImage(fileName: savedName) != nil)

        let restoredPayables = try targetContainer.mainContext.fetch(FetchDescriptor<Payable>())
        #expect(restoredPayables.first?.customIconData != nil)

        // Now simulate restoring an older backup (iconFiles == nil) when local file is absent:
        // existing.customIconData must be preserved rather than wiped to nil.
        CustomIconsStore.shared.deleteIcons(fileNames: [savedName])
        let legacyPayload = BackupPayload(
            version: payload.version,
            appName: payload.appName,
            exportedAt: payload.exportedAt,
            categories: payload.categories,
            paymentMethods: payload.paymentMethods,
            payables: payload.payables,
            iconFiles: nil
        )
        try BackupManager.restoreBackup(legacyPayload, modelContext: targetContainer.mainContext)
        let afterLegacyRestore = try targetContainer.mainContext.fetch(FetchDescriptor<Payable>())
        #expect(afterLegacyRestore.first?.customIconData != nil)
    }

    @Test @MainActor func seedDefaultPaymentMethodsRunsWhenCategoriesAlreadyExist() throws {
        let schema = Schema([Payable.self, Payables.Category.self, PaymentMethod.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        context.insert(Payables.Category(name: "Custom Only"))
        try context.save()

        DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: context)

        let categories = try context.fetch(FetchDescriptor<Payables.Category>())
        let methods = try context.fetch(FetchDescriptor<PaymentMethod>())
        #expect(categories.count == 1)
        #expect(methods.count == DataSeedHelper.defaultPaymentMethods.count)
    }

}
