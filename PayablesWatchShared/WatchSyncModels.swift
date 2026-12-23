//
//  WatchSyncModels.swift
//  PayablesWatchShared
//
//  Lightweight, Sendable, Codable models shared between iPhone (Payables),
//  Apple Watch (PayablesWatch), Watch Complications (PayablesWatchWidgetExtension),
//  and PayablesTests.
//

import Foundation

// MARK: - Constants

public nonisolated enum WatchSyncConstants {
    public static let appGroupID = "group.jhay.el.Payables"
    public static let watchWidgetKind = "PayablesWatchComplication"
    public static let urlScheme = "payableswatch"

    public static let snapshotFileName = "watch_snapshot_v1.json"
    public static let pendingCommandsFileName = "watch_pending_commands_v1.json"
    public static let preferencesDefaultsKey = "payablesWatchPreferencesV1"

    // WatchConnectivity payload dictionary keys
    public static let snapshotPayloadKey = "payablesWatchSnapshotV1"
    public static let commandPayloadKey = "payablesWatchCommandV1"
    public static let requestSyncKey = "payablesWatchRequestSyncV1"
    public static let iconFileMetadataKey = "payablesWatchIconKeyV1"

    /// Maximum number of processed command IDs retained for idempotency & acknowledgement.
    public static let maxAcknowledgedCommandIDs = 200
    /// Target byte budget keeping applicationContext well under WatchConnectivity's 65 KB limit.
    public static let maxApplicationContextBytes = 56_000

    // Shared notification identifiers & category actions (exact parity with NotificationManager)
    public static let payableNotificationPrefix = "payable-"
    public static let advanceNotificationPrefix = "payable-advance-"
    public static let dueNotificationPrefix = "payable-due-"
    public static let snoozeNotificationPrefix = "payable-snooze-"
    public static let payableReminderCategoryID = "PAYABLE_REMINDER_ACTIONS"
    public static let markAsPaidNotificationActionID = "MARK_AS_PAID"
    public static let snooze1HourNotificationActionID = "SNOOZE_1H"

    public static func notificationIdentifiers(for payableID: UUID) -> [String] {
        let id = payableID.uuidString
        return [
            "\(payableNotificationPrefix)\(id)",
            "\(advanceNotificationPrefix)\(id)",
            "\(dueNotificationPrefix)\(id)",
            "\(snoozeNotificationPrefix)\(id)"
        ]
    }
}

// MARK: - Billing Cycle (Exact Parity with Payable BillingCycle)

