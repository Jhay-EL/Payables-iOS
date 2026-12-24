//
//  CalendarSyncManager.swift
//  Payables
//
//  Opt-in Apple Calendar synchronization via EventKit.
//  Writes active upcoming payable due dates as free all-day events to a dedicated
//  "Payables" calendar (or a user-selected writable Apple Calendar) with deep links
//  back into Payables.
//

import EventKit
import Foundation
import Observation
import SwiftData
import CoreData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Domain Types

struct WritableCalendarOption: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let sourceTitle: String

    var displayLabel: String {
        sourceTitle.isEmpty ? title : "\(title) (\(sourceTitle))"
    }
}

struct CalendarEventPayload: Equatable, Sendable {
    let title: String
    let notes: String
    let url: URL?
}

enum CalendarSyncResult: Equatable, Sendable {
    case success(syncedCount: Int)
    case missingPermission
    case noWritableCalendar
    case error(String)
}

// MARK: - Calendar Sync Manager

@Observable
@MainActor
final class CalendarSyncManager {
    static let shared = CalendarSyncManager()

    // MARK: - Constants

    static let dedicatedCalendarSelectionID = ""
    static let dedicatedCalendarTitle = "Payables"
    static let eventMarkerPrefix = "[Payables:"
    static let defaultSyncHorizonDays = 60
    static let defaultMaxOccurrencesPerPayable = 6
    static let defaultMaxFirstDueDays = 365

    enum PrefKey {
        static let enabled = "calendarSyncEnabled"
        static let selectedCalendarID = "calendarSyncSelectedCalendarID"
        static let dedicatedCalendarID = "calendarSyncDedicatedCalendarID"
        static let createdDedicatedCalendar = "calendarSyncCreatedDedicatedCalendar"
        static let lastSyncedCount = "calendarSyncLastCount"
        static let lastSyncedTimestamp = "calendarSyncLastTimestamp"
    }

    // MARK: - Observable State

    var authorizationStatus: EKAuthorizationStatus = .notDetermined
    var isSyncing: Bool = false
    var syncedCount: Int = 0
    var lastSyncedAt: Date? = nil
    var statusMessage: String? = nil
    var writableCalendars: [WritableCalendarOption] = []

    var hasFullAccess: Bool {
        authorizationStatus == .fullAccess
    }

