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
    @AppStorage("appThemeMode") private var appThemeModeRaw = AppThemeMode.system.rawValue

    private var preferredColorScheme: ColorScheme? {
        (AppThemeMode(rawValue: appThemeModeRaw) ?? .system).colorScheme
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Payable.self,
            Category.self,
            PaymentMethod.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(preferredColorScheme)
                .onAppear {
                    DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: sharedModelContainer.mainContext)
                    Task {
                        await NotificationManager.shared.checkAuthorizationStatus()
                    }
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
