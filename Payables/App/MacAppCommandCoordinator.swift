//
//  MacAppCommandCoordinator.swift
//  Payables
//

#if os(macOS)
import AppKit
import Foundation
import Observation
import SwiftUI

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            AppIconManager.shared.restoreMacIconIfNeeded()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }
}

struct MacWindowCommandActions {
    var navigate: (ContentView.SidebarItem) -> Void
    var newPayable: () -> Void
    var newCategory: () -> Void
    var refresh: () -> Void
    var toggleInspector: (() -> Void)?
    var focusSearch: (() -> Void)?
}

private struct MacWindowCommandActionsKey: FocusedValueKey {
    typealias Value = MacWindowCommandActions
}

extension FocusedValues {
    var macWindowActions: MacWindowCommandActions? {
        get { self[MacWindowCommandActionsKey.self] }
        set { self[MacWindowCommandActionsKey.self] = newValue }
    }
}

@Observable
final class MacAppCommandCoordinator {
    static let shared = MacAppCommandCoordinator()

    var pendingSidebarItem: ContentView.SidebarItem?
    var newPayableTrigger: Int = 0
    var newCategoryTrigger: Int = 0
    var refreshTrigger: Int = 0
    var toggleInspectorTrigger: Int = 0
    var focusSearchTrigger: Int = 0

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

    func requestToggleInspector() {
        toggleInspectorTrigger += 1
    }

    func requestFocusSearch() {
        focusSearchTrigger += 1
    }
}

struct PayablesMacCommands: Commands {
    @FocusedValue(\.macWindowActions) private var windowActions
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        SidebarCommands()

        CommandGroup(replacing: .newItem) {
            Button("New Payable…") {
                if let windowActions {
                    windowActions.newPayable()
                } else {
                    openWindow(id: "main")
                    MacAppCommandCoordinator.shared.requestNewPayable()
                }
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("New Category…") {
                if let windowActions {
                    windowActions.newCategory()
                } else {
                    openWindow(id: "main")
                    MacAppCommandCoordinator.shared.requestNewCategory()
                }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Divider()

            Button("New Window") {
                openWindow(id: "main")
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
        }

        CommandGroup(after: .pasteboard) {
            Divider()

            Button("Find…") {
                windowActions?.focusSearch?()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(windowActions?.focusSearch == nil)
        }

        CommandGroup(after: .sidebar) {
            Button("Toggle Inspector") {
                windowActions?.toggleInspector?()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(windowActions?.toggleInspector == nil)

            Divider()

            Button("Refresh") {
                windowActions?.refresh()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(windowActions == nil)
        }

        CommandMenu("Navigate") {
            Button("Dashboard") { navigate(.dashboard) }
                .keyboardShortcut("1", modifiers: .command)

            Button("All Payables") { navigate(.allPayables) }
                .keyboardShortcut("2", modifiers: .command)

            Button("This Week") { navigate(.thisWeek) }
                .keyboardShortcut("3", modifiers: .command)

            Button("This Month") { navigate(.thisMonth) }
                .keyboardShortcut("4", modifiers: .command)

            Divider()

            Button("Insights") { navigate(.insights) }
                .keyboardShortcut("5", modifiers: .command)

            Button("AI Savings Advisor") { navigate(.aiAdvisor) }
                .keyboardShortcut("6", modifiers: .command)

            Button("Price Tracker") { navigate(.priceTracker) }
                .keyboardShortcut("7", modifiers: .command)

            Divider()

            Button("Paused") { navigate(.paused) }
            Button("Finished") { navigate(.finished) }

            Divider()

            Button("Manage Categories") { navigate(.categories) }
            Button("Payment Methods") { navigate(.paymentMethods) }
        }
    }

    private func navigate(_ item: ContentView.SidebarItem) {
        if let windowActions {
            windowActions.navigate(item)
        } else {
            openWindow(id: "main")
            MacAppCommandCoordinator.shared.navigate(to: item)
        }
    }
}
#endif
