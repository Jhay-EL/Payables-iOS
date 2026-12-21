//
//  PayablePaymentPlanCard.swift
//  Payables
//
//  Apple Card / Apple Wallet inspired payment plan and payment history card
//  powered by Android-parity PayablePaymentScheduleCalculator logic.
//

import SwiftUI

struct PayablePaymentPlanCard: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all
        case paid
        case upcoming

        var id: String { rawValue }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    let summary: PayablePaymentPlanSummary
    let payableIsPaused: Bool
    let payableIsFinished: Bool
    var compactLayout: Bool = false

    private var indicatorAccent: Color {
        appearance.effectiveAccentColor.adaptiveBrandAccent(for: colorScheme)
    }

    @State private var isExpanded = false
    @State private var showAllRows = false
    @State private var selectedFilter: Filter = .all

    private let initialVisibleLimit = 6

    private var filteredItems: [PayablePaymentScheduleItem] {
        switch selectedFilter {
        case .all:
            return summary.items
        case .paid:
            return summary.paidItems
        case .upcoming:
            return summary.scheduledItems
        }
    }

    private var displayedItems: [PayablePaymentScheduleItem] {
        if showAllRows || filteredItems.count <= initialVisibleLimit {
            return filteredItems
        }
        return Array(filteredItems.prefix(initialVisibleLimit))
    }

    private var hasBothStatuses: Bool {
        summary.paidCount > 0 && summary.scheduledCount > 0
    }

    private var horizontalInset: CGFloat {
        compactLayout ? 14 : 18
    }

    private var rowVerticalPadding: CGFloat {
        if compactLayout { return 10 }
        return appearance.listDensity == .compact ? 10 : 12
    }

    private var filterBinding: Binding<Filter> {
        Binding(
            get: { selectedFilter },
            set: { newValue in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                    selectedFilter = newValue
                    showAllRows = false
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            switch summary.kind {
            case .paymentPlan:
                paymentPlanHeader
            case .paymentHistory:
                paymentHistoryHeader
            case .oneTime:
                oneTimeContent
            }

            if summary.kind != .oneTime {
                FluidDisclosureContainer(progress: isExpanded ? 1 : 0) {
                    VStack(spacing: 0) {
                        Divider()
                            .padding(.horizontal, horizontalInset)

                        expandedTimelineBody
                    }
                }
                .allowsHitTesting(isExpanded)
                .accessibilityHidden(!isExpanded)
            }
        }
        .onChange(of: summary.items.count) { _, _ in
            if !hasBothStatuses && selectedFilter != .all {
                selectedFilter = .all
            }
        }
    }

    // MARK: - Payment Plan Header (Fixed-Term Recurring with End Date)

    private var paymentPlanHeader: some View {
        Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                isExpanded.toggle()
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Total Paid")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(summary.formattedTotalPaid)
                            .appAmountFont(.title3, weight: .bold)
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText())
                    }

                    Spacer(minLength: 8)

                    if summary.scheduledCount > 0 {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Remaining")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            Text(summary.formattedRemainingScheduled)
                                .appAmountFont(.callout, weight: .semibold)
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                    }

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .padding(.top, 4)
                }

                // Apple Card-style slim progress bar
                GeometryReader { proxy in
                    let trackWidth = max(proxy.size.width, 1)
                    let fillWidth = max(summary.paidCount > 0 ? 8 : 0, trackWidth * summary.completionProgress)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))

                        if summary.paidCount > 0 {
                            Capsule()
                                .fill(indicatorAccent.gradient)
                                .frame(width: min(trackWidth, fillWidth))
                                .animation(.spring(response: 0.45, dampingFraction: 0.84), value: summary.completionProgress)
                        }
                    }
                }
                .frame(height: 7)

                HStack {
                    Text("\(summary.paidCount) of \(summary.totalExpectedCount) paid")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    Spacer()

                    if summary.scheduledCount > 0 {
                        Text("\(summary.scheduledCount) upcoming")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(indicatorAccent)
                            .monospacedDigit()
                    } else if summary.paidCount > 0 {
                        Text("Plan Complete")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(indicatorAccent)
                    }
                }
            }
            .padding(.horizontal, horizontalInset)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isExpanded ? "Collapses the payment schedule" : "Expands to show all installments")
    }

    // MARK: - Payment History Header (Ongoing Recurring Subscription)

    private var paymentHistoryHeader: some View {
        Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total Paid")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Text(summary.formattedTotalPaid)
                        .appAmountFont(.title3, weight: .bold)
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                }

                Spacer(minLength: 8)

                Text(paymentCountBadgeText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(summary.items.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(indicatorAccent))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(
                                summary.items.isEmpty
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
                                    : indicatorAccent.opacity(colorScheme == .dark ? 0.18 : 0.12)
                            )
                    )

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, horizontalInset)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isExpanded ? "Collapses payment history" : "Expands to show all payment dates")
    }

    private var paymentCountBadgeText: String {
        let count = summary.items.count
        if count == 0 { return "None yet" }
        return count == 1 ? "1 payment" : "\(count) payments"
    }

    // MARK: - One-Time Payable Inline Content

    @ViewBuilder
    private var oneTimeContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let statusBanner = summary.statusBannerText {
                statusBannerRow(statusBanner)
                Divider()
                    .padding(.horizontal, horizontalInset)
            }

            if let item = summary.items.first {
                paymentRow(item)
            } else {
                emptyPaymentsRow
            }
        }
    }

    // MARK: - Expanded Timeline Body

    private var expandedTimelineBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let statusBanner = summary.statusBannerText {
                statusBannerRow(statusBanner)
            }

            if hasBothStatuses {
                Picker("Filter payments", selection: filterBinding) {
                    Text("All (\(summary.items.count))").tag(Filter.all)
                    Text("Paid (\(summary.paidCount))").tag(Filter.paid)
                    Text("Upcoming (\(summary.scheduledCount))").tag(Filter.upcoming)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, horizontalInset)
                .padding(.top, summary.statusBannerText == nil ? 12 : 4)
                .padding(.bottom, 6)
            }

            if displayedItems.isEmpty {
                emptyPaymentsRow
            } else {
                ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, item in
                    paymentRow(item)

                    if index < displayedItems.count - 1 {
                        Divider()
                            .padding(.leading, horizontalInset + 40)
                    }
                }

                if filteredItems.count > initialVisibleLimit {
                    Divider()
                        .padding(.horizontal, horizontalInset)

                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                            showAllRows.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(
                                showAllRows
                                    ? "Show Fewer"
                                    : "Show All \(filteredItems.count) Payments"
                            )
                            .font(.subheadline.weight(.semibold))

                            Image(systemName: showAllRows ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(indicatorAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Subcomponents

    private func statusBannerRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: payableIsFinished ? "flag.checkered.circle.fill" : "pause.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(payableIsFinished ? .indigo : .orange)

            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, 10)
    }

    private var emptyPaymentsRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .font(.subheadline)
                .foregroundStyle(.tertiary)

            Text("No payments recorded yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, 14)
    }

    private func paymentRow(_ item: PayablePaymentScheduleItem) -> some View {
        let isUpcoming = item.isUpcoming

        return HStack(spacing: 12) {
            NativeIconBadge(
                systemName: isUpcoming ? "clock.fill" : "checkmark",
                tint: isUpcoming ? .gray : appearance.effectiveAccentColor,
                size: 28,
                cornerRadius: 7,
                symbolSize: isUpcoming ? 13 : 12,
                useAppAccent: !isUpcoming
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(item.date.formatted(date: .long, time: .omitted))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isUpcoming ? Color.primary.opacity(0.88) : Color.primary)
                    .lineLimit(1)

                Text(rowSubtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(item.formattedAmount)
                    .appAmountFont(.subheadline, weight: .semibold)
                    .foregroundStyle(isUpcoming ? Color.secondary : Color.primary)
                    .lineLimit(1)

                Text(isUpcoming ? "Scheduled" : "Paid")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isUpcoming ? Color.secondary : indicatorAccent)
            }
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, rowVerticalPadding)
    }

    private func rowSubtitle(for item: PayablePaymentScheduleItem) -> String {
        switch summary.kind {
        case .paymentPlan:
            return "Installment \(item.installmentNumber) of \(summary.totalExpectedCount)"
        case .paymentHistory:
            return "Payment #\(item.installmentNumber)"
        case .oneTime:
            return "One-time payment"
        }
    }
}