public nonisolated enum WatchBillingCycle: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case weekly = "Weekly"
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case yearly = "Yearly"

    public var id: String { rawValue }

    public var displayName: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }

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

    public func monthlyEquivalent(for amount: Decimal) -> Decimal {
        switch self {
        case .weekly:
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

// MARK: - Price History Entry

public nonisolated struct WatchPriceHistoryEntry: Codable, Hashable, Sendable {
    public var effectiveDate: Date
    public var amount: Decimal
    public var currencyCode: String

    public init(effectiveDate: Date, amount: Decimal, currencyCode: String) {
        self.effectiveDate = effectiveDate
        self.amount = amount
        self.currencyCode = currencyCode
    }
}

// MARK: - Payable Record

public nonisolated struct WatchPayableRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var planDetails: String
    public var amount: Decimal
    public var currencyCode: String
    public var billingCycle: WatchBillingCycle
    public var startDate: Date
    public var nextDueDate: Date
    public var endDate: Date?
    public var paidThroughDate: Date?
    public var isRecurring: Bool
    public var isPaused: Bool
    public var isFinished: Bool
    public var iconName: String
    public var customIconKey: String?
    public var iconNeedsLightBacking: Bool
    public var hexColor: String
    public var categoryName: String?
    public var categoryIconName: String?
    public var categoryHexColor: String?
    public var paymentMethodName: String?
    public var notes: String
    public var priceHistory: [WatchPriceHistoryEntry]
    public var notificationDismissedAt: Date?
    public var updatedAt: Date

    public init(
        id: UUID,
        title: String,
        planDetails: String = "",
        amount: Decimal,
        currencyCode: String = "USD",
        billingCycle: WatchBillingCycle = .monthly,
        startDate: Date = Date(),
        nextDueDate: Date = Date(),
        endDate: Date? = nil,
        paidThroughDate: Date? = nil,
        isRecurring: Bool = true,
        isPaused: Bool = false,
        isFinished: Bool = false,
        iconName: String = "creditcard.fill",
        customIconKey: String? = nil,
        iconNeedsLightBacking: Bool = false,
        hexColor: String = "#007AFF",
        categoryName: String? = nil,
        categoryIconName: String? = nil,
        categoryHexColor: String? = nil,
        paymentMethodName: String? = nil,
        notes: String = "",
        priceHistory: [WatchPriceHistoryEntry] = [],
        notificationDismissedAt: Date? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.planDetails = planDetails
        self.amount = amount
        self.currencyCode = currencyCode
        self.billingCycle = billingCycle
        self.startDate = startDate
        self.nextDueDate = nextDueDate
        self.endDate = endDate
        self.paidThroughDate = paidThroughDate
        self.isRecurring = isRecurring
        self.isPaused = isPaused
        self.isFinished = isFinished
        self.iconName = iconName
        self.customIconKey = customIconKey
        self.iconNeedsLightBacking = iconNeedsLightBacking
        self.hexColor = hexColor
        self.categoryName = categoryName
        self.categoryIconName = categoryIconName
        self.categoryHexColor = categoryHexColor
        self.paymentMethodName = paymentMethodName
        self.notes = notes
        self.priceHistory = priceHistory
        self.notificationDismissedAt = notificationDismissedAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.planDetails = (try? container.decodeIfPresent(String.self, forKey: .planDetails)) ?? ""
        self.amount = try container.decode(Decimal.self, forKey: .amount)
        self.currencyCode = try container.decode(String.self, forKey: .currencyCode)
        self.billingCycle = try container.decode(WatchBillingCycle.self, forKey: .billingCycle)
        self.startDate = try container.decode(Date.self, forKey: .startDate)
        self.nextDueDate = try container.decode(Date.self, forKey: .nextDueDate)
        self.endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        self.paidThroughDate = try container.decodeIfPresent(Date.self, forKey: .paidThroughDate)
        self.isRecurring = (try? container.decodeIfPresent(Bool.self, forKey: .isRecurring)) ?? true
        self.isPaused = (try? container.decodeIfPresent(Bool.self, forKey: .isPaused)) ?? false
        self.isFinished = (try? container.decodeIfPresent(Bool.self, forKey: .isFinished)) ?? false
        self.iconName = (try? container.decodeIfPresent(String.self, forKey: .iconName)) ?? "creditcard.fill"
        self.customIconKey = try container.decodeIfPresent(String.self, forKey: .customIconKey)
        self.iconNeedsLightBacking = (try? container.decodeIfPresent(Bool.self, forKey: .iconNeedsLightBacking)) ?? false
        self.hexColor = (try? container.decodeIfPresent(String.self, forKey: .hexColor)) ?? "#007AFF"
        self.categoryName = try container.decodeIfPresent(String.self, forKey: .categoryName)
        self.categoryIconName = try container.decodeIfPresent(String.self, forKey: .categoryIconName)
        self.categoryHexColor = try container.decodeIfPresent(String.self, forKey: .categoryHexColor)
        self.paymentMethodName = try container.decodeIfPresent(String.self, forKey: .paymentMethodName)
        self.notes = (try? container.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        self.priceHistory = (try? container.decodeIfPresent([WatchPriceHistoryEntry].self, forKey: .priceHistory)) ?? []
        self.notificationDismissedAt = try container.decodeIfPresent(Date.self, forKey: .notificationDismissedAt)
        self.updatedAt = (try? container.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date()
    }

    public var isActive: Bool {
        !isPaused && !isFinished
    }

    /// Category color takes priority when present, otherwise individual payable color.
    public var displayHexColor: String {
        if let catHex = categoryHexColor?.trimmingCharacters(in: .whitespacesAndNewlines), !catHex.isEmpty {
            return catHex
        }
        let cleaned = hexColor.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "#007AFF" : cleaned
    }
}

// MARK: - Apple Watch Preferences (Configured on iPhone, Synced to Watch)

public nonisolated enum WatchUpNextWindow: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case thisWeek = "thisWeek"
    case thisMonth = "thisMonth"
    case allActive = "allActive"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .thisWeek: return "This Week"
        case .thisMonth: return "This Month"
        case .allActive: return "All Active"
        }
    }
}

