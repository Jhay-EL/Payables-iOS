//
//  PriceIncreaseTrackerService.swift
//  Payables
//
//  Scans public Google News RSS feeds for subscription price hikes scoped to each
//  payable's currency region, verified with Apple Intelligence (FoundationModels)
//  or on-device heuristics.
//

import Foundation
import Observation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Models

enum PriceIncreaseAnalysisMode: String, Codable {
    case appleIntelligence = "Apple Intelligence"
    case localHeuristic = "On-Device Heuristic"
}

struct RssNewsArticle: Sendable {
    let title: String
    let link: String
    let publishedAt: Date
    let sourceName: String
    let snippet: String
}

struct PriceIncreaseAlert: Codable, Identifiable, Hashable {
    let id: String
    let payableId: String
    let payableName: String
    let currentPrice: String
    let currentCurrency: String
    let billingCycle: String
    let headline: String
    let summary: String
    let sourceName: String
    let sourceUrl: String
    let publishedAt: Date
    let detectedNewPrice: String?
    let detectedCurrency: String?
    let effectiveDateText: String?
    let regionName: String
    let analysisMode: PriceIncreaseAnalysisMode
    let detectedAt: Date
    var isRead: Bool
    var isDismissed: Bool
}

struct PriceIncreaseScanResult {
    let scannedServicesCount: Int
    let newlyDiscoveredCount: Int
    let analysisMode: PriceIncreaseAnalysisMode
    let scannedAt: Date
}

// MARK: - Apple Intelligence Verification Schema

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct PriceHikeVerificationResult {
    @Guide(description: "True only if this news article confirms a real subscription price increase for this service.")
    var isRealPriceIncrease: Bool

    @Guide(description: "Concise 1-2 sentence summary of the price change for the user.")
    var summary: String

    @Guide(description: "New numeric price mentioned if clear, e.g. 22.99, otherwise empty string.")
    var detectedNewPrice: String

    @Guide(description: "Effective date text if mentioned, e.g. May 2026, otherwise empty string.")
    var effectiveDateText: String
}
#endif

// MARK: - Price Increase Tracker Service

@Observable
@MainActor
final class PriceIncreaseTrackerService {
    static let shared = PriceIncreaseTrackerService()

    private let alertsStorageKey = "payables_price_increase_alerts_v1"
    private let lastScanStorageKey = "payables_price_increase_last_scan_v1"

    var alerts: [PriceIncreaseAlert] = []
    var lastScanDate: Date? = nil
    var isScanning: Bool = false
    var scanProgressText: String = ""

    var activeAlerts: [PriceIncreaseAlert] {
        alerts.filter { !$0.isDismissed }
            .sorted { $0.publishedAt > $1.publishedAt }
    }

    var activeAlertCount: Int {
        activeAlerts.count
    }

