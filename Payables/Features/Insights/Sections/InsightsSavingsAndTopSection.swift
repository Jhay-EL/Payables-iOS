//
//  InsightsSavingsAndTopSection.swift
//  Payables
//

import SwiftUI
import SwiftData

struct TopFiveRankedItem: Identifiable {
    var id: UUID { ranked.id }
    let rank: Int
    let ranked: RankedPayable
    let color: Color
    let shareOfAllPercentage: Int
}

extension InsightsView {
    // MARK: - 6. Savings & Expiring Soon

    var pausedSavingsRow: some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "pause.fill", tint: .orange)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text("Saved by Pausing (\(pausedAndExpiring.pausedCount))")
                    .font(.body)
                    .foregroundStyle(.primary)

                let monthlyText = CurrencyConverter.format(
                    double: pausedAndExpiring.monthlySavedFromPaused,
                    currencyCode: defaultCurrency
                )
                let yearlyText = CurrencyConverter.format(
                    double: pausedAndExpiring.yearlySavedFromPaused,
                    currencyCode: defaultCurrency
                )
                Text("\(monthlyText)/mo (\(yearlyText)/yr)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)
        }
    }

    func expiringSoonRow(expiring: ExpiringPayableInfo) -> some View {
        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
            NativeIconBadge(systemName: "calendar.badge.clock", tint: expiring.payable.color)

            VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                Text(expiring.payable.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(expiringDaysLabel(expiring.daysRemaining))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .nativeSeparatorAlignedToText()

            Spacer(minLength: 8)

            if expiring.monthlyDropOff > 0.0 {
                let formatted = CurrencyConverter.format(
                    double: expiring.monthlyDropOff,
                    currencyCode: defaultCurrency
                )
                Text("-\(formatted)/mo")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(appearance.effectiveAccentColor)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
    }

    var pausedAndExpiringSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Savings & Expiring Soon")
                .font(.headline)

            cardContainer {
                VStack(alignment: .leading, spacing: 14) {
                    if pausedAndExpiring.pausedCount > 0 {
                        pausedSavingsRow
                    }

                    if pausedAndExpiring.pausedCount > 0 && !pausedAndExpiring.expiringSoon.isEmpty {
                        Divider()
                    }

                    if !pausedAndExpiring.expiringSoon.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Ending Within 90 Days", systemImage: "calendar.badge.clock")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            ForEach(pausedAndExpiring.expiringSoon) { expiring in
                                NavigationLink {
                                    PayableDetailView(payable: expiring.payable)
                                } label: {
                                    HStack(spacing: 10) {
                                        expiringSoonRow(expiring: expiring)

                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    func expiringDaysLabel(_ days: Int) -> String {
        switch days {
        case 0: return "Ends today"
        case 1: return "Ends tomorrow"
        default: return "Ends in \(days) days"
        }
    }

    // MARK: - 7. Top 5 Most Expensive

    /// Perceptually distinct, high-contrast Apple HIG chart palette for both Light and Dark appearances.
    private static let topFiveChartPaletteHexes: [String] = [
        "#0A84FF", // Vibrant Blue
        "#10B981", // Emerald Teal
        "#F97316", // Vivid Orange
        "#FF375F", // Coral Pink
        "#AF52DE"  // Rich Violet
    ]

    var topFiveTotal: Double {
        topFivePayables.reduce(0.0) { $0 + max($1.rankedCost, 0.0) }
    }

    var allActiveRankedTotal: Double {
        activePayables.reduce(0.0) { partial, payable in
            let (cost, _) = SpendingInsightsCalculator.estimateAnnualOrRemainingCost(
                for: payable,
                mainCurrency: defaultCurrency,
                liveRatesPerUSD: liveRates
            )
            return partial + max(cost, 0.0)
        }
    }

    var topFiveMaxCost: Double {
        topFivePayables.map(\.rankedCost).max() ?? 0.0
    }

    var topFiveItems: [TopFiveRankedItem] {
        let denominator = max(allActiveRankedTotal, topFiveTotal)
        return topFivePayables.enumerated().map { index, ranked in
            let hex = Self.topFiveChartPaletteHexes[index % Self.topFiveChartPaletteHexes.count]
            let pct = denominator > 0.0
                ? Int(((max(ranked.rankedCost, 0.0) / denominator) * 100.0).rounded())
                : 0
            return TopFiveRankedItem(
                rank: index + 1,
                ranked: ranked,
                color: Color(hex: hex),
                shareOfAllPercentage: pct
            )
        }
    }

    var selectedTopFiveItem: TopFiveRankedItem? {
        guard let selectedTopFiveID else { return nil }
        return topFiveItems.first { $0.id == selectedTopFiveID }
    }

    var topFiveConcentrationView: some View {
        let positiveItems = topFiveItems.filter { $0.ranked.rankedCost > 0 }
        let topTotal = topFiveTotal
        let allTotal = max(allActiveRankedTotal, topTotal)
        let otherTotal = max(0.0, allTotal - topTotal)
        let otherCount = max(0, activePayables.count - positiveItems.count)
        let hasOthers = otherCount > 0 && otherTotal > 0.01
        let topFiveShare = allTotal > 0.0 ? Int(((topTotal / allTotal) * 100.0).rounded()) : 0
        let otherShare = max(0, 100 - topFiveShare)
        let selected = selectedTopFiveItem

        return VStack(alignment: .leading, spacing: 12) {
            // Summary header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasOthers
                         ? "Top \(positiveItems.count) of \(activePayables.count) Active"
                         : "All \(positiveItems.count) Active Payables")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(CurrencyConverter.format(double: topTotal, currencyCode: defaultCurrency))
                            .appAmountFont(.title3, weight: .bold)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .contentTransition(.numericText(value: topTotal))

                        Text(hasOthers
                             ? "of \(CurrencyConverter.format(double: allTotal, currencyCode: defaultCurrency))/yr"
                             : "estimated/yr")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }

                Spacer(minLength: 6)

                if hasOthers {
                    Text("\(topFiveShare)% of total")
                        .font(.caption2.bold())
                        .monospacedDigit()
                        .foregroundStyle(appearance.effectiveAccentColor.contrastingForegroundColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(appearance.effectiveAccentColor)
                        .clipShape(Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                } else if let leader = positiveItems.first {
                    Text("#1 is \(leader.shareOfAllPercentage)%")
                        .font(.caption2.bold())
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(leader.color)
                        .clipShape(Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            // Apple "iPhone Storage"-style segmented concentration bar
            GeometryReader { geo in
                let gap: CGFloat = 2.5
                let segmentCount = positiveItems.count + (hasOthers ? 1 : 0)
                let totalGap = CGFloat(max(0, segmentCount - 1)) * gap
                let usableWidth = max(0, geo.size.width - totalGap)
                let rawWeights: [Double] = positiveItems.map { max($0.ranked.rankedCost, 0.0) } + (hasOthers ? [otherTotal] : [])
                let rawWidths: [CGFloat] = rawWeights.map { weight in
                    let fraction = allTotal > 0.0 ? (weight / allTotal) : 0.0
                    return max(6, usableWidth * fraction)
                }
                let totalRawWidth = rawWidths.reduce(0, +)
                let scaleFactor = (totalRawWidth > usableWidth && totalRawWidth > 0) ? (usableWidth / totalRawWidth) : 1.0

                HStack(spacing: gap) {
                    ForEach(Array(positiveItems.enumerated()), id: \.element.id) { index, item in
                        let segWidth = rawWidths[index] * scaleFactor
                        let isSelected = selected?.id == item.id
                        let isDimmed = selected != nil && !isSelected

                        Button {
                            withAnimation(fluidSpring) {
                                selectedTopFiveID = isSelected ? nil : item.id
                            }
                        } label: {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(item.color.gradient)
                                .opacity(isDimmed ? 0.30 : 1.0)
                                .scaleEffect(y: isSelected ? 1.08 : 1.0)
                                .frame(width: segWidth)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("#\(item.rank) \(item.ranked.payable.title), \(item.shareOfAllPercentage) percent of total")
                    }

                    if hasOthers, let otherRawWidth = rawWidths.last {
                        let otherWidth = otherRawWidth * scaleFactor

                        Button {
                            if selectedTopFiveID != nil {
                                withAnimation(fluidSpring) {
                                    selectedTopFiveID = nil
                                }
                            }
                        } label: {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.secondary.opacity(colorScheme == .dark ? 0.30 : 0.22))
                                .opacity(selected != nil ? 0.35 : 1.0)
                                .frame(width: otherWidth)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(otherCount) other payables, \(otherShare) percent of total")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055))
                )
                .scaleEffect(
                    x: (reduceMotion || animateTopFiveChart) ? 1.0 : 0.02,
                    y: 1.0,
                    anchor: .leading
                )
                .opacity((reduceMotion || animateTopFiveChart) ? 1.0 : 0.0)
                .animation(
                    reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.65, dampingFraction: 0.82),
                    value: animateTopFiveChart
                )
                .animation(fluidSpring, value: selectedTopFiveID)
            }
            .frame(height: 20)
            .task(id: hasEnteredScreen) {
                guard hasEnteredScreen, !animateTopFiveChart else { return }
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(90))
                }
                guard !Task.isCancelled else { return }
                animateTopFiveChart = true
            }

            // Inspection callout when a bar segment is tapped
            if let selected {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(selected.color)
                        .frame(width: 10, height: 10)

                    Text("#\(selected.rank) \(selected.ranked.payable.title)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text("\(CurrencyConverter.format(double: selected.ranked.rankedCost, currencyCode: defaultCurrency)) (\(selected.shareOfAllPercentage)%)")
                        .appAmountFont(.footnote, weight: .semibold)
                        .foregroundStyle(selected.color)
                        .fixedSize(horizontal: true, vertical: false)

                    Button {
                        withAnimation(fluidSpring) {
                            selectedTopFiveID = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear selection")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(nestedTileBackground(cornerRadius: 10))
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if hasOthers {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        HStack(spacing: 2) {
                            ForEach(positiveItems.prefix(3)) { item in
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        Text("Top \(positiveItems.count): \(topFiveShare)%")
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.secondary.opacity(colorScheme == .dark ? 0.45 : 0.35))
                            .frame(width: 6, height: 6)
                        Text("\(otherCount) \(otherCount == 1 ? "other" : "others"): \(otherShare)% (\(CurrencyConverter.format(double: otherTotal, currencyCode: defaultCurrency)))")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
            }
        }
        .animation(fluidSpring, value: selectedTopFiveID)
    }

    var topFiveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top 5 Most Expensive")
                .font(.headline)

            cardContainer {
                if topFivePayables.isEmpty {
                    emptyCardState(
                        icon: "trophy",
                        message: "No data available."
                    )
                } else {
                    VStack(spacing: 0) {
                        if topFiveTotal > 0 {
                            topFiveConcentrationView
                                .padding(16)

                            Divider()
                        }

                        ForEach(Array(topFiveItems.enumerated()), id: \.element.id) { index, item in
                            NavigationLink {
                                PayableDetailView(payable: item.ranked.payable)
                            } label: {
                                HStack(spacing: 10) {
                                    topFiveRowContent(item: item)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .desktopHoverCard(cornerRadius: 10)

                            if index < topFiveItems.count - 1 {
                                Divider()
                                    .padding(.leading, 57)
                            }
                        }
                    }
                }
            }
        }
    }

    func topFiveRowContent(item: TopFiveRankedItem) -> some View {
        let ranked = item.ranked
        let payable = ranked.payable
        let isSelected = selectedTopFiveID == item.id
        let maxCost = topFiveMaxCost
        let relativeRatio = maxCost > 0.0 ? min(max(ranked.rankedCost / maxCost, 0.04), 1.0) : 0.0

        let formattedRankedCost = CurrencyConverter.format(
            double: ranked.rankedCost,
            currencyCode: defaultCurrency
        )
        let primaryCostText: String = switch ranked.costType {
        case .annualized: "\(formattedRankedCost)/yr"
        case .remaining: "\(formattedRankedCost) remaining"
        case .oneTime: "\(formattedRankedCost) one-time"
        }

        let cycleAmountInMain = SpendingInsightsCalculator.resolvedMainCurrencyAmount(
            for: payable,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        let cycleAmountDisplay: String? = if payable.isRecurring &&
            (ranked.costType != .annualized || payable.billingCycle != .yearly) {
            if let amt = cycleAmountInMain {
                "\(CurrencyConverter.format(double: amt, currencyCode: defaultCurrency))/\(payable.billingCycle.shortLabel)"
            } else {
                "\(payable.formattedAmount)/\(payable.billingCycle.shortLabel)"
            }
        } else {
            nil
        }

        let trailingSecondaryText: String? = {
            if let cycleAmountDisplay, topFiveTotal > 0 {
                return "\(cycleAmountDisplay) · \(item.shareOfAllPercentage)%"
            } else if let cycleAmountDisplay {
                return cycleAmountDisplay
            } else if topFiveTotal > 0 {
                return "\(item.shareOfAllPercentage)%"
            }
            return nil
        }()

        return HStack(alignment: .center, spacing: NativeMetrics.iconToLabelSpacing) {
            NativeTextBadge(text: "#\(item.rank)", tint: item.color)
                .scaleEffect(isSelected ? 1.12 : 1.0)
                .animation(fluidSpring, value: isSelected)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text(payable.title)
                            .font(isSelected ? .body.weight(.semibold) : .body)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(buildTopFiveSubtitle(for: payable))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(primaryCostText)
                            .appAmountFont(.body, weight: isSelected ? .semibold : .regular)
                            .foregroundStyle(isSelected ? item.color : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: true, vertical: false)

                        if let trailingSecondaryText {
                            Text(trailingSecondaryText)
                                .appAmountFont(.caption, weight: .regular)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .layoutPriority(1)
                }

                if topFiveTotal > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))

                            Capsule()
                                .fill(item.color.gradient)
                                .frame(width: geo.size.width * ((reduceMotion || animateTopFiveChart) ? relativeRatio : 0))
                                .animation(
                                    barSpring(delay: reduceMotion ? 0 : Double(item.rank - 1) * 0.045),
                                    value: animateTopFiveChart
                                )
                        }
                    }
                    .frame(height: 4)
                }
            }
            .nativeSeparatorAlignedToText()
        }
        .padding(.vertical, 2)
    }

    func buildTopFiveSubtitle(for payable: Payable) -> String {
        let plan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !payable.isRecurring {
            return plan.isEmpty ? "One-time" : "\(plan) · One-time"
        }
        let cycle = payable.billingCycle.displayName
        if plan.isEmpty || plan.caseInsensitiveCompare(cycle) == .orderedSame {
            return cycle
        }
        return "\(plan) · \(cycle)"
    }

}
