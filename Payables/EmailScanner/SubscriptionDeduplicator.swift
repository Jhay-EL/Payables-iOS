//
//  SubscriptionDeduplicator.swift
//  Payables
//
//  Consolidates repeated billing receipts from the same merchant, infers recurring
//  cadence from receipt date intervals, and classifies candidates against existing
//  SwiftData Payables as NEW, PRICE_CHANGED, or ALREADY_TRACKED.
//

import Foundation

public nonisolated struct ExistingPayableSnapshot: Sendable {
    public let id: UUID
    public let title: String
    public let amount: Decimal
    public let currencyCode: String
    public let websiteURLString: String
    public let isFinished: Bool

    public init(
        id: UUID,
        title: String,
        amount: Decimal,
        currencyCode: String,
        websiteURLString: String,
        isFinished: Bool
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.currencyCode = currencyCode
        self.websiteURLString = websiteURLString
        self.isFinished = isFinished
    }

    @MainActor
    internal init(payable: Payable) {
        self.id = payable.id
        self.title = payable.title
        self.amount = payable.amount
        self.currencyCode = payable.currencyCode
        self.websiteURLString = payable.websiteURLString
        self.isFinished = payable.isFinished
    }
}

public nonisolated enum SubscriptionDeduplicator {
    private static let stripTitleSuffixes: Set<String> = [
        "subscription",
        "membership",
        "inc",
        "llc",
        "ltd",
        "gmbh",
        "billing",
        "payments"
    ]

    private static let tokenSplitChars = CharacterSet(charactersIn: " \t\n\r-_.,/")

    /// Consolidates raw detected subscriptions and classifies each against existing payables.
    @MainActor
    internal static func consolidateAndClassify(
        detected: [DetectedSubscription],
        existingPayables: [Payable]
    ) -> [ReviewedSubscriptionItem] {
        let snapshots = existingPayables.map { ExistingPayableSnapshot(payable: $0) }
        return consolidateAndClassify(detected: detected, existingSnapshots: snapshots)
    }

    public static func consolidateAndClassify(
        detected: [DetectedSubscription],
        existingSnapshots: [ExistingPayableSnapshot]
    ) -> [ReviewedSubscriptionItem] {
        guard !detected.isEmpty else { return [] }

        let consolidated = consolidateReceipts(detected)
        let activeOrPaused = existingSnapshots.filter { !$0.isFinished }

        let reviewed: [ReviewedSubscriptionItem] = consolidated.map { candidate in
            let match = findMatchingPayable(candidate: candidate, in: activeOrPaused)
                ?? findMatchingPayable(candidate: candidate, in: existingSnapshots)

            guard let match else {
                return ReviewedSubscriptionItem(
                    detected: candidate,
                    status: .new,
                    isSelected: true
                )
            }

            let sameCurrency = candidate.currencyCode.caseInsensitiveCompare(match.currencyCode) == .orderedSame
            let candidateDouble = NSDecimalNumber(decimal: candidate.amount).doubleValue
            let existingDouble = NSDecimalNumber(decimal: match.amount).doubleValue
            let priceChanged = sameCurrency && abs(candidateDouble - existingDouble) > 0.01

            return ReviewedSubscriptionItem(
                detected: candidate,
                status: priceChanged ? .priceChanged : .alreadyTracked,
                matchedPayableID: match.id,
                matchedPayableTitle: match.title,
                matchedPayableAmount: match.amount,
                matchedPayableCurrency: match.currencyCode,
                isSelected: false
            )
        }

        return reviewed.sorted { lhs, rhs in
            if lhs.status.sortRank != rhs.status.sortRank {
                return lhs.status.sortRank < rhs.status.sortRank
            }
            if abs(lhs.detected.confidence - rhs.detected.confidence) > 0.0001 {
                return lhs.detected.confidence > rhs.detected.confidence
            }
            return lhs.detected.title.lowercased() < rhs.detected.title.lowercased()
        }
    }

    /// Merges multiple receipts from the same merchant into a single candidate,
    /// preserving the latest price/details and inferring recurring cadence from receipt intervals.
    public static func consolidateReceipts(_ detected: [DetectedSubscription]) -> [DetectedSubscription] {
        var order: [String] = []
        var grouped: [String: [DetectedSubscription]] = [:]

        for item in detected {
            let key = merchantGroupKey(item)
            if grouped[key] == nil {
                order.append(key)
                grouped[key] = [item]
            } else {
                grouped[key]?.append(item)
            }
        }

        return order.compactMap { key -> DetectedSubscription? in
            guard let group = grouped[key], !group.isEmpty else { return nil }
            if group.count == 1 { return group[0] }

            let sortedByDate = group.sorted { parseDateOrDistantPast($0.billingDateIso) < parseDateOrDistantPast($1.billingDateIso) }
            guard var merged = sortedByDate.last else { return nil }

            let distinctDates = Array(
                Set(sortedByDate.compactMap { DetectedSubscription.parseISODate($0.billingDateIso) })
            ).sorted()

            if let inferredCycle = inferCycleFromDates(distinctDates) {
                merged.billingCycle = inferredCycle
            }

            merged.isRecurring = distinctDates.count >= 2 || merged.isRecurring

            if let bestCategory = sortedByDate.last(where: {
                let c = $0.suggestedCategory.trimmingCharacters(in: .whitespacesAndNewlines)
                return !c.isEmpty && c.caseInsensitiveCompare("Not set") != .orderedSame
            })?.suggestedCategory {
                merged.suggestedCategory = bestCategory
            }

            if let bestPaymentMethod = sortedByDate.last(where: {
                let pm = $0.suggestedPaymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
                return !pm.isEmpty && pm.caseInsensitiveCompare("Not set") != .orderedSame
            })?.suggestedPaymentMethod {
                merged.suggestedPaymentMethod = bestPaymentMethod
            }

            if let bestWebsite = sortedByDate.last(where: {
                !$0.website.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })?.website {
                merged.website = bestWebsite
            }

            if let bestPlan = sortedByDate.last(where: {
                !$0.planDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })?.planDetails {
                merged.planDetails = bestPlan
            }

            if let bestNotes = sortedByDate.last(where: {
                !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })?.notes {
                merged.notes = bestNotes
            }

            if let bestColor = sortedByDate.last(where: {
                !$0.brandColorHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })?.brandColorHex {
                merged.brandColorHex = bestColor
            }

            merged.confidence = group.map(\.confidence).max() ?? merged.confidence
            merged.receiptCount = group.count
            return merged
        }
    }

    public static func inferCycleFromDates(_ sortedDistinctDates: [Date], calendar: Calendar = Calendar(identifier: .gregorian)) -> BillingCycle? {
        guard sortedDistinctDates.count >= 2 else { return nil }

        var gaps: [Int] = []
        for idx in 0..<(sortedDistinctDates.count - 1) {
            let a = calendar.startOfDay(for: sortedDistinctDates[idx])
            let b = calendar.startOfDay(for: sortedDistinctDates[idx + 1])
            if let days = calendar.dateComponents([.day], from: a, to: b).day, days >= 5 {
                gaps.append(days)
            }
        }
        guard !gaps.isEmpty else { return nil }

        let sortedGaps = gaps.sorted()
        let medianGap = sortedGaps[sortedGaps.count / 2]

        switch medianGap {
        case 5...10: return .weekly
        case 25...35: return .monthly
        case 80...100: return .quarterly
        case 350...380: return .yearly
        default: return nil
        }
    }

    public static func normalizeMerchantKey(_ raw: String) -> String {
        let lower = raw.lowercased()
        let tokens = lower
            .components(separatedBy: tokenSplitChars)
            .filter { !$0.isEmpty && !stripTitleSuffixes.contains($0) }
        let joined = tokens.isEmpty ? lower : tokens.joined()
        return String(joined.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    public static func normalizeDomain(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("https://") {
            value.removeFirst("https://".count)
        } else if value.hasPrefix("http://") {
            value.removeFirst("http://".count)
        }
        if value.hasPrefix("www.") {
            value.removeFirst("www.".count)
        }
        if let slash = value.firstIndex(of: "/") {
            value = String(value[..<slash])
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Private Matching

    private static func merchantGroupKey(_ item: DetectedSubscription) -> String {
        let titleKey = normalizeMerchantKey(item.title)
        let currencyKey = item.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return "\(titleKey)|\(currencyKey)"
    }

    private static func findMatchingPayable(
        candidate: DetectedSubscription,
        in payables: [ExistingPayableSnapshot]
    ) -> ExistingPayableSnapshot? {
        let candidateKey = normalizeMerchantKey(candidate.title)
        let candidateDomain = normalizeDomain(candidate.website)

        return payables.first { payable in
            let existingKey = normalizeMerchantKey(payable.title)
            let existingDomain = normalizeDomain(payable.websiteURLString)

            if !candidateKey.isEmpty && candidateKey == existingKey {
                return true
            }
            if !candidateDomain.isEmpty && !existingDomain.isEmpty && candidateDomain == existingDomain {
                return true
            }
            if candidateKey.count >= 4 && existingKey.count >= 4 &&
                (candidateKey.contains(existingKey) || existingKey.contains(candidateKey)) {
                return true
            }
            return false
        }
    }

    private static func parseDateOrDistantPast(_ iso: String) -> Date {
        DetectedSubscription.parseISODate(iso) ?? .distantPast
    }
}
