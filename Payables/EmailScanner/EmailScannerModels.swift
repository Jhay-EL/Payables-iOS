//
//  EmailScannerModels.swift
//  Payables
//
//  Core domain models, Keychain-backed credential storage, and scan preferences
//  for the 100% on-device Apple Intelligence AI Email Scanner.
//

import Foundation
import Observation
import Security
import SwiftUI

// MARK: - Email Provider & Auth Mode

public nonisolated enum EmailProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case gmail = "GMAIL"
    case outlook = "OUTLOOK"
    case icloud = "ICLOUD"
    case customIMAP = "CUSTOM_IMAP"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gmail: return "Gmail"
        case .outlook: return "Outlook / Hotmail"
        case .icloud: return "iCloud Mail"
        case .customIMAP: return "Custom IMAP"
        }
    }

    public var subtitle: String {
        switch self {
        case .gmail: return "Google Sign-In (read-only) or Gmail App Password"
        case .outlook: return "Microsoft Sign-In · Outlook, Hotmail & Live"
        case .icloud: return "Apple iCloud Mail · App-Specific Password"
        case .customIMAP: return "Yahoo, Fastmail, or any IMAP SSL server"
        }
    }

    public var defaultHost: String {
        switch self {
        case .gmail: return "imap.gmail.com"
        case .outlook: return "outlook.office365.com"
        case .icloud: return "imap.mail.me.com"
        case .customIMAP: return ""
        }
    }

    public var defaultPort: Int { 993 }

    public var supportsOAuth: Bool {
        switch self {
        case .gmail, .outlook: return true
        case .icloud, .customIMAP: return false
        }
    }

    public var supportsManualIMAP: Bool {
        switch self {
        case .gmail, .icloud, .customIMAP: return true
        case .outlook: return false
        }
    }

    public static func availableProviders(includeOutlookOAuth: Bool) -> [EmailProvider] {
        includeOutlookOAuth
            ? [.icloud, .gmail, .outlook, .customIMAP]
            : [.icloud, .gmail, .customIMAP]
    }

    public func displaySubtitle(hasBuiltInGmailOAuth: Bool) -> String {
        if self == .gmail && !hasBuiltInGmailOAuth {
            return "Gmail App Password · Read-only IMAP"
        }
        return subtitle
    }

    public var setupHint: String {
        switch self {
        case .gmail:
            return "Enable 2-Step Verification in your Google Account, then create a 16-character App Password under Google Account → Security → App passwords."
        case .outlook:
            return "Sign in with Microsoft OAuth 2.0 to grant read-only Mail.Read access. Microsoft no longer supports IMAP App Passwords for personal Outlook/Hotmail accounts."
        case .icloud:
            return "Go to account.apple.com → Sign-In and Security → App-Specific Passwords, generate a password for Payables, and enter your full @icloud.com (or @me.com) email address."
        case .customIMAP:
            return "Enter your provider's IMAP SSL host (e.g. imap.mail.yahoo.com or imap.fastmail.com, port 993) and your App Password."
        }
    }

    public var systemImage: String {
        switch self {
        case .gmail: return "envelope.fill"
        case .outlook: return "envelope.badge.fill"
        case .icloud: return "icloud.fill"
        case .customIMAP: return "server.rack"
        }
    }

    public var tintColor: Color {
        switch self {
        case .gmail: return .red
        case .outlook: return .blue
        case .icloud: return .cyan
        case .customIMAP: return .indigo
        }
    }

    /// Direct URL to Apple Account Security for generating an iCloud Mail App-Specific Password.
    public static let appleAccountSecurityURL = URL(string: "https://account.apple.com/account/manage/section/security")!

    /// Validates Apple's standard 16-letter hyphenated App-Specific Password format (`xxxx-xxxx-xxxx-xxxx`).
    public static func isValidAppleAppSpecificPassword(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[a-zA-Z]{4}-[a-zA-Z]{4}-[a-zA-Z]{4}-[a-zA-Z]{4}$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    /// Normalizes pasted Apple App-Specific Passwords (trims whitespace; inserts hyphens if 16 raw letters).
    public static func normalizeAppleAppSpecificPassword(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isValidAppleAppSpecificPassword(trimmed) {
            return trimmed.lowercased()
        }
        let lettersOnly = trimmed.filter(\.isLetter)
        if lettersOnly.count == 16 && trimmed.allSatisfy({ $0.isLetter || $0 == "-" || $0 == " " }) {
            let chars = Array(lettersOnly.lowercased())
            return stride(from: 0, to: 16, by: 4)
                .map { String(chars[$0..<($0 + 4)]) }
                .joined(separator: "-")
        }
        return trimmed
    }
}

