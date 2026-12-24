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
    var onAddPayable: (() -> Void)? = nil
    var onAddCategory: (() -> Void)? = nil

    @State private var advisorService = AiSavingsAdvisorService.shared
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var report: AiAdvisorReport?
    @State private var isAnalyzing = false
    @State private var showingSimulator = false
    @State private var simulatedCancelIDs: Set<UUID> = []

    @State private var isAsking = false
    @State private var qaHistory: [AiQuestionAnswer] = []
    #if os(macOS)
    @State private var macCommands = MacAppCommandCoordinator.shared
    #endif

    /// Precomputes monthly equivalents once (O(N)) before sorting to avoid O(N log N) FX lookups.
    private var activePayables: [Payable] {
        let rateTable = exchangeService.rateTable
        let currency = defaultCurrency
        let weighted: [(payable: Payable, monthly: Decimal)] = allPayables.compactMap { payable in
            guard payable.isActive else { return nil }
            let monthly = payable.convertedMonthlyEquivalentIfAvailable(
                targetCurrency: currency,
                rateTable: rateTable
            ) ?? 0
            return (payable, monthly)
        }
        return weighted
            .sorted { $0.monthly > $1.monthly }
            .map(\.payable)
    }

    private var whatIfResult: WhatIfSavingsResult {
        AiSavingsAdvisorService.calculateWhatIfSavings(
            activePayables: activePayables,
            selectedIDs: simulatedCancelIDs,
            mainCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable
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
                defaultCurrency: defaultCurrency,
                rateTable: exchangeService.rateTable
            )
            .macOSSheetFrame(minWidth: 520, idealWidth: 560, minHeight: 460, idealHeight: 540)
        }
        #if os(macOS)
        .onChange(of: macCommands.refreshTrigger) { _, _ in
            Task { await runAnalysis(forceRefresh: true) }
        }
        #endif
        .task {
            let currentActive = activePayables
            let fingerprint = AiSavingsAdvisorService.computePayablesFingerprint(
                activePayables: currentActive,
                mainCurrency: defaultCurrency
            )
            if report == nil {
                report = advisorService.loadCachedReport(for: defaultCurrency, expectedFingerprint: fingerprint)
            }
            if report == nil && !currentActive.isEmpty {
                await runAnalysis(forceRefresh: false)
            }
        }
    }

    private var advisorContent: some View {
        Group {
            #if os(macOS)
            macOSAdvisorContent
            #else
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
                    .nativeAdaptiveRowBackground()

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
            #endif
        }
        .navigationTitle("AI Savings Advisor")
        #if os(iOS)
        .navigationBarTitleDisplayMode(PadInterfaceHelper.isPad ? .inline : .large)
        #endif
        .toolbar {
            #if os(iOS)
            if let onAddPayable {
                ToolbarItem(placement: .primaryAction) {
                    SideBarAddControl(
                        onAddPayable: onAddPayable,
                        onAddCategory: onAddCategory
                    )
                }
                .preferVerticalBarAxis()

                if PadInterfaceHelper.isPad {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }
            }
            #endif

            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await runAnalysis(forceRefresh: true) }
                } label: {
                    if isAnalyzing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Refresh Analysis", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isAnalyzing || activePayables.isEmpty)
                .help("Refresh AI Analysis (⌘R)")
            }
            .preferVerticalBarAxis()
        }
    }

    #if os(macOS)
    private var macOSAdvisorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if activePayables.isEmpty {
                    ContentUnavailableView(
                        "No Active Payables",
                        systemImage: "sparkles",
                        description: Text("Add subscriptions and recurring bills to unlock personalized savings advice.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                } else {
                    // Top row: Savings Potential hero + What-If Simulator card
                    HStack(alignment: .top, spacing: 18) {
                        summarySection
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)

                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 10) {
                                NativeIconBadge(systemName: "slider.horizontal.3", tint: .green, size: 36, cornerRadius: 9, symbolSize: 17)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("What-If Cancel Simulator")
                                        .font(.headline)
                                    Text(
                                        simulatedCancelIDs.isEmpty
                                            ? "Preview savings before you cancel"
                                            : "Simulating \(simulatedCancelIDs.count) cut\(simulatedCancelIDs.count == 1 ? "" : "s")"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }

                            if !simulatedCancelIDs.isEmpty {
                                Text("Saves \(whatIfResult.yearlySavings.formatted(.currency(code: defaultCurrency)))/yr")
                                    .appAmountFont(.title2, weight: .bold)
                                    .foregroundStyle(.green)
                            } else {
                                Text("Select active subscriptions to model your projected monthly and yearly spend.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Button {
                                showingSimulator = true
                            } label: {
                                Label("Open Simulator", systemImage: "slider.horizontal.3")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(18)
                        .frame(maxWidth: 320, alignment: .leading)
                        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                    }

                    // Middle 2-column row: Flagged Subscriptions + Saving Tips
                    let flags = report?.flaggedSubscriptions ?? []
                    let tips = report?.savingTips ?? []
                    if !flags.isEmpty || !tips.isEmpty {
                        HStack(alignment: .top, spacing: 18) {
                            if !flags.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    DesktopSectionHeader(title: "Flagged Subscriptions", count: flags.count)
                                    VStack(spacing: 0) {
                                        ForEach(Array(flags.enumerated()), id: \.element.id) { index, flag in
                                            HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                                                NativeIconBadge(systemName: flag.flagType.systemImage, tint: .orange)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack {
                                                        Text(flag.title)
                                                            .font(.body.weight(.medium))
                                                        Spacer()
                                                        Text(flag.flagType.rawValue)
                                                            .font(.caption2.bold())
                                                            .foregroundStyle(.white)
                                                            .padding(.horizontal, 8)
                                                            .padding(.vertical, 3)
                                                            .background(Color.orange, in: Capsule())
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
                                            }
                                            .padding(14)
                                            if index < flags.count - 1 {
                                                Divider().padding(.leading, 55)
                                            }
                                        }
                                    }
                                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                                }
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            }

                            if !tips.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    DesktopSectionHeader(title: "Saving Tips", count: tips.count)
                                    VStack(spacing: 0) {
                                        ForEach(Array(tips.enumerated()), id: \.element.id) { index, tip in
                                            HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                                                NativeIconBadge(systemName: "lightbulb.fill", tint: appearance.effectiveAccentColor)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(tip.title)
                                                        .font(.body.weight(.medium))
                                                    Text(tip.detail)
                                                        .font(.footnote)
                                                        .foregroundStyle(.secondary)
                                                    if tip.estimatedMonthlySavings > 0 {
                                                        Text("Est. \(Decimal(tip.estimatedMonthlySavings).formatted(.currency(code: defaultCurrency)))/mo savings")
                                                            .font(.footnote.weight(.medium))
                                                            .foregroundStyle(.green)
                                                    }
                                                }
                                            }
                                            .padding(14)
                                            if index < tips.count - 1 {
                                                Divider().padding(.leading, 55)
                                            }
                                        }
                                    }
                                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                                }
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                        }
                    }

                    // Bottom full-width Ask AI card
                    VStack(alignment: .leading, spacing: 12) {
                        DesktopSectionHeader(title: "Ask About Your Spending")
                        AskAiComposerView(
                            isAsking: isAsking,
                            qaHistory: qaHistory,
                            style: .macOSCard,
                            accentColor: appearance.effectiveAccentColor,
                            onSubmit: { query in
                                Task { await submitQuestion(query) }
                            }
                        )
                        .padding(16)
                        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                    }
                }

                engineStatusFooter
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(1040)
        }
        .background(AppCanvasBackdropView())
    }
    #endif

    // MARK: - Subviews

    private var engineStatusFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: advisorService.isAppleIntelligenceAvailable ? "apple.intelligence" : "cpu")
            Text(engineStatusText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var engineStatusText: String {
        let engine = report?.engineLabel ?? advisorService.activeEngineLabel
        guard let generatedAt = report?.generatedAt else {
            return "Powered by \(engine)"
        }
        let timestamp = Calendar.current.isDateInToday(generatedAt)
            ? generatedAt.formatted(date: .omitted, time: .shortened)
            : generatedAt.formatted(date: .abbreviated, time: .shortened)
        return "Powered by \(engine) · Updated \(timestamp)"
    }

    private func verdictBadgeTint(for verdict: String) -> Color {
        let lower = verdict.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("lean") || lower.contains("optim") || lower.contains("low") || lower.contains("great") {
            return .green
        }
        if lower.contains("high") || lower.contains("heavy") || lower.contains("bloated") || lower.contains("trim") {
            return .orange
        }
        return appearance.effectiveAccentColor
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
            let badgeTint = verdictBadgeTint(for: report.spendingVerdict)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    NativeIconBadge(
                        systemName: "sparkles",
                        tint: .purple,
                        size: 28,
                        cornerRadius: 7,
                        symbolSize: 13
                    )

                    Text("Savings Potential")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(report.spendingVerdict)
                        .font(.caption.bold())
                        .foregroundStyle(badgeTint.contrastingForegroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(badgeTint, in: Capsule())
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Decimal(report.potentialYearlySavings).formatted(.currency(code: defaultCurrency)))
                        .appAmountFont(.largeTitle, weight: .bold)
                        .foregroundStyle(.primary)
                    Text("/ year")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(report.executiveSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange, in: Capsule())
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
            AskAiComposerView(
                isAsking: isAsking,
                qaHistory: qaHistory,
                style: .iOSListRows,
                accentColor: appearance.effectiveAccentColor,
                onSubmit: { query in
                    Task { await submitQuestion(query) }
                }
            )
        }
    }

    // MARK: - Actions

    private func runAnalysis(forceRefresh: Bool = false) async {
        let currentActive = activePayables
        guard !isAnalyzing, !currentActive.isEmpty else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        report = await advisorService.generateReport(
            activePayables: currentActive,
            mainCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable,
            forceRefresh: forceRefresh
        )
    }

    private func submitQuestion(_ rawQuestion: String) async {
        let trimmed = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        let response = await advisorService.answerQuestion(
            trimmed,
            activePayables: activePayables,
            mainCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable
        )
        withAnimation {
            qaHistory.insert(response, at: 0)
        }
    }
}

