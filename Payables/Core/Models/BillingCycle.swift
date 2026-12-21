//
//  BillingCycle.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation

/// Defines recurring billing intervals and handles date arithmetic & monthly spend normalization.
public enum BillingCycle: String, Codable, CaseIterable, Identifiable, Sendable {
    case weekly = "Weekly"
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case yearly = "Yearly"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }

    public var systemImageName: String {
        switch self {
        case .weekly: return "calendar.badge.clock"
        case .monthly: return "calendar"
        case .quarterly: return "calendar.day.timeline.left"
        case .yearly: return "clock.arrow.2.circlepath"
        }
    }

    /// Advances a given date by exactly one billing cycle period.
    public func advance(date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly:
            return calendar.date(byAdding: .weekOfYear, value: 1, to: date) ?? date
        case .monthly:
            return calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .quarterly:
            return calendar.date(byAdding: .month, value: 3, to: date) ?? date
        case .yearly:
            return calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }

    /// Steps back a given date by exactly one billing cycle period.
    public func stepBack(date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly:
            return calendar.date(byAdding: .weekOfYear, value: -1, to: date) ?? date
        case .monthly:
            return calendar.date(byAdding: .month, value: -1, to: date) ?? date
        case .quarterly:
            return calendar.date(byAdding: .month, value: -3, to: date) ?? date
        case .yearly:
            return calendar.date(byAdding: .year, value: -1, to: date) ?? date
        }
    }

    /// Computes the next upcoming due date based on the start/billing anchor date.
    /// If anchorDate is in the past, advances cycle by cycle until reaching today or later.
    public func calculateNextDueDate(from anchorDate: Date, relativeTo referenceDate: Date = Date(), calendar: Calendar = .current) -> Date {
        let startOfReferenceDay = calendar.startOfDay(for: referenceDate)
        var nextDue = anchorDate

        while calendar.startOfDay(for: nextDue) < startOfReferenceDay {
            nextDue = advance(date: nextDue, calendar: calendar)
        }

        return nextDue
    }

    /// Converts an amount in this billing cycle to its equivalent monthly commitment.
    public func monthlyEquivalent(for amount: Decimal) -> Decimal {
        switch self {
        case .weekly:
            // 52 weeks per year / 12 months
            return (amount * 52) / 12
        case .monthly:
            return amount
        case .quarterly:
            return amount / 3
        case .yearly:
            return amount / 12
        }
    }
}