public nonisolated enum EmailAuthMode: String, Codable, Sendable {
    case googleOAuth = "GOOGLE_OAUTH"
    case microsoftOAuth = "MICROSOFT_OAUTH"
    case imapPassword = "IMAP_PASSWORD"

    public var badgeLabel: String {
        switch self {
        case .googleOAuth: return "Google Sign-In"
        case .microsoftOAuth: return "Microsoft Sign-In"
        case .imapPassword: return "IMAP App Password"
        }
    }
}

// MARK: - Persisted Account Metadata & Keychain Secrets

public nonisolated struct EmailAccountConfig: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var provider: EmailProvider
    public var email: String
    public var authMode: EmailAuthMode
    public var imapHost: String
    public var imapPort: Int
    public var oauthClientId: String
    public var oauthExpiresAtMillis: Int64
    public var label: String
    public var enabled: Bool

    public init(
        id: String = UUID().uuidString,
        provider: EmailProvider,
        email: String,
        authMode: EmailAuthMode = .imapPassword,
        imapHost: String? = nil,
        imapPort: Int? = nil,
        oauthClientId: String = "",
        oauthExpiresAtMillis: Int64 = 0,
        label: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.provider = provider
        self.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        self.authMode = authMode
        self.imapHost = (imapHost ?? provider.defaultHost).trimmingCharacters(in: .whitespacesAndNewlines)
        self.imapPort = imapPort ?? provider.defaultPort
        self.oauthClientId = oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.oauthExpiresAtMillis = oauthExpiresAtMillis
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.enabled = enabled
    }

    public var effectiveHost: String {
        let trimmed = imapHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? provider.defaultHost : trimmed
    }

    public var effectivePort: Int {
        (1...65535).contains(imapPort) ? imapPort : provider.defaultPort
    }

    public var displayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "\(provider.displayName) (\(email))" : trimmed
    }

    public var authBadge: String {
        authMode.badgeLabel
    }
}

public nonisolated struct EmailAccountSecrets: Codable, Hashable, Sendable {
    public var password: String
    public var oauthAccessToken: String
    public var oauthRefreshToken: String

    public init(
        password: String = "",
        oauthAccessToken: String = "",
        oauthRefreshToken: String = ""
    ) {
        self.password = password
        self.oauthAccessToken = oauthAccessToken
        self.oauthRefreshToken = oauthRefreshToken
    }
}

// MARK: - Scan Candidate & Detection Models

public nonisolated struct FilteredEmailMessage: Codable, Identifiable, Hashable, Sendable {
    public var id: String { "\(accountEmail)|\(messageId)" }
    public let messageId: String
    public let accountEmail: String
    public let sender: String
    public let subject: String
    public let dateIso: String // YYYY-MM-DD
    public let bodySnippet: String

    public init(
        messageId: String,
        accountEmail: String,
        sender: String,
        subject: String,
        dateIso: String,
        bodySnippet: String
    ) {
        self.messageId = messageId
        self.accountEmail = accountEmail
        self.sender = sender
        self.subject = subject
        self.dateIso = dateIso
        self.bodySnippet = bodySnippet
    }
}

