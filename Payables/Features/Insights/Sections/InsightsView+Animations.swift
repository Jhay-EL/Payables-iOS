//
//  InsightsView+Animations.swift
//  Payables
//

import SwiftUI
import SwiftData

extension InsightsView {
    // MARK: - Animation Helpers

    var fluidSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.42, dampingFraction: 0.84)
    }

    var entranceSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.48, dampingFraction: 0.86)
    }

    var heroCounterSpring: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.58, dampingFraction: 0.84)
    }

    func barSpring(delay: Double = 0) -> Animation {
        reduceMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.62, dampingFraction: 0.78).delay(delay)
    }

    func effectiveBarScale(for key: String) -> Double {
        if reduceMotion { return 1.0 }
        guard hasEnteredScreen else { return 0.0 }
        if isPlayingBreakdownWave {
            return barScaleByKey[key] ?? 0.0
        }
        return barScaleByKey[key] ?? 1.0
    }

    func isBreakdownRowRevealed(for key: String) -> Bool {
        if reduceMotion { return true }
        guard hasEnteredScreen else { return false }
        if isPlayingBreakdownWave {
            return (barScaleByKey[key] ?? 0.0) > 0.0
        }
        return true
    }

    @MainActor
    func runOpeningChoreography() async {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil

        if reduceMotion {
            hasEnteredScreen = true
            hasAnimatedHeroAmount = true
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            animateForecastBars = true
            animateCashFlowBars = true
            animateTopFiveChart = true
            return
        }

        hasEnteredScreen = false
        hasAnimatedHeroAmount = false
        isPlayingBreakdownWave = true
        barScaleByKey = [:]
        animateForecastBars = false
        animateCashFlowBars = false
        animateTopFiveChart = false
        selectedTopFiveID = nil

        // Wait briefly so the initial 0-height bars & starting hero state render on screen first.
        try? await Task.sleep(for: .milliseconds(55))
        guard !Task.isCancelled else { return }

        withAnimation(entranceSpring) {
            hasEnteredScreen = true
        }

        try? await Task.sleep(for: .milliseconds(45))
        guard !Task.isCancelled else { return }

        withAnimation(heroCounterSpring) {
            hasAnimatedHeroAmount = true
        }

        let keys = breakdownItems.map(\.key)
        for (index, key) in keys.enumerated() {
            if index > 0 {
                try? await Task.sleep(for: .milliseconds(55))
            }
            guard !Task.isCancelled else { return }
            withAnimation(barSpring()) {
                barScaleByKey[key] = 1.0
            }
        }

        isPlayingBreakdownWave = false
    }

    func dimensionIndex(_ dimension: BreakdownDimension) -> Int {
        switch dimension {
        case .category: return 0
        case .paymentMethod: return 1
        case .billingCycle: return 2
        }
    }

    var breakdownTabTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let offset: CGFloat = 18
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: breakdownSlideDirection * offset)),
            removal: .opacity.combined(with: .offset(x: -breakdownSlideDirection * offset))
        )
    }

    var breakdownDimensionSelection: Binding<BreakdownDimension> {
        Binding(
            get: { breakdownDimension },
            set: { newDimension in
                guard newDimension != breakdownDimension else { return }
                switchBreakdownDimension(to: newDimension)
            }
        )
    }

    @MainActor
    func switchBreakdownDimension(to newDimension: BreakdownDimension) {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil

        let forward = dimensionIndex(newDimension) >= dimensionIndex(breakdownDimension)
        breakdownSlideDirection = forward ? 1 : -1

        if reduceMotion {
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            withAnimation(fluidSpring) {
                breakdownDimension = newDimension
                expandedBreakdownKey = nil
                selectedChartKey = nil
            }
            return
        }

        // Reset bar scale atomically before flipping dimension so new bars start at 0 with zero flash.
        isPlayingBreakdownWave = true
        barScaleByKey = [:]

        withAnimation(fluidSpring) {
            breakdownDimension = newDimension
            expandedBreakdownKey = nil
            selectedChartKey = nil
        }

        startBreakdownBarWave(
            keys: breakdownKeys(for: newDimension, timeframe: spendingTimeframe),
            initialDelayMs: 65,
            staggerMs: 50
        )
    }

    @MainActor
    func switchSpendingTimeframe(to newTimeframe: SpendingTimeframe) {
        guard newTimeframe != spendingTimeframe else { return }
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil
        breakdownSlideDirection = 1

        if reduceMotion {
            isPlayingBreakdownWave = false
            barScaleByKey = [:]
            withAnimation(fluidSpring) {
                spendingTimeframe = newTimeframe
                expandedBreakdownKey = nil
                selectedChartKey = nil
            }
            return
        }

        isPlayingBreakdownWave = true
        barScaleByKey = [:]

        withAnimation(fluidSpring) {
            spendingTimeframe = newTimeframe
            expandedBreakdownKey = nil
            selectedChartKey = nil
        }

        startBreakdownBarWave(
            keys: breakdownKeys(for: breakdownDimension, timeframe: newTimeframe),
            initialDelayMs: 55,
            staggerMs: 45
        )
    }

    func breakdownKeys(for dimension: BreakdownDimension, timeframe: SpendingTimeframe) -> [String] {
        SpendingInsightsCalculator.calculateBreakdown(
            activePayables: activePayables,
            dimension: dimension,
            timeframe: timeframe,
            mainCurrency: defaultCurrency,
            liveRatesPerUSD: liveRates
        )
        .filter { $0.value > 0.0 }
        .sorted { $0.value > $1.value }
        .map(\.key)
    }

    @MainActor
    func startBreakdownBarWave(keys: [String], initialDelayMs: Int, staggerMs: Int) {
        breakdownWaveTask?.cancel()

        breakdownWaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(initialDelayMs))
            guard !Task.isCancelled else { return }

            for (index, key) in keys.enumerated() {
                if index > 0 {
                    try? await Task.sleep(for: .milliseconds(staggerMs))
                }
                guard !Task.isCancelled else { return }
                withAnimation(barSpring()) {
                    barScaleByKey[key] = 1.0
                }
            }

            isPlayingBreakdownWave = false
        }
    }

    @MainActor
    func resetOpeningAnimations() {
        breakdownWaveTask?.cancel()
        breakdownWaveTask = nil
        hasEnteredScreen = false
        hasAnimatedHeroAmount = false
        isPlayingBreakdownWave = false
        barScaleByKey = [:]
        animateForecastBars = false
        animateCashFlowBars = false
        animateTopFiveChart = false
        selectedTopFiveID = nil
    }

}
