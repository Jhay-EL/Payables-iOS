//
//  PayableDetailView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData

struct PayableDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Bindable var payable: Payable
    @State private var showingEditSheet = false
    @State private var showingDeleteAlert = false
    @State private var paymentTrigger = 0

    var body: some View {
        List {
            // Hero Header Card
            Section {
                heroHeader
            }

            // Primary Status Actions
            Section {
                actionButtons
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            // Schedule & Due Date
            scheduleSection

            // Category & Payment
            categorizationSection

            // Notes
            if !payable.notes.isEmpty {
                notesSection
            }

            // Website
            if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                websiteSection(url: url)
            }
        }
        .nativeGroupedListStyle()
        .navigationTitle(payable.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.success, trigger: paymentTrigger)
        .sensoryFeedback(.selection, trigger: payable.isPaused)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEditSheet = true
                }
            }
            ToolbarItem(placement: .destructiveAction) {
                Button(role: .destructive) {
                    showingDeleteAlert = true
                } label: {
                    Label("Delete", systemImage: "trash")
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
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete '\(payable.title)'? This cannot be undone.")
        }
    }

    // MARK: - Subviews

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                tint: payable.color,
                size: NativeMetrics.heroIconSize,
                cornerRadius: NativeMetrics.heroIconCornerRadius
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(payable.title)
                    .font(.title2.bold())
                    .foregroundStyle(.primary)

                if !payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(payable.planDetails)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Text(payable.formattedAmount)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                statusCapsule(
                    text: payable.billingCycle.displayName,
                    foreground: payable.color,
                    background: payable.color.opacity(0.15)
                )

                if payable.isFinished {
                    statusCapsule(
                        text: "Completed",
                        foreground: .secondary,
                        background: Color.secondary.opacity(0.15)
                    )
                } else if payable.isPaused {
                    statusCapsule(
                        text: "Paused",
                        foreground: .orange,
                        background: Color.orange.opacity(0.15)
                    )
                } else if payable.isOverdue {
                    statusCapsule(
                        text: payable.relativeDueDateString,
                        foreground: .red,
                        background: Color.red.opacity(0.15)
                    )
                } else {
                    statusCapsule(
                        text: payable.relativeDueDateString,
                        foreground: .blue,
                        background: Color.blue.opacity(0.15)
                    )
                }
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusCapsule(text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(background)
            .foregroundStyle(foreground)
            .clipShape(Capsule())
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring) {
                    payable.markAsPaid()
                    paymentTrigger += 1
                    NotificationManager.shared.scheduleNotification(for: payable)
                }
            } label: {
                Label("Mark Paid", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(payable.color)

            Button {
                withAnimation(.spring) {
                    payable.togglePause()
                    if payable.isPaused {
                        NotificationManager.shared.cancelNotification(for: payable)
                    } else {
                        NotificationManager.shared.scheduleNotification(for: payable)
                    }
                }
            } label: {
                Label(
                    payable.isPaused ? "Resume" : "Pause",
                    systemImage: payable.isPaused ? "play.fill" : "pause.fill"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(.orange)
        }
    }

    private var scheduleSection: some View {
        Section("Schedule & Due Date") {
            LabeledContent("Next Due Date", value: payable.nextDueDate.formatted(date: .long, time: .omitted))
            LabeledContent("Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))
            if let endDate = payable.endDate {
                LabeledContent("End Date", value: endDate.formatted(date: .long, time: .omitted))
            }
            LabeledContent("Monthly Equivalent") {
                Text(payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var categorizationSection: some View {
        Section("Category & Payment") {
            LabeledContent("Category") {
                if let category = payable.category {
                    Label(category.name, systemImage: category.iconName)
                        .foregroundStyle(category.color)
                } else {
                    Text("None")
                        .foregroundStyle(.secondary)
                }
            }

            LabeledContent("Payment Method") {
                if let method = payable.paymentMethod {
                    Label(method.displayTitle, systemImage: method.iconName)
                        .foregroundStyle(method.color)
                } else {
                    Text("None")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var notesSection: some View {
        Section("Notes") {
            Text(payable.notes)
                .font(.body)
                .foregroundStyle(.primary)
        }
    }

    private func websiteSection(url: URL) -> some View {
        Section {
            Link(destination: url) {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "safari", tint: .blue)

                    Text("Visit Service Website")
                        .font(.body)
                        .foregroundStyle(.primary)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}
