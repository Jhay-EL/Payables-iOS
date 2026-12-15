//
//  CurrencySettingsView.swift
//  Payables
//
//  Dedicated Currency settings page with search.
//

import SwiftUI

struct CurrencyOption: Identifiable, Hashable {
    let code: String
    let name: String
    let symbol: String

    var id: String { code }

    static let supported: [CurrencyOption] = [
        CurrencyOption(code: "USD", name: "US Dollar", symbol: "$"),
        CurrencyOption(code: "EUR", name: "Euro", symbol: "€"),
        CurrencyOption(code: "GBP", name: "British Pound", symbol: "£"),
        CurrencyOption(code: "CAD", name: "Canadian Dollar", symbol: "CA$"),
        CurrencyOption(code: "AUD", name: "Australian Dollar", symbol: "A$"),
        CurrencyOption(code: "JPY", name: "Japanese Yen", symbol: "¥"),
        CurrencyOption(code: "CHF", name: "Swiss Franc", symbol: "CHF"),
        CurrencyOption(code: "INR", name: "Indian Rupee", symbol: "₹")
    ]

    static func displayLabel(for code: String) -> String {
        if let match = supported.first(where: { $0.code == code }) {
            return "\(match.code) — \(match.name)"
        }
        return code
    }
}

struct CurrencySettingsView: View {
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var searchText = ""

    private var filteredCurrencies: [CurrencyOption] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return CurrencyOption.supported }
        return CurrencyOption.supported.filter {
            $0.code.lowercased().contains(query) ||
            $0.name.lowercased().contains(query) ||
            $0.symbol.lowercased().contains(query)
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(filteredCurrencies) { option in
                    Button {
                        defaultCurrency = option.code
                    } label: {
                        HStack(spacing: 12) {
                            Text(option.symbol)
                                .font(.headline)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 40, height: 34)
                                .background(Color.accentColor.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.code)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(option.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if defaultCurrency == option.code {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("All Currencies")
            } footer: {
                Text("Choose the default currency used for totals, forecasts, and multi-currency conversions.")
            }
        }
        .searchable(text: $searchText, prompt: "Search currency...")
        .navigationTitle("Currency")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
