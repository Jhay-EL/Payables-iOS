//
//  PayablesWatchWidget.swift
//  PayablesWatchWidget
//
//  watchOS WidgetKit complications and Smart Stack cards supporting
//  accessoryCircular, accessoryCorner, accessoryRectangular, and accessoryInline
//  with automatic 7-day midnight rollover and dynamic Smart Stack relevance.
//

import Foundation
import SwiftUI
import WidgetKit
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Timeline Entry

nonisolated struct PayablesWatchTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot
    let relevance: TimelineEntryRelevance?
}

// MARK: - Timeline Provider

nonisolated struct PayablesWatchTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PayablesWatchTimelineEntry {
        let now = Date()
        return PayablesWatchTimelineEntry(
            date: now,
            snapshot: .sample(referenceDate: now),
            relevance: TimelineEntryRelevance(score: 50)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (PayablesWatchTimelineEntry) -> Void) {
        let now = Date()
        let stored = WatchSharedStore.loadReconciledSnapshot()
        let snapshot: WatchSnapshot
        if context.isPreview, (stored == nil || stored?.payables.isEmpty == true) {
            snapshot = .sample(referenceDate: now, currency: stored?.defaultCurrency ?? "USD")
        } else {
            snapshot = stored ?? WatchSnapshot(generatedAt: now)
        }
        let metrics = WatchSummaryCalculator.summarize(snapshot: snapshot, today: now)
        completion(
            PayablesWatchTimelineEntry(
                date: now,
                snapshot: snapshot,
                relevance: TimelineEntryRelevance(score: metrics.smartStackRelevanceScore)
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PayablesWatchTimelineEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let snapshot = WatchSharedStore.loadReconciledSnapshot(calendar: calendar) ?? WatchSnapshot(generatedAt: now)

        func makeEntry(at date: Date) -> PayablesWatchTimelineEntry {
            let metrics = WatchSummaryCalculator.summarize(snapshot: snapshot, today: date, calendar: calendar)
            return PayablesWatchTimelineEntry(
                date: date,
                snapshot: snapshot,
                relevance: TimelineEntryRelevance(score: metrics.smartStackRelevanceScore, duration: 3600)
            )
        }

        var entries: [PayablesWatchTimelineEntry] = [makeEntry(at: now)]

        // Midnight rollover entries for 7 days so countdown tokens & overdue status stay accurate.
        let startOfToday = calendar.startOfDay(for: now)
        for dayOffset in 1...7 {
            if let midnight = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday),
               let refreshDate = calendar.date(byAdding: .second, value: 5, to: midnight) {
                entries.append(makeEntry(at: refreshDate))
            }
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Entry View

struct PayablesWatchWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PayablesWatchTimelineEntry

    private var preferences: WatchPreferences {
        entry.snapshot.preferences
    }

    private var hideAmounts: Bool {
        preferences.privacyMode.masksComplications
    }

    private var metrics: WatchOverviewMetrics {
        WatchSummaryCalculator.summarize(snapshot: entry.snapshot, today: entry.date)
    }

    private var deepLinkURL: URL {
        switch preferences.complicationMode {
        case .nextDue:
            if let nextID = metrics.nextDueItem?.id {
                return WatchDeepLink.payable(id: nextID).url
            }
            return WatchDeepLink.dashboard.url
        case .weeklyTotal:
            return WatchDeepLink.scope(.thisWeek).url
        case .monthlyTotal:
            return WatchDeepLink.scope(.thisMonth).url
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryCorner:
                cornerView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            default:
                rectangularView
            }
        }
        .widgetURL(deepLinkURL)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    // MARK: - Accessory Circular

    private var circularView: some View {
        ZStack {
            switch preferences.complicationMode {
            case .nextDue:
                if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                    let token = WatchSummaryCalculator.circularDueToken(daysUntil: days)
                    let progress = min(max(Double(7 - max(days, 0)) / 7.0, 0.12), 1.0)

                    Gauge(value: progress) {
                        Image(systemName: days < 0 ? "exclamationmark" : "creditcard.fill")
                            .font(.system(size: 10, weight: .bold))
                    } currentValueLabel: {
                        Text(token)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.7)
                    }
                    .gaugeStyle(.accessoryCircular)
                    .tint(days < 0 ? .red : (days == 0 ? .orange : .blue))
                    .accessibilityLabel("\(next.title), \(WatchSummaryCalculator.compactDueLabel(daysUntil: days))")
                } else {
                    VStack(spacing: 2) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .widgetAccentable()
                        Text("0")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .accessibilityLabel("No upcoming payables")
                }

            case .weeklyTotal:
                let progress = metrics.activeCount > 0
                    ? min(max(Double(metrics.dueThisWeekCount) / Double(metrics.activeCount), 0.12), 1.0)
                    : 0.0
                Gauge(value: progress) {
                    Text("WK")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                } currentValueLabel: {
                    Text("\(metrics.dueThisWeekCount)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                .gaugeStyle(.accessoryCircular)
                .tint(metrics.dueThisWeekCount > 0 ? .orange : .green)
                .accessibilityLabel("\(metrics.dueThisWeekCount) bills due this week")

            case .monthlyTotal:
                let progress = metrics.activeCount > 0
                    ? min(max(Double(metrics.dueThisMonthCount) / Double(metrics.activeCount), 0.12), 1.0)
                    : 0.0
                Gauge(value: progress) {
                    Text("MO")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                } currentValueLabel: {
                    Text("\(metrics.activeCount)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                .gaugeStyle(.accessoryCircular)
                .tint(.blue)
                .accessibilityLabel("\(metrics.activeCount) active bills")
            }
        }
    }

    // MARK: - Accessory Corner

    private var cornerView: some View {
        Group {
            switch preferences.complicationMode {
            case .nextDue:
                if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                    let amountText = hideAmounts
                        ? WatchSummaryCalculator.maskedAmountPlaceholder
                        : metrics.nextDueFormattedAmount
                    Image(systemName: days < 0 ? "exclamationmark.circle.fill" : "creditcard.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(days < 0 ? .red : (days == 0 ? .orange : .blue))
                        .widgetAccentable()
                        .widgetLabel {
                            Text("\(next.title) \(amountText)")
                        }
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .widgetAccentable()
                        .widgetLabel {
                            Text("All Paid")
                        }
                }

            case .weeklyTotal:
                let amountText = hideAmounts
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : metrics.formattedDueThisWeekTotal
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.orange)
                    .widgetAccentable()
                    .widgetLabel {
                        Text("Week \(amountText)")
                    }

            case .monthlyTotal:
                let amountText = hideAmounts
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : metrics.formattedMonthlyTotal
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.blue)
                    .widgetAccentable()
                    .widgetLabel {
                        Text("Month \(amountText)")
                    }
            }
        }
    }

    // MARK: - Accessory Rectangular (Smart Stack & Modular Face)

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch preferences.complicationMode {
            case .nextDue:
                if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                    HStack(spacing: 5) {
                        rectangularLeadingBadge(for: next)
                        Text(next.title)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        duePill(daysUntil: days)
                    }

                    Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.nextDueFormattedAmount)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .widgetAccentable()

                    HStack(spacing: 4) {
                        if metrics.overdueCount > 1 {
                            Text("\(metrics.overdueCount) overdue")
                                .foregroundStyle(.red)
                        } else if metrics.dueThisWeekCount > 0 {
                            Text(
                                hideAmounts
                                    ? "\(metrics.dueThisWeekCount) due this week"
                                    : "\(metrics.dueThisWeekCount) this wk · \(metrics.formattedDueThisWeekTotal)"
                            )
                            .foregroundStyle(.secondary)
                        } else {
                            Text(
                                hideAmounts
                                    ? "\(metrics.activeCount) active bills"
                                    : "\(metrics.activeCount) active · \(metrics.formattedMonthlyTotal)/mo"
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .lineLimit(1)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Payables")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    Text("All caught up")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text("No upcoming bills")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

            case .weeklyTotal:
                HStack(spacing: 5) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("This Week")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    countPill(text: "\(metrics.dueThisWeekCount)", fill: .orange)
                }

                Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.formattedDueThisWeekTotal)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .widgetAccentable()

                Text(metrics.nextDueItem.map { "Next: \($0.title)" } ?? "No upcoming bills")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

            case .monthlyTotal:
                HStack(spacing: 5) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text("Monthly")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    countPill(text: "\(metrics.activeCount)", fill: .blue)
                }

                Text(hideAmounts ? WatchSummaryCalculator.maskedAmountPlaceholder : metrics.formattedMonthlyTotal)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .widgetAccentable()

                Text(
                    hideAmounts
                        ? "\(metrics.dueThisWeekCount) due this week"
                        : "\(metrics.dueThisWeekCount) this wk · \(metrics.formattedDueThisWeekTotal)"
                )
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func rectangularLeadingBadge(for record: WatchPayableRecord) -> some View {
        #if canImport(UIKit)
        if preferences.showCustomIcons,
           let key = record.customIconKey,
           let iconImage = WatchIconImageCache.shared.image(forKey: key) {
            ZStack {
                if record.iconNeedsLightBacking {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(Color(white: 0.94))
                }
                Image(uiImage: iconImage)
                    .resizable()
                    .scaledToFit()
                    .padding(record.iconNeedsLightBacking ? 1.5 : 0)
            }
            .frame(width: 14, height: 14)
            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        } else {
            Circle()
                .fill(WatchColorHelper.color(fromHex: record.displayHexColor))
                .frame(width: 7, height: 7)
        }
        #else
        Circle()
            .fill(WatchColorHelper.color(fromHex: record.displayHexColor))
            .frame(width: 7, height: 7)
        #endif
    }

    private func duePill(daysUntil: Int) -> some View {
        let label = WatchSummaryCalculator.compactDueLabel(daysUntil: daysUntil)
        let bgColor: Color = daysUntil < 0 ? .red : (daysUntil == 0 ? .orange : (daysUntil <= 3 ? .blue : Color(white: 0.30)))
        return countPill(text: label, fill: bgColor)
    }

    private func countPill(text: String, fill: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(fill, in: Capsule())
            .lineLimit(1)
    }

    // MARK: - Accessory Inline

    private var inlineView: some View {
        Group {
            switch preferences.complicationMode {
            case .nextDue:
                let amountText = hideAmounts
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : metrics.nextDueFormattedAmount
                if metrics.overdueCount > 0, let next = metrics.nextDueItem {
                    if metrics.overdueCount == 1 {
                        Label("\(next.title) · \(amountText) · Late", systemImage: "exclamationmark.circle.fill")
                    } else {
                        Label("\(metrics.overdueCount) overdue · \(next.title)", systemImage: "exclamationmark.circle.fill")
                    }
                } else if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                    let dueText = WatchSummaryCalculator.compactDueLabel(daysUntil: days)
                    Label("\(next.title) · \(amountText) · \(dueText)", systemImage: "creditcard.fill")
                } else {
                    Label("Payables · All caught up", systemImage: "checkmark.circle.fill")
                }

            case .weeklyTotal:
                let amountText = hideAmounts
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : metrics.formattedDueThisWeekTotal
                Label("This Week · \(amountText)", systemImage: "calendar.badge.clock")

            case .monthlyTotal:
                let amountText = hideAmounts
                    ? WatchSummaryCalculator.maskedAmountPlaceholder
                    : metrics.formattedMonthlyTotal
                Label("Monthly · \(amountText)", systemImage: "creditcard.fill")
            }
        }
    }
}

// MARK: - Widget Definition

struct PayablesWatchComplication: Widget {
    let kind: String = WatchSyncConstants.watchWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PayablesWatchTimelineProvider()) { entry in
            PayablesWatchWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Payables")
        .description("See your next due bill, overdue alerts, and weekly total on your watch face or Smart Stack.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

#Preview("Smart Stack", as: .accessoryRectangular) {
    PayablesWatchComplication()
} timeline: {
    PayablesWatchTimelineEntry(date: .now, snapshot: .sample(), relevance: TimelineEntryRelevance(score: 85))
}

#Preview("Circular", as: .accessoryCircular) {
    PayablesWatchComplication()
} timeline: {
    PayablesWatchTimelineEntry(date: .now, snapshot: .sample(), relevance: TimelineEntryRelevance(score: 85))
}
