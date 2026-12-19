//
//  PayablesApp.swift
//  Payables
//
//  Created by Jhay EL on 06/07/2026.
//

import SwiftUI
import SwiftData
#if os(macOS)
import Security
import Observation

@Observable
final class MacAppCommandCoordinator {
    static let shared = MacAppCommandCoordinator()

    var pendingSidebarItem: ContentView.SidebarItem?
    var newPayableTrigger: Int = 0
    var newCategoryTrigger: Int = 0
    var refreshTrigger: Int = 0

    func navigate(to item: ContentView.SidebarItem) {
        pendingSidebarItem = item
    }

    func requestNewPayable() {
        newPayableTrigger += 1
    }

    func requestNewCategory() {
        newCategoryTrigger += 1
    }

    func requestRefresh() {
        refreshTrigger += 1
    }
}
#endif

@main
struct PayablesApp: App {
    @State private var appearance = AppAppearanceManager.shared
    @State private var iconManager = AppIconManager.shared
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    private var preferredColorScheme: ColorScheme? {
        appearance.themeMode.colorScheme
    }

    private static var hasCloudKitEntitlement: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(
                  task,
                  "com.apple.developer.icloud-container-identifiers" as CFString,
                  nil
              ) else {
            return false
        }
        if let containers = value as? [String] {
            return containers.contains("iCloud.jhay.el.Payables")
        }
        return false
        #else
        return true
        #endif
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Payable.self,
            Category.self,
            PaymentMethod.self,
        ])
        if PayablesApp.hasCloudKitEntitlement {
            let cloudConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .private("iCloud.jhay.el.Payables")
            )
            if let container = try? ModelContainer(for: schema, configurations: [cloudConfiguration]) {
                return container
            }
        }

        let localConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: [localConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    init() {
        NotificationManager.shared.configure(modelContainer: sharedModelContainer)
        AiSummaryNotificationService.shared.registerBackgroundTask(modelContainer: sharedModelContainer)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(preferredColorScheme)
                .tint(appearance.effectiveAccentColor)
                .environment(\.appAppearance, appearance)
                .environment(\.defaultMinListRowHeight, appearance.listDensity.minRowHeight)
                #if os(macOS)
                .frame(minWidth: 900, minHeight: 600)
                #endif
                .onAppear {
                    iconManager.restoreMacIconIfNeeded()
                    DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: sharedModelContainer.mainContext)
                    WidgetSyncCoordinator.shared.start(container: sharedModelContainer)
                    CalendarSyncManager.shared.startObserving(container: sharedModelContainer)
                    AiSummaryNotificationService.shared.startObserving(container: sharedModelContainer)
                    AiSummaryNotificationService.shared.scheduleBackgroundRefreshIfNeeded()
                    Task {
                        await NotificationManager.shared.checkAuthorizationStatus()
                        await exchangeService.ensureRatesLoaded()
                        WidgetSyncCoordinator.shared.syncNow(modelContext: sharedModelContainer.mainContext)
                    }
                }
                .onChange(of: defaultCurrency) { _, _ in
                    WidgetSyncCoordinator.shared.syncNow(modelContext: sharedModelContainer.mainContext)
                }
                .onChange(of: appearance.themeMode) { _, _ in
                    WidgetSyncCoordinator.shared.reloadWidgetTimelines()
                }
                .onChange(of: appearance.activeAccentLabel) { _, _ in
                    WidgetSyncCoordinator.shared.reloadWidgetTimelines()
                }
                .onChange(of: exchangeService.lastUpdated) { _, _ in
                    WidgetSyncCoordinator.shared.syncNow(modelContext: sharedModelContainer.mainContext)
                }
        }
        .modelContainer(sharedModelContainer)
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        .commands {
            SidebarCommands()

            CommandGroup(replacing: .newItem) {
                Button("New Payable…") {
                    MacAppCommandCoordinator.shared.requestNewPayable()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("New Category…") {
                    MacAppCommandCoordinator.shared.requestNewCategory()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    MacAppCommandCoordinator.shared.navigate(to: .settings)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu("Navigate") {
                Button("Dashboard") {
                    MacAppCommandCoordinator.shared.navigate(to: .dashboard)
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("All Payables") {
                    MacAppCommandCoordinator.shared.navigate(to: .allPayables)
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("This Week") {
                    MacAppCommandCoordinator.shared.navigate(to: .thisWeek)
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("This Month") {
                    MacAppCommandCoordinator.shared.navigate(to: .thisMonth)
                }
                .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button("Insights") {
                    MacAppCommandCoordinator.shared.navigate(to: .insights)
                }
                .keyboardShortcut("5", modifiers: .command)

                Button("AI Savings Advisor") {
                    MacAppCommandCoordinator.shared.navigate(to: .aiAdvisor)
                }
                .keyboardShortcut("6", modifiers: .command)

                Button("Price Tracker") {
                    MacAppCommandCoordinator.shared.navigate(to: .priceTracker)
                }
                .keyboardShortcut("7", modifiers: .command)

                Divider()

                Button("Refresh") {
                    MacAppCommandCoordinator.shared.requestRefresh()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        #endif
    }
}
