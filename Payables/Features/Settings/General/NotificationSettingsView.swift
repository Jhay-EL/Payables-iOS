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
                .nativeAdaptiveRowBackground()

            if notificationsEnabled {
                advanceReminderSection
                    .nativeAdaptiveRowBackground()
                dueDateNotificationSection
                    .nativeAdaptiveRowBackground()
            }

            aiSummariesSection
                .nativeAdaptiveRowBackground()
            priceIncreaseAlertsSection
                .nativeAdaptiveRowBackground()
            appleCalendarSection
                .nativeAdaptiveRowBackground()
        }
        .nativeGroupedFormStyle()
        .animation(.easeInOut(duration: 0.25), value: notificationManager.isAuthorized)
        .animation(.easeInOut(duration: 0.22), value: notificationsEnabled)
        .animation(.easeInOut(duration: 0.22), value: advanceReminderEnabled)
        .animation(.easeInOut(duration: 0.22), value: dueDateNotificationEnabled)
        .animation(.easeInOut(duration: 0.22), value: calendarSyncEnabled)
        .animation(.easeInOut(duration: 0.22), value: calendarSyncManager.authorizationStatus)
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
            Toggle("Allow Notifications", isOn: $notificationsEnabled)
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
                        Text("Permission")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(
                            notificationManager.authorizationStatus == .denied
                                ? "Blocked in Settings"
                                : "Required to receive alerts"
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
        } footer: {
            Text("Reminders, summaries, and price alerts for active payables.")
        }
    }

    // MARK: - Advance Reminder Section

    private var advanceReminderSection: some View {
        Section {
            Toggle("Enable", isOn: $advanceReminderEnabled)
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
                    "Time",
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
            Text(advanceReminderFooter)
        }
    }

    // MARK: - Due Date Notification Section

    private var dueDateNotificationSection: some View {
        Section {
            Toggle("Enable", isOn: $dueDateNotificationEnabled)
                .onChange(of: dueDateNotificationEnabled) { _, _ in
                    reschedulePayableNotifications()
                }

            if dueDateNotificationEnabled {
                DatePicker(
                    "Time",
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
                        Text("Show Amounts")
                        Text("Price & payment method")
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
                        Text("Mark as Paid & Snooze 1h")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: quickActionsEnabled) { _, _ in
                    reschedulePayableNotifications()
                }
            }
        } header: {
            Text("Due Date")
        } footer: {
            Text(dueDateFooter)
        }
    }

    // MARK: - AI Summaries Section

    private var aiSummariesSection: some View {
        Section {
            Toggle(isOn: $weeklyAiSummaryEnabled) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "sparkles", tint: .purple)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Weekly")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Sundays · \(formattedDueDateTime)")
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
                        Text("Monthly")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Month end · \(formattedDueDateTime)")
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
            Text("Spending recaps generated on-device via \(advisorService.activeEngineLabel).")
        }
    }

    // MARK: - Price Increase Alerts Section

    private var priceIncreaseAlertsSection: some View {
        Section {
            Toggle("Enable", isOn: $priceHikeAlertsEnabled)
                .disabled(!notificationsEnabled)
        } header: {
            Text("Price Alerts")
        } footer: {
            Text("Alerts for subscription price increases found by Price Tracker.")
        }
    }

    // MARK: - Apple Calendar Section

    private var appleCalendarSection: some View {
        Section {
            Toggle(isOn: calendarSyncToggleBinding) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "calendar", tint: .red)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Sync Payables")
                            .font(.body)
                            .foregroundStyle(.primary)
                        if let status = calendarToggleErrorText {
                            Text(status)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
            .disabled(calendarSyncManager.isSyncing)

            if calendarSyncManager.isPermissionDenied {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("Calendar Access")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Blocked in Settings")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Button("Open Settings") {
                        openSystemCalendarSettings()
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if calendarSyncEnabled && calendarSyncManager.hasFullAccess {
                Picker("Calendar", selection: $selectedCalendarID) {
                    Text("Payables").tag(CalendarSyncManager.dedicatedCalendarSelectionID)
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

                        Text("Sync Now")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        if calendarSyncManager.isSyncing {
                            ProgressView()
                                #if os(macOS)
                                .controlSize(.small)
                                #endif
                        } else {
                            Text(calendarSyncTrailingText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(calendarSyncManager.isSyncing)
            }
        } header: {
            Text("Apple Calendar")
        } footer: {
            Text("Syncs upcoming due dates as all-day events up to 60 days ahead.")
        }
    }

    private var advanceReminderFooter: String {
        guard advanceReminderEnabled else {
            return "Get reminded before a payable is due."
        }
        return footerWithAlertStyle(
            base: "Notifies you before each due date.",
            style: selectedAdvanceAlertStyle
        )
    }

    private var dueDateFooter: String {
        guard dueDateNotificationEnabled else {
            return "Get alerted on the day a payable is due."
        }
        return footerWithAlertStyle(
            base: "Alerts you on each due date.",
            style: selectedDueDateAlertStyle
        )
    }

    private func footerWithAlertStyle(base: String, style: NotificationAlertStyle) -> String {
        switch style {
        case .standard:
            return base
        case .timeSensitive:
            return "\(base) Breaks through Focus."
        case .silent:
            return "\(base) Delivered quietly."
        }
    }

    private var calendarToggleErrorText: String? {
        if !(calendarSyncEnabled && calendarSyncManager.hasFullAccess),
           let status = calendarSyncManager.statusMessage,
           !status.isEmpty {
            return status
        }
        return nil
    }

    private var calendarSyncTrailingText: String {
        let count = calendarSyncManager.syncedCount
        return count == 1 ? "1 event" : "\(count) events"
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
