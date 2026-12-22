//
//  CurrencySettingsView.swift
//  Payables
//
//  Dedicated Currency settings page with search and live exchange rate controls.
//

import SwiftUI
import SwiftData

public struct CurrencyOption: Identifiable, Hashable, Sendable {
    public let code: String
    public let name: String
    public let symbol: String

    public var id: String { code }

    public init(code: String, name: String, symbol: String) {
        self.code = code
        self.name = name
        self.symbol = symbol
    }

    /// All 33 ISO-4217 currencies supported by FreecurrencyAPI v1,
    /// matching Android Payables' `CurrencyList.kt` order and names with disambiguated dollar badges.
    public nonisolated static let supported: [CurrencyOption] = [
        CurrencyOption(code: "USD", name: "United States Dollar", symbol: "$"),
        CurrencyOption(code: "EUR", name: "Euro", symbol: "€"),
        CurrencyOption(code: "JPY", name: "Japanese Yen", symbol: "¥"),
        CurrencyOption(code: "GBP", name: "British Pound", symbol: "£"),
        CurrencyOption(code: "AUD", name: "Australian Dollar", symbol: "A$"),
        CurrencyOption(code: "CAD", name: "Canadian Dollar", symbol: "CA$"),
        CurrencyOption(code: "CHF", name: "Swiss Franc", symbol: "CHF"),
        CurrencyOption(code: "CNY", name: "Chinese Yuan", symbol: "¥"),
        CurrencyOption(code: "HKD", name: "Hong Kong Dollar", symbol: "HK$"),
        CurrencyOption(code: "NZD", name: "New Zealand Dollar", symbol: "NZ$"),
        CurrencyOption(code: "SEK", name: "Swedish Krona", symbol: "kr"),
        CurrencyOption(code: "KRW", name: "South Korean Won", symbol: "₩"),
        CurrencyOption(code: "SGD", name: "Singapore Dollar", symbol: "S$"),
        CurrencyOption(code: "NOK", name: "Norwegian Krone", symbol: "kr"),
        CurrencyOption(code: "MXN", name: "Mexican Peso", symbol: "MX$"),
        CurrencyOption(code: "INR", name: "Indian Rupee", symbol: "₹"),
        CurrencyOption(code: "RUB", name: "Russian Ruble", symbol: "₽"),
        CurrencyOption(code: "ZAR", name: "South African Rand", symbol: "R"),
        CurrencyOption(code: "TRY", name: "Turkish Lira", symbol: "₺"),
        CurrencyOption(code: "BRL", name: "Brazilian Real", symbol: "R$"),
        CurrencyOption(code: "DKK", name: "Danish Krone", symbol: "kr"),
        CurrencyOption(code: "PLN", name: "Polish Zloty", symbol: "zł"),
        CurrencyOption(code: "THB", name: "Thai Baht", symbol: "฿"),
        CurrencyOption(code: "IDR", name: "Indonesian Rupiah", symbol: "Rp"),
        CurrencyOption(code: "HUF", name: "Hungarian Forint", symbol: "Ft"),
        CurrencyOption(code: "CZK", name: "Czech Koruna", symbol: "Kč"),
        CurrencyOption(code: "ILS", name: "Israeli New Shekel", symbol: "₪"),
        CurrencyOption(code: "MYR", name: "Malaysian Ringgit", symbol: "RM"),
        CurrencyOption(code: "PHP", name: "Philippine Peso", symbol: "₱"),
        CurrencyOption(code: "RON", name: "Romanian Leu", symbol: "lei"),
        CurrencyOption(code: "BGN", name: "Bulgarian Lev", symbol: "лв"),
        CurrencyOption(code: "HRK", name: "Croatian Kuna", symbol: "kn"),
        CurrencyOption(code: "ISK", name: "Icelandic Króna", symbol: "kr")
    ]

    public nonisolated static let supportedCodes: Set<String> = Set(supported.map(\.code))

    public nonisolated static func isSupported(_ code: String) -> Bool {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return supportedCodes.contains(normalized)
    }

    public nonisolated static func find(code: String) -> CurrencyOption? {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return supported.first { $0.code == normalized }
    }

    public nonisolated static func search(_ query: String) -> [CurrencyOption] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return supported }
        return supported.filter {
            $0.code.lowercased().contains(q) ||
            $0.name.lowercased().contains(q) ||
            $0.symbol.lowercased().contains(q)
        }
    }

    public nonisolated static func displayLabel(for code: String) -> String {
        if let match = find(code: code) {
            return "\(match.code) — \(match.name)"
        }
        return code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Detects the device region's ISO-4217 currency code if supported by Payables,
    /// falling back to `"USD"` when the region has no currency or uses an unsupported code.
    public nonisolated static func detectedRegionalCurrencyCode(locale: Locale = .current) -> String {
        if let code = locale.currency?.identifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased(),
           isSupported(code) {
            return code
        }
        return "USD"
    }

    /// Sets `"defaultCurrency"` in `UserDefaults` on first launch based on the device's region.
    /// Does nothing if a default currency has already been saved (preserving user choices).
    public nonisolated static func seedDefaultCurrencyFromRegionIfNeeded(
        userDefaults: UserDefaults = .standard,
        locale: Locale = .current
    ) {
        let key = "defaultCurrency"
        if let existing = userDefaults.string(forKey: key)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return
        }
        userDefaults.set(detectedRegionalCurrencyCode(locale: locale), forKey: key)
    }
}