// MARK: - Isolated Ask AI Composer (Prevents parent list re-sorts on keystrokes)

private struct AskAiComposerView: View {
    enum LayoutStyle {
        case iOSListRows
        case macOSCard
    }

    let isAsking: Bool
    let qaHistory: [AiQuestionAnswer]
    let style: LayoutStyle
    let accentColor: Color
    let onSubmit: (String) -> Void

    @State private var questionText = ""

    private let suggestedPrompts = ["Most expensive?", "Yearly total?", "Where can I save?"]

    private func triggerSubmit(_ text: String? = nil) {
        let candidate = (text ?? questionText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !isAsking else { return }
        questionText = ""
        onSubmit(candidate)
    }

    var body: some View {
        switch style {
        case .iOSListRows:
            HStack(spacing: 10) {
                TextField("e.g. What is my most expensive bill?", text: $questionText)
                    .textFieldStyle(.plain)
                    .onSubmit { triggerSubmit() }

                Button {
                    triggerSubmit()
                } label: {
                    if isAsking {
                        ProgressView()
                            .frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(questionText.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : accentColor)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isAsking || questionText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestedPrompts, id: \.self) { prompt in
                        Button(prompt) {
                            triggerSubmit(prompt)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor.contrastingForegroundColor)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(accentColor, in: Capsule())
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

        case .macOSCard:
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    TextField("e.g. What is my most expensive bill?", text: $questionText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { triggerSubmit() }

                    Button {
                        triggerSubmit()
                    } label: {
                        if isAsking {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Ask", systemImage: "arrow.up.circle.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isAsking || questionText.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                HStack(spacing: 8) {
                    ForEach(suggestedPrompts, id: \.self) { prompt in
                        Button(prompt) {
                            triggerSubmit(prompt)
                        }
                        .font(.caption.weight(.medium))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if !qaHistory.isEmpty {
                    Divider()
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
        }
    }
}

// MARK: - Interactive What-If Cancel Simulator Sheet

private struct WhatIfSimulatorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let activePayables: [Payable]
    @Binding var selectedIDs: Set<UUID>
    let defaultCurrency: String
    let rateTable: CachedExchangeRateTable?

    private var result: WhatIfSavingsResult {
        AiSavingsAdvisorService.calculateWhatIfSavings(
            activePayables: activePayables,
            selectedIDs: selectedIDs,
            mainCurrency: defaultCurrency,
            rateTable: rateTable
        )
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("What-If Simulator")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            simulatorListContent
                .listStyle(.inset)
                .scrollContentBackground(.hidden)

            Divider()

            HStack(spacing: 10) {
                if !selectedIDs.isEmpty {
                    Button("Reset") {
                        selectedIDs.removeAll()
                    }
                    .nativeSecondaryButton()
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        #else
        NavigationStack {
            simulatorListContent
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
        #endif
    }

    private var simulatorListContent: some View {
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

            Section {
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

                            if let monthly = payable.convertedMonthlyEquivalentIfAvailable(targetCurrency: defaultCurrency, rateTable: rateTable) {
                                Text(monthly.formatted(.currency(code: defaultCurrency)) + "/mo")
                                    .appAmountFont(.subheadline, weight: .semibold)
                                    .foregroundStyle(isSelected ? .green : .primary)
                            } else {
                                Text(payable.monthlyEquivalentAmount.formatted(.currency(code: payable.currencyCode)) + "/mo")
                                    .appAmountFont(.subheadline, weight: .semibold)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .desktopHoverCard(cornerRadius: 8)
                }
            } header: {
                #if os(macOS)
                Text("Select Subscriptions to Simulate Cancelling")
                #else
                Text("Tap Subscriptions to Simulate Cancelling")
                #endif
            }
        }
    }
}
