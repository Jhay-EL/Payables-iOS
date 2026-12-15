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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Engine Status Banner
                engineStatusPill

                if activePayables.isEmpty {
                    ContentUnavailableView(
                        "No Active Payables",
                        systemImage: "sparkles",
                        description: Text("Add subscriptions and recurring bills to unlock personalized savings advice.")
                    )
                    .padding(.top, 40)
                } else {
                    // Executive Summary & Potential Savings Card
                    summarySection

                    // Interactive What-If Cancel Simulator Entry Card
                    whatIfEntryCard

                    // Flagged Subscriptions
                    if let flags = report?.flaggedSubscriptions, !flags.isEmpty {
                        flaggedSection(flags: flags)
                    }

                    // Saving Tips
                    if let tips = report?.savingTips, !tips.isEmpty {
                        tipsSection(tips: tips)
                    }

                    // Ask AI Q&A Section
                    askAiSection
                }
            }
            .padding(.vertical, 12)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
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

    private var engineStatusPill: some View {
        HStack(spacing: 8) {
            Image(systemName: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(advisorService.isAppleIntelligenceAvailable ? .purple : .accentColor)

            Text("Powered by \(report?.engineLabel ?? advisorService.activeEngineLabel)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            if let generatedAt = report?.generatedAt {
                Text(generatedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(Capsule())
        .padding(.horizontal, 16)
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
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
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
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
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
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 16)
        }
    }

    private var whatIfEntryCard: some View {
        Button {
            showingSimulator = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.green.opacity(0.16))
                        .frame(width: 42, height: 42)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.green)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("What-If Cancel Simulator")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)

                    if simulatedCancelIDs.isEmpty {
                        Text("Simulate cancelling subscriptions to preview savings")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Simulating \(simulatedCancelIDs.count) cut · Saves \(whatIfResult.yearlySavings.formatted(.currency(code: defaultCurrency)))/yr")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    private func flaggedSection(flags: [AiSubscriptionFlag]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Flagged Subscriptions")
                .font(.headline)
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                ForEach(Array(flags.enumerated()), id: \.element.id) { index, flag in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.orange.opacity(0.16))
                                .frame(width: 36, height: 36)
                            Image(systemName: flag.flagType.systemImage)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(flag.title)
                                    .font(.subheadline.weight(.semibold))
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
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if flag.yearlySavings > 0 {
                                Text("Potential savings: \(Decimal(flag.yearlySavings).formatted(.currency(code: defaultCurrency)))/yr")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .padding(14)

                    if index < flags.count - 1 {
                        Divider().padding(.leading, 62)
                    }
                }
            }
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
        }
    }

    private func tipsSection(tips: [AiSavingTip]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saving Tips")
                .font(.headline)
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                ForEach(Array(tips.enumerated()), id: \.element.id) { index, tip in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.accentColor.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: "lightbulb.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(tip.title)
                                .font(.subheadline.weight(.semibold))
                            Text(tip.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if tip.estimatedMonthlySavings > 0 {
                                Text("Est. \(Decimal(tip.estimatedMonthlySavings).formatted(.currency(code: defaultCurrency)))/mo savings")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .padding(14)

                    if index < tips.count - 1 {
                        Divider().padding(.leading, 62)
                    }
                }
            }
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
        }
    }

    private var askAiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ask About Your Spending")
                .font(.headline)
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    TextField("e.g. What is my most expensive bill?", text: $questionText)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onSubmit {
                            Task { await submitQuestion() }
                        }

                    Button {
                        Task { await submitQuestion() }
                    } label: {
                        if isAsking {
                            ProgressView()
                                .frame(width: 38, height: 38)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(questionText.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : Color.accentColor)
                        }
                    }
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
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                        }
                    }
                }

                ForEach(qaHistory) { qa in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(qa.question)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(qa.answer)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(nsColorOrUIColor: .systemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(14)
            .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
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
                                    .font(.title2.bold())
                                    .monospacedDigit()
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Yearly Savings")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(result.yearlySavings.formatted(.currency(code: defaultCurrency)))
                                    .font(.title2.bold())
                                    .monospacedDigit()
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
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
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
