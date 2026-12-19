//
//  PayablesWidget.swift
//  PayablesWidget
//
//  WidgetKit timeline provider and multi-family Payables widget supporting
//  Home Screen (Small 2×2, Medium 4×2, Large 4×4) and Lock Screen / StandBy
//  (Rectangular 2×1, Inline) with automatic midnight day-rollover entries.
//

import WidgetKit
import SwiftUI

struct PayablesTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let config: WidgetAppearanceConfig
    let isPlaceholder: Bool
}

struct PayablesTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PayablesTimelineEntry {
        let now = Date()
        return PayablesTimelineEntry(
            date: now,
            snapshot: .sample(referenceDate: now),
            config: .default,
            isPlaceholder: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (PayablesTimelineEntry) -> Void) {
        let now = Date()
        let config = WidgetSharedStore.loadConfig()
        let storedSnapshot = WidgetSharedStore.loadSnapshot()
        let snapshot: WidgetSnapshot
        if context.isPreview, (storedSnapshot == nil || storedSnapshot?.items.isEmpty == true) {
            snapshot = .sample(referenceDate: now, currency: storedSnapshot?.defaultCurrency ?? "USD")
        } else {
            snapshot = storedSnapshot ?? WidgetSnapshot(generatedAt: now)
        }

        completion(
            PayablesTimelineEntry(
                date: now,
                snapshot: snapshot,
                config: config,
                isPlaceholder: false
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PayablesTimelineEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let config = WidgetSharedStore.loadConfig()
        let snapshot = WidgetSharedStore.loadSnapshot() ?? WidgetSnapshot(generatedAt: now)

        var entries: [PayablesTimelineEntry] = [
            PayablesTimelineEntry(
                date: now,
                snapshot: snapshot,
                config: config,
                isPlaceholder: false
            )
        ]

        // Schedule midnight rollover entries for the next 7 days so relative labels
        // ("Tomorrow" -> "Today" -> "Overdue") stay fresh even if the app stays closed.
        let startOfToday = calendar.startOfDay(for: now)
        for dayOffset in 1...7 {
            if let midnight = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday),
               let refreshDate = calendar.date(byAdding: .second, value: 5, to: midnight) {
                entries.append(
                    PayablesTimelineEntry(
                        date: refreshDate,
                        snapshot: snapshot,
                        config: config,
                        isPlaceholder: false
                    )
                )
            }
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct PayablesWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: PayablesTimelineEntry

    private var renderedBackgroundImage: WidgetPlatformImage? {
        guard entry.config.backgroundStyle == .photo, entry.config.hasBackgroundImage else { return nil }
        return WidgetSharedStore.loadRenderedBackgroundImage()
    }

    private var nextDueDeepLink: URL {
        let next = WidgetSummaryCalculator.buildNextDueSummary(
            snapshot: entry.snapshot,
            today: entry.date
        )
        if let id = next.item?.id {
            return WidgetDeepLink.payable(id: id).url
        }
        return WidgetDeepLink.allPayables.url
    }

    var body: some View {
        switch family {
        case .systemSmall:
            PayablesSmallWidgetView(
                snapshot: entry.snapshot,
                config: entry.config,
                referenceDate: entry.date
            )
            .widgetURL(nextDueDeepLink)
            .containerBackground(for: .widget) {
                PayablesWidgetBackgroundView(
                    config: entry.config,
                    backgroundImage: renderedBackgroundImage,
                    applyLiveBlur: false
                )
            }

        case .systemMedium:
            PayablesMediumWidgetView(
                snapshot: entry.snapshot,
                config: entry.config,
                referenceDate: entry.date,
                enableDeepLinks: true
            )
            .widgetURL(WidgetDeepLink.allPayables.url)
            .containerBackground(for: .widget) {
                PayablesWidgetBackgroundView(
                    config: entry.config,
                    backgroundImage: renderedBackgroundImage,
                    applyLiveBlur: false
                )
            }

        case .systemLarge:
            PayablesLargeWidgetView(
                snapshot: entry.snapshot,
                config: entry.config,
                referenceDate: entry.date,
                enableDeepLinks: true
            )
            .widgetURL(WidgetDeepLink.allPayables.url)
            .containerBackground(for: .widget) {
                PayablesWidgetBackgroundView(
                    config: entry.config,
                    backgroundImage: renderedBackgroundImage,
                    applyLiveBlur: false
                )
            }

        #if os(iOS)
        case .accessoryRectangular:
            PayablesCompactWidgetView(
                snapshot: entry.snapshot,
                config: entry.config,
                referenceDate: entry.date,
                isLockScreenStyle: true
            )
            .widgetURL(nextDueDeepLink)
            .containerBackground(.fill.tertiary, for: .widget)

        case .accessoryInline:
            PayablesInlineWidgetView(
                snapshot: entry.snapshot,
                referenceDate: entry.date
            )
            .widgetURL(nextDueDeepLink)
            .containerBackground(.clear, for: .widget)
        #endif

        default:
            PayablesSmallWidgetView(
                snapshot: entry.snapshot,
                config: entry.config,
                referenceDate: entry.date
            )
            .widgetURL(nextDueDeepLink)
            .containerBackground(for: .widget) {
                PayablesWidgetBackgroundView(
                    config: entry.config,
                    backgroundImage: renderedBackgroundImage,
                    applyLiveBlur: false
                )
            }
        }
    }
}

struct PayablesWidget: Widget {
    let kind: String = PayablesWidgetConstants.widgetKind

    private var supportedWidgetFamilies: [WidgetFamily] {
        #if os(iOS)
        return [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline]
        #else
        return [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PayablesTimelineProvider()) { entry in
            PayablesWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Payables")
        .description("Track upcoming bills, totals, and your next due payment at a glance.")
        .supportedFamilies(supportedWidgetFamilies)
        .contentMarginsDisabled()
    }
}

#Preview("Medium 4×2", as: .systemMedium) {
    PayablesWidget()
} timeline: {
    PayablesTimelineEntry(date: .now, snapshot: .sample(), config: .default, isPlaceholder: false)
}

#Preview("Small 2×2", as: .systemSmall) {
    PayablesWidget()
} timeline: {
    PayablesTimelineEntry(date: .now, snapshot: .sample(), config: .default, isPlaceholder: false)
}

#if os(iOS)
#Preview("Lock Screen 2×1", as: .accessoryRectangular) {
    PayablesWidget()
} timeline: {
    PayablesTimelineEntry(date: .now, snapshot: .sample(), config: .default, isPlaceholder: false)
}
#endif
