//
//  NotificationAndCalendarTests.swift
//  PayablesTests
//
//  Unit tests for Custom Reminder Time, Alert Styles, Quick Actions,
//  Weekly & Monthly AI Summary notifications, and Apple Calendar Sync.
//

import Foundation
import Testing
import UserNotifications
@testable import Payables

@MainActor
struct NotificationAndCalendarTests {

    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        let cal = utcCalendar()
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return cal.date(from: comps)!
    }

    // MARK: - Advance Reminder Time & Alert Style Tests

    @Test func computeReminderDateUsesCustomTimeAndDaysBefore() {
        let cal = utcCalendar()
        let now = utcDate(2026, 5, 10, hour: 8, minute: 0)
        let dueDate = utcDate(2026, 5, 15, hour: 0, minute: 0)

        let fire2DaysBefore = NotificationManager.computeReminderDate(
            forDueDate: dueDate,
            daysBefore: 2,
            hour: 18,
            minute: 45,
            now: now,
            calendar: cal
        )
        #expect(fire2DaysBefore == utcDate(2026, 5, 13, hour: 18, minute: 45))

        let fireOnDueDate = NotificationManager.computeReminderDate(
            forDueDate: dueDate,
            daysBefore: 0,
            hour: 7,
            minute: 15,
            now: now,
            calendar: cal
        )
        #expect(fireOnDueDate == utcDate(2026, 5, 15, hour: 7, minute: 15))

        // Past fire date returns nil
        let pastFire = NotificationManager.computeReminderDate(
            forDueDate: utcDate(2026, 5, 10, hour: 0, minute: 0),
            daysBefore: 0,
            hour: 7,
            minute: 30,
            now: now,
            calendar: cal
        )
        #expect(pastFire == nil)
    }

    @Test func alertStyleMapsToNativeAppleInterruptionLevels() {
        #expect(NotificationAlertStyle.standard.interruptionLevel == .active)
        #expect(NotificationAlertStyle.standard.usesSound == true)

        #expect(NotificationAlertStyle.timeSensitive.interruptionLevel == .timeSensitive)
        #expect(NotificationAlertStyle.timeSensitive.usesSound == true)

        #expect(NotificationAlertStyle.silent.interruptionLevel == .passive)
        #expect(NotificationAlertStyle.silent.usesSound == false)
    }

    @Test @MainActor func separateAdvanceAndDueDateNotificationContentsRespectPreferences() {
        let method = PaymentMethod(name: "Apple Card")
        let payable = Payable(
            title: "iCloud+",
            amount: 2.99,
            currencyCode: "USD",
            billingCycle: .monthly,
            paymentMethod: method
        )

        // Advance Reminder with amount shown
        let advanceShown = NotificationManager.shared.buildAdvanceReminderContent(
            for: payable,
            daysBefore: 3,
            alertStyle: .timeSensitive,
            showAmount: true
        )
        #expect(advanceShown.title == "Reminder: iCloud+ due in 3 days")
        #expect(advanceShown.interruptionLevel == .timeSensitive)
        #expect(advanceShown.sound != nil)
        #expect(advanceShown.categoryIdentifier.isEmpty)
        #expect(advanceShown.body.contains("Apple Card"))
        #expect(advanceShown.userInfo["notificationType"] as? String == "advance")

        // Advance Reminder with amount hidden (privacy mode)
        let advanceHidden = NotificationManager.shared.buildAdvanceReminderContent(
            for: payable,
            daysBefore: 1,
            alertStyle: .silent,
            showAmount: false
        )
        #expect(advanceHidden.title == "Reminder: iCloud+ due tomorrow")
        #expect(advanceHidden.interruptionLevel == .passive)
        #expect(advanceHidden.sound == nil)
        #expect(!advanceHidden.body.contains("2.99"))
        #expect(!advanceHidden.body.contains("Apple Card"))

        // Due Date Notification with Quick Actions & amount shown
        let dueWithActions = NotificationManager.shared.buildDueDateNotificationContent(
            for: payable,
            alertStyle: .timeSensitive,
            showAmount: true,
            quickActionsEnabled: true
        )
        #expect(dueWithActions.title == "Due Today: iCloud+")
        #expect(dueWithActions.interruptionLevel == .timeSensitive)
        #expect(dueWithActions.sound != nil)
        #expect(dueWithActions.categoryIdentifier == NotificationManager.payableReminderActionsCategoryID)
        #expect(dueWithActions.body.contains("due today"))
        #expect(dueWithActions.body.contains("Apple Card"))
        #expect(dueWithActions.userInfo["notificationType"] as? String == "due")

        // Due Date Notification silent, privacy mode, without Quick Actions
        let dueSilentHidden = NotificationManager.shared.buildDueDateNotificationContent(
            for: payable,
            alertStyle: .silent,
            showAmount: false,
            quickActionsEnabled: false
        )
        #expect(dueSilentHidden.interruptionLevel == .passive)
        #expect(dueSilentHidden.sound == nil)
        #expect(dueSilentHidden.categoryIdentifier.isEmpty)
        #expect(dueSilentHidden.body == "Your payable for iCloud+ is due today.")
    }

    // MARK: - AI Summary Delivery Schedule Tests

    @Test func weeklyDeliverySlotsLandOnSundaysAtCustomTime() {
        let cal = utcCalendar()
        // 2026-05-13 is a Wednesday
        let wednesday = utcDate(2026, 5, 13, hour: 12, minute: 0)
        let slots = AiSummaryNotificationService.nextWeeklyDeliveryDates(
            count: 2,
            hour: 19,
            minute: 30,
            now: wednesday,
            calendar: cal
        )
        #expect(slots.count == 2)
        // First Sunday: 2026-05-17 (Mon 2026-05-11 .. Sun 2026-05-17)
        #expect(slots[0].fireDate == utcDate(2026, 5, 17, hour: 19, minute: 30))
        #expect(slots[0].periodStart == utcDate(2026, 5, 11))
        #expect(slots[0].periodEnd == utcDate(2026, 5, 17))
        // Second Sunday: 2026-05-24
        #expect(slots[1].fireDate == utcDate(2026, 5, 24, hour: 19, minute: 30))

        // On Sunday AFTER fire time -> skips to next Sunday
        let sundayLate = utcDate(2026, 5, 17, hour: 20, minute: 0)
        let afterPass = AiSummaryNotificationService.nextWeeklyDeliveryDates(
            count: 1,
            hour: 19,
            minute: 30,
            now: sundayLate,
            calendar: cal
        )
        #expect(afterPass.first?.fireDate == utcDate(2026, 5, 24, hour: 19, minute: 30))
    }

    @Test func monthlyDeliverySlotsLandOnExactMonthEndsIncludingLeapYear() {
        let cal = utcCalendar()
        // 2028 is a leap year -> Feb has 29 days
        let febMid = utcDate(2028, 2, 10, hour: 10, minute: 0)
        let leapSlots = AiSummaryNotificationService.nextMonthlyDeliveryDates(
            count: 2,
            hour: 9,
            minute: 0,
            now: febMid,
            calendar: cal
        )
        #expect(leapSlots.count == 2)
        #expect(leapSlots[0].periodStart == utcDate(2028, 2, 1))
        #expect(leapSlots[0].periodEnd == utcDate(2028, 2, 29))
        #expect(leapSlots[0].fireDate == utcDate(2028, 2, 29, hour: 9, minute: 0))
        #expect(leapSlots[1].periodEnd == utcDate(2028, 3, 31))
        #expect(leapSlots[1].fireDate == utcDate(2028, 3, 31, hour: 9, minute: 0))

        // Non-leap year Feb 2026 -> 28 days; if past fire time on Feb 28, advances to March 31
        let feb28Late = utcDate(2026, 2, 28, hour: 10, minute: 0)
        let nextSlots = AiSummaryNotificationService.nextMonthlyDeliveryDates(
            count: 1,
            hour: 9,
            minute: 0,
            now: feb28Late,
            calendar: cal
        )
        #expect(nextSlots.first?.fireDate == utcDate(2026, 3, 31, hour: 9, minute: 0))
    }

    @Test func aiPeriodStatsCountsPaidRemainingAndNextUpcoming() {
        let cal = utcCalendar()
        let periodStart = utcDate(2026, 5, 1)
        let periodEnd = utcDate(2026, 5, 31)

        // Paid in May (nextDueDate already advanced to June 5)
        let netflix = Payable(
            title: "Netflix",
            amount: 15,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 1, 5),
            isRecurring: true
        )
        netflix.nextDueDate = utcDate(2026, 6, 5)

        // Remaining in May (due May 20)
        let spotify = Payable(
            title: "Spotify",
            amount: 10,
            currencyCode: "EUR", // 10 EUR = 10.80 USD with fallback rate
            billingCycle: .monthly,
            startDate: utcDate(2026, 1, 20),
            isRecurring: true
        )
        spotify.nextDueDate = utcDate(2026, 5, 20)

        // Finished one-time payable paid May 10
        let dentist = Payable(
            title: "Dentist",
            amount: 50,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 5, 10),
            isRecurring: false,
            isFinished: true
        )
        dentist.finishedAt = utcDate(2026, 5, 10)

        // Paused payable should be ignored
        let pausedGym = Payable(
            title: "Gym",
            amount: 40,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 5, 15),
            isRecurring: true,
            isPaused: true
        )
        pausedGym.nextDueDate = utcDate(2026, 5, 15)

        let stats = AiSummaryNotificationService.computePeriodStats(
            payables: [netflix, spotify, dentist, pausedGym],
            periodStart: periodStart,
            periodEnd: periodEnd,
            mainCurrency: "USD",
            periodLabel: "this month",
            calendar: cal
        )

        #expect(stats.activePayableCount == 2)
        #expect(stats.paidCount == 2)
        #expect(stats.paidTotal == Decimal(65))
        #expect(stats.remainingCount == 1)
        #expect(stats.remainingTotal == Decimal(string: "10.80"))
        #expect(stats.remainingTitles == ["Spotify"])
        #expect(stats.nextUpcomingTitle == "Netflix")
        #expect(stats.nextUpcomingDate == utcDate(2026, 6, 5))
    }

    @Test func aiFallbackSummaryCoversAllTemplates() {
        let allPaid = AiPeriodSummaryStats(
            periodLabel: "this week",
            activePayableCount: 3,
            paidCount: 2,
            paidTotal: 30,
            remainingCount: 0,
            remainingTotal: 0,
            remainingTitles: [],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )
        let allPaidMsg = AiSummaryNotificationService.buildFallbackSummary(stats: allPaid, mainCurrency: "USD")
        #expect(allPaidMsg.contains("paid all 2"))
        #expect(allPaidMsg.contains("all caught up"))

        let mixed = AiPeriodSummaryStats(
            periodLabel: "this month",
            activePayableCount: 3,
            paidCount: 1,
            paidTotal: 15,
            remainingCount: 2,
            remainingTotal: 40,
            remainingTitles: ["Spotify", "Cloud"],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )
        let mixedMsg = AiSummaryNotificationService.buildFallbackSummary(stats: mixed, mainCurrency: "USD")
        #expect(mixedMsg.contains("1 paid"))
        #expect(mixedMsg.contains("2 left"))

        let remainingOnly = AiPeriodSummaryStats(
            periodLabel: "this week",
            activePayableCount: 2,
            paidCount: 0,
            paidTotal: 0,
            remainingCount: 1,
            remainingTotal: 12,
            remainingTitles: ["Netflix"],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )
        let remMsg = AiSummaryNotificationService.buildFallbackSummary(stats: remainingOnly, mainCurrency: "USD")
        #expect(remMsg.contains("1 payable due this week"))
        #expect(remMsg.contains("Netflix"))

        let nextOnly = AiPeriodSummaryStats(
            periodLabel: "this week",
            activePayableCount: 2,
            paidCount: 0,
            paidTotal: 0,
            remainingCount: 0,
            remainingTotal: 0,
            remainingTitles: [],
            nextUpcomingTitle: "iCloud+",
            nextUpcomingDate: utcDate(2026, 6, 1)
        )
        let nextMsg = AiSummaryNotificationService.buildFallbackSummary(stats: nextOnly, mainCurrency: "USD")
        #expect(nextMsg.contains("No payables due this week"))
        #expect(nextMsg.contains("iCloud+"))

        let allClear = AiPeriodSummaryStats(
            periodLabel: "this month",
            activePayableCount: 2,
            paidCount: 0,
            paidTotal: 0,
            remainingCount: 0,
            remainingTotal: 0,
            remainingTitles: [],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )
        let clearMsg = AiSummaryNotificationService.buildFallbackSummary(stats: allClear, mainCurrency: "USD")
        #expect(clearMsg.contains("All clear this month"))
    }

    @Test func aiSummaryFingerprintAndConservativeBackgroundRefreshScheduling() {
        let cal = utcCalendar()
        let now = utcDate(2026, 5, 11, hour: 10, minute: 0) // Monday 10:00
        let sundayFire = utcDate(2026, 5, 17, hour: 19, minute: 0) // 6 days away

        // Far-out summary schedules BG refresh conservatively (<= 72h, >= 24h), never every 6h
        let farRefresh = AiSummaryNotificationService.nextBackgroundRefreshDate(
            earliestSummaryFireDate: sundayFire,
            now: now
        )
        let farDelta = farRefresh.timeIntervalSince(now)
        #expect(farDelta >= 24 * 3600)
        #expect(farDelta <= 72 * 3600)

        // Unknown delivery date defaults to 24h
        let defaultRefresh = AiSummaryNotificationService.nextBackgroundRefreshDate(
            earliestSummaryFireDate: nil,
            now: now
        )
        #expect(defaultRefresh.timeIntervalSince(now) == 24 * 3600)

        // Fingerprint is deterministic for identical inputs and changes when stats/prefs change
        let slot = AiSummaryDeliverySlot(
            kind: .weekly,
            periodStart: utcDate(2026, 5, 11),
            periodEnd: utcDate(2026, 5, 17),
            fireDate: sundayFire
        )
        let statsA = AiPeriodSummaryStats(
            periodLabel: "this week",
            activePayableCount: 3,
            paidCount: 1,
            paidTotal: 15,
            remainingCount: 2,
            remainingTotal: 30,
            remainingTitles: ["Spotify", "Netflix"],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )
        let statsB = AiPeriodSummaryStats(
            periodLabel: "this week",
            activePayableCount: 3,
            paidCount: 2,
            paidTotal: 30,
            remainingCount: 1,
            remainingTotal: 15,
            remainingTitles: ["Netflix"],
            nextUpcomingTitle: nil,
            nextUpcomingDate: nil
        )

        let fp1 = AiSummaryNotificationService.buildScheduleFingerprint(
            mainCurrency: "USD",
            hour: 19,
            minute: 0,
            alertStyle: .standard,
            usedLowPowerMode: false,
            slotStats: [(slot, statsA)]
        )
        let fp2 = AiSummaryNotificationService.buildScheduleFingerprint(
            mainCurrency: "USD",
            hour: 19,
            minute: 0,
            alertStyle: .standard,
            usedLowPowerMode: false,
            slotStats: [(slot, statsA)]
        )
        let fpChanged = AiSummaryNotificationService.buildScheduleFingerprint(
            mainCurrency: "USD",
            hour: 19,
            minute: 0,
            alertStyle: .standard,
            usedLowPowerMode: false,
            slotStats: [(slot, statsB)]
        )
        #expect(fp1 == fp2)
        #expect(fp1 != fpChanged)
    }

    // MARK: - Apple Calendar Sync Helper Tests

    @Test func calendarSyncCollectsUpcomingDatesWithinHorizonAndCap() {
        let cal = utcCalendar()
        let today = utcDate(2026, 5, 1)

        // Weekly subscription -> capped at 6 occurrences within 60-day horizon
        let weekly = Payable(
            title: "Meal Box",
            amount: 45,
            currencyCode: "USD",
            billingCycle: .weekly,
            startDate: utcDate(2026, 5, 3),
            isRecurring: true
        )
        weekly.nextDueDate = utcDate(2026, 5, 3)

        let weeklyDates = CalendarSyncManager.collectUpcomingDueDates(for: weekly, today: today, calendar: cal)
        #expect(weeklyDates.count == 6)
        #expect(weeklyDates.first == utcDate(2026, 5, 3))
        #expect(weeklyDates.last == utcDate(2026, 6, 7))

        // Monthly subscription with endDate stops at endDate
        let endingMonthly = Payable(
            title: "Installment",
            amount: 100,
            currencyCode: "USD",
            billingCycle: .monthly,
            startDate: utcDate(2026, 5, 10),
            endDate: utcDate(2026, 6, 10),
            isRecurring: true
        )
        endingMonthly.nextDueDate = utcDate(2026, 5, 10)
        let endingDates = CalendarSyncManager.collectUpcomingDueDates(for: endingMonthly, today: today, calendar: cal)
        #expect(endingDates == [utcDate(2026, 5, 10), utcDate(2026, 6, 10)])

        // Yearly subscription 4 months away still includes its first upcoming due date (within 365 days)
        let yearly = Payable(
            title: "Domain Renewal",
            amount: 15,
            currencyCode: "USD",
            billingCycle: .yearly,
            startDate: utcDate(2026, 9, 15),
            isRecurring: true
        )
        yearly.nextDueDate = utcDate(2026, 9, 15)
        let yearlyDates = CalendarSyncManager.collectUpcomingDueDates(for: yearly, today: today, calendar: cal)
        #expect(yearlyDates == [utcDate(2026, 9, 15)])

        // Paused or finished payables produce zero events
        let paused = Payable(title: "Paused", amount: 10, isPaused: true)
        #expect(CalendarSyncManager.collectUpcomingDueDates(for: paused, today: today, calendar: cal).isEmpty)
    }

    @Test func calendarEventPayloadIncludesTitleMarkerAndDeepLink() {
        let cat = Payables.Category(name: "Streaming")
        let method = PaymentMethod(name: "Visa", lastFourDigits: "4242")
        let payable = Payable(
            title: "Netflix",
            amount: 15.99,
            currencyCode: "USD",
            billingCycle: .monthly,
            notes: "4K Family",
            category: cat,
            paymentMethod: method
        )

        let payload = CalendarSyncManager.buildEventPayload(for: payable)
        #expect(payload.title.hasPrefix("Netflix · "))
        #expect(payload.notes.contains("Cycle: Monthly"))
        #expect(payload.notes.contains("Category: Streaming"))
        #expect(payload.notes.contains("Payment: Visa (••4242)"))
        #expect(payload.notes.contains("Notes: 4K Family"))
        #expect(payload.notes.contains("[Payables:\(payable.id.uuidString)]"))
        #expect(payload.url?.absoluteString == "payables://payable/\(payable.id.uuidString)")
    }
}
