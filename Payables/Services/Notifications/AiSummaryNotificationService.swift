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
    private static let lastFingerprintKey = "payables_ai_summary_last_fingerprint_v1"
    private static let messageCacheKey = "payables_ai_summary_message_cache_v1"
    private static let maxCachedMessages = 8

    private let center = UNUserNotificationCenter.current()
    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var isBackgroundTaskRegistered = false
    private var isSyncing = false
    private var needsResyncAfterCurrent = false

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
        #elseif os(macOS)
        scheduleMacBackgroundActivityIfNeeded()
        #endif
    }

    #if os(macOS)
    private var macActivityScheduler: NSBackgroundActivityScheduler?

    private func scheduleMacBackgroundActivityIfNeeded() {
        let shouldRun = NotificationManager.savedNotificationsEnabled()
            && (Self.savedWeeklyEnabled() || Self.savedMonthlyEnabled())
        guard shouldRun else {
            macActivityScheduler?.invalidate()
            macActivityScheduler = nil
            return
        }
        guard macActivityScheduler == nil else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: Self.backgroundTaskIdentifier)
        scheduler.repeats = true
        scheduler.interval = 12 * 3600
        scheduler.tolerance = 2 * 3600
        scheduler.qualityOfService = .utility
        scheduler.schedule { [weak self] completion in
            Task { @MainActor [weak self] in
                if let self, let container = self.observedContainer {
                    await self.syncScheduledSummaries(modelContext: container.mainContext)
                    if NotificationManager.savedNotificationsEnabled() {
                        let payables = (try? container.mainContext.fetch(FetchDescriptor<Payable>())) ?? []
                        NotificationManager.shared.rescheduleAll(payables: payables)
                    }
                }
                completion(.finished)
            }
        }
        self.macActivityScheduler = scheduler
    }
    #endif

    func scheduleBackgroundRefreshIfNeeded(earliestSummaryFireDate: Date? = nil) {
        #if os(iOS)
        let shouldRun = NotificationManager.savedNotificationsEnabled()
            && (Self.savedWeeklyEnabled() || Self.savedMonthlyEnabled())
        guard shouldRun else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundTaskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.earliestBeginDate = Self.nextBackgroundRefreshDate(
            earliestSummaryFireDate: earliestSummaryFireDate
        )
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Expected on iOS Simulator where BGTaskScheduler is unavailable.
        }
        #elseif os(macOS)
        scheduleMacBackgroundActivityIfNeeded()
        #endif
    }

    /// Computes a battery-conscious `BGAppRefreshTask` earliest begin date:
    /// schedules ~12 hours before the next upcoming summary delivery (instead of waking every 6h),
    /// clamped to `[4h, 72h]` (or 24h when no delivery slot is known yet).
    static func nextBackgroundRefreshDate(
        earliestSummaryFireDate: Date?,
        now: Date = Date()
    ) -> Date {
        let minInterval: TimeInterval = 4 * 3600
        let defaultInterval: TimeInterval = 24 * 3600
        let maxInterval: TimeInterval = 72 * 3600

        guard let fireDate = earliestSummaryFireDate else {
            return now.addingTimeInterval(defaultInterval)
        }
        let leadTime = fireDate.timeIntervalSince(now) - (12 * 3600)
        if leadTime <= minInterval {
            // Summary fires within ~16 hours: refresh once ~4 hours from now (or right before fire)
            let clamped = max(minInterval, min(defaultInterval, fireDate.timeIntervalSince(now) * 0.5))
            return now.addingTimeInterval(clamped)
        }
        return now.addingTimeInterval(min(max(leadTime, defaultInterval), maxInterval))
    }

    // MARK: - Deterministic Fingerprints & AI Copy Cache

    static func statsFingerprint(
        _ stats: AiPeriodSummaryStats,
        mainCurrency: String
    ) -> String {
        let nextDay = stats.nextUpcomingDate.map { String(Int($0.timeIntervalSince1970)) } ?? "none"
        let titles = stats.remainingTitles.prefix(3).joined(separator: ",")
        return [
            mainCurrency.uppercased(),
            stats.periodLabel,
            "\(stats.activePayableCount)",
            "\(stats.paidCount)",
            "\(stats.paidTotal)",
            "\(stats.remainingCount)",
            "\(stats.remainingTotal)",
            titles,
            stats.nextUpcomingTitle ?? "none",
            nextDay
        ].joined(separator: "|")
    }

    static func buildScheduleFingerprint(
        mainCurrency: String,
        hour: Int,
        minute: Int,
        alertStyle: NotificationAlertStyle,
        usedLowPowerMode: Bool,
        slotStats: [(slot: AiSummaryDeliverySlot, stats: AiPeriodSummaryStats)]
    ) -> String {
        let header = "\(mainCurrency.uppercased())|\(hour):\(minute)|\(alertStyle.rawValue)|lp:\(usedLowPowerMode ? 1 : 0)"
        let body = slotStats.map { entry in
            let s = entry.slot
            let statsKey = statsFingerprint(entry.stats, mainCurrency: mainCurrency)
            return "\(s.kind.rawValue)@\(Int(s.fireDate.timeIntervalSince1970))[\(Int(s.periodStart.timeIntervalSince1970))-\(Int(s.periodEnd.timeIntervalSince1970))]=\(statsKey)"
        }.joined(separator: ";")
        return "\(header)#\(body)"
    }

    private func loadCachedMessages(defaults: UserDefaults = .standard) -> [String: String] {
        guard let data = defaults.data(forKey: Self.messageCacheKey),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private func saveCachedMessages(_ messages: [String: String], defaults: UserDefaults = .standard) {
        var trimmed = messages
        if trimmed.count > Self.maxCachedMessages {
            let keysToKeep = Array(trimmed.keys.sorted().suffix(Self.maxCachedMessages))
            trimmed = trimmed.filter { keysToKeep.contains($0.key) }
        }
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: Self.messageCacheKey)
        }
    }

    private func shouldUseOnDeviceLLM() -> Bool {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled {
            return false
        }
        if info.thermalState == .serious || info.thermalState == .critical {
            return false
        }
        return true
    }

    // MARK: - Scheduling Entry Point

    func syncScheduledSummaries(modelContext: ModelContext? = nil) async {
        if isSyncing {
            needsResyncAfterCurrent = true
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            if needsResyncAfterCurrent {
                needsResyncAfterCurrent = false
                scheduleRefreshIfEnabled(delayMilliseconds: 400)
            }
        }

        guard NotificationManager.savedNotificationsEnabled() else {
            await removePendingSummaryRequests()
            UserDefaults.standard.removeObject(forKey: Self.lastFingerprintKey)
            scheduleBackgroundRefreshIfNeeded()
            return
        }

        let weeklyEnabled = Self.savedWeeklyEnabled()
        let monthlyEnabled = Self.savedMonthlyEnabled()
        guard weeklyEnabled || monthlyEnabled else {
            await removePendingSummaryRequests()
            UserDefaults.standard.removeObject(forKey: Self.lastFingerprintKey)
            scheduleBackgroundRefreshIfNeeded()
            return
        }

        guard let context = modelContext ?? observedContainer?.mainContext else { return }
        let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        let activePayables = payables.filter { $0.isActive }
        guard !activePayables.isEmpty else {
            await removePendingSummaryRequests()
            UserDefaults.standard.removeObject(forKey: Self.lastFingerprintKey)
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

        let earliestFireDate = slots.map(\.fireDate).min()
        let cachedRateTable = CurrencyExchangeService.shared.rateTable ?? CurrencyExchangeService.loadCachedRateTable()
        let slotStats: [(slot: AiSummaryDeliverySlot, stats: AiPeriodSummaryStats)] = slots.map { slot in
            let stats = Self.computePeriodStats(
                payables: payables,
                periodStart: slot.periodStart,
                periodEnd: slot.periodEnd,
                mainCurrency: mainCurrency,
                periodLabel: slot.kind.periodLabel,
                calendar: calendar,
                rateTable: cachedRateTable
            )
            return (slot, stats)
        }

        let allowLLM = shouldUseOnDeviceLLM()
        let fingerprint = Self.buildScheduleFingerprint(
            mainCurrency: mainCurrency,
            hour: hour,
            minute: minute,
            alertStyle: alertStyle,
            usedLowPowerMode: !allowLLM,
            slotStats: slotStats
        )

        var expectedIDs = Set<String>()
        var wCount = 0
        var mCount = 0
        for slot in slots {
            switch slot.kind {
            case .weekly:
                expectedIDs.insert("\(slot.kind.identifierPrefix)\(wCount)")
                wCount += 1
            case .monthly:
                expectedIDs.insert("\(slot.kind.identifierPrefix)\(mCount)")
                mCount += 1
            }
        }

        // Fast no-op exit: if summary content, timing, and alert preferences haven't changed
        // AND the expected summary notifications are already scheduled, skip removing/rebuilding
        // notifications and avoid waking the on-device Apple Intelligence model completely.
        if UserDefaults.standard.string(forKey: Self.lastFingerprintKey) == fingerprint {
            let pending = await center.pendingNotificationRequests()
            let existingSummaryIDs = Set(
                pending.map(\.identifier).filter { $0.hasPrefix(NotificationManager.aiSummaryIdentifierPrefix) }
            )
            if existingSummaryIDs == expectedIDs {
                scheduleBackgroundRefreshIfNeeded(earliestSummaryFireDate: earliestFireDate)
                return
            }
        }

        await removePendingSummaryRequests()

        var messageCache = loadCachedMessages()
        var messageCacheDirty = false
        var weeklyIndex = 0
        var monthlyIndex = 0

        for entry in slotStats {
            let slot = entry.slot
            let stats = entry.stats

            // Use Apple Intelligence for the immediate upcoming period (with per-stats caching)
            // and fast deterministic copy for further-out slots.
            let isImmediateSlot = (slot.kind == .weekly && weeklyIndex == 0)
                || (slot.kind == .monthly && monthlyIndex == 0)
            let body: String
            if isImmediateSlot && allowLLM {
                let msgKey = "\(slot.kind.rawValue)|\(Int(slot.periodStart.timeIntervalSince1970))|\(Self.statsFingerprint(stats, mainCurrency: mainCurrency))"
                if let cachedCopy = messageCache[msgKey] {
                    body = cachedCopy
                } else {
                    let generated = await generateSummaryMessage(
                        stats: stats,
                        mainCurrency: mainCurrency,
                        kind: slot.kind
                    )
                    body = generated
                    messageCache[msgKey] = generated
                    messageCacheDirty = true
                }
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

        if messageCacheDirty {
            saveCachedMessages(messageCache)
        }
        UserDefaults.standard.set(fingerprint, forKey: Self.lastFingerprintKey)
        scheduleBackgroundRefreshIfNeeded(earliestSummaryFireDate: earliestFireDate)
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
                amount: payable.activeAmount,
                from: payable.activeCurrencyCode,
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
        if shouldUseOnDeviceLLM(),
           #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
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
