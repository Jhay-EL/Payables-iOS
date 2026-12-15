//
//  NotificationManager.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import Observation
import UserNotifications

@Observable
@MainActor
final class NotificationManager {
    static let shared = NotificationManager()

    var isAuthorized: Bool = false

    private let center = UNUserNotificationCenter.current()

    private init() {
        Task {
            await checkAuthorizationStatus()
        }
    }

    func checkAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        isAuthorized = (settings.authorizationStatus == .authorized)
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            return granted
        } catch {
            print("Error requesting notification authorization: \(error)")
            isAuthorized = false
            return false
        }
    }

    /// Schedules a reminder for an active payable based on the user's preference.
    func scheduleNotification(for payable: Payable, daysBefore: Int = 1) {
        guard !payable.isPaused, !payable.isFinished else {
            cancelNotification(for: payable)
            return
        }

        let calendar = Calendar.current
        let targetDate = calendar.date(byAdding: .day, value: -daysBefore, to: payable.nextDueDate) ?? payable.nextDueDate

        // Set to 9:00 AM on the reminder day
        var components = calendar.dateComponents([.year, .month, .day], from: targetDate)
        components.hour = 9
        components.minute = 0
        components.second = 0

        guard let fireDate = calendar.date(from: components), fireDate > Date() else {
            // Target date is in the past, skip scheduling
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Payment Due: \(payable.title)"
        if daysBefore == 0 {
            content.body = "\(payable.title) (\(payable.formattedAmount)) is due today."
        } else if daysBefore == 1 {
            content.body = "\(payable.title) (\(payable.formattedAmount)) is due tomorrow."
        } else {
            content.body = "\(payable.title) (\(payable.formattedAmount)) is due in \(daysBefore) days."
        }
        content.sound = .default
        content.userInfo = ["payableId": payable.id.uuidString]

        let triggerComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

        let request = UNNotificationRequest(
            identifier: "payable-\(payable.id.uuidString)",
            content: content,
            trigger: trigger
        )

        let payableTitle = payable.title
        center.add(request) { error in
            if let error = error {
                print("Failed to schedule notification for \(payableTitle): \(error)")
            }
        }
    }

    /// Cancels scheduled notifications for a specific payable.
    func cancelNotification(for payable: Payable) {
        center.removePendingNotificationRequests(withIdentifiers: ["payable-\(payable.id.uuidString)"])
    }

    /// Reschedules all notifications for active payables.
    func rescheduleAll(payables: [Payable], daysBefore: Int = 1) {
        center.removeAllPendingNotificationRequests()
        for payable in payables where !payable.isPaused && !payable.isFinished {
            scheduleNotification(for: payable, daysBefore: daysBefore)
        }
    }

    /// Sends an immediate test notification to verify system integration.
    func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Payables Reminder Test"
        content.body = "Notifications are active and configured for your subscriptions."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "test-notification", content: content, trigger: trigger)

        center.add(request)
    }
}
