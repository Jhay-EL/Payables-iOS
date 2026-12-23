//
//  NotificationManager.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import Observation
import OSLog
import SwiftData
import UserNotifications

// MARK: - Alert Style (Apple Native Interruption Levels)

enum NotificationAlertStyle: String, CaseIterable, Identifiable, Sendable {
    case standard = "standard"
    case timeSensitive = "timeSensitive"
    case silent = "silent"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "Standard"
        case .timeSensitive: return "Time Sensitive"
        case .silent: return "Silent"
        }
    }

    var descriptionText: String {
        switch self {
        case .standard:
            return "Shows a banner and plays the default notification sound."
        case .timeSensitive:
            return "Breaks through Focus and Scheduled Summary with sound so urgent due dates aren't missed."
        case .silent:
            return "Delivered quietly to Notification Center without sound or waking the screen."
        }
    }

    var interruptionLevel: UNNotificationInterruptionLevel {
        switch self {
        case .standard: return .active
        case .timeSensitive: return .timeSensitive
        case .silent: return .passive
        }
    }

    var usesSound: Bool {
        switch self {
        case .standard, .timeSensitive: return true
        case .silent: return false
        }
    }
}

// MARK: - Notification Navigation Target

enum NotificationNavigationTarget: Equatable, Sendable {
    case payable(UUID)
    case aiAdvisor
}

// MARK: - Notification Manager

@Observable
@MainActor
final class NotificationManager {
    static let shared = NotificationManager()

    // MARK: - Preference Keys

    enum PrefKey {
        // Master toggle
        static let notificationsEnabled = "notificationsEnabled"

        // Advance Reminder (before due date)
        static let advanceReminderEnabled = "advanceReminderEnabled"
        static let reminderDaysBefore = "reminderDaysBefore"
        static let reminderHour = "reminderHour"
        static let reminderMinute = "reminderMinute"
        static let advanceAlertStyle = "advanceNotificationAlertStyle"

        // Due Date Notification (on due date)
        static let dueDateNotificationEnabled = "dueDateNotificationEnabled"
        static let dueDateHour = "dueDateReminderHour"
        static let dueDateMinute = "dueDateReminderMinute"
        static let alertStyle = "notificationAlertStyle"
        static let dueDateShowAmount = "dueDateShowAmount"
        static let quickActionsEnabled = "notificationQuickActionsEnabled"

        // Summaries & Alerts
        static let aiWeeklySummaryEnabled = "aiWeeklySummaryEnabled"
        static let aiMonthlySummaryEnabled = "aiMonthlySummaryEnabled"
        static let priceHikeAlertsEnabled = "priceHikeAlertsEnabled"
    }

    // MARK: - Notification Identifiers & Actions

    static let payableIdentifierPrefix = "payable-"
    static let advanceIdentifierPrefix = "payable-advance-"
    static let dueIdentifierPrefix = "payable-due-"
    static let snoozeIdentifierPrefix = "payable-snooze-"
    static let aiSummaryIdentifierPrefix = "ai-summary-"

    static let payableReminderActionsCategoryID = "PAYABLE_REMINDER_ACTIONS"
    static let markAsPaidActionID = "MARK_AS_PAID"
    static let snooze1HourActionID = "SNOOZE_1H"

    static let maxScheduledPayableReminders = 56

    // MARK: - Observable State

    var isAuthorized: Bool = false
    var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var pendingNavigationTarget: NotificationNavigationTarget? = nil

    private let center = UNUserNotificationCenter.current()
    private let delegateBridge: NotificationCenterDelegateBridge
    private weak var modelContainer: ModelContainer?
    private var isConfigured = false

    private init() {
        self.delegateBridge = NotificationCenterDelegateBridge()
        Task {
            await checkAuthorizationStatus()
        }
    }

    // MARK: - Configuration & Delegate Registration