public nonisolated enum WatchSummaryMetric: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case monthlyTotal = "monthlyTotal"
    case thisWeekDue = "thisWeekDue"
    case thisMonthDue = "thisMonthDue"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .monthlyTotal: return "Monthly Total"
        case .thisWeekDue: return "This Week"
        case .thisMonthDue: return "This Month"
        }
    }

    public var watchHeroTitle: String {
        switch self {
        case .monthlyTotal: return "Monthly"
        case .thisWeekDue: return "This Week"
        case .thisMonthDue: return "This Month"
        }
    }
}

public nonisolated enum WatchPrivacyMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case off = "off"
    case complicationsOnly = "complicationsOnly"
    case everywhere = "everywhere"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .complicationsOnly: return "Complications"
        case .everywhere: return "Everywhere"
        }
    }

    public var masksComplications: Bool {
        self != .off
    }

    public var masksWatchApp: Bool {
        self == .everywhere
    }
}

public nonisolated enum WatchComplicationMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case nextDue = "nextDue"
    case weeklyTotal = "weeklyTotal"
    case monthlyTotal = "monthlyTotal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nextDue: return "Next Due"
        case .weeklyTotal: return "Weekly Total"
        case .monthlyTotal: return "Monthly Total"
        }
    }
}

public nonisolated struct WatchPreferences: Codable, Equatable, Hashable, Sendable {
    public static let allowedUpNextLimits: [Int] = [3, 5, 6, 8, 10]

    public var summaryMetric: WatchSummaryMetric
    public var upNextWindow: WatchUpNextWindow
    public var upNextLimit: Int
    public var showCustomIcons: Bool
    public var showConvertedAmounts: Bool
    public var privacyMode: WatchPrivacyMode
    public var swipeToMarkPaidEnabled: Bool
    public var confirmMarkPaid: Bool
    public var showSecondaryActions: Bool
    public var hapticsEnabled: Bool
    public var complicationMode: WatchComplicationMode
    public var smartStackUrgentBoost: Bool
    public var syncNotificationDismissals: Bool

    public static let `default` = WatchPreferences()

    public init(
        summaryMetric: WatchSummaryMetric = .monthlyTotal,
        upNextWindow: WatchUpNextWindow = .thisMonth,
        upNextLimit: Int = 6,
        showCustomIcons: Bool = true,
        showConvertedAmounts: Bool = true,
        privacyMode: WatchPrivacyMode = .off,
        swipeToMarkPaidEnabled: Bool = true,
        confirmMarkPaid: Bool = true,
        showSecondaryActions: Bool = true,
        hapticsEnabled: Bool = true,
        complicationMode: WatchComplicationMode = .nextDue,
        smartStackUrgentBoost: Bool = true,
        syncNotificationDismissals: Bool = true
    ) {
        self.summaryMetric = summaryMetric
        self.upNextWindow = upNextWindow
        self.upNextLimit = Self.clampUpNextLimit(upNextLimit)
        self.showCustomIcons = showCustomIcons
        self.showConvertedAmounts = showConvertedAmounts
        self.privacyMode = privacyMode
        self.swipeToMarkPaidEnabled = swipeToMarkPaidEnabled
        self.confirmMarkPaid = confirmMarkPaid
        self.showSecondaryActions = showSecondaryActions
        self.hapticsEnabled = hapticsEnabled
        self.complicationMode = complicationMode
        self.smartStackUrgentBoost = smartStackUrgentBoost
        self.syncNotificationDismissals = syncNotificationDismissals
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.summaryMetric = (try? container.decodeIfPresent(WatchSummaryMetric.self, forKey: .summaryMetric)) ?? .monthlyTotal
        self.upNextWindow = (try? container.decodeIfPresent(WatchUpNextWindow.self, forKey: .upNextWindow)) ?? .thisMonth
        let decodedLimit = (try? container.decodeIfPresent(Int.self, forKey: .upNextLimit)) ?? 6
        self.upNextLimit = Self.clampUpNextLimit(decodedLimit)
        self.showCustomIcons = (try? container.decodeIfPresent(Bool.self, forKey: .showCustomIcons)) ?? true
        self.showConvertedAmounts = (try? container.decodeIfPresent(Bool.self, forKey: .showConvertedAmounts)) ?? true
        self.privacyMode = (try? container.decodeIfPresent(WatchPrivacyMode.self, forKey: .privacyMode)) ?? .off
        self.swipeToMarkPaidEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .swipeToMarkPaidEnabled)) ?? true
        self.confirmMarkPaid = (try? container.decodeIfPresent(Bool.self, forKey: .confirmMarkPaid)) ?? true
        self.showSecondaryActions = (try? container.decodeIfPresent(Bool.self, forKey: .showSecondaryActions)) ?? true
        self.hapticsEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled)) ?? true
        self.complicationMode = (try? container.decodeIfPresent(WatchComplicationMode.self, forKey: .complicationMode)) ?? .nextDue
        self.smartStackUrgentBoost = (try? container.decodeIfPresent(Bool.self, forKey: .smartStackUrgentBoost)) ?? true
        self.syncNotificationDismissals = (try? container.decodeIfPresent(Bool.self, forKey: .syncNotificationDismissals)) ?? true
    }

    private static func clampUpNextLimit(_ value: Int) -> Int {
        min(max(value, 1), 20)
    }
}

