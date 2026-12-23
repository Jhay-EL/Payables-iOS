//
//  InsightsBreakdownSection.swift
//  Payables
//

import SwiftUI
import SwiftData
import Charts

extension InsightsView {
    // MARK: - 3. Spending Breakdown

    var spendingTimeframeMenu: some View {
        #if os(macOS)
        Picker("Timeframe", selection: Binding(
            get: { spendingTimeframe },
            set: { newTimeframe in
                Task { @MainActor in
                    switchSpendingTimeframe(to: newTimeframe)
                }
            }
        )) {
            ForEach(SpendingTimeframe.allCases) { tf in
                Text(tf.displayName).tag(tf)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        #else
        Menu {
            ForEach(SpendingTimeframe.allCases) { tf in
                Button {
                    switchSpendingTimeframe(to: tf)
                } label: {
                    if spendingTimeframe == tf {
                        Label(tf.displayName, systemImage: "checkmark")
                    } else {
                        Text(tf.displayName)
                    }
                }
            }
        } label: {
            let accent = appearance.effectiveAccentColor
            HStack(spacing: 4) {
                Text(spendingTimeframe.displayName)
                    .font(.caption.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(accent.contrastingForegroundColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent, in: Capsule())
            .textCase(nil)
        }
        #endif
    }

    var spendingBreakdownHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Spending Breakdown")
                Text("\(spendingTimeframe.displayName) · By \(breakdownDimension.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                    .id("\(spendingTimeframe.rawValue)-\(breakdownDimension.rawValue)")
                    .transition(.opacity)
                    .animation(fluidSpring, value: spendingTimeframe)
                    .animation(fluidSpring, value: breakdownDimension)
            }

            Spacer(minLength: 8)

            spendingTimeframeMenu
        }
    }

    func selectedBarCallout(for item: BreakdownDisplayItem) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(item.color)
                .frame(width: 10, height: 10)

            Text(item.displayName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 6)

            Text("\(CurrencyConverter.format(double: item.amount, currencyCode: defaultCurrency)) (\(item.percentage)%)")
                .appAmountFont(.footnote, weight: .semibold)
                .foregroundStyle(appearance.effectiveAccentColor)
                .fixedSize(horizontal: true, vertical: false)

            Button {
                withAnimation(fluidSpring) {
                    selectedChartKey = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear chart selection")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(nestedTileBackground(cornerRadius: 10))
    }

    var animatedBreakdownChartContainer: some View {
        ZStack {
            breakdownChartView
                .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                .transition(breakdownTabTransition)
        }
        .frame(height: 204)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            chartWidth = newWidth
        }
        .animation(fluidSpring, value: breakdownDimension)
        .animation(fluidSpring, value: spendingTimeframe)
    }

    var breakdownChartView: some View {
        let items = breakdownItems
        let maxVal = items.map(\.amount).max() ?? 0.0
        let showDecimals = maxVal > 0.0 && maxVal < 10.0
        let isScrollable = items.count > 5
        let visibleSlots = min(max(items.count, 1), 5)
        #if os(macOS)
        let plotWidth = max(180, (chartWidth > 0 ? chartWidth : 440) - 42)
        let slotLabelWidth = max(56, floor(plotWidth / CGFloat(visibleSlots)) - 2)
        #else
        let plotWidth = max(140, (chartWidth > 0 ? chartWidth : 310) - 68)
        let slotLabelWidth = max(44, floor(plotWidth / CGFloat(visibleSlots)) - 6)
        #endif
        let compactMap = SpendingInsightsCalculator.compactAxisLabels(for: items.map(\.displayName))
        let displayByKey = Dictionary(uniqueKeysWithValues: items.map { ($0.key, compactMap[$0.displayName] ?? $0.displayName) })

        return Chart(items) { item in
            let isDimmed = selectedChartKey != nil && selectedChartKey != item.key
            let barScale = effectiveBarScale(for: item.key)
            BarMark(
                x: .value("Group", item.key),
                y: .value("Amount", item.amount * barScale),
                width: .ratio(0.62)
            )
            .foregroundStyle(item.color.gradient)
            .opacity(isDimmed ? 0.32 : 1.0)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 8,
                    bottomLeadingRadius: 3,
                    bottomTrailingRadius: 3,
                    topTrailingRadius: 8,
                    style: .continuous
                )
            )
        }
        .chartYScale(domain: 0...(maxVal > 0 ? maxVal * 1.16 : 10))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.25))
                AxisValueLabel {
                    if let num = value.as(Double.self) {
                        Text(
                            CurrencyConverter.format(
                                double: num,
                                currencyCode: defaultCurrency,
                                showDecimals: showDecimals
                            )
                        )
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: items.map(\.key)) { value in
                AxisValueLabel(centered: true, verticalSpacing: 8) {
                    if let key = value.as(String.self) {
                        Text(displayByKey[key] ?? key)
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(selectedChartKey == key ? Color.primary : Color.secondary)
                            .fontWeight(selectedChartKey == key ? .semibold : .regular)
                            .frame(width: slotLabelWidth, alignment: .center)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedChartKey)
        .modifier(ConditionalHorizontalChartScrollModifier(enabled: isScrollable, visibleDomainLength: 5))
        .frame(height: 204)
        .animation(barSpring(), value: barScaleByKey)
        .animation(fluidSpring, value: selectedChartKey)
    }

    private var breakdownExpansionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.2)
            : .spring(response: 0.36, dampingFraction: 0.86)
    }

    var spendingBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spending Breakdown")
                        .font(.headline)
                        .lineLimit(1)

                    Text("\(spendingTimeframe.displayName) · By \(breakdownDimension.label)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .id("\(spendingTimeframe.rawValue)-\(breakdownDimension.rawValue)")
                        .transition(.opacity)
                        .animation(fluidSpring, value: spendingTimeframe)
                        .animation(fluidSpring, value: breakdownDimension)
                }

                Spacer(minLength: 8)

                spendingTimeframeMenu
            }

            #if !os(macOS)
            NativeSegmentedControl(
                "Breakdown Dimension",
                selection: breakdownDimensionSelection,
                items: BreakdownDimension.allCases,
                title: { $0.label },
                placement: .standalone
            )
            #endif

            cardContainer {
                #if os(macOS)
                VStack(alignment: .leading, spacing: 16) {
                    NativeSegmentedControl(
                        "Breakdown Dimension",
                        selection: breakdownDimensionSelection,
                        items: BreakdownDimension.allCases,
                        title: { $0.label }
                    )

                    if breakdownItems.isEmpty {
                        emptyCardState(
                            icon: "chart.bar",
                            message: "No recurring spending data available."
                        )
                        .id("empty-\(breakdownDimension.rawValue)")
                        .transition(breakdownTabTransition)
                    } else {
                        if let selectedItem = selectedChartItem {
                            selectedBarCallout(for: selectedItem)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        animatedBreakdownChartContainer

                        Divider()

                        VStack(spacing: 4) {
                            ForEach(breakdownItems) { item in
                                let isExpanded = expandedBreakdownKey == item.key
                                let matching = isExpanded ? matchingPayables(for: item) : []

                                VStack(spacing: 0) {
                                    breakdownHeaderRow(item: item)
                                        .zIndex(1)

                                    VStack(spacing: 0) {
                                        if isExpanded && !matching.isEmpty {
                                            VStack(spacing: 4) {
                                                ForEach(matching) { payable in
                                                    NavigationLink {
                                                        PayableDetailView(payable: payable)
                                                    } label: {
                                                        HStack(spacing: 8) {
                                                            breakdownChildPayableRow(payable: payable, indented: false)
                                                            Image(systemName: "chevron.right")
                                                                .font(.caption2)
                                                                .foregroundStyle(.tertiary)
                                                        }
                                                        .padding(.vertical, 6)
                                                        .padding(.horizontal, 10)
                                                        .background(nestedTileBackground(cornerRadius: 10))
                                                    }
                                                    .buttonStyle(.plain)
                                                    .desktopHoverCard(cornerRadius: 10)
                                                }
                                            }
                                            .padding(.top, 4)
                                            .padding(.leading, 22)
                                            .padding(.bottom, 6)
                                            .transition(
                                                .asymmetric(
                                                    insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                                                    removal: .opacity
                                                )
                                            )
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)
                                    .clipped()
                                }
                            }
                        }
                        .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                        .transition(breakdownTabTransition)
                    }
                }
                .padding(16)
                .clipped()
                .animation(fluidSpring, value: selectedChartKey)
                .animation(fluidSpring, value: breakdownDimension)
                .animation(fluidSpring, value: spendingTimeframe)
                .animation(breakdownExpansionAnimation, value: expandedBreakdownKey)
                #else
                if breakdownItems.isEmpty {
                    emptyCardState(
                        icon: "chart.bar",
                        message: "No recurring spending data available."
                    )
                    .id("empty-\(breakdownDimension.rawValue)")
                    .transition(breakdownTabTransition)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        if let selectedItem = selectedChartItem {
                            selectedBarCallout(for: selectedItem)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        animatedBreakdownChartContainer

                        Divider()

                        VStack(spacing: 4) {
                            ForEach(breakdownItems) { item in
                                let isExpanded = expandedBreakdownKey == item.key
                                let matching = isExpanded ? matchingPayables(for: item) : []

                                VStack(spacing: 0) {
                                    breakdownHeaderRow(item: item)
                                        .zIndex(1)

                                    VStack(spacing: 0) {
                                        if isExpanded && !matching.isEmpty {
                                            VStack(spacing: 4) {
                                                ForEach(matching) { payable in
                                                    NavigationLink {
                                                        PayableDetailView(payable: payable)
                                                    } label: {
                                                        HStack(spacing: 8) {
                                                            breakdownChildPayableRow(payable: payable, indented: false)
                                                            Image(systemName: "chevron.right")
                                                                .font(.caption2)
                                                                .foregroundStyle(.tertiary)
                                                        }
                                                        .padding(.vertical, 6)
                                                        .padding(.horizontal, 10)
                                                        .background(nestedTileBackground(cornerRadius: 10))
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.top, 4)
                                            .padding(.leading, 22)
                                            .padding(.bottom, 6)
                                            .transition(
                                                .asymmetric(
                                                    insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                                                    removal: .opacity
                                                )
                                            )
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)
                                    .clipped()
                                }
                            }
                        }
                        .id("\(breakdownDimension.rawValue)-\(spendingTimeframe.rawValue)")
                        .transition(breakdownTabTransition)
                    }
                    .padding(16)
                    .clipped()
                    .animation(fluidSpring, value: selectedChartKey)
                    .animation(fluidSpring, value: breakdownDimension)
                    .animation(fluidSpring, value: spendingTimeframe)
                    .animation(breakdownExpansionAnimation, value: expandedBreakdownKey)
                }
                #endif
            }
        }
    }

    func breakdownHeaderRow(item: BreakdownDisplayItem) -> some View {
        let isExpanded = expandedBreakdownKey == item.key
        let isSelectedInChart = selectedChartKey == item.key
        let isRevealed = isBreakdownRowRevealed(for: item.key)

        return Button {
            withAnimation(breakdownExpansionAnimation) {
                expandedBreakdownKey = isExpanded ? nil : item.key
            }
        } label: {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(item.color)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isSelectedInChart ? 1.2 : 1.0)
                    .animation(fluidSpring, value: isSelectedInChart)

                Text(item.displayName)
                    .font(isSelectedInChart ? .body.weight(.semibold) : .body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeSeparatorAlignedToText()

                Text("\(CurrencyConverter.format(double: item.amount, currencyCode: defaultCurrency)) (\(item.percentage)%)")
                    .appAmountFont(.body, weight: isSelectedInChart ? .semibold : .regular)
                    .foregroundStyle(isSelectedInChart ? appearance.effectiveAccentColor : .secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .contentTransition(.numericText(value: item.amount))

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(breakdownExpansionAnimation, value: isExpanded)
            }
            .padding(.vertical, 2)
            .opacity(isRevealed ? 1.0 : 0.25)
            .offset(y: isRevealed ? 0 : 6)
            .animation(fluidSpring, value: isRevealed)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .desktopHoverCard(cornerRadius: 8)
        .appRowDensity()
    }

    func breakdownChildPayableRow(payable: Payable, indented: Bool = true) -> some View {
        let converted = SpendingInsightsCalculator.resolvedMainCurrencyAmount(
            for: payable,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        let scaledConverted = converted.map {
            SpendingInsightsCalculator.scaleAmountForTimeframe(
                amountValue: $0,
                billingCycle: payable.billingCycle,
                timeframe: spendingTimeframe,
                isRecurring: payable.isRecurring
            )
        }
        let displayAmountText = if let scaledConverted {
            CurrencyConverter.format(double: scaledConverted, currencyCode: defaultCurrency)
        } else {
            payable.formattedAmount
        }

        return HStack(spacing: 8) {
            Text(payable.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, indented ? 24 : 0)

            Text(displayAmountText)
                .appAmountFont(.footnote, weight: .medium)
                .foregroundStyle(appearance.effectiveAccentColor)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
    }

}
