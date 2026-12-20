//
//  AiSavingsAdvisorService.swift
//  Payables
//
//  On-device AI Savings Advisor powered by Apple Intelligence (FoundationModels)
//  with a deterministic on-device fallback for unsupported devices / simulators.
//

import Foundation
import Observation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Advisor Domain Models

enum AiFlagType: String, Codable, CaseIterable {
    case overlap = "Overlap"
    case highCost = "High Cost"
    case priceHike = "Price Hike"
    case review = "Consider Cutting"

    var systemImage: String {
        switch self {
        case .overlap: return "square.on.square"
        case .highCost: return "dollarsign.circle.fill"
        case .priceHike: return "chart.line.uptrend.xyaxis"
        case .review: return "scissors"
        }
    }
}

struct AiSubscriptionFlag: Codable, Identifiable, Hashable {
    var id: String { "\(payableId)-\(flagType.rawValue)-\(title)" }
    let payableId: String
    let title: String
    let reason: String
    let flagType: AiFlagType
    let monthlySavings: Double
    let yearlySavings: Double
}

struct AiSavingTip: Codable, Identifiable, Hashable {
    var id: String { "\(title)-\(detail.prefix(24))" }
    let title: String
    let detail: String
    let estimatedMonthlySavings: Double
}

struct AiAdvisorReport: Codable {
    let generatedAt: Date
    let engineLabel: String
    let mainCurrency: String
    let executiveSummary: String
    let spendingVerdict: String
    let flaggedSubscriptions: [AiSubscriptionFlag]
    let savingTips: [AiSavingTip]
    let potentialMonthlySavings: Double
    let potentialYearlySavings: Double
}

struct WhatIfSavingsResult {
    let selectedIDs: Set<UUID>
    let currentMonthlyTotal: Decimal
    let projectedMonthlyTotal: Decimal
    let monthlySavings: Decimal
    let yearlySavings: Decimal
    let percentReduction: Double
}

struct AiQuestionAnswer: Identifiable {
    let id = UUID()
    let question: String
    let answer: String
    let engineLabel: String
}

// MARK: - Apple Intelligence Generable Schemas

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct GeneratedAdvisorOutput {
    @Guide(description: "Concise 2-sentence executive summary of the user's recurring spending.")
    var executiveSummary: String

    @Guide(description: "Short 2-4 word spending verdict such as Lean, Balanced, Elevated, or Heavy.")
    var spendingVerdict: String

    @Guide(description: "Up to 3 actionable saving tips tailored to the user's subscriptions.")
    var tips: [GeneratedSavingTip]
}

@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct GeneratedSavingTip {
    @Guide(description: "Short tip title, 3-6 words")
    var title: String

    @Guide(description: "1-2 sentence practical saving recommendation")
    var detail: String

    @Guide(description: "Estimated monthly savings in the user's main currency")
    var estimatedMonthlySavings: Double
}
#endif

// MARK: - AI Savings Advisor Service

@Observable
@MainActor
final class AiSavingsAdvisorService {
    static let shared = AiSavingsAdvisorService()

    private let cacheKey = "payables_ai_advisor_cached_report_v1"

