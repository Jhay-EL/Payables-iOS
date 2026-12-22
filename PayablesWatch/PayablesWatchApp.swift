//
//  PayablesWatchApp.swift
//  PayablesWatch
//
//  Native watchOS entry point for Payables with synced accent color and
//  complication / Smart Stack deep link routing.
//

import Foundation
import SwiftData
import SwiftUI

@main
struct PayablesWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var connectivity = WatchConnectivityManager.shared
    @State private var watchNotifications = WatchNotificationManager.shared
    @State private var pendingDeepLink: WatchDeepLink?

    init() {
        WatchNotificationManager.shared.configure()
    }

    private var accentColor: Color {
        if let hex = connectivity.effectiveSnapshot?.accentColorHex, !hex.isEmpty {
            return WatchColorHelper.color(fromHex: hex)
        }
        return .blue
    }

    var body: some Scene {
        WindowGroup {
            WatchDashboardView(pendingDeepLink: $pendingDeepLink)
                .tint(accentColor)
                .environment(connectivity)
                .onOpenURL { url in
                    if let link = WatchDeepLink.parse(url) {
                        pendingDeepLink = link
                    }
                }
                .onChange(of: watchNotifications.pendingPayableID) { _, newID in
                    guard let newID else { return }
                    pendingDeepLink = .payable(id: newID)
                    _ = watchNotifications.consumePendingPayableID()
                }
                .onAppear {
                    if let existing = watchNotifications.consumePendingPayableID() {
                        pendingDeepLink = .payable(id: existing)
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        connectivity.handleAppBecameActive()
                    }
                }
        }
        .modelContainer(WatchCloudSyncManager.shared.modelContainer)
    }
}