    var activeAnalysisMode: PriceIncreaseAnalysisMode {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return .appleIntelligence
            }
        }
        #endif
        return .localHeuristic
    }

    private init() {
        loadFromStorage()
    }

    // MARK: - Persistence

    private func loadFromStorage() {
        if let data = UserDefaults.standard.data(forKey: alertsStorageKey),
           let decoded = try? JSONDecoder().decode([PriceIncreaseAlert].self, from: data) {
            alerts = decoded
        }
        let ts = UserDefaults.standard.double(forKey: lastScanStorageKey)
        if ts > 0 {
            lastScanDate = Date(timeIntervalSince1970: ts)
        }
    }

    private func saveToStorage() {
        if let data = try? JSONEncoder().encode(alerts) {
            UserDefaults.standard.set(data, forKey: alertsStorageKey)
        }
        if let lastScanDate {
            UserDefaults.standard.set(lastScanDate.timeIntervalSince1970, forKey: lastScanStorageKey)
        }
    }

    func markAllRead() {
        var changed = false
        for i in alerts.indices where !alerts[i].isRead {
            alerts[i].isRead = true
            changed = true
        }
        if changed { saveToStorage() }
    }

    func dismissAlert(id: String) {
        if let idx = alerts.firstIndex(where: { $0.id == id }) {
            alerts[idx].isDismissed = true
            saveToStorage()
        }
    }

    func clearAllAlerts() {
        alerts.removeAll()
        saveToStorage()
    }

    // MARK: - Scanning Engine

    func scan(payables: [Payable]) async -> PriceIncreaseScanResult {
        let mode = activeAnalysisMode
        let candidates = payables.filter { payable in
            payable.isActive && payable.isRecurring && !Self.isGenericPersonalBill(payable.title)
        }

        isScanning = true
        defer {
            isScanning = false
            scanProgressText = ""
        }

        var newlyDiscovered: [PriceIncreaseAlert] = []
        let existingKeys = Set(alerts.map { "\($0.payableId)|\($0.headline.lowercased())" })

        for (index, payable) in candidates.enumerated() {
            let serviceName = Self.cleanServiceName(payable.title)
            guard serviceName.count >= 2 else { continue }
            scanProgressText = "Checking \(serviceName) (\(index + 1)/\(candidates.count))…"

            let region = Self.regionProfile(for: payable.currencyCode)
            let articles = await fetchNewsArticles(serviceName: serviceName, region: region)

            for article in articles.prefix(2) {
                let dedupKey = "\(payable.id.uuidString)|\(article.title.lowercased())"
                if existingKeys.contains(dedupKey) { continue }

                if let alert = await evaluateArticle(
                    article,
                    payable: payable,
                    serviceName: serviceName,
                    regionName: region.regionName,
                    mode: mode
                ) {
                    newlyDiscovered.append(alert)
                    break // At most one top alert per service per scan
                }
            }
        }

        if !newlyDiscovered.isEmpty {
            alerts.insert(contentsOf: newlyDiscovered, at: 0)
        }
        let now = Date()
        lastScanDate = now
        saveToStorage()

        return PriceIncreaseScanResult(
            scannedServicesCount: candidates.count,
            newlyDiscoveredCount: newlyDiscovered.count,
            analysisMode: mode,
            scannedAt: now
        )
    }

    // MARK: - Article Evaluation (Apple Intelligence + Heuristic Fallback)

    private func evaluateArticle(
        _ article: RssNewsArticle,
        payable: Payable,
        serviceName: String,
        regionName: String,
        mode: PriceIncreaseAnalysisMode
    ) async -> PriceIncreaseAlert? {
        let lowerTitle = article.title.lowercased()
        let lowerService = serviceName.lowercased()
        guard lowerTitle.contains(lowerService) else { return nil }
        guard Self.priceHikeKeywords.contains(where: { lowerTitle.contains($0) }) else { return nil }

        var summary = article.snippet.isEmpty ? article.title : article.snippet
        var detectedNewPrice = Self.extractPriceNumber(from: "\(article.title) \(article.snippet)")
        var effectiveDateText: String? = nil

        #if canImport(FoundationModels)
        if mode == .appleIntelligence,
           #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability {
            do {
                let prompt = """
                Service: \(serviceName) (currently \(payable.formattedAmount) \(payable.billingCycle.displayName) in \(regionName))
                Headline: \(article.title)
                Snippet: \(article.snippet)
                Determine if this confirms an actual subscription price increase for \(serviceName).
                """
                let session = LanguageModelSession(
                    instructions: "You verify subscription price increase news articles accurately and concisely."
                )
                let response = try await session.respond(to: prompt, generating: PriceHikeVerificationResult.self)
                let result = response.content
                guard result.isRealPriceIncrease else { return nil }
                if !result.summary.isEmpty { summary = result.summary }
                if !result.detectedNewPrice.isEmpty { detectedNewPrice = result.detectedNewPrice }
                if !result.effectiveDateText.isEmpty { effectiveDateText = result.effectiveDateText }
            } catch {
                // Keep heuristic result if FoundationModels fails
            }
        }
        #endif

        return PriceIncreaseAlert(
            id: UUID().uuidString,
            payableId: payable.id.uuidString,
            payableName: payable.title,
            currentPrice: "\(payable.amount)",
            currentCurrency: payable.currencyCode,
            billingCycle: payable.billingCycle.displayName,
            headline: article.title,
            summary: summary,
            sourceName: article.sourceName,
            sourceUrl: article.link,
            publishedAt: article.publishedAt,
            detectedNewPrice: detectedNewPrice,
            detectedCurrency: payable.currencyCode,
            effectiveDateText: effectiveDateText,
            regionName: regionName,
            analysisMode: mode,
            detectedAt: Date(),
            isRead: false,
            isDismissed: false
        )
    }

    // MARK: - Google News RSS Fetch

    private func fetchNewsArticles(serviceName: String, region: (regionName: String, gl: String, hl: String)) async -> [RssNewsArticle] {
        let query = "\"\(serviceName)\" (\"price increase\" OR \"price hike\" OR \"raising prices\") when:60d"
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://news.google.com/rss/search?q=\(encodedQuery)&hl=\(region.hl)&gl=\(region.gl)&ceid=\(region.gl):en") else {
            return []
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Payables-iOS/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return []
            }
            return SimpleRssParser.parse(data: data)
        } catch {
            return []
        }
    }

    // MARK: - Helpers & Keyword Tables (Matching Android PriceIncreaseNewsClient)

    private static let genericPersonalNames: Set<String> = [
        "rent", "mortgage", "utilities", "electricity", "water", "gas",
        "internet", "groceries", "loan", "car payment", "insurance",
        "tax", "taxes", "allowance", "gym", "phone", "home internet"
    ]

    private static let noiseSuffixes: Set<String> = [
        "subscription", "plan", "membership", "monthly", "yearly", "annual",
        "weekly", "quarterly", "account", "bill", "service", "premium", "duo", "family", "plus", "pro"
    ]

    private static let priceHikeKeywords: [String] = [
        "price increase", "price hike", "price rise", "prices rising",
        "raising prices", "raises price", "raising price", "raise prices",
        "hikes price", "hikes prices", "more expensive", "subscription cost",
        "monthly fee", "rate increase", "price change", "price jump",
        "new pricing", "cost more"
    ]

    static func isGenericPersonalBill(_ title: String) -> Bool {
        let lower = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return genericPersonalNames.contains(where: { lower == $0 || lower.hasPrefix("\($0) ") })
    }

    static func cleanServiceName(_ raw: String) -> String {
        let withoutParens = raw.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        let tokens = withoutParens
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !noiseSuffixes.contains($0.lowercased()) && !$0.lowercased().hasSuffix("tb") && !$0.lowercased().hasSuffix("gb") }
        let cleaned = tokens.prefix(2).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
    }

    private static func regionProfile(for currencyCode: String) -> (regionName: String, gl: String, hl: String) {
        switch currencyCode.uppercased() {
        case "EUR": return ("Europe", "DE", "en-DE")
        case "GBP": return ("United Kingdom", "GB", "en-GB")
        case "CAD": return ("Canada", "CA", "en-CA")
        case "AUD": return ("Australia", "AU", "en-AU")
        case "JPY": return ("Japan", "JP", "en-JP")
        case "CHF": return ("Switzerland", "CH", "en-CH")
        case "INR": return ("India", "IN", "en-IN")
        default: return ("United States", "US", "en-US")
        }
    }

    private static func extractPriceNumber(from text: String) -> String? {
        let pattern = "(?:\\$|€|£|₹|¥)\\s?(\\d{1,4}(?:\\.\\d{1,2})?)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

// MARK: - Lightweight RSS XML Parser

private final class SimpleRssParser: NSObject, XMLParserDelegate {
    private var articles: [RssNewsArticle] = []
    private var inItem = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentLink = ""
    private var currentPubDate = ""
    private var currentSource = ""
    private var currentDescription = ""

    private static let rfc822Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return df
    }()

    static func parse(data: Data) -> [RssNewsArticle] {
        let parserDelegate = SimpleRssParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        parser.parse()
        return parserDelegate.articles
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "item" {
            inItem = true
            currentTitle = ""
            currentLink = ""
            currentPubDate = ""
            currentSource = ""
            currentDescription = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else { return }
        switch currentElement {
        case "title": currentTitle += string
        case "link": currentLink += string
        case "pubDate": currentPubDate += string
        case "source": currentSource += string
        case "description": currentDescription += string
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "item" && inItem {
            inItem = false
            let cleanedTitle = currentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedLink = currentLink.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedSource = currentSource.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedSnippet = currentDescription
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let pubDate = Self.rfc822Formatter.date(from: currentPubDate.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Date()

            if !cleanedTitle.isEmpty && !cleanedLink.isEmpty {
                articles.append(RssNewsArticle(
                    title: cleanedTitle,
                    link: cleanedLink,
                    publishedAt: pubDate,
                    sourceName: cleanedSource.isEmpty ? "Google News" : cleanedSource,
                    snippet: String(cleanedSnippet.prefix(240))
                ))
            }
        }
    }
}
