//
//  InsightsView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData
import Charts

struct InsightsView: View {
    @Query private var payables: [Payable]
    @Query private var categories: [Category]

    var embedInNavigationStack: Bool = true

    private var activePayables: [Payable] {
        payables.filter { !$0.isPaused && !$0.isFinished }
    }

    private var totalMonthlySpend: Decimal {
        activePayables.reduce(Decimal(0)) { $0 + $1.monthlyEquivalentAmount }
    }

    private var categorySpendBreakdown: [(name: String, amount: Double, color: Color, percentage: Double)] {
        let total = (totalMonthlySpend as NSDecimalNumber).doubleValue
        guard total > 0 else { return [] }

        var spendMap: [String: (amount: Double, color: Color)] = [:]

        for payable in activePayables {
            let catName = payable.category?.name ?? "Uncategorized"
            let catColor = payable.category?.color ?? .gray
            let amount = (payable.monthlyEquivalentAmount as NSDecimalNumber).doubleValue

            if let existing = spendMap[catName] {
                spendMap[catName] = (amount: existing.amount + amount, color: existing.color)
            } else {
                spendMap[catName] = (amount: amount, color: catColor)
            }
        }

        return spendMap.map { (name, tuple) in
            let pct = (tuple.amount / total) * 100
            return (name: name, amount: tuple.amount, color: tuple.color, percentage: pct)
        }.sorted { $0.amount > $1.amount }
    }

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    insightsScrollContent
                }
            } else {
                insightsScrollContent
            }
        }
    }

    private var insightsScrollContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Header Total Card
                totalSpendCard

                if activePayables.isEmpty {
                    ContentUnavailableView(
                        "No Data Available",
                        systemImage: "chart.pie",
                        description: Text("Add active payables to see spending insights.")
                    )
                    .padding(.top, 40)
                } else {
                    // Category Distribution Chart
                    categoryPieChartSection

                    // Category Spending Breakdown List
                    categoryListBreakdownSection

                    // Cycle Breakdown Card
                    billingCycleBreakdownSection
                }
            }
            .padding(.vertical)
        }
        .background(Color(nsColorOrUIColor: .systemGroupedBackground))
        .navigationTitle("Insights")
    }

    // MARK: - Subviews

    private var totalSpendCard: some View {
        VStack(spacing: 8) {
            Text("Total Monthly Expenditure")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text(totalMonthlySpend.formatted(.currency(code: "USD")))
                .font(.system(size: 34, weight: .bold, design: .rounded))

            Text("Based on \(activePayables.count) active subscriptions & bills")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }

    private var categoryPieChartSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Spend by Category")
                .font(.headline)

            Chart(categorySpendBreakdown, id: \.name) { item in
                SectorMark(
                    angle: .value("Amount", item.amount),
                    innerRadius: .ratio(0.55),
                    angularInset: 1.5
                )
                .cornerRadius(4)
                .foregroundStyle(item.color)
            }
            .frame(height: 220)
        }
        .padding()
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }

    private var categoryListBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Category Breakdown")
                .font(.headline)

            VStack(spacing: 12) {
                ForEach(categorySpendBreakdown, id: \.name) { item in
                    VStack(spacing: 6) {
                        HStack {
                            Circle()
                                .fill(item.color)
                                .frame(width: 10, height: 10)

                            Text(item.name)
                                .font(.subheadline.weight(.medium))

                            Spacer()

                            Text(Decimal(item.amount).formatted(.currency(code: "USD")) + "/mo")
                                .font(.subheadline.bold())

                            Text(String(format: "(%.0f%%)", item.percentage))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ProgressView(value: item.percentage, total: 100)
                            .tint(item.color)
                    }
                }
            }
        }
        .padding()
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }

    private var billingCycleBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Spend by Cycle")
                .font(.headline)

            VStack(spacing: 10) {
                ForEach(BillingCycle.allCases) { cycle in
                    let count = activePayables.filter { $0.billingCycle == cycle }.count
                    let spend = activePayables
                        .filter { $0.billingCycle == cycle }
                        .reduce(Decimal(0)) { $0 + $1.monthlyEquivalentAmount }

                    HStack {
                        Label(cycle.displayName, systemImage: cycle.systemImageName)
                            .font(.subheadline)
                        Spacer()
                        Text("\(count) items")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(spend.formatted(.currency(code: "USD")) + "/mo")
                            .font(.subheadline.bold())
                    }
                    if cycle != BillingCycle.allCases.last {
                        Divider()
                    }
                }
            }
        }
        .padding()
        .background(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }
}