public nonisolated struct DetectedSubscription: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var planDetails: String
    public var amount: Decimal
    public var currencyCode: String
    public var billingCycle: BillingCycle
    public var billingDateIso: String // YYYY-MM-DD
    public var endDateIso: String?
    public var isRecurring: Bool
    public var suggestedCategory: String
    public var suggestedPaymentMethod: String
    public var website: String
    public var notes: String
    public var brandColorHex: String
    public var brandColorsCSV: String?
    public var customIconFileName: String?
    public var iconName: String
    public var confidence: Double
    public var sourceSubject: String
    public var sourceSender: String
    public var sourceDate: String
    public var receiptCount: Int

    public init(
        id: String = UUID().uuidString,
        title: String,
        planDetails: String = "",
        amount: Decimal,
        currencyCode: String = "USD",
        billingCycle: BillingCycle = .monthly,
        billingDateIso: String,
        endDateIso: String? = nil,
        isRecurring: Bool = true,
        suggestedCategory: String = "",
        suggestedPaymentMethod: String = "",
        website: String = "",
        notes: String = "",
        brandColorHex: String = "#007AFF",
        brandColorsCSV: String? = nil,
        customIconFileName: String? = nil,
        iconName: String = "creditcard.fill",
        confidence: Double = 0.8,
        sourceSubject: String = "",
        sourceSender: String = "",
        sourceDate: String = "",
        receiptCount: Int = 1
    ) {
        self.id = id
        self.title = title
        self.planDetails = planDetails
        self.amount = amount
        self.currencyCode = currencyCode
        self.billingCycle = billingCycle
        self.billingDateIso = billingDateIso
        self.endDateIso = endDateIso
        self.isRecurring = isRecurring
        self.suggestedCategory = suggestedCategory
        self.suggestedPaymentMethod = suggestedPaymentMethod
        self.website = website
        self.notes = notes
        self.brandColorHex = brandColorHex
        self.brandColorsCSV = brandColorsCSV
        self.customIconFileName = customIconFileName
        self.iconName = iconName
        self.confidence = confidence
        self.sourceSubject = sourceSubject
        self.sourceSender = sourceSender
        self.sourceDate = sourceDate
        self.receiptCount = receiptCount
    }

    public var formattedAmount: String {
        amount.formatted(.currency(code: currencyCode))
    }

    public var parsedBillingDate: Date {
        Self.parseISODate(billingDateIso) ?? Date()
    }

    public var parsedEndDate: Date? {
        guard let endDateIso, !endDateIso.isEmpty else { return nil }
        return Self.parseISODate(endDateIso)
    }

    public static func parseISODate(_ iso: String) -> Date? {
        let prefix = String(iso.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1970...2100).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone.current
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return comps.date
    }

    public static func formatISODate(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}

public nonisolated enum SubscriptionMatchStatus: String, Codable, Sendable {
    case new = "NEW"
    case priceChanged = "PRICE_CHANGED"
    case alreadyTracked = "ALREADY_TRACKED"

    public var displayTitle: String {
        switch self {
        case .new: return "New"
        case .priceChanged: return "Price Changed"
        case .alreadyTracked: return "Already Tracked"
        }
    }

    public var sortRank: Int {
        switch self {
        case .new: return 0
        case .priceChanged: return 1
        case .alreadyTracked: return 2
        }
    }
}

public nonisolated struct ReviewedSubscriptionItem: Identifiable, Hashable, Sendable {
    public var id: String { detected.id }
    public var detected: DetectedSubscription
    public let status: SubscriptionMatchStatus
    public let matchedPayableID: UUID?
    public let matchedPayableTitle: String?
    public let matchedPayableAmount: Decimal?
    public let matchedPayableCurrency: String?
    public var isSelected: Bool

    public init(
        detected: DetectedSubscription,
        status: SubscriptionMatchStatus,
        matchedPayableID: UUID? = nil,
        matchedPayableTitle: String? = nil,
        matchedPayableAmount: Decimal? = nil,
        matchedPayableCurrency: String? = nil,
        isSelected: Bool? = nil
    ) {
        self.detected = detected
        self.status = status
        self.matchedPayableID = matchedPayableID
        self.matchedPayableTitle = matchedPayableTitle
        self.matchedPayableAmount = matchedPayableAmount
        self.matchedPayableCurrency = matchedPayableCurrency
        self.isSelected = isSelected ?? (status == .new)
    }
}

// MARK: - Scan Progress & Fetch Outcomes

