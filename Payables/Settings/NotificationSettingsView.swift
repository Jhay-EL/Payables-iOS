//
//  NotificationSettingsView.swift
//  Payables
//
//  Dedicated Notifications & Calendar Sync settings page.
//

import SwiftUI
import SwiftData
import UserNotifications
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct NotificationSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var allPayables: [Payable]

    @State private var notificationManager = NotificationManager.shared
    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var calendarSyncManager = CalendarSyncManager.shared

    // Master Push Toggle
    @AppStorage(NotificationManager.PrefKey.notificationsEnabled) private var notificationsEnabled = true

    // Advance Reminder Preferences (days before due date)
    @AppStorage(NotificationManager.PrefKey.advanceReminderEnabled) private var advanceReminderEnabled = true
    @AppStorage(NotificationManager.PrefKey.reminderDaysBefore) private var reminderDaysBefore = 1
    @AppStorage(NotificationManager.PrefKey.reminderHour) private var advanceHour = 9
    @AppStorage(NotificationManager.PrefKey.reminderMinute) private var advanceMinute = 0
    @AppStorage(NotificationManager.PrefKey.advanceAlertStyle) private var advanceAlertStyleRaw = NotificationAlertStyle.standard.rawValue

    // Due Date Notification Preferences (on due date)
    @AppStorage(NotificationManager.PrefKey.dueDateNotificationEnabled) private var dueDateNotificationEnabled = true
    @AppStorage(NotificationManager.PrefKey.dueDateHour) private var dueDateHour = 9
    @AppStorage(NotificationManager.PrefKey.dueDateMinute) private var dueDateMinute = 0
    @AppStorage(NotificationManager.PrefKey.alertStyle) private var dueDateAlertStyleRaw = NotificationAlertStyle.standard.rawValue
    @AppStorage(NotificationManager.PrefKey.dueDateShowAmount) private var showAmountInNotifications = true
    @AppStorage(NotificationManager.PrefKey.quickActionsEnabled) private var quickActionsEnabled = true

    // AI Summaries & Price Alerts
    @AppStorage(NotificationManager.PrefKey.aiWeeklySummaryEnabled) private var weeklyAiSummaryEnabled = false
    @AppStorage(NotificationManager.PrefKey.aiMonthlySummaryEnabled) private var monthlyAiSummaryEnabled = false
    @AppStorage(NotificationManager.PrefKey.priceHikeAlertsEnabled) private var priceHikeAlertsEnabled = true

    // Apple Calendar Sync
    @AppStorage(CalendarSyncManager.PrefKey.enabled) private var calendarSyncEnabled = false
    @AppStorage(CalendarSyncManager.PrefKey.selectedCalendarID) private var selectedCalendarID = CalendarSyncManager.dedicatedCalendarSelectionID

    private var selectedAdvanceAlertStyle: NotificationAlertStyle {
        NotificationAlertStyle(rawValue: advanceAlertStyleRaw) ?? .standard
    }

    private var selectedDueDateAlertStyle: NotificationAlertStyle {
        NotificationAlertStyle(rawValue: dueDateAlertStyleRaw) ?? .standard
    }

    private var formattedAdvanceTime: String {
        NotificationManager.formattedReminderTime(hour: advanceHour, minute: advanceMinute)
    }

    private var formattedDueDateTime: String {
        NotificationManager.formattedReminderTime(hour: dueDateHour, minute: dueDateMinute)
    }

    private func timeBinding(hour: Binding<Int>, minute: Binding<Int>, onChange: @escaping () -> Void) -> Binding<Date> {
        Binding<Date>(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = min(max(hour.wrappedValue, 0), 23)
                comps.minute = min(max(minute.wrappedValue, 0), 59)
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                let newHour = comps.hour ?? 9
                let newMinute = comps.minute ?? 0
                if newHour != hour.wrappedValue || newMinute != minute.wrappedValue {
                    hour.wrappedValue = newHour
                    minute.wrappedValue = newMinute
                    onChange()
                }
            }
        )
    }

    private var advanceAlertStyleBinding: Binding<NotificationAlertStyle> {
        Binding<NotificationAlertStyle>(
            get: { selectedAdvanceAlertStyle },
            set: { newStyle in
                guard newStyle.rawValue != advanceAlertStyleRaw else { return }
                advanceAlertStyleRaw = newStyle.rawValue
                reschedulePayableNotifications()
            }
        )
    }

    private var dueDateAlertStyleBinding: Binding<NotificationAlertStyle> {
        Binding<NotificationAlertStyle>(
            get: { selectedDueDateAlertStyle },
            set: { newStyle in
                guard newStyle.rawValue != dueDateAlertStyleRaw else { return }
                dueDateAlertStyleRaw = newStyle.rawValue
                rescheduleAllNotificationsAndSummaries()
            }
        )
    }

    private var calendarSyncToggleBinding: Binding<Bool> {
        Binding<Bool>(
            get: { calendarSyncEnabled && calendarSyncManager.hasFullAccess },
            set: { enable in
                Task {
                    if enable {
                        let result = await calendarSyncManager.enableAndSync(modelContext: modelContext)
                        if case .success = result {
                            calendarSyncEnabled = true
                        } else {
                            calendarSyncEnabled = false
                        }
                    } else {
                        calendarSyncEnabled = false
                        await calendarSyncManager.disableAndClearSyncedEvents()
                    }
                }
            }
        )
    }

    var body: some View {
        Form {
            pushNotificationsSection

            if notificationsEnabled {
                advanceReminderSection
                dueDateNotificationSection
            }

            aiSummariesSection
            priceIncreaseAlertsSection
            appleCalendarSection
        }
        .nativeGroupedFormStyle()
        .animation(.easeInOut(duration: 0.25), value: notificationManager.isAuthorized)
        .animation(.easeInOut(duration: 0.22), value: notificationsEnabled)
        .animation(.easeInOut(duration: 0.22), value: advanceReminderEnabled)
        .animation(.easeInOut(duration: 0.22), value: dueDateNotificationEnabled)
        .navigationTitle("Notifications")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if reminderDaysBefore <= 0 {
                reminderDaysBefore = 1
            }
            await notificationManager.checkAuthorizationStatus()
            calendarSyncManager.refreshAuthorizationStatus()
            if calendarSyncEnabled && !calendarSyncManager.hasFullAccess {
                calendarSyncEnabled = false
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await notificationManager.checkAuthorizationStatus()
                }
                calendarSyncManager.refreshAuthorizationStatus()
                if calendarSyncEnabled && !calendarSyncManager.hasFullAccess {
                    calendarSyncEnabled = false
                }
            }
        }
    }

    // MARK: - Push Notifications Section

    private var pushNotificationsSection: some View {
        Section {
            Toggle("Enable Notifications", isOn: $notificationsEnabled)
                .onChange(of: notificationsEnabled) { _, enabled in
                    if enabled {
                        Task {
                            let granted = await notificationManager.requestAuthorization()
                            if granted {
                                rescheduleAllNotificationsAndSummaries()
                            } else {
                                openSystemNotificationSettings()
                            }
                        }
                    } else {
                        notificationManager.cancelAllNotifications()
                        AiSummaryNotificationService.shared.scheduleBackgroundRefreshIfNeeded()
                    }
                }

            if !notificationManager.isAuthorized {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Notification Permission")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(
                            notificationManager.authorizationStatus == .denied
                                ? "Blocked in System Settings"
                                : "Required to deliver reminders and alerts"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Button(notificationManager.authorizationStatus == .denied ? "Open Settings" : "Enable") {
                        Task {
                            if notificationManager.authorizationStatus == .denied {
                                openSystemNotificationSettings()
                            } else {
                                let granted = await notificationManager.requestAuthorization()
                                if granted && notificationsEnabled {
                                    rescheduleAllNotificationsAndSummaries()
                                } else if !granted {
                                    openSystemNotificationSettings()
                                }
                            }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        } header: {
            Text("Push Notifications")
        } footer: {
            Text("Receive advance reminders, due-date alerts, AI spending summaries, and price hike alerts for your active subscriptions and bills.")
        }
    }

    // MARK: - Advance Reminder Section

    private var advanceReminderSection: some View {
        Section {
            Toggle(isOn: $advanceReminderEnabled) {
                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text("Advance Reminder")
                    Text("Get notified before a payable is due")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: advanceReminderEnabled) { _, _ in
                reschedulePayableNotifications()
            }

            if advanceReminderEnabled {
                Picker("Remind Me", selection: $reminderDaysBefore) {
                    Text("1 day before").tag(1)
                    Text("2 days before").tag(2)
                    Text("3 days before").tag(3)
                    Text("1 week before").tag(7)
                }
                .onChange(of: reminderDaysBefore) { _, _ in
                    reschedulePayableNotifications()
                }

                DatePicker(
                    "Reminder Time",
                    selection: timeBinding(
                        hour: $advanceHour,
                        minute: $advanceMinute,
                        onChange: reschedulePayableNotifications
                    ),
                    displayedComponents: .hourAndMinute
                )

                Picker("Alert Style", selection: advanceAlertStyleBinding) {
                    ForEach(NotificationAlertStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
            }
        } header: {
            Text("Advance Reminder")
        } footer: {
            if advanceReminderEnabled {
                Text("Advance reminders are sent at \(formattedAdvanceTime) on the selected day before each due date. \(selectedAdvanceAlertStyle.descriptionText)")
            } else {
                Text("Turn on to get an early heads-up before upcoming due dates.")
            }
        }
    }

    // MARK: - Due Date Notification Section

    private var dueDateNotificationSection: some View {
        Section {
            Toggle(isOn: $dueDateNotificationEnabled) {
                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text("Due Date Notification")
                    Text("Get alerted on the day a payable is due")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: dueDateNotificationEnabled) { _, _ in
                reschedulePayableNotifications()
            }

            if dueDateNotificationEnabled {
                DatePicker(
                    "Notification Time",
                    selection: timeBinding(
                        hour: $dueDateHour,
                        minute: $dueDateMinute,
                        onChange: rescheduleAllNotificationsAndSummaries
                    ),
                    displayedComponents: .hourAndMinute
                )

                Picker("Alert Style", selection: dueDateAlertStyleBinding) {
                    ForEach(NotificationAlertStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                Toggle(isOn: $showAmountInNotifications) {
                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Show Amount & Payment Method")
                        Text("Hide financial details from banners for extra privacy")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: showAmountInNotifications) { _, _ in
                    reschedulePayableNotifications()
                }

                Toggle(isOn: $quickActionsEnabled) {
                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Quick Actions")
                        Text("Mark as Paid & Snooze 1 Hour directly from the notification")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: quickActionsEnabled) { _, _ in
                    reschedulePayableNotifications()
                }
            }
        } header: {
            Text("Due Date Notification")
        } footer: {
            if dueDateNotificationEnabled {
                Text("Due-date alerts are sent at \(formattedDueDateTime) on the day each payable is due. \(selectedDueDateAlertStyle.descriptionText)")
            } else {
                Text("Turn on to be alerted on the actual due date with Quick Actions.")
            }
        }
    }

    // MARK: - AI Summaries Section

    private var aiSummariesSection: some View {
        Section {
            Toggle(isOn: $weeklyAiSummaryEnabled) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "sparkles", tint: .purple)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Weekly AI Summary")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(
                            notificationsEnabled
                                ? "Every Sunday at \(formattedDueDateTime) — recap paid & upcoming payables"
                                : "Enable notifications above to schedule weekly summaries"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
            .disabled(!notificationsEnabled)
            .onChange(of: weeklyAiSummaryEnabled) { _, _ in
                Task {
                    await AiSummaryNotificationService.shared.syncScheduledSummaries(modelContext: modelContext)
                }
            }

            Toggle(isOn: $monthlyAiSummaryEnabled) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "calendar.badge.clock", tint: .indigo)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Monthly AI Summary")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(
                            notificationsEnabled
                                ? "Last day of each month at \(formattedDueDateTime) — monthly spending recap"
                                : "Enable notifications above to schedule monthly summaries"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
            .disabled(!notificationsEnabled)
            .onChange(of: monthlyAiSummaryEnabled) { _, _ in
                Task {
                    await AiSummaryNotificationService.shared.syncScheduledSummaries(modelContext: modelContext)
                }
            }
        } header: {
            Text("AI Summaries")
        } footer: {
            Text("Powered 100% on-device by \(advisorService.activeEngineLabel). Summaries run locally on your Apple device without sending financial records to external servers.")
        }
    }

    // MARK: - Price Increase Alerts Section

    private var priceIncreaseAlertsSection: some View {
        Section {
            Toggle("Subscription Price Hike Alerts", isOn: $priceHikeAlertsEnabled)
                .disabled(!notificationsEnabled)
        } header: {
            Text("Price Increase Alerts")
        } footer: {
            Text("Highlight potential subscription price increases discovered by the Price Increase Tracker.")
        }
    }

    // MARK: - Apple Calendar Section

    private var appleCalendarSection: some View {
        Section {
            Toggle(isOn: calendarSyncToggleBinding) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "calendar", tint: .red)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Sync to Apple Calendar")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(calendarToggleSubtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
            .disabled(calendarSyncManager.isSyncing)

            if calendarSyncManager.isPermissionDenied {
                Button {
                    openSystemCalendarSettings()
                } label: {
                    Label("Open Calendar Settings", systemImage: "gearshape")
                }
            }

            if calendarSyncEnabled && calendarSyncManager.hasFullAccess {
                Picker("Target Calendar", selection: $selectedCalendarID) {
                    Text("Payables (Dedicated)").tag(CalendarSyncManager.dedicatedCalendarSelectionID)
                    ForEach(calendarSyncManager.writableCalendars) { option in
                        Text(option.displayLabel).tag(option.id)
                    }
                }
                .onChange(of: selectedCalendarID) { _, _ in
                    Task {
                        _ = await calendarSyncManager.syncNow(modelContext: modelContext)
                    }
                }

                Button {
                    Task {
                        _ = await calendarSyncManager.syncNow(modelContext: modelContext)
                    }
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "arrow.triangle.2.circlepath", tint: .blue)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Sync Now")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text(calendarSyncNowSubtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        if calendarSyncManager.isSyncing {
                            ProgressView()
                                #if os(macOS)
                                .controlSize(.small)
                                #endif
                        }
                    }
                }
                .disabled(calendarSyncManager.isSyncing)
            }
        } header: {
            Text("Apple Calendar")
        } footer: {
            Text("Active payables sync as free all-day events (up to 60 days ahead, plus your next renewal within 12 months) with a deep link back to Payables. Turning sync off removes only Payables-created events.")
        }
    }

    private var calendarToggleSubtitle: String {
        if !(calendarSyncEnabled && calendarSyncManager.hasFullAccess),
           let status = calendarSyncManager.statusMessage,
           !status.isEmpty {
            return status
        }
        return "Add upcoming due dates as all-day events in Apple Calendar"
    }

    private var calendarSyncNowSubtitle: String {
        if calendarSyncManager.isSyncing {
            return "Syncing upcoming payables..."
        }
        if let status = calendarSyncManager.statusMessage, !status.isEmpty {
            return status
        }
        let count = calendarSyncManager.syncedCount
        return count == 1 ? "1 upcoming event synced" : "\(count) upcoming events synced"
    }

    // MARK: - Helpers

    private func reschedulePayableNotifications() {
        notificationManager.rescheduleAll(
            payables: allPayables,
            advanceEnabled: advanceReminderEnabled,
            daysBefore: reminderDaysBefore,
            advanceHour: advanceHour,
            advanceMinute: advanceMinute,
            advanceAlertStyle: selectedAdvanceAlertStyle,
            dueDateEnabled: dueDateNotificationEnabled,
            dueDateHour: dueDateHour,
            dueDateMinute: dueDateMinute,
            dueDateAlertStyle: selectedDueDateAlertStyle,
            showAmount: showAmountInNotifications,
            quickActionsEnabled: quickActionsEnabled
        )
    }

    private func rescheduleAllNotificationsAndSummaries() {
        reschedulePayableNotifications()
        Task {
            await AiSummaryNotificationService.shared.syncScheduledSummaries(modelContext: modelContext)
        }
    }

    private func openSystemNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func openSystemCalendarSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
