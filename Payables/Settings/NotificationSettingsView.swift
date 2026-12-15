//
//  NotificationSettingsView.swift
//  Payables
//
//  Dedicated Notifications settings page.
//

import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct NotificationSettingsView: View {
    @Query private var allPayables: [Payable]

    @State private var notificationManager = NotificationManager.shared
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1
    @AppStorage("priceHikeAlertsEnabled") private var priceHikeAlertsEnabled = true

    @State private var showingTestAlert = false

    var body: some View {
        Form {
            Section {
                Toggle("Enable Due Date Reminders", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { _, enabled in
                        if enabled {
                            Task {
                                let granted = await notificationManager.requestAuthorization()
                                if granted {
                                    notificationManager.rescheduleAll(
                                        payables: allPayables,
                                        daysBefore: reminderDaysBefore
                                    )
                                }
                            }
                        }
                    }

                HStack {
                    Text("Notification Permission")
                    Spacer()
                    if notificationManager.isAuthorized {
                        Label("Enabled", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .font(.subheadline)
                    } else {
                        Button("Enable") {
                            Task {
                                let granted = await notificationManager.requestAuthorization()
                                if !granted {
                                    openSystemNotificationSettings()
                                }
                            }
                        }
                        .font(.subheadline)
                    }
                }
            } header: {
                Text("Push Notifications")
            } footer: {
                Text("Receive advance reminders and due-date alerts for all active subscriptions and bills.")
            }

            if notificationsEnabled {
                Section {
                    Picker("Remind Me", selection: $reminderDaysBefore) {
                        Text("On due date").tag(0)
                        Text("1 day before").tag(1)
                        Text("2 days before").tag(2)
                        Text("3 days before").tag(3)
                        Text("1 week before").tag(7)
                    }
                    .onChange(of: reminderDaysBefore) { _, newValue in
                        notificationManager.rescheduleAll(
                            payables: allPayables,
                            daysBefore: newValue
                        )
                    }

                    Button {
                        notificationManager.rescheduleAll(
                            payables: allPayables,
                            daysBefore: reminderDaysBefore
                        )
                        notificationManager.sendTestNotification()
                        showingTestAlert = true
                    } label: {
                        Label("Send Test Reminder", systemImage: "bell.badge")
                    }
                } header: {
                    Text("Advance Reminder")
                } footer: {
                    Text("Reminders are scheduled at 9:00 AM on the selected day before each due date.")
                }
            }

            Section {
                Toggle("Subscription Price Hike Alerts", isOn: $priceHikeAlertsEnabled)
            } header: {
                Text("Price Increase Alerts")
            } footer: {
                Text("Highlight potential subscription price increases discovered by the Price Increase Tracker.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notifications")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await notificationManager.checkAuthorizationStatus()
        }
        .alert("Test Reminder Sent", isPresented: $showingTestAlert) {
            Button("OK") {}
        } message: {
            Text("A test notification will arrive in a moment. Make sure notifications are allowed in system settings.")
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
}