public nonisolated enum EmailConnectionResult: Equatable, Sendable {
    case success(inboxMessageCount: Int)
    case authenticationFailed(String)
    case connectionError(String)
}

public nonisolated enum EmailFetchResult: Sendable {
    case success([FilteredEmailMessage])
    case error(String)
}

public nonisolated struct EmailScanSummary: Sendable {
    public let accountsScanned: Int
    public let emailsMatched: Int
    public let emailsAnalyzed: Int
    public let items: [ReviewedSubscriptionItem]
    public let warnings: [String]
    public let sourceDescription: String

    public init(
        accountsScanned: Int,
        emailsMatched: Int,
        emailsAnalyzed: Int,
        items: [ReviewedSubscriptionItem],
        warnings: [String] = [],
        sourceDescription: String = ""
    ) {
        self.accountsScanned = accountsScanned
        self.emailsMatched = emailsMatched
        self.emailsAnalyzed = emailsAnalyzed
        self.items = items
        self.warnings = warnings
        self.sourceDescription = sourceDescription
    }
}

public nonisolated enum EmailScanProgress: Sendable {
    case idle
    case connecting(accountLabel: String, accountIndex: Int, totalAccounts: Int)
    case fetching(accountLabel: String, matchedCount: Int)
    case analyzing(emailIndex: Int, totalEmails: Int, totalCandidates: Int)
    case enriching(completed: Int, total: Int)
    case completed(EmailScanSummary)
    case failed(String)
}

// MARK: - Keychain-Backed Email Account Store

@Observable
@MainActor
public final class EmailAccountStore {
    public static let shared = EmailAccountStore()

    private let defaults: UserDefaults
    private let keychainService: String

    private let accountsDefaultsKey = "payables_email_scanner_accounts_v1"
    private let scanWindowDefaultsKey = "payables_email_scanner_window_months_v1"
    private let disclosureAcceptedKey = "payables_email_scanner_disclosure_accepted_v1"
    private let gmailClientIdKey = "payables_email_scanner_gmail_client_id_v1"
    private let outlookClientIdKey = "payables_email_scanner_outlook_client_id_v1"
    private let fallbackSecretsPrefix = "payables_email_scanner_secret_fallback_"

    public private(set) var accounts: [EmailAccountConfig] = []

    public var scanWindowMonths: Int {
        didSet {
            let clamped = [3, 6, 12].contains(scanWindowMonths) ? scanWindowMonths : 6
            if scanWindowMonths != clamped {
                scanWindowMonths = clamped
            }
            defaults.set(clamped, forKey: scanWindowDefaultsKey)
        }
    }

    public var hasAcceptedDisclosure: Bool {
        didSet {
            defaults.set(hasAcceptedDisclosure, forKey: disclosureAcceptedKey)
        }
    }

    public var customGmailClientId: String {
        didSet {
            defaults.set(customGmailClientId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: gmailClientIdKey)
        }
    }

    public var customOutlookClientId: String {
        didSet {
            defaults.set(customOutlookClientId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: outlookClientIdKey)
        }
    }