struct CurrencySettingsView: View {
    @Environment(\.appAppearance) private var appearance
    @Environment(\.modelContext) private var modelContext
    @Query private var allPayables: [Payable]
    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage(CurrencyExchangeProvider.storageKey)
    private var currencyExchangeProviderRaw: String = CurrencyExchangeProvider.frankfurter.rawValue
    @State private var exchangeService = CurrencyExchangeService.shared
    @State private var searchText = ""

    private var activeExchangeProvider: CurrencyExchangeProvider {
        CurrencyExchangeProvider(rawValue: currencyExchangeProviderRaw) ?? .frankfurter
    }

    private var filteredCurrencies: [CurrencyOption] {
        CurrencyOption.search(searchText)
    }

    private func hasForeignPayables(for mainCurrency: String) -> Bool {
        let normalizedMain = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return allPayables.contains {
            $0.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != normalizedMain
        }
    }

    var body: some View {
        List {
            Section {
                if filteredCurrencies.isEmpty {
                    ContentUnavailableView(
                        "No currencies found",
                        systemImage: "magnifyingglass",
                        description: Text("Try searching by code, name, or symbol")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredCurrencies) { option in
                        Button {
                            selectCurrency(option)
                        } label: {
                            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                                NativeTextBadge(
                                    text: option.symbol,
                                    tint: .blue,
                                    useAppAccent: true
                                )

                                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                                    Text(option.code)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(option.name)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .nativeSeparatorAlignedToText()

                                Spacer()

                                if defaultCurrency.uppercased() == option.code {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(appearance.effectiveAccentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .appRowDensity()
                    }
                }
            } header: {
                Text("All Currencies (\(CurrencyOption.supported.count))")
            } footer: {
                Text("Choose the default currency used for totals, forecasts, and multi-currency conversions.")
            }
            .nativeAdaptiveRowBackground()

            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                exchangeRatesSection
            }
        }
        .nativeGroupedListStyle()
        .adaptiveSearchable(text: $searchText, prompt: "Search currency…")
        .navigationTitle("Currency")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var exchangeRatesSection: some View {
        Section {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(systemName: "arrow.triangle.2.circlepath.circle.fill", tint: .green)

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text(exchangeService.lastSource?.label(forPreferred: activeExchangeProvider) ?? "Rates not fetched yet")
                        .font(.body)
                        .foregroundStyle(.primary)

                    if let lastUpdated = exchangeService.lastUpdated {
                        Text("Base \(exchangeService.cachedBaseCurrency ?? defaultCurrency) · Updated \(lastUpdated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Tap Refresh to download live rates for \(defaultCurrency)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                Button {
                    Task {
                        _ = await exchangeService.refreshRates(baseCurrency: defaultCurrency)
                        WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
                    }
                } label: {
                    if exchangeService.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(exchangeService.isRefreshing)
                .accessibilityLabel("Refresh exchange rates")
            }
            .appRowDensity()

            if exchangeService.lastRefreshWasThrottled {
                Text("Rates were updated less than 5 minutes ago.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let error = exchangeService.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            NavigationLink {
                CurrencyExchangeSettingsView()
            } label: {
                HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: activeExchangeProvider.iconName, tint: .teal)

                    Text("Rate Source")
                        .font(.body)
                        .foregroundStyle(.primary)
                        .nativeSeparatorAlignedToText()

                    Spacer(minLength: 8)

                    Text(activeExchangeProvider.displayName)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
            .appRowDensity()
        } header: {
            Text("Exchange Rates")
        } footer: {
            Text("Rates refresh relative to \(defaultCurrency) via \(activeExchangeProvider.displayName) with automatic fallbacks, cached for 48 hours.")
        }
        .nativeAdaptiveRowBackground()
    }

    private func selectCurrency(_ option: CurrencyOption) {
        guard CurrencyOption.isSupported(option.code) else { return }
        defaultCurrency = option.code
        let hasForeign = hasForeignPayables(for: option.code)
        Task {
            await exchangeService.handleDefaultCurrencyChanged(
                to: option.code,
                hasForeignPayables: hasForeign
            )
            WidgetSyncCoordinator.shared.syncNow(modelContext: modelContext)
        }
    }
}
