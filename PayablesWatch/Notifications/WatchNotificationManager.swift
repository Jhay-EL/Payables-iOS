//
//  WatchNotificationManager.swift
//  PayablesWatch
//
//  Native watchOS notification delegate registering Payables quick actions
//  (Mark as Paid, Snooze 1 Hour, custom dismiss), deep-linking notification taps
//  straight into WatchPayableDetailView, and reconciling delivered Watch banners
//  when bills are paid or cleared on iPhone, iPad, Mac, or Vision Pro.
//

import Foundation
import Observation
import OSLog
import UserNotifications

@Observable
@MainActor
final class WatchNotificationManager {
    static let shared = WatchNotificationManager()

    private let logger = Logger(subsystem: "jhay.el.Payables.watchkitapp", category: "WatchNotifications")
    private let center = UNUserNotificationCenter.current()
    private let delegateBridge: WatchNotificationDelegateBridge
    private var isConfigured = false

    /// Set when the user taps a payable notification on Apple Watch; consumed by `PayablesWatchApp`.
    var pendingPayableID: UUID?

    private init() {
        self.delegateBridge = WatchNotificationDelegateBridge()
    }

    func configure() {
        guard !isConfigured else { return }
        isConfigured = true
        center.delegate = delegateBridge
        registerCategories()
    }

    private func registerCategories() {
        let markAsPaidAction = UNNotificationAction(
            identifier: WatchSyncConstants.markAsPaidNotificationActionID,
            title: "Mark as Paid",
            options: [.authenticationRequired]
        )
        let snoozeAction = UNNotificationAction(
            identifier: WatchSyncConstants.snooze1HourNotificationActionID,
            title: "Snooze 1 Hour",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: WatchSyncConstants.payableReminderCategoryID,
            actions: [markAsPaidAction, snoozeAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }

    // MARK: - Clear & Reconcile Delivered Watch Notifications

    func clearNotifications(for payableID: UUID, includePending: Bool = true) {
        let identifiers = WatchSyncConstants.notificationIdentifiers(for: payableID)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        if includePending {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
    }

    /// Clears delivered Watch notifications whose bills have been paid, paused, finished,
    /// deleted, or dismissed on any synced device.
    func reconcileDeliveredNotifications(with snapshot: WatchSnapshot) {
        struct RecordState: Sendable {
            let isActive: Bool
            let paidThroughDate: Date?
            let notificationDismissedAt: Date?
        }

        var stateByID: [UUID: RecordState] = [:]
        stateByID.reserveCapacity(snapshot.payables.count)
        for record in snapshot.payables {
            stateByID[record.id] = RecordState(
                isActive: record.isActive,
                paidThroughDate: record.paidThroughDate,
                notificationDismissedAt: record.notificationDismissedAt
            )
        }

        let centerRef = center
        let prefix = WatchSyncConstants.payableNotificationPrefix
        let states = stateByID

        Task {
            let delivered = await centerRef.deliveredNotifications()
            var toRemove: [String] = []
            let calendar = Calendar.current

            for notification in delivered {
                let identifier = notification.request.identifier
                guard identifier.hasPrefix(prefix) else { continue }
                guard let idString = notification.request.content.userInfo["payableId"] as? String,
                      let uuid = UUID(uuidString: idString) else {
                    continue
                }

                if let state = states[uuid] {
                    if WatchSummaryCalculator.shouldClearDeliveredNotification(
                        deliveredDate: notification.date,
                        isActive: state.isActive,
                        paidThroughDate: state.paidThroughDate,
                        notificationDismissedAt: state.notificationDismissedAt,
                        calendar: calendar
                    ) {
                        toRemove.append(identifier)
                    }
                } else {
                    toRemove.append(identifier)
                }
            }

            if !toRemove.isEmpty {
                centerRef.removeDeliveredNotifications(withIdentifiers: toRemove)
            }
        }
    }

    // MARK: - Notification Action Handling

    func handleNotificationResponse(
        actionIdentifier: String,
        payableIDString: String?,
        originalTitle: String,
        originalBody: String
    ) async {
        guard let payableIDString, let uuid = UUID(uuidString: payableIDString) else { return }

        switch actionIdentifier {
        case WatchSyncConstants.markAsPaidNotificationActionID:
            clearNotifications(for: uuid, includePending: true)
            WatchConnectivityManager.shared.performMutation(.markAsPaid, for: uuid)

        case WatchSyncConstants.snooze1HourNotificationActionID:
            await scheduleLocalSnooze1Hour(
                payableIDString: payableIDString,
                title: originalTitle,
                body: originalBody
            )

        case UNNotificationDismissActionIdentifier:
            clearNotifications(for: uuid, includePending: false)
            if WatchConnectivityManager.shared.preferences.syncNotificationDismissals {
                WatchConnectivityManager.shared.performMutation(.dismissNotification, for: uuid)
            }

        case UNNotificationDefaultActionIdentifier:
            pendingPayableID = uuid

        default:
            break
        }
    }

    func consumePendingPayableID() -> UUID? {
        let id = pendingPayableID
        pendingPayableID = nil
        return id
    }

    private func scheduleLocalSnooze1Hour(
        payableIDString: String,
        title: String,
        body: String
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title.hasPrefix("Snoozed: ") ? title : "Snoozed: \(title)"
        content.body = body
        content.sound = .default
        content.categoryIdentifier = WatchSyncConstants.payableReminderCategoryID
        content.userInfo = [
            "payableId": payableIDString,
            "notificationType": "snooze",
            "isSnooze": true
        ]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(
            identifier: "\(WatchSyncConstants.snoozeNotificationPrefix)\(payableIDString)",
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
        } catch {
            logger.error("Failed to schedule Watch 1h snooze: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - Nonisolated UNUserNotificationCenterDelegate Bridge

private nonisolated final class WatchNotificationDelegateBridge: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let content = response.notification.request.content
        let payableID = content.userInfo["payableId"] as? String
        let title = content.title
        let body = content.body

        await WatchNotificationManager.shared.handleNotificationResponse(
            actionIdentifier: actionID,
            payableIDString: payableID,
            originalTitle: title,
            originalBody: body
        )
    }
}
