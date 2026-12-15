//
//  PayablesAppIntents.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import AppIntents
import SwiftData
import Foundation

// MARK: - View Upcoming Payables Intent

struct GetUpcomingPayablesIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Upcoming Payables"
    static var description: IntentDescription = IntentDescription("Lists subscriptions and bills due soon.")

    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        return .result(dialog: "Opening Payables to view your upcoming subscriptions and bills.")
    }
}

// MARK: - App Shortcuts Provider for Siri & Spotlight

struct PayablesShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetUpcomingPayablesIntent(),
            phrases: [
                "Check my \(.applicationName)",
                "Show upcoming bills in \(.applicationName)",
                "What subscriptions are due in \(.applicationName)"
            ],
            shortTitle: "Upcoming Payables",
            systemImageName: "calendar.badge.clock"
        )
    }
}