    public var hasBuiltInGmailOAuth: Bool {
        let plistValue = Bundle.main.object(forInfoDictionaryKey: "GMAIL_OAUTH_CLIENT_ID") as? String ?? ""
        return !plistValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var hasBuiltInOutlookOAuth: Bool {
        let plistValue = Bundle.main.object(forInfoDictionaryKey: "OUTLOOK_OAUTH_CLIENT_ID") as? String ?? ""
        return !plistValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var effectiveGmailClientId: String {
        let custom = customGmailClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let plistValue = Bundle.main.object(forInfoDictionaryKey: "GMAIL_OAUTH_CLIENT_ID") as? String ?? ""
        return plistValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var effectiveOutlookClientId: String {
        let custom = customOutlookClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let plistValue = Bundle.main.object(forInfoDictionaryKey: "OUTLOOK_OAUTH_CLIENT_ID") as? String ?? ""
        return plistValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var enabledAccounts: [EmailAccountConfig] {
        accounts.filter(\.enabled)
    }

    public init(
        defaults: UserDefaults = .standard,
        keychainService: String = "com.app.payables.emailscanner"
    ) {
        self.defaults = defaults
        self.keychainService = keychainService

        let storedWindow = defaults.integer(forKey: scanWindowDefaultsKey)
        self.scanWindowMonths = [3, 6, 12].contains(storedWindow) ? storedWindow : 6
        self.hasAcceptedDisclosure = defaults.bool(forKey: disclosureAcceptedKey)
        self.customGmailClientId = defaults.string(forKey: gmailClientIdKey) ?? ""
        self.customOutlookClientId = defaults.string(forKey: outlookClientIdKey) ?? ""
        self.accounts = loadPersistedAccounts()
    }

    // MARK: - Account CRUD

    public func upsertAccount(_ account: EmailAccountConfig, secrets: EmailAccountSecrets) {
        var nextAccounts = accounts
        var resolvedAccount = account

        if let existingIdx = nextAccounts.firstIndex(where: {
            $0.email.caseInsensitiveCompare(account.email) == .orderedSame &&
            $0.provider == account.provider
        }) {
            resolvedAccount.id = nextAccounts[existingIdx].id
            resolvedAccount.enabled = true
            nextAccounts[existingIdx] = resolvedAccount
        } else {
            nextAccounts.append(resolvedAccount)
        }

        saveSecrets(secrets, forAccountID: resolvedAccount.id)
        accounts = nextAccounts
        persistAccounts(nextAccounts)
    }

    public func updateAccountMetadata(_ account: EmailAccountConfig) {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[idx] = account
        persistAccounts(accounts)
    }

    public func setAccountEnabled(id: String, enabled: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[idx].enabled = enabled
        persistAccounts(accounts)
    }

    public func removeAccount(id: String) {
        deleteSecrets(forAccountID: id)
        accounts.removeAll { $0.id == id }
        persistAccounts(accounts)
    }

    public func loadSecrets(forAccountID id: String) -> EmailAccountSecrets {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let decoded = try? JSONDecoder().decode(EmailAccountSecrets.self, from: data) {
            return decoded
        }

        #if DEBUG
        // Fallback for unsigned Simulator builds where Keychain returns errSecMissingEntitlement (-34018)
        if let fallbackData = defaults.data(forKey: fallbackSecretsPrefix + id),
           let decoded = try? JSONDecoder().decode(EmailAccountSecrets.self, from: fallbackData) {
            return decoded
        }
        #endif
        return EmailAccountSecrets()
    }

    public func saveSecrets(_ secrets: EmailAccountSecrets, forAccountID id: String) {
        guard let data = try? JSONEncoder().encode(secrets) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        if status == errSecSuccess {
            defaults.removeObject(forKey: fallbackSecretsPrefix + id)
        } else {
            #if DEBUG
            defaults.set(data, forKey: fallbackSecretsPrefix + id)
            #endif
        }
    }

    public func deleteSecrets(forAccountID id: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id
        ]
        SecItemDelete(query as CFDictionary)
        defaults.removeObject(forKey: fallbackSecretsPrefix + id)
    }

    /// Removes all connected email accounts, Keychain secrets, consent flags, and saved OAuth client IDs.
    public func eraseAll() {
        for account in accounts {
            deleteSecrets(forAccountID: account.id)
        }
        accounts = []
        defaults.removeObject(forKey: accountsDefaultsKey)
        defaults.removeObject(forKey: disclosureAcceptedKey)
        defaults.removeObject(forKey: gmailClientIdKey)
        defaults.removeObject(forKey: outlookClientIdKey)
        hasAcceptedDisclosure = false
        customGmailClientId = ""
        customOutlookClientId = ""
    }

    // MARK: - Private Persistence

    private func loadPersistedAccounts() -> [EmailAccountConfig] {
        guard let data = defaults.data(forKey: accountsDefaultsKey),
              let decoded = try? JSONDecoder().decode([EmailAccountConfig].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persistAccounts(_ items: [EmailAccountConfig]) {
        if items.isEmpty {
            defaults.removeObject(forKey: accountsDefaultsKey)
        } else if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: accountsDefaultsKey)
        }
    }
}