    var isAppleIntelligenceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return true
            }
        }
        #endif
        return false
    }

    var activeEngineLabel: String {
        isAppleIntelligenceAvailable ? "Apple Intelligence" : "On-Device Analysis"
    }

    private init() {}

    // MARK: - Report Caching

    func loadCachedReport(for mainCurrency: String) -> AiAdvisorReport? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let decoded = try? JSONDecoder().decode(AiAdvisorReport.self, from: data),
              decoded.mainCurrency == mainCurrency else {
            return nil
        }
        return decoded
    }

    private func saveCachedReport(_ report: AiAdvisorReport) {
        if let data = try? JSONEncoder().encode(report) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    // MARK: - Report Generation

    func generateReport(
        activePayables: [Payable],
        mainCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) async -> AiAdvisorReport {
        // Compute deterministic flags (overlaps & high-cost items) first so savings math is always exact
        let flags = computeDeterministicFlags(activePayables: activePayables, mainCurrency: mainCurrency, rateTable: rateTable)
        let totalMonthly = activePayables.reduce(Decimal(0)) {
            $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
        }
        let totalMonthlyDouble = (totalMonthly as NSDecimalNumber).doubleValue
        let potentialMonthly = flags.reduce(0.0) { $0 + $1.monthlySavings }
        let potentialYearly = potentialMonthly * 12.0

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability {
            do {
                let summaryLines = activePayables.prefix(15).map { payable -> String in
                    let monthly = payable.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0
                    let cat = payable.category?.name ?? "Uncategorized"
                    return "- \(payable.title): \(monthly.formatted(.currency(code: mainCurrency)))/mo (\(payable.billingCycle.displayName), \(cat))"
                }.joined(separator: "\n")

                let prompt = """
                Analyze these active subscriptions totaling \(totalMonthly.formatted(.currency(code: mainCurrency)))/month in \(mainCurrency):
                \(summaryLines)
                Provide a clear executive summary, a short spending verdict, and up to 3 practical saving tips.
                """

                let session = LanguageModelSession(
                    instructions: "You are a concise, privacy-first personal finance advisor inside a subscription tracker app."
                )
                let response = try await session.respond(to: prompt, generating: GeneratedAdvisorOutput.self)
                let generated = response.content

                let tips = generated.tips.map {
                    AiSavingTip(
                        title: $0.title,
                        detail: $0.detail,
                        estimatedMonthlySavings: max(0, $0.estimatedMonthlySavings)
                    )
                }

                let report = AiAdvisorReport(
                    generatedAt: Date(),
                    engineLabel: "Apple Intelligence",
                    mainCurrency: mainCurrency,
                    executiveSummary: generated.executiveSummary,
                    spendingVerdict: generated.spendingVerdict,
                    flaggedSubscriptions: flags,
                    savingTips: tips.isEmpty ? buildHeuristicTips(activePayables: activePayables, mainCurrency: mainCurrency, rateTable: rateTable) : tips,
                    potentialMonthlySavings: potentialMonthly,
                    potentialYearlySavings: potentialYearly
                )
                saveCachedReport(report)
                return report
            } catch {
                // Fall back cleanly to on-device deterministic analysis
            }
        }
        #endif

        // Deterministic On-Device Analysis Fallback
        let verdict: String
        if totalMonthlyDouble < 50 {
            verdict = "Lean"
        } else if totalMonthlyDouble < 150 {
            verdict = "Balanced"
        } else if totalMonthlyDouble < 300 {
            verdict = "Elevated"
        } else {
            verdict = "Heavy"
        }

        let formattedMonthly = totalMonthly.formatted(.currency(code: mainCurrency))
        let formattedYearly = (totalMonthly * 12).formatted(.currency(code: mainCurrency))
        let executiveSummary: String
        if flags.isEmpty {
            executiveSummary = "You have \(activePayables.count) active payables totaling \(formattedMonthly)/mo (\(formattedYearly)/yr). Your recurring commitments look streamlined with no obvious overlaps."
        } else {
            let formattedPotential = Decimal(potentialYearly).formatted(.currency(code: mainCurrency))
            executiveSummary = "You spend \(formattedMonthly)/mo (\(formattedYearly)/yr) across \(activePayables.count) active payables. Reviewing \(flags.count) flagged item\(flags.count == 1 ? "" : "s") could save up to \(formattedPotential)/year."
        }

        let report = AiAdvisorReport(
            generatedAt: Date(),
            engineLabel: "On-Device Analysis",
            mainCurrency: mainCurrency,
            executiveSummary: executiveSummary,
            spendingVerdict: verdict,
            flaggedSubscriptions: flags,
            savingTips: buildHeuristicTips(activePayables: activePayables, mainCurrency: mainCurrency, rateTable: rateTable),
            potentialMonthlySavings: potentialMonthly,
            potentialYearlySavings: potentialYearly
        )
        saveCachedReport(report)
        return report
    }

    // MARK: - Ask AI Q&A

    func answerQuestion(
        _ question: String,
        activePayables: [Payable],
        mainCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) async -> AiQuestionAnswer {
        let totalMonthly = activePayables.reduce(Decimal(0)) {
            $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability {
            do {
                let contextLines = activePayables.prefix(15).map { payable -> String in
                    let monthly = payable.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0
                    return "- \(payable.title): \(monthly.formatted(.currency(code: mainCurrency)))/mo, \(payable.billingCycle.displayName), due \(payable.relativeDueDateString), category: \(payable.category?.name ?? "None")"
                }.joined(separator: "\n")

                let prompt = """
                User's active payables (total \(totalMonthly.formatted(.currency(code: mainCurrency)))/mo in \(mainCurrency)):
                \(contextLines)

                Question: \(question)
                Answer concisely in 2-4 sentences using exact figures from the list above.
                """

                let session = LanguageModelSession(
                    instructions: "You are a helpful, concise personal finance assistant inside the Payables app."
                )
                let response = try await session.respond(to: prompt)
                return AiQuestionAnswer(
                    question: question,
                    answer: response.content,
                    engineLabel: "Apple Intelligence"
                )
            } catch {
                // Fall back cleanly
            }
        }
        #endif

        // Deterministic Q&A Fallback
        let q = question.lowercased()
        let answer: String
        if activePayables.isEmpty {
            answer = "You don't have any active payables yet. Add subscriptions or bills to get personalized spending answers."
        } else if q.contains("expensive") || q.contains("highest") || q.contains("most") {
            let sorted = activePayables.sorted {
                ($0.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) >
                    ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
            }
            let top = sorted.prefix(3).map {
                "\($0.title) (\(($0.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0).formatted(.currency(code: mainCurrency)))/mo)"
            }.joined(separator: ", ")
            answer = "Your highest monthly commitments are: \(top)."
        } else if q.contains("year") || q.contains("annual") {
            let yearly = (totalMonthly * 12).formatted(.currency(code: mainCurrency))
            answer = "At your current pace, your \(activePayables.count) active payables total \(yearly) per year (\(totalMonthly.formatted(.currency(code: mainCurrency)))/month)."
        } else if q.contains("save") || q.contains("cut") || q.contains("cancel") {
            let sorted = activePayables.sorted {
                ($0.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) >
                    ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
            }
            if let biggest = sorted.first {
                let annual = ((biggest.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) * 12).formatted(.currency(code: mainCurrency))
                answer = "Cancelling or downgrading \(biggest.title) alone would save \(annual)/year. Try the What-If Simulator below to test combinations."
            } else {
                answer = "Use the What-If Simulator below to see how much you can save by cancelling or pausing subscriptions."
            }
        } else {
            let formattedMonthly = totalMonthly.formatted(.currency(code: mainCurrency))
            let dueSoon = activePayables.filter { $0.isDueThisWeek() }.count
            answer = "You currently have \(activePayables.count) active payables totaling \(formattedMonthly)/month, with \(dueSoon) due this week."
        }

        return AiQuestionAnswer(question: question, answer: answer, engineLabel: "On-Device Analysis")
    }

    // MARK: - What-If Simulator Math

    static func calculateWhatIfSavings(
        activePayables: [Payable],
        selectedIDs: Set<UUID>,
        mainCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> WhatIfSavingsResult {
        let currentMonthly = activePayables.reduce(Decimal(0)) {
            $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
        }
        let savedMonthly = activePayables
            .filter { selectedIDs.contains($0.id) }
            .reduce(Decimal(0)) {
                $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
            }
        let projectedMonthly = max(Decimal(0), currentMonthly - savedMonthly)
        let currentDouble = (currentMonthly as NSDecimalNumber).doubleValue
        let savedDouble = (savedMonthly as NSDecimalNumber).doubleValue
        let pct = currentDouble > 0 ? (savedDouble / currentDouble) * 100.0 : 0.0

        return WhatIfSavingsResult(
            selectedIDs: selectedIDs,
            currentMonthlyTotal: currentMonthly,
            projectedMonthlyTotal: projectedMonthly,
            monthlySavings: savedMonthly,
            yearlySavings: savedMonthly * 12,
            percentReduction: pct
        )
    }

    // MARK: - Heuristic Flagging & Tips

    private func computeDeterministicFlags(
        activePayables: [Payable],
        mainCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> [AiSubscriptionFlag] {
        guard !activePayables.isEmpty else { return [] }
        var flags: [AiSubscriptionFlag] = []
        var flaggedIDs = Set<UUID>()

        let totalMonthly = activePayables.reduce(Decimal(0)) {
            $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
        }
        let totalDouble = (totalMonthly as NSDecimalNumber).doubleValue

        // 1. Category Overlap Detection (e.g., multiple Entertainment / Streaming / Cloud items)
        let grouped = Dictionary(grouping: activePayables) { $0.category?.name ?? "" }
        for (catName, items) in grouped where !catName.isEmpty && items.count >= 2 {
            let sorted = items.sorted {
                ($0.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) >
                    ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
            }
            if let candidate = sorted.last {
                let monthly = ((candidate.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) as NSDecimalNumber).doubleValue
                if monthly > 0 && !flaggedIDs.contains(candidate.id) {
                    flaggedIDs.insert(candidate.id)
                    flags.append(AiSubscriptionFlag(
                        payableId: candidate.id.uuidString,
                        title: candidate.title,
                        reason: "Overlaps with \(items.count - 1) other active item\(items.count - 1 == 1 ? "" : "s") in \(catName).",
                        flagType: .overlap,
                        monthlySavings: monthly,
                        yearlySavings: monthly * 12
                    ))
                }
            }
        }

        // 2. High-Cost Commitment (> 30% of total monthly spend and >= 20/mo)
        for payable in activePayables where !flaggedIDs.contains(payable.id) {
            let monthly = ((payable.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) as NSDecimalNumber).doubleValue
            if totalDouble > 0 && (monthly / totalDouble) >= 0.30 && monthly >= 20 {
                flaggedIDs.insert(payable.id)
                let pct = Int((monthly / totalDouble) * 100)
                flags.append(AiSubscriptionFlag(
                    payableId: payable.id.uuidString,
                    title: payable.title,
                    reason: "Accounts for \(pct)% of your total monthly recurring spend.",
                    flagType: .highCost,
                    monthlySavings: monthly * 0.25,
                    yearlySavings: monthly * 0.25 * 12
                ))
            }
        }

        return Array(flags.prefix(5))
    }

    private func buildHeuristicTips(
        activePayables: [Payable],
        mainCurrency: String,
        rateTable: CachedExchangeRateTable? = nil
    ) -> [AiSavingTip] {
        var tips: [AiSavingTip] = []

        let monthlyItems = activePayables.filter { $0.billingCycle == .monthly && $0.isRecurring }
        if !monthlyItems.isEmpty {
            let monthlySum = monthlyItems.reduce(Decimal(0)) {
                $0 + ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
            }
            let estSwitchSavings = ((monthlySum as NSDecimalNumber).doubleValue) * 0.15
            tips.append(AiSavingTip(
                title: "Switch Top Monthly Plans to Annual",
                detail: "You have \(monthlyItems.count) monthly subscriptions. Moving key services to annual billing typically saves 15–20%.",
                estimatedMonthlySavings: estSwitchSavings
            ))
        }

        let pausedCandidate = activePayables.max {
            ($0.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) <
                ($1.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0)
        }
        if let top = pausedCandidate {
            let monthly = ((top.convertedMonthlyEquivalentIfAvailable(targetCurrency: mainCurrency, rateTable: rateTable) ?? 0) as NSDecimalNumber).doubleValue
            tips.append(AiSavingTip(
                title: "Audit Your Top Expense",
                detail: "\(top.title) is your largest recurring commitment. Check for lower tiers, family sharing, or promotional retention rates.",
                estimatedMonthlySavings: monthly * 0.20
            ))
        }

        if tips.isEmpty {
            tips.append(AiSavingTip(
                title: "Review Upcoming Renewals",
                detail: "Enable due-date reminders in Settings so you can cancel unused trials before they auto-renew.",
                estimatedMonthlySavings: 0
            ))
        }

        return tips
    }
}
