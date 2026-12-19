//
//  PayablesApp.swift
//  Payables
//
//  Created by Jhay EL on 06/07/2026.
//

import SwiftUI
import SwiftData

@main
struct PayablesApp: App {
    @State private var appearance = AppAppearanceManager.shared
    @State private var iconManager = AppIconManager.shared
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    private var preferredColorScheme: ColorScheme? {
        appearance.themeMode.colorScheme
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Payable.self,
            Category.self,
            PaymentMethod.self,
        ])
        let cloudConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private("iCloud.jhay.el.Payables")
        )

        do {
            return try ModelContainer(for: schema, configurations: [cloudConfiguration])
        } catch {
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
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(preferredColorScheme)
                .tint(appearance.effectiveAccentColor)
                .environment(\.appAppearance, appearance)
                .environment(\.defaultMinListRowHeight, appearance.listDensity.minRowHeight)
                .onAppear {
                    iconManager.restoreMacIconIfNeeded()
                    DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: sharedModelContainer.mainContext)
                    WidgetSyncCoordinator.shared.start(container: sharedModelContainer)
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
        .defaultSize(width: 1050, height: 720)
        .commands {
            SidebarCommands()
        }
        #endif
    }
}
