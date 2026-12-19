//
//  PayableDetailView.swift
//  Payables
//
//  Apple-native iOS 26 detail screen with centered Liquid Glass hero,
//  tactile quick-action tiles, clean grouped metadata, and safe bottom delete.
//

import SwiftUI
import SwiftData

struct PayableDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1

    @Bindable var payable: Payable
    @State private var showingEditSheet = false
    @State private var showingDeleteAlert = false
    @State private var paymentTrigger = 0
    @State private var statusTrigger = 0

    private var trimmedPlanDetails: String {
        payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNotes: String {
        payable.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var statusInfo: (text: String, icon: String, color: Color) {
        if payable.isFinished {
            return ("Finished", "checkmark.seal.fill", .indigo)
        } else if payable.isPaused {
            return ("Paused", "pause.circle.fill", .orange)
        } else if payable.isOverdue {
            return (payable.relativeDueDateString, "exclamationmark.circle.fill", .red)
        } else {
            return (payable.relativeDueDateString, "calendar", .blue)
        }
    }

    var body: some View {
        List {
            // Centered Hero Header
            Section {
                heroHeader
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
            }

            // Quick Actions (Apple Contacts / Wallet Liquid Glass Tiles)
            Section {
                actionTiles
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
            }

            // Billing & Schedule
            scheduleSection
                .nativeAdaptiveRowBackground()

            // Category & Payment
            categorizationSection
                .nativeAdaptiveRowBackground()

            // Notes
            if !trimmedNotes.isEmpty {
                notesSection
                    .nativeAdaptiveRowBackground()
            }

            // Website
            if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                websiteSection(url: url)
                    .nativeAdaptiveRowBackground()
            }

            // Safe Bottom Destructive Action (Apple HIG)
            Section {
                Button(role: .destructive) {
                    showingDeleteAlert = true
                } label: {
                    Text("Delete Payable")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
        #if os(iOS)
        .listSectionSpacing(18)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("")
        .sensoryFeedback(.success, trigger: paymentTrigger)
        .sensoryFeedback(.selection, trigger: statusTrigger)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEditSheet = true
                }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            NavigationStack {
                AddEditPayableSheet(payableToEdit: payable)
            }
        }
        .alert("Delete Payable", isPresented: $showingDeleteAlert) {
            Button("Delete", role: .destructive) {
                NotificationManager.shared.cancelNotification(for: payable)
                modelContext.delete(payable)
                try? modelContext.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete '\(payable.title)'? This cannot be undone.")
        }
    }

    // MARK: - Centered Hero Header

    private var heroHeader: some View {
        VStack(spacing: 12) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                tint: payable.color,
                size: 72,
                cornerRadius: 18
            )
            .shadow(color: payable.color.opacity(0.25), radius: 14, y: 6)

            VStack(spacing: 3) {
                Text(payable.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                if !trimmedPlanDetails.isEmpty {
                    Text(trimmedPlanDetails)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            Text(payable.formattedAmount)
                .appAmountFont(size: 38, weight: .bold)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .padding(.top, 2)

            HStack(spacing: 6) {
                Image(systemName: statusInfo.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusInfo.color)

                Text(statusInfo.text)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(statusInfo.color)

                Text("·")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.tertiary)

                Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(statusInfo.color.opacity(0.12))
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Quick Action Tiles

    private var actionTiles: some View {
        #if os(visionOS)
        actionTilesRow
        #else
        GlassEffectContainer(spacing: 10) {
            actionTilesRow
        }
        #endif
    }

    private var actionTilesRow: some View {
        HStack(spacing: 10) {
            if payable.isActive {
                quickActionTile(
                    title: "Mark Paid",
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.markAsPaid()
                        paymentTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            if !payable.isFinished {
                quickActionTile(
                    title: payable.isPaused ? "Resume" : "Pause",
                    systemImage: payable.isPaused ? "play.fill" : "pause.fill",
                    tint: .orange
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        payable.togglePause()
                        statusTrigger += 1
                        updateNotification()
                        try? modelContext.save()
                    }
                }
            }

            quickActionTile(
                title: payable.isFinished ? "Reactivate" : "Finish",
                systemImage: payable.isFinished ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill",
                tint: payable.isFinished ? .blue : .indigo
            ) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    payable.toggleFinished()
                    statusTrigger += 1
                    updateNotification()
                    try? modelContext.save()
                }
            }
        }
    }

    private func quickActionTile(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(DetailActionGlassModifier())
    }

    // MARK: - Schedule Section

    private var scheduleSection: some View {
        Section("Billing & Schedule") {
            if payable.isFinished, let finishedAt = payable.finishedAt {
                LabeledContent("Finished On", value: finishedAt.formatted(date: .long, time: .omitted))
            } else if payable.isPaused, let pausedAt = payable.pausedAt {
                LabeledContent("Paused On", value: pausedAt.formatted(date: .long, time: .omitted))
            } else {
                LabeledContent(
                    payable.isRecurring ? "Next Due Date" : "Due Date",
                    value: payable.nextDueDate.formatted(date: .long, time: .omitted)
                )
            }

            LabeledContent(
                "Billing Cycle",
                value: payable.isRecurring ? payable.billingCycle.displayName : "One-time"
            )

            LabeledContent("Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))

            if let endDate = payable.endDate {
                LabeledContent("End Date", value: endDate.formatted(date: .long, time: .omitted))
            }

            if payable.isRecurring {
                LabeledContent("Monthly Equivalent") {
                    Text(payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Yearly Estimate") {
                    Text((payable.monthlyEquivalentAmount * 12).formatted(.currency(code: payable.currencyCode)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Categorization Section

    private var categorizationSection: some View {
        Section("Details") {
            LabeledContent("Category") {
                if let category = payable.category {
                    HStack(spacing: 6) {
                        Image(systemName: category.iconName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(category.color)
                        Text(category.name)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("None")
                        .foregroundStyle(.tertiary)
                }
            }

            LabeledContent("Payment Method") {
                if let method = payable.paymentMethod {
                    HStack(spacing: 6) {
                        Image(systemName: method.iconName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(method.color)
                        Text(method.displayTitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("None")
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Notes & Website Sections

    private var notesSection: some View {
        Section("Notes") {
            Text(trimmedNotes)
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
        }
    }

    private func websiteSection(url: URL) -> some View {
        Section {
            Link(destination: url) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "safari", tint: .blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Visit Service Website")
                            .font(.body)
                            .foregroundStyle(.primary)
                        if let host = url.host {
                            Text(host)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func updateNotification() {
        if notificationsEnabled && payable.isActive {
            NotificationManager.shared.scheduleNotification(for: payable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: payable)
        }
    }
}

private struct DetailActionGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
        content
            .glassBackgroundEffect(in: .rect(cornerRadius: 16))
        #else
        content
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
        #endif
    }
}
