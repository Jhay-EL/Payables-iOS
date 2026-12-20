//
//  AiSummaryNotificationService.swift
//  Payables
//
//  Generates and schedules weekly (Sunday) and monthly (last day of month)
//  AI summary notifications on-device via Apple Intelligence with a
//  deterministic fallback, matching Android Payables' AiSummaryNotificationWorker.
//

import Foundation
import Observation
import OSLog
import SwiftData
import CoreData
import UserNotifications
#if canImport(FoundationModels)
import FoundationModels
#endif
#if os(iOS)
import BackgroundTasks
#endif

// MARK: - Domain Types

enum AiSummaryPeriodKind: String, CaseIterable, Sendable {
    case weekly
    case monthly

    var notificationTitle: String {
        switch self {
        case .weekly: return "Weekly Payables Summary"
        case .monthly: return "Monthly Payables Summary"
        }
    }

    var periodLabel: String {
        switch self {
        case .weekly: return "this week"
        case .monthly: return "this month"
        }
    }

    var identifierPrefix: String {
        "\(NotificationManager.aiSummaryIdentifierPrefix)\(rawValue)-"
    }
}

struct AiSummaryDeliverySlot: Equatable, Sendable {
    let kind: AiSummaryPeriodKind
    let periodStart: Date
    let periodEnd: Date
    let fireDate: Date
}

struct AiPeriodSummaryStats: Equatable, Sendable {
    let periodLabel: String
    let activePayableCount: Int
    let paidCount: Int
    let paidTotal: Decimal
    let remainingCount: Int
    let remainingTotal: Decimal
    let remainingTitles: [String]
    let nextUpcomingTitle: String?
    let nextUpcomingDate: Date?
}

// MARK: - AI Summary Notification Service

@Observable
@MainActor
final class AiSummaryNotificationService {
    static let shared = AiSummaryNotificationService()

    static let backgroundTaskIdentifier = "jhay.el.Payables.aiSummaryRefresh"
    private static let maxCycleSteps = 2000
    private static let scheduledPeriodsAhead = 2

    private let center = UNUserNotificationCenter.current()
    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var isBackgroundTaskRegistered = false

    private init() {}

    // MARK: - Saved Preferences