    /// Configures `UNUserNotificationCenter` delegate, registers Quick Action categories,
    /// and retains a reference to SwiftData's `ModelContainer` for background action handling.
    func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard !isConfigured else { return }
        isConfigured = true
        center.delegate = delegateBridge
        registerNotificationCategories()
    }

    func registerNotificationCategories() {
        let markAsPaidAction = UNNotificationAction(
            identifier: Self.markAsPaidActionID,
            title: "Mark as Paid",
            options: [.authenticationRequired]
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snooze1HourActionID,
            title: "Snooze 1 Hour",
            options: []
        )
        let payableCategory = UNNotificationCategory(
            identifier: Self.payableReminderActionsCategoryID,
            actions: [markAsPaidAction, snoozeAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([payableCategory])
    }

    // MARK: - Saved Preference Readers (Safe Defaults)

    static func savedNotificationsEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: PrefKey.notificationsEnabled) == nil { return true }
        return defaults.bool(forKey: PrefKey.notificationsEnabled)
    }

    // Advance Reminder
    static func savedAdvanceReminderEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: PrefKey.advanceReminderEnabled) == nil { return true }
        return defaults.bool(forKey: PrefKey.advanceReminderEnabled)
    }

    static func savedReminderDaysBefore(defaults: UserDefaults = .standard) -> Int {
        if defaults.object(forKey: PrefKey.reminderDaysBefore) == nil { return 1 }
        let value = defaults.integer(forKey: PrefKey.reminderDaysBefore)
        return value > 0 ? value : 1
    }

    static func savedReminderHour(defaults: UserDefaults = .standard) -> Int {
        if defaults.object(forKey: PrefKey.reminderHour) == nil { return 9 }
        return min(max(defaults.integer(forKey: PrefKey.reminderHour), 0), 23)
    }

    static func savedReminderMinute(defaults: UserDefaults = .standard) -> Int {
        if defaults.object(forKey: PrefKey.reminderMinute) == nil { return 0 }
        return min(max(defaults.integer(forKey: PrefKey.reminderMinute), 0), 59)
    }

    static func savedAdvanceAlertStyle(defaults: UserDefaults = .standard) -> NotificationAlertStyle {
        guard let raw = defaults.string(forKey: PrefKey.advanceAlertStyle),
              let style = NotificationAlertStyle(rawValue: raw) else {
            return .standard
        }
        return style
    }

    // Due Date Notification
    static func savedDueDateNotificationEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: PrefKey.dueDateNotificationEnabled) == nil { return true }
        return defaults.bool(forKey: PrefKey.dueDateNotificationEnabled)
    }

    static func savedDueDateHour(defaults: UserDefaults = .standard) -> Int {
        if defaults.object(forKey: PrefKey.dueDateHour) == nil { return 9 }
        return min(max(defaults.integer(forKey: PrefKey.dueDateHour), 0), 23)
    }

    static func savedDueDateMinute(defaults: UserDefaults = .standard) -> Int {
        if defaults.object(forKey: PrefKey.dueDateMinute) == nil { return 0 }
        return min(max(defaults.integer(forKey: PrefKey.dueDateMinute), 0), 59)
    }

    static func savedAlertStyle(defaults: UserDefaults = .standard) -> NotificationAlertStyle {
        guard let raw = defaults.string(forKey: PrefKey.alertStyle),
              let style = NotificationAlertStyle(rawValue: raw) else {
            return .standard
        }
        return style
    }

    static func savedShowAmount(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: PrefKey.dueDateShowAmount) == nil { return true }
        return defaults.bool(forKey: PrefKey.dueDateShowAmount)
    }

    static func savedQuickActionsEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: PrefKey.quickActionsEnabled) == nil { return true }
        return defaults.bool(forKey: PrefKey.quickActionsEnabled)
    }

    static func formattedReminderTime(hour: Int, minute: Int, calendar: Calendar = .current) -> String {
        var components = DateComponents()
        components.hour = min(max(hour, 0), 23)
        components.minute = min(max(minute, 0), 59)
        let date = calendar.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Authorization

    func checkAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        isAuthorized = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await checkAuthorizationStatus()
            return granted
        } catch {
            AppLogger.notifications.error("Error requesting notification authorization: \(error.localizedDescription, privacy: .private)")
            isAuthorized = false
            return false
        }
    }

    // MARK: - Pure Schedule Calculation (Testable)

    /// Computes the exact fire `Date` for a reminder at `hour:minute` on `dueDate - daysBefore`.
    /// Returns `nil` when the calculated fire date is already in the past relative to `now`.
    static func computeReminderDate(
        forDueDate dueDate: Date,
        daysBefore: Int,
        hour: Int,
        minute: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)
        let targetDate = calendar.date(byAdding: .day, value: -daysBefore, to: dueDate) ?? dueDate

        var components = calendar.dateComponents([.year, .month, .day], from: targetDate)
        components.hour = clampedHour
        components.minute = clampedMinute
        components.second = 0

        guard let fireDate = calendar.date(from: components), fireDate > now else {
            return nil
        }
        return fireDate
    }

    // MARK: - Individual Payable Scheduling

    /// Schedules both Advance Reminder and Due Date notifications for an active payable
    /// based on the user's independent toggles and preferences (or explicit overrides).
    func scheduleNotification(
        for payable: Payable,
        daysBefore: Int? = nil,
        hour: Int? = nil,
        minute: Int? = nil,
        alertStyle: NotificationAlertStyle? = nil,
        quickActionsEnabled: Bool? = nil
    ) {
        guard !payable.isPaused, !payable.isFinished, Self.savedNotificationsEnabled() else {
            cancelNotification(for: payable)
            return
        }

        let id = payable.id.uuidString
        let calendar = Calendar.current

        // Clean up any legacy single-reminder identifier from earlier versions and clear
        // delivered banners for cycles that have already been paid or dismissed.
        center.removePendingNotificationRequests(withIdentifiers: ["\(Self.payableIdentifierPrefix)\(id)"])
        reconcileDeliveredNotifications(with: [payable], removeMissingPayables: false)

        let showAmount = Self.savedShowAmount()

        // 1. Advance Reminder (days before due date)
        let advanceID = "\(Self.advanceIdentifierPrefix)\(id)"
        let advanceEnabled = Self.savedAdvanceReminderEnabled()
        let effectiveDaysBefore = max(daysBefore ?? Self.savedReminderDaysBefore(), 1)
        let effectiveAdvanceHour = hour ?? Self.savedReminderHour()
        let effectiveAdvanceMinute = minute ?? Self.savedReminderMinute()
        let effectiveAdvanceStyle = Self.savedAdvanceAlertStyle()

        if advanceEnabled,
           let advanceFireDate = Self.computeReminderDate(
               forDueDate: payable.nextDueDate,
               daysBefore: effectiveDaysBefore,
               hour: effectiveAdvanceHour,
               minute: effectiveAdvanceMinute,
               calendar: calendar
           ) {
            let content = buildAdvanceReminderContent(
                for: payable,
                daysBefore: effectiveDaysBefore,
                alertStyle: effectiveAdvanceStyle,
                showAmount: showAmount
            )
            let triggerComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: advanceFireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)
            let request = UNNotificationRequest(identifier: advanceID, content: content, trigger: trigger)
            let title = payable.title
            center.add(request) { error in
                if let error {
                    AppLogger.notifications.error("Failed to schedule advance reminder for \(title, privacy: .private): \(error.localizedDescription, privacy: .private)")
                }
            }
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [advanceID])
        }

        // 2. Due Date Notification (on the actual due date)
        let dueID = "\(Self.dueIdentifierPrefix)\(id)"
        let dueEnabled = Self.savedDueDateNotificationEnabled()
        let effectiveDueHour = Self.savedDueDateHour()
        let effectiveDueMinute = Self.savedDueDateMinute()
        let effectiveDueStyle = alertStyle ?? Self.savedAlertStyle()
        let effectiveQuickActions = quickActionsEnabled ?? Self.savedQuickActionsEnabled()

        if dueEnabled,
           let dueFireDate = Self.computeReminderDate(
               forDueDate: payable.nextDueDate,
               daysBefore: 0,
               hour: effectiveDueHour,
               minute: effectiveDueMinute,
               calendar: calendar
           ) {
            let content = buildDueDateNotificationContent(
                for: payable,
                alertStyle: effectiveDueStyle,
                showAmount: showAmount,
                quickActionsEnabled: effectiveQuickActions
            )
            let triggerComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: dueFireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)
            let request = UNNotificationRequest(identifier: dueID, content: content, trigger: trigger)
            let title = payable.title
            center.add(request) { error in
                if let error {
                    AppLogger.notifications.error("Failed to schedule due-date notification for \(title, privacy: .private): \(error.localizedDescription, privacy: .private)")
                }
            }
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [dueID])
        }
    }

    // MARK: - Content Builders (Testable)

    func buildAdvanceReminderContent(
        for payable: Payable,
        daysBefore: Int,
        alertStyle: NotificationAlertStyle,
        showAmount: Bool = true
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let shortDate = payable.nextDueDate.formatted(.dateTime.month(.abbreviated).day())

        if daysBefore == 1 {
            content.title = "Reminder: \(payable.title) due tomorrow"
        } else {
            content.title = "Reminder: \(payable.title) due in \(daysBefore) days"
        }

        if showAmount {
            let methodSuffix = formattedPaymentMethodSuffix(for: payable)
            if daysBefore == 1 {
                content.body = "\(payable.formattedAmount) due tomorrow (\(shortDate))\(methodSuffix)."
            } else {
                content.body = "\(payable.formattedAmount) due on \(shortDate)\(methodSuffix)."
            }
        } else {
            if daysBefore == 1 {
                content.body = "Your payable for \(payable.title) is due tomorrow (\(shortDate))."
            } else {
                content.body = "Your payable for \(payable.title) is due on \(shortDate)."
            }
        }

        applyAlertStyle(alertStyle, to: content)
        content.categoryIdentifier = ""
        content.userInfo = [
            "payableId": payable.id.uuidString,
            "notificationType": "advance",
            "alertStyle": alertStyle.rawValue
        ]
        return content
    }

    func buildDueDateNotificationContent(
        for payable: Payable,
        alertStyle: NotificationAlertStyle,
        showAmount: Bool = true,
        quickActionsEnabled: Bool = true
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Due Today: \(payable.title)"

        if showAmount {
            let methodSuffix = formattedPaymentMethodSuffix(for: payable)
            content.body = "\(payable.formattedAmount) is due today\(methodSuffix)."
        } else {
            content.body = "Your payable for \(payable.title) is due today."
        }

        applyAlertStyle(alertStyle, to: content)
        content.categoryIdentifier = quickActionsEnabled ? Self.payableReminderActionsCategoryID : ""
        content.userInfo = [
            "payableId": payable.id.uuidString,
            "notificationType": "due",
            "alertStyle": alertStyle.rawValue
        ]
        return content
    }

    private func formattedPaymentMethodSuffix(for payable: Payable) -> String {
        if let methodName = payable.paymentMethod?.name, !methodName.isEmpty {
            return " via \(methodName)"
        }
        return ""
    }

    func applyAlertStyle(_ style: NotificationAlertStyle, to content: UNMutableNotificationContent) {
        content.interruptionLevel = style.interruptionLevel
        content.sound = style.usesSound ? .default : nil
    }

    /// Cancels pending and clears delivered advance, due-date, snooze, and legacy reminders for a specific payable.
    func cancelNotification(for payable: Payable) {
        let identifiers = WatchSyncConstants.notificationIdentifiers(for: payable.id)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Clears delivered notifications for a payable ID (advance, due-date, snooze, and legacy).
    func clearDeliveredNotifications(for payableID: UUID) {
        let identifiers = WatchSyncConstants.notificationIdentifiers(for: payableID)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Removes delivered notifications from Notification Center whose bills have been paid,
    /// paused, finished, deleted, or dismissed on another device (Apple Watch, iPhone, iPad, Mac, Vision Pro).
    func reconcileDeliveredNotifications(
        with payables: [Payable],
        removeMissingPayables: Bool = true
    ) {
        struct PayableNotificationState: Sendable {
            let isActive: Bool
            let paidThroughDate: Date?
            let notificationDismissedAt: Date?
        }

        var stateByID: [UUID: PayableNotificationState] = [:]
        stateByID.reserveCapacity(payables.count)
        for payable in payables {
            stateByID[payable.id] = PayableNotificationState(
                isActive: payable.isActive,
                paidThroughDate: payable.paidThroughDate,
                notificationDismissedAt: payable.notificationDismissedAt
            )
        }

        let centerRef = center
        let payablePrefix = Self.payableIdentifierPrefix
        let snapshotStates = stateByID

        Task {
            let delivered = await centerRef.deliveredNotifications()
            var idsToRemove: [String] = []
            let calendar = Calendar.current

            for notification in delivered {
                let identifier = notification.request.identifier
                guard identifier.hasPrefix(payablePrefix) else { continue }
                let userInfoID = notification.request.content.userInfo["payableId"] as? String
                guard let uuidString = userInfoID, let uuid = UUID(uuidString: uuidString) else { continue }

                if let state = snapshotStates[uuid] {
                    if WatchSummaryCalculator.shouldClearDeliveredNotification(
                        deliveredDate: notification.date,
                        isActive: state.isActive,
                        paidThroughDate: state.paidThroughDate,
                        notificationDismissedAt: state.notificationDismissedAt,
                        calendar: calendar
                    ) {
                        idsToRemove.append(identifier)
                    }
                } else if removeMissingPayables {
                    idsToRemove.append(identifier)
                }
            }

            if !idsToRemove.isEmpty {
                centerRef.removeDeliveredNotifications(withIdentifiers: idsToRemove)
            }
        }
    }

    /// Reschedules all Advance Reminder and Due Date notifications chronologically
    /// without disturbing AI Summary or active snooze notifications.
    func rescheduleAll(
        payables: [Payable],
        advanceEnabled: Bool? = nil,
        daysBefore: Int? = nil,
        advanceHour: Int? = nil,
        advanceMinute: Int? = nil,
        advanceAlertStyle: NotificationAlertStyle? = nil,
        dueDateEnabled: Bool? = nil,
        dueDateHour: Int? = nil,
        dueDateMinute: Int? = nil,
        dueDateAlertStyle: NotificationAlertStyle? = nil,
        showAmount: Bool? = nil,
        quickActionsEnabled: Bool? = nil
    ) {
        let effectiveAdvanceEnabled = advanceEnabled ?? Self.savedAdvanceReminderEnabled()
        let effectiveDaysBefore = max(daysBefore ?? Self.savedReminderDaysBefore(), 1)
        let effectiveAdvanceHour = advanceHour ?? Self.savedReminderHour()
        let effectiveAdvanceMinute = advanceMinute ?? Self.savedReminderMinute()
        let effectiveAdvanceStyle = advanceAlertStyle ?? Self.savedAdvanceAlertStyle()

        let effectiveDueEnabled = dueDateEnabled ?? Self.savedDueDateNotificationEnabled()
        let effectiveDueHour = dueDateHour ?? Self.savedDueDateHour()
        let effectiveDueMinute = dueDateMinute ?? Self.savedDueDateMinute()
        let effectiveDueStyle = dueDateAlertStyle ?? Self.savedAlertStyle()
        let effectiveShowAmount = showAmount ?? Self.savedShowAmount()
        let effectiveQuickActions = quickActionsEnabled ?? Self.savedQuickActionsEnabled()

        let calendar = Calendar.current
        let now = Date()
        let activePayables = payables.filter { !$0.isPaused && !$0.isFinished }

        var candidates: [(fireDate: Date, request: UNNotificationRequest)] = []

        if Self.savedNotificationsEnabled() {
            for payable in activePayables {
                let id = payable.id.uuidString

                if effectiveAdvanceEnabled,
                   let advanceFireDate = Self.computeReminderDate(
                       forDueDate: payable.nextDueDate,
                       daysBefore: effectiveDaysBefore,
                       hour: effectiveAdvanceHour,
                       minute: effectiveAdvanceMinute,
                       now: now,
                       calendar: calendar
                   ) {
                    let content = buildAdvanceReminderContent(
                        for: payable,
                        daysBefore: effectiveDaysBefore,
                        alertStyle: effectiveAdvanceStyle,
                        showAmount: effectiveShowAmount
                    )
                    let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: advanceFireDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let req = UNNotificationRequest(
                        identifier: "\(Self.advanceIdentifierPrefix)\(id)",
                        content: content,
                        trigger: trigger
                    )
                    candidates.append((advanceFireDate, req))
                }

                if effectiveDueEnabled,
                   let dueFireDate = Self.computeReminderDate(
                       forDueDate: payable.nextDueDate,
                       daysBefore: 0,
                       hour: effectiveDueHour,
                       minute: effectiveDueMinute,
                       now: now,
                       calendar: calendar
                   ) {
                    let content = buildDueDateNotificationContent(
                        for: payable,
                        alertStyle: effectiveDueStyle,
                        showAmount: effectiveShowAmount,
                        quickActionsEnabled: effectiveQuickActions
                    )
                    let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: dueFireDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let req = UNNotificationRequest(
                        identifier: "\(Self.dueIdentifierPrefix)\(id)",
                        content: content,
                        trigger: trigger
                    )
                    candidates.append((dueFireDate, req))
                }
            }
        }

        // Prioritize soonest upcoming notifications within Apple's 64-request ceiling.
        let requestsToAdd = candidates
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(Self.maxScheduledPayableReminders)
            .map(\.request)

        let payablePrefix = Self.payableIdentifierPrefix
        let snoozePrefix = Self.snoozeIdentifierPrefix

        reconcileDeliveredNotifications(with: payables, removeMissingPayables: true)

        Task {
            let pending = await center.pendingNotificationRequests()
            let existingPayableIDs = pending
                .map(\.identifier)
                .filter { $0.hasPrefix(payablePrefix) && !$0.hasPrefix(snoozePrefix) }
            if !existingPayableIDs.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: existingPayableIDs)
            }

            for request in requestsToAdd {
                do {
                    try await center.add(request)
                } catch {
                    AppLogger.notifications.error("Failed to schedule notification \(request.identifier, privacy: .public): \(error.localizedDescription, privacy: .private)")
                }
            }
        }
    }

    /// Cancels all pending payable advance, due-date, legacy, and snooze reminders.
    func cancelAllPayableReminders() {
        Task {
            let pending = await center.pendingNotificationRequests()
            let payableIDs = pending
                .map(\.identifier)
                .filter { $0.hasPrefix(Self.payableIdentifierPrefix) }
            if !payableIDs.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: payableIDs)
            }
        }
    }

    /// Cancels every pending notification scheduled by Payables (advance, due-date, snoozes, AI summaries).
    func cancelAllNotifications() {
        center.removeAllPendingNotificationRequests()
    }

    // MARK: - Quick Action & Tap Handling

    func handleNotificationResponse(
        actionIdentifier: String,
        payableIDString: String?,
        summaryType: String?,
        originalTitle: String,
        originalBody: String,
        alertStyleRaw: String?
    ) async {
        switch actionIdentifier {
        case Self.markAsPaidActionID:
            if let payableIDString, let uuid = UUID(uuidString: payableIDString) {
                await performMarkAsPaidAction(payableID: uuid)
            }

        case Self.snooze1HourActionID:
            if let payableIDString {
                let style = alertStyleRaw.flatMap(NotificationAlertStyle.init(rawValue:)) ?? Self.savedAlertStyle()
                await scheduleSnooze1Hour(
                    payableIDString: payableIDString,
                    title: originalTitle,
                    body: originalBody,
                    alertStyle: style
                )
            }

        case UNNotificationDefaultActionIdentifier:
            if let payableIDString, let uuid = UUID(uuidString: payableIDString) {
                pendingNavigationTarget = .payable(uuid)
            } else if summaryType != nil {
                pendingNavigationTarget = .aiAdvisor
            }

        case UNNotificationDismissActionIdentifier:
            if let payableIDString, let uuid = UUID(uuidString: payableIDString) {
                await performDismissNotificationAction(payableID: uuid)
            }

        default:
            break
        }
    }

    private func performDismissNotificationAction(payableID: UUID) async {
        clearDeliveredNotifications(for: payableID)
        #if os(iOS)
        guard WatchPreferencesStore.load().syncNotificationDismissals else { return }
        #endif
        guard let container = modelContainer else { return }
        let context = container.mainContext
        let descriptor = FetchDescriptor<Payable>(
            predicate: #Predicate<Payable> { $0.id == payableID }
        )
        guard let payable = (try? context.fetch(descriptor))?.first else { return }

        payable.markNotificationDismissed()
        try? context.save()

        #if os(iOS)
        WatchSyncCoordinator.shared.syncNow(modelContext: context, force: true)
        #endif
    }

    private func performMarkAsPaidAction(payableID: UUID) async {
        clearDeliveredNotifications(for: payableID)
        guard let container = modelContainer else { return }
        let context = container.mainContext
        let descriptor = FetchDescriptor<Payable>(
            predicate: #Predicate<Payable> { $0.id == payableID }
        )
        guard let payable = (try? context.fetch(descriptor))?.first, payable.isActive else {
            return
        }

        payable.markAsPaid()
        try? context.save()

        if Self.savedNotificationsEnabled() && payable.isActive {
            scheduleNotification(for: payable)
        } else {
            cancelNotification(for: payable)
        }

        WidgetSyncCoordinator.shared.syncNow(modelContext: context)
        #if os(iOS)
        WatchSyncCoordinator.shared.syncNow(modelContext: context, force: true)
        #endif
        CalendarSyncManager.shared.scheduleSyncIfEnabled()
        AiSummaryNotificationService.shared.scheduleRefreshIfEnabled()
    }

    private func scheduleSnooze1Hour(
        payableIDString: String,
        title: String,
        body: String,
        alertStyle: NotificationAlertStyle
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title.hasPrefix("Snoozed: ") ? title : "Snoozed: \(title)"
        content.body = body
        applyAlertStyle(alertStyle, to: content)
        content.categoryIdentifier = Self.savedQuickActionsEnabled() ? Self.payableReminderActionsCategoryID : ""
        content.userInfo = [
            "payableId": payableIDString,
            "notificationType": "snooze",
            "alertStyle": alertStyle.rawValue,
            "isSnooze": true
        ]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(
            identifier: "\(Self.snoozeIdentifierPrefix)\(payableIDString)",
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
        } catch {
            AppLogger.notifications.error("Failed to schedule 1-hour snooze notification: \(error.localizedDescription, privacy: .private)")
        }
    }

    func consumeNavigationTarget() -> NotificationNavigationTarget? {
        let target = pendingNavigationTarget
        pendingNavigationTarget = nil
        return target
    }
}

// MARK: - UNUserNotificationCenterDelegate Bridge

private final class NotificationCenterDelegateBridge: NSObject, UNUserNotificationCenterDelegate, Sendable {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let styleRaw = notification.request.content.userInfo["alertStyle"] as? String
        let style = styleRaw.flatMap(NotificationAlertStyle.init(rawValue:)) ?? .standard
        switch style {
        case .silent:
            return [.list]
        case .standard, .timeSensitive:
            return [.banner, .list, .sound]
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let content = response.notification.request.content
        let payableID = content.userInfo["payableId"] as? String
        let summaryType = content.userInfo["summaryType"] as? String
        let alertStyleRaw = content.userInfo["alertStyle"] as? String
        let title = content.title
        let body = content.body

        await NotificationManager.shared.handleNotificationResponse(
            actionIdentifier: actionID,
            payableIDString: payableID,
            summaryType: summaryType,
            originalTitle: title,
            originalBody: body,
            alertStyleRaw: alertStyleRaw
        )
    }
}
