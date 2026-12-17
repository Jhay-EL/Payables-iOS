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
        ScrollView {
            VStack(spacing: 24) {
                // Hero Header
                heroHeader

                // Primary Status Actions
                actionButtons

                // Details Card Section
                VStack(spacing: 16) {
                    scheduleSection
                    categorizationSection
                    if !payable.notes.isEmpty {
                        notesSection
                    }
                    if !payable.websiteURLString.isEmpty, let url = URL(string: payable.websiteURLString) {
                        websiteSection(url: url)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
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
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(payable.color.gradient)
                    .frame(width: 80, height: 80)
                    .shadow(color: payable.color.opacity(0.3), radius: 10, y: 5)

                PayableIconView(
                    iconName: payable.iconName,
                    customIconFileName: payable.customIconFileName,
                    size: 52,
                    symbolFontSize: 36,
                    foregroundColor: payable.color.contrastingForegroundColor,
                    cornerRadius: 12
                )
            }

            Text(payable.title)
                .font(.title.bold())
                .multilineTextAlignment(.center)

            if !payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(payable.planDetails)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Text(payable.formattedAmount)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                Text(payable.billingCycle.displayName)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(payable.color.opacity(0.15))
                    .foregroundStyle(payable.color)
                    .clipShape(Capsule())

                if payable.isFinished {
                    Text("Completed")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.15))
                        .foregroundStyle(.secondary)
                        .clipShape(Capsule())
                } else if payable.isPaused {
                    Text("Paused")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.15))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                } else if payable.isOverdue {
                    Text(payable.relativeDueDateString)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.15))
                        .foregroundStyle(.red)
                        .clipShape(Capsule())
                } else {
                    Text(payable.relativeDueDateString)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.15))
                        .foregroundStyle(.blue)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal)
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
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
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
                Label(payable.isPaused ? "Resume" : "Pause",
                      systemImage: payable.isPaused ? "play.fill" : "pause.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(.orange)
        }
        .padding(.horizontal)
    }

    private var scheduleSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Schedule & Due Date")
                    .font(.headline)
                Spacer()
            }

            VStack(spacing: 8) {
                detailRow(title: "Next Due Date", value: payable.nextDueDate.formatted(date: .long, time: .omitted))
                Divider()
                detailRow(title: "Start Date", value: payable.startDate.formatted(date: .long, time: .omitted))
                if let endDate = payable.endDate {
                    Divider()
                    detailRow(title: "End Date", value: endDate.formatted(date: .long, time: .omitted))
                }
                Divider()
                detailRow(title: "Monthly Normalized", value: payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)))
            }
            .padding()
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var categorizationSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Category & Payment")
                    .font(.headline)
                Spacer()
            }

            VStack(spacing: 8) {
                HStack {
                    Text("Category")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let category = payable.category {
                        Label(category.name, systemImage: category.iconName)
                            .foregroundStyle(category.color)
                            .fontWeight(.medium)
                    } else {
                        Text("None")
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                HStack {
                    Text("Payment Method")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let method = payable.paymentMethod {
                        Label(method.displayTitle, systemImage: method.iconName)
                            .foregroundStyle(method.color)
                            .fontWeight(.medium)
                    } else {
                        Text("None")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var notesSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Notes")
                    .font(.headline)
                Spacer()
            }

            HStack {
                Text(payable.notes)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding()
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func websiteSection(url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Label("Visit Service Website", systemImage: "safari")
                    .font(.headline)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline)
            }
            .padding()
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
    }
}