// MARK: - Snapshot

public nonisolated struct WatchSnapshot: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var generatedAt: Date
    public var defaultCurrency: String
    public var liveRatesPerUSD: [String: Double]
    public var accentColorHex: String?
    public var payables: [WatchPayableRecord]
    public var acknowledgedCommandIDs: [UUID]
    public var preferences: WatchPreferences

    public init(
        schemaVersion: Int = 1,
        generatedAt: Date = Date(),
        defaultCurrency: String = "USD",
        liveRatesPerUSD: [String: Double] = [:],
        accentColorHex: String? = nil,
        payables: [WatchPayableRecord] = [],
        acknowledgedCommandIDs: [UUID] = [],
        preferences: WatchPreferences = .default
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.defaultCurrency = defaultCurrency
        self.liveRatesPerUSD = liveRatesPerUSD
        self.accentColorHex = accentColorHex
        self.payables = payables
        self.acknowledgedCommandIDs = acknowledgedCommandIDs
        self.preferences = preferences
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.generatedAt = (try? container.decodeIfPresent(Date.self, forKey: .generatedAt)) ?? Date()
        self.defaultCurrency = (try? container.decodeIfPresent(String.self, forKey: .defaultCurrency)) ?? "USD"
        self.liveRatesPerUSD = (try? container.decodeIfPresent([String: Double].self, forKey: .liveRatesPerUSD)) ?? [:]
        self.accentColorHex = try container.decodeIfPresent(String.self, forKey: .accentColorHex)
        self.payables = (try? container.decodeIfPresent([WatchPayableRecord].self, forKey: .payables)) ?? []
        self.acknowledgedCommandIDs = (try? container.decodeIfPresent([UUID].self, forKey: .acknowledgedCommandIDs)) ?? []
        self.preferences = (try? container.decodeIfPresent(WatchPreferences.self, forKey: .preferences)) ?? .default
    }

    public static func sample(referenceDate: Date = Date(), currency: String = "USD") -> WatchSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        func dayOffset(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: today) ?? today
        }

        return WatchSnapshot(
            schemaVersion: 1,
            generatedAt: referenceDate,
            defaultCurrency: currency,
            liveRatesPerUSD: [:],
            accentColorHex: "#007AFF",
            payables: [
                WatchPayableRecord(
                    id: UUID(uuidString: "11111111-1111-1111-1111-111111111111") ?? UUID(),
                    title: "Netflix",
                    planDetails: "Standard",
                    amount: Decimal(string: "15.99") ?? 15.99,
                    currencyCode: currency,
                    billingCycle: .monthly,
                    startDate: dayOffset(-29),
                    nextDueDate: dayOffset(1),
                    iconName: "tv.fill",
                    hexColor: "#E50914",
                    categoryName: "Entertainment",
                    categoryIconName: "tv.fill",
                    categoryHexColor: "#FF3B30",
                    paymentMethodName: "Apple Card"
                ),
                WatchPayableRecord(
                    id: UUID(uuidString: "22222222-2222-2222-2222-222222222222") ?? UUID(),
                    title: "Spotify",
                    planDetails: "Individual",
                    amount: Decimal(string: "10.99") ?? 10.99,
                    currencyCode: currency,
                    billingCycle: .monthly,
                    startDate: dayOffset(-27),
                    nextDueDate: dayOffset(3),
                    iconName: "music.note",
                    hexColor: "#1DB954",
                    categoryName: "Music",
                    categoryIconName: "music.note",
                    categoryHexColor: "#34C759",
                    paymentMethodName: "Visa (••4242)"
                ),
                WatchPayableRecord(
                    id: UUID(uuidString: "33333333-3333-3333-3333-333333333333") ?? UUID(),
                    title: "iCloud+",
                    planDetails: "200 GB",
                    amount: Decimal(string: "2.99") ?? 2.99,
                    currencyCode: currency,
                    billingCycle: .monthly,
                    startDate: dayOffset(-24),
                    nextDueDate: dayOffset(6),
                    iconName: "icloud.fill",
                    hexColor: "#007AFF",
                    categoryName: "Cloud",
                    categoryIconName: "icloud.fill",
                    categoryHexColor: "#007AFF",
                    paymentMethodName: "Apple Card"
                ),
                WatchPayableRecord(
                    id: UUID(uuidString: "44444444-4444-4444-4444-444444444444") ?? UUID(),
                    title: "Gym Membership",
                    planDetails: "Monthly Pass",
                    amount: Decimal(string: "39.00") ?? 39.00,
                    currencyCode: currency,
                    billingCycle: .monthly,
                    startDate: dayOffset(-12),
                    nextDueDate: dayOffset(18),
                    iconName: "figure.run",
                    hexColor: "#FF9500",
                    categoryName: "Health",
                    categoryIconName: "heart.fill",
                    categoryHexColor: "#FF9500",
                    paymentMethodName: "Debit Card"
                )
            ]
        )
    }
}

// MARK: - Mutation Commands (Watch -> iPhone)

public nonisolated enum WatchMutationAction: String, Codable, Hashable, Sendable {
    case markAsPaid
    case togglePause
    case toggleFinished
    case dismissNotification
}

public nonisolated struct WatchMutationCommand: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var payableID: UUID
    public var action: WatchMutationAction
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        payableID: UUID,
        action: WatchMutationAction,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.payableID = payableID
        self.action = action
        self.createdAt = createdAt
    }
}

// MARK: - Watch Navigation Scopes

public nonisolated enum WatchScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case thisWeek = "week"
    case thisMonth = "month"
    case allActive = "all"
    case paused = "paused"
    case finished = "finished"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thisWeek: return "This Week"
        case .thisMonth: return "This Month"
        case .allActive: return "All Active"
        case .paused: return "Paused"
        case .finished: return "Completed"
        }
    }

    public var systemImage: String {
        switch self {
        case .thisWeek: return "calendar.badge.clock"
        case .thisMonth: return "calendar"
        case .allActive: return "tray.full.fill"
        case .paused: return "pause.circle.fill"
        case .finished: return "checkmark.circle.fill"
        }
    }
}
