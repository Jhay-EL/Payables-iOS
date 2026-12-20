//
//  MacAppCommandCoordinator.swift
//  Payables
//

#if os(macOS)
import Foundation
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
