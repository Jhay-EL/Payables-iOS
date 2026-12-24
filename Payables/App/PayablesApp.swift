//
//  PayablesApp.swift
//  Payables
//
//  Created by Jhay EL on 06/07/2026.
//

import SwiftUI
import SwiftData
import AppIntents
#if os(macOS)
import Security
#endif

@main
struct PayablesApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var macAppDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @State private var appearance = AppAppearanceManager.shared
    @State private var iconManager = AppIconManager.shared
    @AppStorage("defaultCurrency") private var defaultCurrency = CurrencyOption.detectedRegionalCurrencyCode()
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var didBootstrapServices = false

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
        var cloudKitFallbackReason: String? = nil

        if PayablesApp.hasCloudKitEntitlement {
            let cloudConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .private(CloudKitSyncCoordinator.containerIdentifier)
            )
            do {
                let container = try ModelContainer(for: schema, configurations: [cloudConfiguration])
                CloudKitSyncCoordinator.shared.configure(cloudKitActive: true)
                return container
            } catch {
                cloudKitFallbackReason = error.localizedDescription
            }
        } else {
            cloudKitFallbackReason = "iCloud entitlement not present in this build"
        }

        let localConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [localConfiguration])
            CloudKitSyncCoordinator.shared.configure(
                cloudKitActive: false,
                fallbackReason: cloudKitFallbackReason
            )
            return container
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    init() {
        CurrencyOption.seedDefaultCurrencyFromRegionIfNeeded()
        NotificationManager.shared.configure(modelContainer: sharedModelContainer)
        AiSummaryNotificationService.shared.registerBackgroundTask(modelContainer: sharedModelContainer)
        PayablesIntentDataStore.shared.configure(modelContainer: sharedModelContainer)
    }

    private func hasForeignCurrencyPayables(for mainCurrency: String, in context: ModelContext) -> Bool {
        let normalizedMain = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let descriptor = FetchDescriptor<Payable>()
        let payables = (try? context.fetch(descriptor)) ?? []
        return payables.contains {
            $0.activeCurrencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != normalizedMain
        }
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .observeVerticalSideBar()
                .preferredColorScheme(preferredColorScheme)
                .tint(appearance.rootWindowTint)
                .environment(\.appAppearance, appearance)
                .environment(\.defaultMinListRowHeight, appearance.listDensity.minRowHeight)
                #if os(macOS)
                .frame(minWidth: 900, minHeight: 600)
                .handlesExternalEvents(preferring: Set(["*"]), allowing: Set(["*"]))
                #endif
                .onAppear {
                    guard !didBootstrapServices else { return }
                    didBootstrapServices = true
                    iconManager.restoreMacIconIfNeeded()
                    DataSeedHelper.seedDefaultCategoriesIfNeeded(modelContext: sharedModelContainer.mainContext)
                    CloudKitSyncCoordinator.shared.startObserving(container: sharedModelContainer)
                    WidgetSyncCoordinator.shared.start(container: sharedModelContainer)
                    #if os(iOS)
                    WatchSyncCoordinator.shared.start(container: sharedModelContainer)
                    #endif
                    CalendarSyncManager.shared.startObserving(container: sharedModelContainer)
                    AiSummaryNotificationService.shared.startObserving(container: sharedModelContainer)
                    AiSummaryNotificationService.shared.scheduleBackgroundRefreshIfNeeded()
                    PayableSpotlightIndexer.shared.startObserving(container: sharedModelContainer)
                    Task {
                        PayablesShortcutsProvider.updateAppShortcutParameters()
                        await NotificationManager.shared.checkAuthorizationStatus()
                        let hasForeign = hasForeignCurrencyPayables(for: defaultCurrency, in: sharedModelContainer.mainContext)
                        await exchangeService.ensureRatesLoaded(mainCurrency: defaultCurrency, hasForeignPayables: hasForeign)
                    }
                }
                .onChange(of: defaultCurrency) { _, newCurrency in
                    let hasForeign = hasForeignCurrencyPayables(for: newCurrency, in: sharedModelContainer.mainContext)
                    Task {
                        await exchangeService.handleDefaultCurrencyChanged(to: newCurrency, hasForeignPayables: hasForeign)
                        WidgetSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150)
                        #if os(iOS)
                        WatchSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150)
                        #endif
                    }
                }
                .onChange(of: appearance.themeMode) { _, _ in
                    WidgetSyncCoordinator.shared.reloadWidgetTimelines()
                }
                .onChange(of: appearance.activeAccentLabel) { _, _ in
                    WidgetSyncCoordinator.shared.reloadWidgetTimelines()
                    #if os(iOS)
                    WatchSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150)
                    #endif
                }
                .onChange(of: exchangeService.rateTable) { _, _ in
                    WidgetSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150)
                    #if os(iOS)
                    WatchSyncCoordinator.shared.scheduleSync(delayMilliseconds: 150)
                    #endif
                }
                .onChange(of: scenePhase) { _, newPhase in
                    #if os(iOS)
                    if newPhase == .active {
                        WatchSyncCoordinator.shared.handleAppBecameActive()
                    }
                    #endif
                }
        }
        .modelContainer(sharedModelContainer)
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        .handlesExternalEvents(matching: Set(["*"]))
        .commands {
            PayablesMacCommands()
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .preferredColorScheme(preferredColorScheme)
                .tint(appearance.rootWindowTint)
                .environment(\.appAppearance, appearance)
                .environment(\.defaultMinListRowHeight, appearance.listDensity.minRowHeight)
                .modelContainer(sharedModelContainer)
                .frame(minWidth: 740, idealWidth: 840, minHeight: 540, idealHeight: 620)
        }
        .windowToolbarStyle(.unified)
        #endif
    }
}