// MARK: - Fluid Top-Anchored Accordion Container & Layout

/// Animatable view wrapper that drives frame-by-frame `progress` interpolation (`0...1`)
/// into `FluidDisclosureLayout`, ensuring the card height, sibling cards below, opacity,
/// and subtle top-anchored slide animate in one synchronized 120Hz spring transaction.
private struct FluidDisclosureContainer<Content: View>: View, Animatable {
    var progress: CGFloat
    @ViewBuilder var content: () -> Content

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = max(0, min(1, progress))
        FluidDisclosureLayout(progress: clamped) {
            content()
                .opacity(Double(clamped))
                .offset(y: (1 - clamped) * -6)
        }
        .clipped()
    }
}

/// Smoothly interpolates vertical reveal height (`0...1`) while keeping the child
/// pinned to the top edge at its full natural height so rows never squish, overlap
/// the disclosure header, or clip unevenly during expand/collapse transitions.
private struct FluidDisclosureLayout: Layout {
    var progress: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let clamped = max(0, min(1, progress))
        let measured = child.sizeThatFits(
            ProposedViewSize(width: proposal.width, height: nil)
        )
        return CGSize(
            width: proposal.width ?? measured.width,
            height: measured.height * clamped
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let child = subviews.first else { return }
        let childProposal = ProposedViewSize(width: bounds.width, height: nil)
        let naturalSize = child.sizeThatFits(childProposal)
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: naturalSize.height)
        )
    }
}
