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

    private var metrics: WatchOverviewMetrics {
        WatchSummaryCalculator.summarize(snapshot: entry.snapshot, today: entry.date)
    }

    private var deepLinkURL: URL {
        if let nextID = metrics.nextDueItem?.id {
            return WatchDeepLink.payable(id: nextID).url
        }
        return WatchDeepLink.dashboard.url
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
        }
    }

    // MARK: - Accessory Corner

    private var cornerView: some View {
        Group {
            if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                Image(systemName: days < 0 ? "exclamationmark.circle.fill" : "creditcard.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(days < 0 ? .red : (days == 0 ? .orange : .blue))
                    .widgetAccentable()
                    .widgetLabel {
                        Text("\(next.title) \(metrics.nextDueFormattedAmount)")
                    }
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .widgetAccentable()
                    .widgetLabel {
                        Text("All Paid")
                    }
            }
        }
    }

    // MARK: - Accessory Rectangular (Smart Stack & Modular Face)

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                HStack(spacing: 5) {
                    rectangularLeadingBadge(for: next)
                    Text(next.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    duePill(daysUntil: days)
                }

                Text(metrics.nextDueFormattedAmount)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .widgetAccentable()

                HStack(spacing: 4) {
                    if metrics.overdueCount > 1 {
                        Text("\(metrics.overdueCount) overdue")
                            .foregroundStyle(.red)
                    } else if metrics.dueThisWeekCount > 0 {
                        Text("\(metrics.dueThisWeekCount) this wk · \(metrics.formattedDueThisWeekTotal)")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(metrics.activeCount) active · \(metrics.formattedMonthlyTotal)/mo")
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func rectangularLeadingBadge(for record: WatchPayableRecord) -> some View {
        #if canImport(UIKit)
        if let key = record.customIconKey,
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
        return Text(label)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(bgColor, in: Capsule())
            .lineLimit(1)
    }

    // MARK: - Accessory Inline

    private var inlineView: some View {
        Group {
            if metrics.overdueCount > 0, let next = metrics.nextDueItem {
                if metrics.overdueCount == 1 {
                    Label("\(next.title) · \(metrics.nextDueFormattedAmount) · Late", systemImage: "exclamationmark.circle.fill")
                } else {
                    Label("\(metrics.overdueCount) overdue · \(next.title)", systemImage: "exclamationmark.circle.fill")
                }
            } else if let next = metrics.nextDueItem, let days = metrics.nextDueDaysUntil {
                let dueText = WatchSummaryCalculator.compactDueLabel(daysUntil: days)
                Label("\(next.title) · \(metrics.nextDueFormattedAmount) · \(dueText)", systemImage: "creditcard.fill")
            } else {
                Label("Payables · All caught up", systemImage: "checkmark.circle.fill")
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