    var isPermissionDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: PrefKey.enabled)
    }

    private let eventStore = EKEventStore()
    private weak var observedContainer: ModelContainer?
    private var didSaveObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?
    private var needsFollowUpSync = false

    private init() {
        syncedCount = UserDefaults.standard.integer(forKey: PrefKey.lastSyncedCount)
        let ts = UserDefaults.standard.double(forKey: PrefKey.lastSyncedTimestamp)
        if ts > 0 {
            lastSyncedAt = Date(timeIntervalSince1970: ts)
        }
        refreshAuthorizationStatus()
    }

    // MARK: - Lifecycle & SwiftData Observation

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
                    self?.scheduleSyncIfEnabled()
                }
            }
            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleSyncIfEnabled(delayMilliseconds: 700)
                }
            }
        }
        refreshAuthorizationStatus()
        if isEnabled && hasFullAccess {
            scheduleSyncIfEnabled(delayMilliseconds: 350)
        }
    }

    func scheduleSyncIfEnabled(delayMilliseconds: Int = 500) {
        guard isEnabled, hasFullAccess else { return }
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self else { return }
            _ = await self.syncNow()
        }
    }

    // MARK: - Authorization & Calendar Discovery

    func refreshAuthorizationStatus() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
        if hasFullAccess {
            reloadWritableCalendars()
        } else {
            writableCalendars = []
        }
    }

    func requestFullAccess() async -> Bool {
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            if granted {
                eventStore.reset()
            }
            refreshAuthorizationStatus()
            return granted && hasFullAccess
        } catch {
            refreshAuthorizationStatus()
            statusMessage = "Calendar access error: \(error.localizedDescription)"
            return false
        }
    }

    func reloadWritableCalendars() {
        guard hasFullAccess else {
            writableCalendars = []
            return
        }
        let dedicatedID = UserDefaults.standard.string(forKey: PrefKey.dedicatedCalendarID)
        let calendars = eventStore.calendars(for: .event)
            .filter { $0.allowsContentModifications }
            .filter { cal in
                if let dedicatedID, cal.calendarIdentifier == dedicatedID {
                    return false
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.source.title != rhs.source.title {
                    return lhs.source.title.localizedCaseInsensitiveCompare(rhs.source.title) == .orderedAscending
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }

        writableCalendars = calendars.map { cal in
            WritableCalendarOption(
                id: cal.calendarIdentifier,
                title: cal.title,
                sourceTitle: cal.source.title
            )
        }
    }

    // MARK: - Sync & Clear Entry Points

    @discardableResult
    func enableAndSync(modelContext: ModelContext? = nil) async -> CalendarSyncResult {
        refreshAuthorizationStatus()
        if !hasFullAccess {
            let granted = await requestFullAccess()
            guard granted else {
                UserDefaults.standard.set(false, forKey: PrefKey.enabled)
                statusMessage = "Full Calendar access is required to sync payables."
                return .missingPermission
            }
        }
        UserDefaults.standard.set(true, forKey: PrefKey.enabled)
        return await syncNow(modelContext: modelContext)
    }

    @discardableResult
    func syncNow(modelContext: ModelContext? = nil) async -> CalendarSyncResult {
        refreshAuthorizationStatus()
        guard hasFullAccess else {
            UserDefaults.standard.set(false, forKey: PrefKey.enabled)
            statusMessage = "Calendar permission was revoked."
            return .missingPermission
        }

        if isSyncing {
            needsFollowUpSync = true
            return .success(syncedCount: syncedCount)
        }

        guard let context = modelContext ?? observedContainer?.mainContext else {
            return .error("Payables data store is unavailable.")
        }

        let payables = (try? context.fetch(FetchDescriptor<Payable>())) ?? []
        return await performSync(payables: payables)
    }

    func disableAndClearSyncedEvents() async {
        debounceTask?.cancel()
        UserDefaults.standard.set(false, forKey: PrefKey.enabled)
        refreshAuthorizationStatus()

        guard hasFullAccess else {
            updatePersistedSyncStats(count: 0, timestamp: nil)
            statusMessage = "Calendar sync disabled."
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        do {
            try removePayablesTaggedEvents(commit: true)
            try removeDedicatedCalendarIfOwnedAndEmpty()
            reloadWritableCalendars()
            updatePersistedSyncStats(count: 0, timestamp: nil)
            statusMessage = "Synced Payables events removed from Apple Calendar."
        } catch {
            statusMessage = "Could not clear all synced events: \(error.localizedDescription)"
        }
    }

    // MARK: - Core Sync Implementation

    private func performSync(payables: [Payable]) async -> CalendarSyncResult {
        isSyncing = true
        statusMessage = nil

        var finalResult: CalendarSyncResult
        do {
            guard let targetCalendar = resolveTargetCalendar() else {
                UserDefaults.standard.set(false, forKey: PrefKey.enabled)
                statusMessage = "No writable Apple Calendar found on this device."
                isSyncing = false
                return .noWritableCalendar
            }

            try removePayablesTaggedEvents(commit: false)

            let calendar = Calendar.current
            let today = Date()
            let activePayables = payables.filter { $0.isActive }
            var insertedCount = 0

            for payable in activePayables {
                let dueDates = Self.collectUpcomingDueDates(
                    for: payable,
                    today: today,
                    horizonDays: Self.defaultSyncHorizonDays,
                    maxOccurrences: Self.defaultMaxOccurrencesPerPayable,
                    maxFirstDueDays: Self.defaultMaxFirstDueDays,
                    calendar: calendar
                )
                guard !dueDates.isEmpty else { continue }

                let payload = Self.buildEventPayload(for: payable)
                for dueDate in dueDates {
                    let event = EKEvent(eventStore: eventStore)
                    event.calendar = targetCalendar
                    event.title = payload.title
                    event.notes = payload.notes
                    event.url = payload.url
                    event.isAllDay = true
                    let dayStart = calendar.startOfDay(for: dueDate)
                    event.startDate = dayStart
                    event.endDate = dayStart
                    event.availability = .free

                    try eventStore.save(event, span: .thisEvent, commit: false)
                    insertedCount += 1
                }
            }

            try eventStore.commit()
            reloadWritableCalendars()
            let now = Date()
            updatePersistedSyncStats(count: insertedCount, timestamp: now)
            statusMessage = insertedCount == 1
                ? "1 upcoming event synced to \(targetCalendar.title)."
                : "\(insertedCount) upcoming events synced to \(targetCalendar.title)."
            finalResult = .success(syncedCount: insertedCount)
        } catch {
            eventStore.reset()
            statusMessage = "Calendar sync failed: \(error.localizedDescription)"
            finalResult = .error(error.localizedDescription)
        }

        isSyncing = false

        if needsFollowUpSync {
            needsFollowUpSync = false
            scheduleSyncIfEnabled(delayMilliseconds: 250)
        }

        return finalResult
    }

    private func updatePersistedSyncStats(count: Int, timestamp: Date?) {
        syncedCount = count
        lastSyncedAt = timestamp
        UserDefaults.standard.set(count, forKey: PrefKey.lastSyncedCount)
        UserDefaults.standard.set(timestamp?.timeIntervalSince1970 ?? 0, forKey: PrefKey.lastSyncedTimestamp)
    }

    // MARK: - Target Calendar Resolution

    private func resolveTargetCalendar() -> EKCalendar? {
        let selectedID = UserDefaults.standard.string(forKey: PrefKey.selectedCalendarID) ?? Self.dedicatedCalendarSelectionID
        if !selectedID.isEmpty,
           let selected = eventStore.calendar(withIdentifier: selectedID),
           selected.allowsContentModifications {
            return selected
        }

        // Dedicated "Payables" calendar path
        if let savedDedicatedID = UserDefaults.standard.string(forKey: PrefKey.dedicatedCalendarID),
           let existing = eventStore.calendar(withIdentifier: savedDedicatedID),
           existing.allowsContentModifications {
            return existing
        }

        if let existingNamed = eventStore.calendars(for: .event).first(where: {
            $0.allowsContentModifications && $0.title.caseInsensitiveCompare(Self.dedicatedCalendarTitle) == .orderedSame
        }) {
            UserDefaults.standard.set(existingNamed.calendarIdentifier, forKey: PrefKey.dedicatedCalendarID)
            return existingNamed
        }

        if let created = createDedicatedPayablesCalendar() {
            UserDefaults.standard.set(created.calendarIdentifier, forKey: PrefKey.dedicatedCalendarID)
            UserDefaults.standard.set(true, forKey: PrefKey.createdDedicatedCalendar)
            return created
        }

        // Graceful fallback if account/device restricts creating new calendars
        if let defaultCal = eventStore.defaultCalendarForNewEvents, defaultCal.allowsContentModifications {
            return defaultCal
        }
        return eventStore.calendars(for: .event).first(where: { $0.allowsContentModifications })
    }

    private func createDedicatedPayablesCalendar() -> EKCalendar? {
        let candidateSources = orderedCandidateSourcesForNewCalendar()
        for source in candidateSources {
            let newCal = EKCalendar(for: .event, eventStore: eventStore)
            newCal.title = Self.dedicatedCalendarTitle
            newCal.source = source
            newCal.cgColor = Self.payablesCalendarCGColor()
            do {
                try eventStore.saveCalendar(newCal, commit: true)
                return newCal
            } catch {
                eventStore.reset()
                continue
            }
        }
        return nil
    }

    private func orderedCandidateSourcesForNewCalendar() -> [EKSource] {
        var candidates: [EKSource] = []
        let allSources = eventStore.sources

        // 1. Prefer iCloud / CalDAV source so Payables calendar syncs across Apple devices
        let calDAVSources = allSources.filter { $0.sourceType == .calDAV }
        candidates.append(contentsOf: calDAVSources.sorted { lhs, rhs in
            (lhs.title.localizedCaseInsensitiveContains("icloud") ? 0 : 1)
                < (rhs.title.localizedCaseInsensitiveContains("icloud") ? 0 : 1)
        })

        // 2. Default calendar's source
        if let defaultSource = eventStore.defaultCalendarForNewEvents?.source,
           !candidates.contains(where: { $0.sourceIdentifier == defaultSource.sourceIdentifier }) {
            candidates.append(defaultSource)
        }

        // 3. Local source fallback
        let localSources = allSources.filter { $0.sourceType == .local }
        for src in localSources where !candidates.contains(where: { $0.sourceIdentifier == src.sourceIdentifier }) {
            candidates.append(src)
        }

        return candidates
    }

    private static func payablesCalendarCGColor() -> CGColor {
        #if canImport(UIKit)
        return UIColor.systemBlue.cgColor
        #elseif canImport(AppKit)
        return NSColor.systemBlue.cgColor
        #else
        return CGColor(red: 0, green: 0.478, blue: 1, alpha: 1)
        #endif
    }

    // MARK: - Tagged Event & Dedicated Calendar Cleanup

    private func removePayablesTaggedEvents(commit: Bool) throws {
        let writable = eventStore.calendars(for: .event).filter { $0.allowsContentModifications }
        guard !writable.isEmpty else { return }

        let calendar = Calendar.current
        let now = Date()
        guard let windowStart = calendar.date(byAdding: .year, value: -1, to: now),
              let windowEnd = calendar.date(byAdding: .year, value: 2, to: now) else {
            return
        }

        let predicate = eventStore.predicateForEvents(
            withStart: windowStart,
            end: windowEnd,
            calendars: writable
        )
        let matchingEvents = eventStore.events(matching: predicate).filter { event in
            event.notes?.contains(Self.eventMarkerPrefix) == true
        }

        for event in matchingEvents {
            try eventStore.remove(event, span: .thisEvent, commit: false)
        }

        if commit && !matchingEvents.isEmpty {
            try eventStore.commit()
        }
    }

    private func removeDedicatedCalendarIfOwnedAndEmpty() throws {
        guard UserDefaults.standard.bool(forKey: PrefKey.createdDedicatedCalendar),
              let dedicatedID = UserDefaults.standard.string(forKey: PrefKey.dedicatedCalendarID),
              let dedicatedCal = eventStore.calendar(withIdentifier: dedicatedID) else {
            return
        }

        let calendar = Calendar.current
        let now = Date()
        if let windowStart = calendar.date(byAdding: .year, value: -1, to: now),
           let windowEnd = calendar.date(byAdding: .year, value: 2, to: now) {
            let predicate = eventStore.predicateForEvents(
                withStart: windowStart,
                end: windowEnd,
                calendars: [dedicatedCal]
            )
            let remainingEvents = eventStore.events(matching: predicate)
            if !remainingEvents.isEmpty {
                // Keep calendar if the user manually added personal events to it
                return
            }
        }

        try eventStore.removeCalendar(dedicatedCal, commit: true)
        UserDefaults.standard.removeObject(forKey: PrefKey.dedicatedCalendarID)
        UserDefaults.standard.set(false, forKey: PrefKey.createdDedicatedCalendar)
    }

    // MARK: - Pure Schedule & Payload Helpers (Testable)

    /// Collects upcoming due dates for an active payable within the sync horizon
    /// (matching Android's CalendarSyncManager: first due within 365 days, plus recurring
    /// occurrences within 60 days capped at 6 occurrences per payable).
    static func collectUpcomingDueDates(
        for payable: Payable,
        today: Date = Date(),
        horizonDays: Int = defaultSyncHorizonDays,
        maxOccurrences: Int = defaultMaxOccurrencesPerPayable,
        maxFirstDueDays: Int = defaultMaxFirstDueDays,
        calendar: Calendar = .current
    ) -> [Date] {
        guard payable.isActive else { return [] }

        let todayDay = calendar.startOfDay(for: today)
        let firstDueDay = calendar.startOfDay(for: payable.nextDueDate)
        let endDateDay = payable.endDate.map { calendar.startOfDay(for: $0) }

        if let endDateDay, firstDueDay > endDateDay {
            return []
        }

        if let maxFirstDate = calendar.date(byAdding: .day, value: maxFirstDueDays, to: todayDay),
           firstDueDay > maxFirstDate {
            return []
        }

        var dates: [Date] = [firstDueDay]
        guard payable.isRecurring, maxOccurrences > 1 else {
            return dates
        }

        guard let horizonEnd = calendar.date(byAdding: .day, value: horizonDays, to: todayDay) else {
            return dates
        }

        var current = firstDueDay
        while dates.count < maxOccurrences {
            let next = calendar.startOfDay(for: payable.billingCycle.advance(date: current, calendar: calendar))
            if next <= current { break }
            if next > horizonEnd { break }
            if let endDateDay, next > endDateDay { break }
            dates.append(next)
            current = next
        }

        return dates
    }

    static func buildEventPayload(for payable: Payable) -> CalendarEventPayload {
        let formattedPrice = payable.formattedAmount
        let title = "\(payable.title) · \(formattedPrice)"

        var noteLines: [String] = [
            "Amount: \(formattedPrice)",
            "Cycle: \(payable.isRecurring ? payable.billingCycle.displayName : "One-time")"
        ]
        if let categoryName = payable.category?.name, !categoryName.isEmpty {
            noteLines.append("Category: \(categoryName)")
        }
        if let methodName = payable.paymentMethod?.displayTitle, !methodName.isEmpty {
            noteLines.append("Payment: \(methodName)")
        }
        let trimmedNotes = payable.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            noteLines.append("Notes: \(trimmedNotes)")
        }
        noteLines.append("\(eventMarkerPrefix)\(payable.id.uuidString)]")

        return CalendarEventPayload(
            title: title,
            notes: noteLines.joined(separator: "\n"),
            url: WidgetDeepLink.payable(id: payable.id).url
        )
    }
}