    static func savedWeeklyEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: NotificationManager.PrefKey.aiWeeklySummaryEnabled)
    }

    static func savedMonthlyEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: NotificationManager.PrefKey.aiMonthlySummaryEnabled)
    }

    // MARK: - Lifecycle & Observation

    func startObserving(container: ModelContainer) {
        if observedContainer !== container {
            observedContainer = container
            if let existing = didSaveObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            if let existing = remoteChangeObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            didSaveObserver = NotificationCenter.default.addObserver(
                forName: ModelContext.didSave,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRefreshIfEnabled()
                }
            }
            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRefreshIfEnabled(delayMilliseconds: 700)
                }
            }
        }
        scheduleRefreshIfEnabled(delayMilliseconds: 250)
    }

    func scheduleRefreshIfEnabled(delayMilliseconds: Int = 500) {
        guard NotificationManager.savedNotificationsEnabled(),
              Self.savedWeeklyEnabled() || Self.savedMonthlyEnabled() else {
            return
        }
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self, let container = self.observedContainer else { return }
            await self.syncScheduledSummaries(modelContext: container.mainContext)
        }
    }

    // MARK: - Background App Refresh (iOS)

    func registerBackgroundTask(modelContainer: ModelContainer) {
        self.observedContainer = modelContainer
        #if os(iOS)
        guard !isBackgroundTaskRegistered else { return }
        isBackgroundTaskRegistered = true
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.backgroundTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let appRefreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    appRefreshTask.setTaskCompleted(success: false)
                    return
                }
                self.scheduleBackgroundRefreshIfNeeded()
                let refreshWork = Task { @MainActor in
                    if let container = self.observedContainer {
                        await self.syncScheduledSummaries(modelContext: container.mainContext)
                        if NotificationManager.savedNotificationsEnabled() {
                            let payables = (try? container.mainContext.fetch(FetchDescriptor<Payable>())) ?? []
                            NotificationManager.shared.rescheduleAll(payables: payables)
                        }
                    }
                }
                appRefreshTask.expirationHandler = {
                    refreshWork.cancel()
                }
                await refreshWork.value
                appRefreshTask.setTaskCompleted(success: !refreshWork.isCancelled)
            }
        }
        #endif
    }

    func scheduleBackgroundRefreshIfNeeded() {
        #if os(iOS)
        let shouldRun = NotificationManager.savedNotificationsEnabled()
            && (Self.savedWeeklyEnabled() || Self.savedMonthlyEnabled())
        guard shouldRun else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundTaskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Expected on iOS Simulator where BGTaskScheduler is unavailable.
        }
        #endif
    }

    // MARK: - Scheduling Entry Point

    func syncScheduledSummaries(modelContext: ModelContext? = nil) async {
        await removePendingSummaryRequests()

        guard NotificationManager.savedNotificationsEnabled() else {
            scheduleBackgroundRefreshIfNeeded()
            return
        }

        let weeklyEnabled = Self.savedWeeklyEnabled()
        let monthlyEnabled = Self.savedMonthlyEnabled()
        guard weeklyEnabled || monthlyEnabled else {
            scheduleBackgroundRefreshIfNeeded()
            return
        }

        guard let context = modelContext ?? observedContainer?.mainContext else { return }
        let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        let activePayables = payables.filter { $0.isActive }
        guard !activePayables.isEmpty else {
            scheduleBackgroundRefreshIfNeeded()
            return
        }

        let mainCurrency = UserDefaults.standard.string(forKey: "defaultCurrency") ?? "USD"
        let hour = NotificationManager.savedDueDateHour()
        let minute = NotificationManager.savedDueDateMinute()
        let alertStyle = NotificationManager.savedAlertStyle()
        let now = Date()
        let calendar = Calendar.current

        var slots: [AiSummaryDeliverySlot] = []
        if weeklyEnabled {
            slots.append(contentsOf: Self.nextWeeklyDeliveryDates(
                count: Self.scheduledPeriodsAhead,
                hour: hour,
                minute: minute,
                now: now,
                calendar: calendar
            ))
        }
        if monthlyEnabled {
            slots.append(contentsOf: Self.nextMonthlyDeliveryDates(
                count: Self.scheduledPeriodsAhead,
                hour: hour,
                minute: minute,
                now: now,
                calendar: calendar
            ))
        }

        var weeklyIndex = 0
        var monthlyIndex = 0

        let cachedRateTable = CurrencyExchangeService.loadCachedRateTable()
        for slot in slots {
            let stats = Self.computePeriodStats(
                payables: payables,
                periodStart: slot.periodStart,
                periodEnd: slot.periodEnd,
                mainCurrency: mainCurrency,
                periodLabel: slot.kind.periodLabel,
                calendar: calendar,
                rateTable: cachedRateTable
            )

            // Use Apple Intelligence for the immediate upcoming period and fast deterministic copy for further-out slots
            let isImmediateSlot = (slot.kind == .weekly && weeklyIndex == 0)
                || (slot.kind == .monthly && monthlyIndex == 0)
            let body: String
            if isImmediateSlot {
                body = await generateSummaryMessage(
                    stats: stats,
                    mainCurrency: mainCurrency,
                    kind: slot.kind
                )
            } else {
                body = Self.buildFallbackSummary(stats: stats, mainCurrency: mainCurrency)
            }

            let content = UNMutableNotificationContent()
            content.title = slot.kind.notificationTitle
            content.body = body
            // Respect Silent alert style if chosen; otherwise use standard active delivery for summaries.
            if alertStyle == .silent {
                content.interruptionLevel = .passive
                content.sound = nil
            } else {
                content.interruptionLevel = .active
                content.sound = .default
            }
            content.userInfo = [
                "summaryType": slot.kind.rawValue,
                "alertStyle": alertStyle == .silent ? NotificationAlertStyle.silent.rawValue : NotificationAlertStyle.standard.rawValue
            ]

            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: slot.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)

            let slotIndex: Int
            switch slot.kind {
            case .weekly:
                slotIndex = weeklyIndex
                weeklyIndex += 1
            case .monthly:
                slotIndex = monthlyIndex
                monthlyIndex += 1
            }

            let request = UNNotificationRequest(
                identifier: "\(slot.kind.identifierPrefix)\(slotIndex)",
                content: content,
                trigger: trigger
            )

            do {
                try await center.add(request)
            } catch {
                AppLogger.notifications.error("Failed to schedule AI summary notification (\(request.identifier, privacy: .public)): \(error.localizedDescription, privacy: .private)")
            }
        }

        scheduleBackgroundRefreshIfNeeded()
    }

    func removePendingSummaryRequests() async {
        let pending = await center.pendingNotificationRequests()
        let summaryIDs = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(NotificationManager.aiSummaryIdentifierPrefix) }
        if !summaryIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: summaryIDs)
        }
    }

    // MARK: - Pure Delivery Date Calculators (Testable)

    /// Computes the next `count` Sunday delivery slots (covering Monday–Sunday of each week).
    static func nextWeeklyDeliveryDates(
        count: Int,
        hour: Int,
        minute: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [AiSummaryDeliverySlot] {
        guard count > 0 else { return [] }
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)

        let startOfToday = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: startOfToday) // 1 = Sunday
        let daysUntilSunday = (1 - weekday + 7) % 7

        guard var targetSunday = calendar.date(byAdding: .day, value: daysUntilSunday, to: startOfToday) else {
            return []
        }

        func fireDate(on day: Date) -> Date? {
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = clampedHour
            comps.minute = clampedMinute
            comps.second = 0
            return calendar.date(from: comps)
        }

        if let candidate = fireDate(on: targetSunday), candidate <= now {
            guard let nextSunday = calendar.date(byAdding: .day, value: 7, to: targetSunday) else {
                return []
            }
            targetSunday = nextSunday
        }

        var results: [AiSummaryDeliverySlot] = []
        for offset in 0..<count {
            guard let sunday = calendar.date(byAdding: .day, value: offset * 7, to: targetSunday),
                  let monday = calendar.date(byAdding: .day, value: -6, to: sunday),
                  let fire = fireDate(on: sunday) else {
                continue
            }
            results.append(
                AiSummaryDeliverySlot(
                    kind: .weekly,
                    periodStart: calendar.startOfDay(for: monday),
                    periodEnd: calendar.startOfDay(for: sunday),
                    fireDate: fire
                )
            )
        }
        return results
    }

    /// Computes the next `count` end-of-month delivery slots (covering the 1st through last day of each month).
    static func nextMonthlyDeliveryDates(
        count: Int,
        hour: Int,
        minute: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [AiSummaryDeliverySlot] {
        guard count > 0 else { return [] }
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)

        var monthAnchorComponents = calendar.dateComponents([.year, .month], from: now)
        monthAnchorComponents.day = 1
        guard var currentMonthStart = calendar.date(from: monthAnchorComponents) else {
            return []
        }

        func makeSlot(for monthStart: Date) -> AiSummaryDeliverySlot? {
            guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else { return nil }
            let lastDayNumber = dayRange.upperBound - 1
            var endComps = calendar.dateComponents([.year, .month], from: monthStart)
            endComps.day = lastDayNumber
            guard let monthEnd = calendar.date(from: endComps) else { return nil }

            var fireComps = endComps
            fireComps.hour = clampedHour
            fireComps.minute = clampedMinute
            fireComps.second = 0
            guard let fire = calendar.date(from: fireComps) else { return nil }

            return AiSummaryDeliverySlot(
                kind: .monthly,
                periodStart: calendar.startOfDay(for: monthStart),
                periodEnd: calendar.startOfDay(for: monthEnd),
                fireDate: fire
            )
        }

        if let firstSlot = makeSlot(for: currentMonthStart), firstSlot.fireDate <= now {
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: currentMonthStart) else {
                return []
            }
            currentMonthStart = nextMonth
        }

        var results: [AiSummaryDeliverySlot] = []
        for offset in 0..<count {
            guard let monthStart = calendar.date(byAdding: .month, value: offset, to: currentMonthStart),
                  let slot = makeSlot(for: monthStart) else {
                continue
            }
            results.append(slot)
        }
        return results
    }

    // MARK: - Pure Period Stats Calculation (Testable)

    static func computePeriodStats(
        payables: [Payable],
        periodStart: Date,
        periodEnd: Date,
        mainCurrency: String,
        periodLabel: String,
        calendar: Calendar = .current,
        rateTable: CachedExchangeRateTable? = nil
    ) -> AiPeriodSummaryStats {
        let startDay = calendar.startOfDay(for: periodStart)
        let endDay = calendar.startOfDay(for: periodEnd)

        var activePayableCount = 0
        var paidCount = 0
        var paidTotal = Decimal(0)
        var remainingCount = 0
        var remainingTotal = Decimal(0)
        var remainingTitles: [String] = []
        var nextUpcomingTitle: String? = nil
        var nextUpcomingDate: Date? = nil

        for payable in payables {
            if payable.isPaused { continue }

            let convertedAmount = CurrencyConverter.convertDecimalIfAvailable(
                amount: payable.amount,
                from: payable.currencyCode,
                to: mainCurrency,
                rateTable: rateTable
            ) ?? 0
            let endDateDay = payable.endDate.map { calendar.startOfDay(for: $0) }

            if payable.isFinished {
                let completedDay = calendar.startOfDay(for: payable.finishedAt ?? payable.nextDueDate)
                if completedDay >= startDay && completedDay <= endDay {
                    paidCount += 1
                    paidTotal += convertedAmount
                }
                continue
            }

            // Active payable
            activePayableCount += 1
            let nextDueDay = calendar.startOfDay(for: payable.nextDueDate)

            if !payable.isRecurring {
                if nextDueDay >= startDay && nextDueDay <= endDay {
                    remainingCount += 1
                    remainingTotal += convertedAmount
                    if !remainingTitles.contains(payable.title) {
                        remainingTitles.append(payable.title)
                    }
                } else if nextDueDay > endDay {
                    if nextUpcomingDate == nil || nextDueDay < nextUpcomingDate! {
                        nextUpcomingDate = nextDueDay
                        nextUpcomingTitle = payable.title
                    }
                }
                continue
            }

            // Active recurring payable: enumerate occurrences within [startDay, endDay]
            let anchorStart = min(calendar.startOfDay(for: payable.startDate), nextDueDay)
            let occurrences = collectOccurrencesInRange(
                anchorDate: anchorStart,
                endDate: endDateDay,
                billingCycle: payable.billingCycle,
                rangeStart: startDay,
                rangeEnd: endDay,
                calendar: calendar
            )

            for occDay in occurrences {
                if occDay < nextDueDay {
                    paidCount += 1
                    paidTotal += convertedAmount
                } else {
                    remainingCount += 1
                    remainingTotal += convertedAmount
                    if !remainingTitles.contains(payable.title) {
                        remainingTitles.append(payable.title)
                    }
                }
            }

            // Determine earliest upcoming occurrence strictly after endDay
            if let afterPeriodDate = firstOccurrenceAfter(
                startingAt: nextDueDay,
                endDate: endDateDay,
                billingCycle: payable.billingCycle,
                afterDate: endDay,
                calendar: calendar
            ) {
                if nextUpcomingDate == nil || afterPeriodDate < nextUpcomingDate! {
                    nextUpcomingDate = afterPeriodDate
                    nextUpcomingTitle = payable.title
                }
            }
        }

        return AiPeriodSummaryStats(
            periodLabel: periodLabel,
            activePayableCount: activePayableCount,
            paidCount: paidCount,
            paidTotal: paidTotal,
            remainingCount: remainingCount,
            remainingTotal: remainingTotal,
            remainingTitles: remainingTitles,
            nextUpcomingTitle: nextUpcomingTitle,
            nextUpcomingDate: nextUpcomingDate
        )
    }

    private static func collectOccurrencesInRange(
        anchorDate: Date,
        endDate: Date?,
        billingCycle: BillingCycle,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar
    ) -> [Date] {
        var results: [Date] = []
        var cursor = calendar.startOfDay(for: anchorDate)
        var steps = 0

        while cursor <= rangeEnd && steps < maxCycleSteps {
            if let endDate, cursor > endDate { break }
            if cursor >= rangeStart {
                results.append(cursor)
            }
            let next = calendar.startOfDay(for: billingCycle.advance(date: cursor, calendar: calendar))
            if next <= cursor { break }
            cursor = next
            steps += 1
        }
        return results
    }

    private static func firstOccurrenceAfter(
        startingAt start: Date,
        endDate: Date?,
        billingCycle: BillingCycle,
        afterDate: Date,
        calendar: Calendar
    ) -> Date? {
        var cursor = calendar.startOfDay(for: start)
        var steps = 0
        while cursor <= afterDate && steps < maxCycleSteps {
            let next = calendar.startOfDay(for: billingCycle.advance(date: cursor, calendar: calendar))
            if next <= cursor { return nil }
            cursor = next
            steps += 1
        }
        if cursor <= afterDate { return nil }
        if let endDate, cursor > endDate { return nil }
        return cursor
    }

    // MARK: - On-Device AI Generation & Deterministic Fallback

    func generateSummaryMessage(
        stats: AiPeriodSummaryStats,
        mainCurrency: String,
        kind: AiSummaryPeriodKind
    ) async -> String {
        let paidFormatted = stats.paidTotal.formatted(.currency(code: mainCurrency))
        let remainingFormatted = stats.remainingTotal.formatted(.currency(code: mainCurrency))

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability {
            do {
                let periodWord = kind == .monthly ? "monthly" : "weekly"
                var lines: [String] = [
                    "Write a single warm, helpful mobile push notification message (1 to 2 short sentences, under 150 characters, plain text only, no quotes, no markdown) summarizing the user's \(periodWord) payables.",
                    "Facts:",
                    "- Period: \(stats.periodLabel)",
                    "- Total active subscriptions/payables: \(stats.activePayableCount)",
                    "- Paid \(stats.periodLabel): \(stats.paidCount) (\(paidFormatted))",
                    "- Still due \(stats.periodLabel): \(stats.remainingCount) (\(remainingFormatted))"
                ]
                if !stats.remainingTitles.isEmpty {
                    lines.append("- Remaining items: \(stats.remainingTitles.prefix(3).joined(separator: ", "))")
                }
                if let nextTitle = stats.nextUpcomingTitle, let nextDate = stats.nextUpcomingDate {
                    let shortDate = nextDate.formatted(.dateTime.month(.abbreviated).day())
                    lines.append("- Next upcoming after period: \(nextTitle) on \(shortDate)")
                }
                lines.append("If paidCount > 0 and remainingCount == 0, celebrate that they paid all of their payables \(stats.periodLabel).")

                let session = LanguageModelSession(
                    instructions: "You are a concise, privacy-first personal finance assistant inside the Payables app."
                )
                let response = try await session.respond(to: lines.joined(separator: "\n"))
                let cleaned = response.content
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))

                if !cleaned.isEmpty {
                    return String(cleaned.prefix(200))
                }
            } catch {
                // Fall back cleanly to deterministic summary
            }
        }
        #endif

        return Self.buildFallbackSummary(stats: stats, mainCurrency: mainCurrency)
    }

    static func buildFallbackSummary(stats: AiPeriodSummaryStats, mainCurrency: String) -> String {
        let paidFormatted = stats.paidTotal.formatted(.currency(code: mainCurrency))
        let remainingFormatted = stats.remainingTotal.formatted(.currency(code: mainCurrency))

        if stats.paidCount > 0 && stats.remainingCount == 0 {
            return "You have paid all \(stats.paidCount) of your payables \(stats.periodLabel) (\(paidFormatted) total). You're all caught up!"
        } else if stats.paidCount > 0 && stats.remainingCount > 0 {
            return "\(stats.paidCount) paid (\(paidFormatted)) and \(stats.remainingCount) left (\(remainingFormatted)) \(stats.periodLabel)."
        } else if stats.remainingCount > 0 {
            let preview = stats.remainingTitles.prefix(2).joined(separator: ", ")
            let plural = stats.remainingCount == 1 ? "" : "s"
            return "\(stats.remainingCount) payable\(plural) due \(stats.periodLabel) (\(remainingFormatted)) including \(preview)."
        } else if let nextTitle = stats.nextUpcomingTitle, let nextDate = stats.nextUpcomingDate {
            let shortDate = nextDate.formatted(.dateTime.month(.abbreviated).day())
            return "No payables due \(stats.periodLabel). Next up: \(nextTitle) on \(shortDate)."
        } else {
            let plural = stats.activePayableCount == 1 ? "" : "s"
            return "All clear \(stats.periodLabel) across your \(stats.activePayableCount) active payable\(plural)."
        }
    }
}
