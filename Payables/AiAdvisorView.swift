//
//  AiAdvisorView.swift
//  Payables
//
//  AI Savings Advisor screen with Apple Intelligence (FoundationModels) analysis,
//  flagged subscriptions, saving tips, interactive What-If Cancel Simulator, and Ask AI Q&A.
//

import SwiftUI
import SwiftData

struct AiAdvisorView: View {
    @Environment(\.appAppearance) private var appearance
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @Query(sort: \Payable.nextDueDate) private var allPayables: [Payable]

    var embedInNavigationStack: Bool = true

    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var report: AiAdvisorReport?
    @State private var isAnalyzing = false
    @State private var showingSimulator = false
    @State private var simulatedCancelIDs: Set<UUID> = []

    @State private var questionText = ""
    @State private var isAsking = false
    @State private var qaHistory: [AiQuestionAnswer] = []

    private var activePayables: [Payable] {
        allPayables
            .filter { $0.isActive }
            .sorted {
                $0.convertedMonthlyEquivalent(targetCurrency: defaultCurrency) >
                    $1.convertedMonthlyEquivalent(targetCurrency: defaultCurrency)
            }
    }

    private var whatIfResult: WhatIfSavingsResult {
        AiSavingsAdvisorService.calculateWhatIfSavings(
            activePayables: activePayables,
            selectedIDs: simulatedCancelIDs,
            mainCurrency: defaultCurrency
        )
    }

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    advisorContent
                }
            } else {
                advisorContent
            }
        }
        .sheet(isPresented: $showingSimulator) {
            WhatIfSimulatorSheet(
                activePayables: activePayables,
                selectedIDs: $simulatedCancelIDs,
                defaultCurrency: defaultCurrency
            )
        }
        .task {
            if report == nil {
                report = advisorService.loadCachedReport(for: defaultCurrency)
            }
            if report == nil && !activePayables.isEmpty {
                await runAnalysis()
            }
        }
    }

    private var advisorContent: some View {
        List {
            if activePayables.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No Active Payables",
                        systemImage: "sparkles",
                        description: Text("Add subscriptions and recurring bills to unlock personalized savings advice.")
                    )
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    engineStatusFooter
                }
            } else {
                // Executive Summary & Potential Savings Card
                Section {
                    summarySection
                } footer: {
                    engineStatusFooter
                }

                // Interactive What-If Cancel Simulator Entry Card
                Section {
                    whatIfEntryCard
                }
                .nativeAdaptiveRowBackground()

                // Flagged Subscriptions
                if let flags = report?.flaggedSubscriptions, !flags.isEmpty {
                    flaggedSection(flags: flags)
                        .nativeAdaptiveRowBackground()
                }

                // Saving Tips
                if let tips = report?.savingTips, !tips.isEmpty {
                    tipsSection(tips: tips)
                        .nativeAdaptiveRowBackground()
                }

                // Ask AI Q&A Section
                askAiSection
                    .nativeAdaptiveRowBackground()
            }
        }
        .nativeGroupedListStyle()
        .navigationTitle("AI Savings Advisor")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await runAnalysis() }
                } label: {
                    if isAnalyzing {
                        ProgressView()
                    } else {
                        Label("Refresh Analysis", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isAnalyzing || activePayables.isEmpty)
            }
        }
    }

    // MARK: - Subviews

    private var engineStatusFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu")
            Text("Powered by \(report?.engineLabel ?? advisorService.activeEngineLabel)")
            if let generatedAt = report?.generatedAt {
                Text("·")
                Text(generatedAt, style: .relative)
            }
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        if isAnalyzing && report == nil {
            VStack(spacing: 12) {
                ProgressView()
                Text("Analyzing your subscriptions on-device…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        } else if let report {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Savings Potential", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))

                    Spacer()

                    Text(report.spendingVerdict)
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.22))
                        .clipShape(Capsule())
                        .foregroundStyle(.white)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Decimal(report.potentialYearlySavings).formatted(.currency(code: defaultCurrency)))
                        .appAmountFont(.largeTitle, weight: .bold)
                        .foregroundStyle(.white)
                    Text("/ year")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }

                Text(report.executiveSummary)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color.indigo, Color.purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .listRowInsets(EdgeInsets())
        }
    }

    private var whatIfEntryCard: some View {
        Button {
            showingSimulator = true
        } label: {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: "slider.horizontal.3", tint: .green)

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text("What-If Cancel Simulator")
                        .font(.body)
                        .foregroundStyle(.primary)

                    if simulatedCancelIDs.isEmpty {
                        Text("Simulate cancelling subscriptions to preview savings")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Simulating \(simulatedCancelIDs.count) cut · Saves \(whatIfResult.yearlySavings.formatted(.currency(code: defaultCurrency)))/yr")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
                .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func flaggedSection(flags: [AiSubscriptionFlag]) -> some View {
        Section("Flagged Subscriptions") {
            ForEach(flags) { flag in
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: flag.flagType.systemImage, tint: .orange)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(flag.title)
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(flag.flagType.rawValue)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.16))
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                        }

                        Text(flag.reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if flag.yearlySavings > 0 {
                            Text("Potential savings: \(Decimal(flag.yearlySavings).formatted(.currency(code: defaultCurrency)))/yr")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.green)
                        }
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
        }
    }

    private func tipsSection(tips: [AiSavingTip]) -> some View {
        Section("Saving Tips") {
            ForEach(tips) { tip in
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "lightbulb.fill", tint: appearance.effectiveAccentColor)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(tip.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(tip.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if tip.estimatedMonthlySavings > 0 {
                            Text("Est. \(Decimal(tip.estimatedMonthlySavings).formatted(.currency(code: defaultCurrency)))/mo savings")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.green)
                        }
                    }
                    .nativeSeparatorAlignedToText()
                }
            }
        }
    }

    private var askAiSection: some View {
        Section("Ask About Your Spending") {
            HStack(spacing: 10) {
                TextField("e.g. What is my most expensive bill?", text: $questionText)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        Task { await submitQuestion() }
                    }

                Button {
                    Task { await submitQuestion() }
                } label: {
                    if isAsking {
                        ProgressView()
                            .frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(questionText.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : appearance.effectiveAccentColor)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isAsking || questionText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            // Quick suggestion pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Most expensive?", "Yearly total?", "Where can I save?"], id: \.self) { prompt in
                        Button(prompt) {
                            questionText = prompt
                            Task { await submitQuestion() }
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(appearance.effectiveAccentColor.opacity(0.12))
                        .foregroundStyle(appearance.effectiveAccentColor)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            ForEach(qaHistory) { qa in
                VStack(alignment: .leading, spacing: 4) {
                    Text(qa.question)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(qa.answer)
                        .font(.body)
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Actions

    private func runAnalysis() async {
        guard !isAnalyzing, !activePayables.isEmpty else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        report = await advisorService.generateReport(activePayables: activePayables, mainCurrency: defaultCurrency)
    }

    private func submitQuestion() async {
        let trimmed = questionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAsking else { return }
        questionText = ""
        isAsking = true
        defer { isAsking = false }
        let response = await advisorService.answerQuestion(trimmed, activePayables: activePayables, mainCurrency: defaultCurrency)
        withAnimation {
            qaHistory.insert(response, at: 0)
        }
    }
}

// MARK: - Interactive What-If Cancel Simulator Sheet

private struct WhatIfSimulatorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let activePayables: [Payable]
    @Binding var selectedIDs: Set<UUID>
    let defaultCurrency: String

    private var result: WhatIfSavingsResult {
        AiSavingsAdvisorService.calculateWhatIfSavings(
            activePayables: activePayables,
            selectedIDs: selectedIDs,
            mainCurrency: defaultCurrency
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Projected Monthly")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(result.projectedMonthlyTotal.formatted(.currency(code: defaultCurrency)))
                                    .appAmountFont(.title2, weight: .bold)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Yearly Savings")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(result.yearlySavings.formatted(.currency(code: defaultCurrency)))
                                    .appAmountFont(.title2, weight: .bold)
                                    .foregroundStyle(.green)
                            }
                        }

                        if result.percentReduction > 0 {
                            Text(String(format: "%.0f%% reduction in recurring spend", result.percentReduction))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Tap Subscriptions to Simulate Cancelling") {
                    ForEach(activePayables) { payable in
                        let isSelected = selectedIDs.contains(payable.id)
                        Button {
                            withAnimation {
                                if isSelected {
                                    selectedIDs.remove(payable.id)
                                } else {
                                    selectedIDs.insert(payable.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? .green : .secondary)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(payable.title)
                                        .font(.body.weight(.medium))
                                        .strikethrough(isSelected)
                                        .foregroundStyle(isSelected ? .secondary : .primary)
                                    Text(payable.billingCycle.displayName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text(payable.convertedMonthlyEquivalent(targetCurrency: defaultCurrency).formatted(.currency(code: defaultCurrency)) + "/mo")
                                    .appAmountFont(.subheadline, weight: .semibold)
                                    .foregroundStyle(isSelected ? .green : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("What-If Simulator")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if !selectedIDs.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Reset") {
                            selectedIDs.removeAll()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
