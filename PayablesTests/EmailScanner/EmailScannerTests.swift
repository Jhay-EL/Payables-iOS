//
//  EmailScannerTests.swift
//  PayablesTests
//
//  Unit tests for the on-device AI Email Scanner pipeline:
//  pre-filtering, PII redaction, .eml MIME parsing, IMAP protocol helpers,
//  OAuth PKCE helpers, Keychain/account store, normalization, and deduplication.
//

import Foundation
import SwiftData
import Testing
@testable import Payables

struct EmailScannerTests {

    // MARK: - EmailPreFilter Tests

    @Test func billingCandidateAcceptsReceiptsAndRejectsNoise() {
        #expect(
            EmailPreFilter.isBillingCandidate(
                subject: "Your Netflix receipt for November",
                sender: "info@account.netflix.com",
                plainBody: "Thanks for your monthly subscription payment of $15.99."
            ) == true
        )

        #expect(
            EmailPreFilter.isBillingCandidate(
                subject: "Your verification code is 482910",
                sender: "no-reply@accounts.google.com",
                plainBody: "Use this security code to finish signing in. Charged $0.00"
            ) == false
        )

        #expect(
            EmailPreFilter.isBillingCandidate(
                subject: "Your package has shipped!",
                sender: "shipment-tracking@amazon.com",
                plainBody: "Track your package delivery total $49.99"
            ) == false
        )

        #expect(
            EmailPreFilter.isBillingCandidate(
                subject: "Reset your password",
                sender: "security@spotify.com",
                plainBody: "Click below to reset your Spotify subscription password."
            ) == false
        )

        #expect(
            EmailPreFilter.isBillingCandidate(
                subject: "Monthly statement",
                sender: "billing@icloud.com",
                plainBody: "iCloud+ 200GB plan renewed for €2.99."
            ) == true
        )
    }

    @Test func htmlStrippingAndPiiRedaction() {
        let html = """
        <html>
          <head><style>.hidden{display:none}</style><script>alert(1)</script></head>
          <body>
            <h1>Payment Confirmation &amp; Receipt</h1>
            <p>Charged &euro;12.99 to card 4532 1234 5678 9012.</p>
            <p>Direct debit IBAN: DE89370400440532013000</p>
            <p>Verification code: 839201</p>
            <a href="https://tracker.example.com/pixel?id=12345">Manage plan</a>
          </body>
        </html>
        """

        let snippet = EmailPreFilter.prepareSnippet(rawBody: html, isHtml: true)
        #expect(snippet.contains("Payment Confirmation & Receipt"))
        #expect(snippet.contains("€12.99"))
        #expect(snippet.contains("****-****-9012"))
        #expect(!snippet.contains("4532 1234 5678"))
        #expect(snippet.contains("[REDACTED_IBAN]"))
        #expect(!snippet.contains("DE89370400440532013000"))
        #expect(snippet.contains("code: [REDACTED]"))
        #expect(!snippet.contains("839201"))
        #expect(!snippet.contains("alert(1)"))
        #expect(!snippet.contains("tracker.example.com"))
    }

    @Test func candidateDeduplicationNormalizesReplyPrefixesAndDomains() {
        let m1 = FilteredEmailMessage(
            messageId: "1",
            accountEmail: "me@icloud.com",
            sender: "Spotify Billing <no-reply@spotify.com>",
            subject: "Your Spotify Receipt",
            dateIso: "2026-11-01",
            bodySnippet: "Charged €11.99"
        )
        let m2 = FilteredEmailMessage(
            messageId: "2",
            accountEmail: "me@icloud.com",
            sender: "billing@spotify.com",
            subject: "Fwd:   Your Spotify   Receipt",
            dateIso: "2026-11-01",
            bodySnippet: "Charged €11.99"
        )
        let m3 = FilteredEmailMessage(
            messageId: "3",
            accountEmail: "me@icloud.com",
            sender: "billing@spotify.com",
            subject: "Your Spotify Receipt",
            dateIso: "2026-12-01",
            bodySnippet: "Charged €11.99"
        )

        let deduped = EmailPreFilter.deduplicateCandidates([m1, m2, m3])
        #expect(deduped.count == 2)
        #expect(deduped.map(\.messageId) == ["1", "3"])
    }

    @Test func emlMultipartParsingAndRFC2047Decoding() {
        let eml = """
        From: =?UTF-8?B?TmV0ZmxpeCBCaWxsaW5n?= <info@mailer.netflix.com>
        Subject: =?UTF-8?Q?Your_Netflix_Receipt_=E2=82=AC15.99?=
        Date: Tue, 01 Dec 2026 09:30:00 +0000
        Message-ID: <abc-123@netflix.com>
        MIME-Version: 1.0
        Content-Type: multipart/alternative; boundary="bnd_42"

        --bnd_42
        Content-Type: text/plain; charset="UTF-8"
        Content-Transfer-Encoding: quoted-printable

        Your Netflix Standard plan renewed for =E2=82=AC15.99 on card 4111-2222-3333-4444.
        --bnd_42
        Content-Type: text/html; charset="UTF-8"

        <p>HTML body</p>
        --bnd_42--
        """

        let parsed = EmailPreFilter.parseRawEmailOrEML(eml, sourceLabel: "receipt.eml")
        #expect(parsed != nil)
        #expect(parsed?.sender == "Netflix Billing <info@mailer.netflix.com>")
        #expect(parsed?.subject == "Your Netflix Receipt €15.99")
        #expect(parsed?.dateIso == "2026-12-01")
        #expect(parsed?.bodySnippet.contains("€15.99") == true)
        #expect(parsed?.bodySnippet.contains("****-****-4444") == true)
        #expect(parsed?.bodySnippet.contains("4111-2222") == false)
    }

    @Test func plainPastedReceiptTextParsing() {
        let pasted = """
        Apple Receipt
        iCloud+ with 200 GB of Storage
        Renews Monthly - $2.99
        Billed to card 5555 4444 3333 2222
        """
        let parsed = EmailPreFilter.parseRawEmailOrEML(pasted, sourceLabel: "Pasted Email")
        #expect(parsed != nil)
        #expect(parsed?.subject == "Apple Receipt")
        #expect(parsed?.bodySnippet.contains("****-****-2222") == true)
        #expect(parsed?.bodySnippet.contains("5555 4444") == false)
    }

    // MARK: - SubscriptionDeduplicator Tests

    @Test func receiptConsolidationInfersMonthlyCadenceAndMergesRichestFields() {
        let oct = DetectedSubscription(
            title: "Spotify Inc.",
            planDetails: "Premium",
            amount: Decimal(string: "10.99")!,
            currencyCode: "EUR",
            billingCycle: .yearly, // intentionally wrong single-email guess
            billingDateIso: "2026-10-05",
            isRecurring: false,
            suggestedCategory: "Entertainment",
            website: "spotify.com",
            confidence: 0.78
        )
        let nov = DetectedSubscription(
            title: "Spotify Subscription",
            planDetails: "",
            amount: Decimal(string: "11.99")!,
            currencyCode: "EUR",
            billingCycle: .monthly,
            billingDateIso: "2026-11-05",
            isRecurring: false,
            suggestedCategory: "",
            suggestedPaymentMethod: "Apple Pay",
            website: "",
            confidence: 0.92
        )

        let consolidated = SubscriptionDeduplicator.consolidateReceipts([oct, nov])
        #expect(consolidated.count == 1)
        let merged = consolidated[0]
        #expect(merged.amount == Decimal(string: "11.99")!)
        #expect(merged.billingCycle == .monthly)
        #expect(merged.isRecurring == true)
        #expect(merged.receiptCount == 2)
        #expect(merged.suggestedCategory == "Entertainment")
        #expect(merged.suggestedPaymentMethod == "Apple Pay")
        #expect(merged.website == "spotify.com")
        #expect(merged.planDetails == "Premium")
        #expect(merged.confidence == 0.92)
    }

    @Test func inferCycleFromDateIntervals() {
        let cal = Calendar(identifier: .gregorian)
        func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d))!
        }

        #expect(SubscriptionDeduplicator.inferCycleFromDates([date(2026, 1, 1), date(2026, 1, 8)], calendar: cal) == .weekly)
        #expect(SubscriptionDeduplicator.inferCycleFromDates([date(2026, 1, 1), date(2026, 2, 1), date(2026, 3, 1)], calendar: cal) == .monthly)
        #expect(SubscriptionDeduplicator.inferCycleFromDates([date(2026, 1, 1), date(2026, 4, 1)], calendar: cal) == .quarterly)
        #expect(SubscriptionDeduplicator.inferCycleFromDates([date(2025, 6, 15), date(2026, 6, 15)], calendar: cal) == .yearly)
    }

    @Test @MainActor func classifyNewPriceChangedAndAlreadyTracked() {
        let existingNetflix = Payable(
            title: "Netflix",
            amount: Decimal(string: "15.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            websiteURLString: "https://www.netflix.com"
        )
        let existingSpotify = Payable(
            title: "Spotify",
            amount: Decimal(string: "10.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            websiteURLString: "https://spotify.com"
        )

        let detectedNetflixHike = DetectedSubscription(
            title: "Netflix Subscription",
            amount: Decimal(string: "17.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            billingDateIso: "2026-12-01",
            website: "netflix.com",
            confidence: 0.95
        )
        let detectedSpotifySame = DetectedSubscription(
            title: "Spotify",
            amount: Decimal(string: "10.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            billingDateIso: "2026-12-01",
            website: "spotify.com",
            confidence: 0.90
        )
        let detectedNewICloud = DetectedSubscription(
            title: "iCloud+",
            amount: Decimal(string: "2.99")!,
            currencyCode: "USD",
            billingCycle: .monthly,
            billingDateIso: "2026-12-01",
            website: "apple.com",
            confidence: 0.88
        )

        let reviewed = SubscriptionDeduplicator.consolidateAndClassify(
            detected: [detectedSpotifySame, detectedNetflixHike, detectedNewICloud],
            existingPayables: [existingNetflix, existingSpotify]
        )

        #expect(reviewed.count == 3)
        // Sorted by status rank: NEW -> PRICE_CHANGED -> ALREADY_TRACKED
        #expect(reviewed[0].status == .new)
        #expect(reviewed[0].detected.title == "iCloud+")
        #expect(reviewed[0].isSelected == true)

        #expect(reviewed[1].status == .priceChanged)
        #expect(reviewed[1].matchedPayableID == existingNetflix.id)
        #expect(reviewed[1].matchedPayableAmount == Decimal(string: "15.99")!)
        #expect(reviewed[1].isSelected == false)

        #expect(reviewed[2].status == .alreadyTracked)
        #expect(reviewed[2].matchedPayableID == existingSpotify.id)
        #expect(reviewed[2].isSelected == false)
    }

    // MARK: - IMAP & OAuth Helpers

    @Test func imapProtocolHelpers() {
        #expect(ImapEmailScannerClient.escapeImapQuotedString(#"pa"ss\word"#) == #""pa\"ss\\word""#)
        #expect(
            ImapEmailScannerClient.buildSubjectOrClause(terms: ["receipt", "invoice", "renewal"])
                == #"OR SUBJECT "receipt" OR SUBJECT "invoice" SUBJECT "renewal""#
        )
        #expect(ImapEmailScannerClient.parseSearchResponseUIDs(from: ["* SEARCH 12 45 99", "A0003 OK SEARCH completed"]) == [12, 45, 99])
        #expect(ImapEmailScannerClient.parseExistsCount(from: ["* FLAGS (\\Answered)", "* 412 EXISTS", "* 0 RECENT"]) == 412)
        #expect(ImapEmailScannerClient.parseTrailingLiteralLength(from: "* 1 FETCH (BODY[TEXT] {2048}") == 2048)
        #expect(ImapEmailScannerClient.parseTrailingLiteralLength(from: "* 1 FETCH (FLAGS ())") == nil)
        #expect(ImapEmailScannerClient.parseUIDFromFetchLine("* 12 FETCH (UID 4821 BODY[HEADER.FIELDS (FROM SUBJECT)] {312}") == 4821)
        #expect(ImapEmailScannerClient.parseUIDFromFetchLine(" UID 905)") == 905)
        #expect(ImapEmailScannerClient.parseUIDFromFetchLine("* 3 FETCH (FLAGS (\\Seen))") == nil)
    }

    @Test func oauthPkceAndGoogleReversedScheme() {
        // RFC 7636 Appendix B test vector
        let challenge = PKCEPair.sha256CodeChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")

        let scheme = GmailOAuthScannerClient.reversedClientScheme(for: "123456-abcde.apps.googleusercontent.com")
        #expect(scheme == "com.googleusercontent.apps.123456-abcde")
        let redirect = GmailOAuthScannerClient.redirectURI(for: "123456-abcde.apps.googleusercontent.com")
        #expect(redirect == "com.googleusercontent.apps.123456-abcde:/oauth2redirect")
    }

    // MARK: - Normalization & Account Store Tests

    @Test func extractedFieldNormalizationAndDecimalParsing() {
        #expect(AppleIntelligenceEmailScannerService.parsePositiveDecimal("$15.99") == Decimal(string: "15.99"))
        #expect(AppleIntelligenceEmailScannerService.parsePositiveDecimal("€12,50") == Decimal(string: "12.50"))
        #expect(AppleIntelligenceEmailScannerService.parsePositiveDecimal("1,299.00") == Decimal(string: "1299.00"))
        #expect(AppleIntelligenceEmailScannerService.parsePositiveDecimal("1.299,50") == Decimal(string: "1299.50"))
        #expect(AppleIntelligenceEmailScannerService.parsePositiveDecimal("0.00") == nil)

        #expect(AppleIntelligenceEmailScannerService.normalizeCurrencyCode("€", fallback: "USD") == "EUR")
        #expect(AppleIntelligenceEmailScannerService.normalizeCurrencyCode("gbp", fallback: "USD") == "GBP")
        #expect(AppleIntelligenceEmailScannerService.normalizeCurrencyCode("", fallback: "CAD") == "CAD")

        #expect(AppleIntelligenceEmailScannerService.normalizeBillingCycle("Annual") == .yearly)
        #expect(AppleIntelligenceEmailScannerService.normalizeBillingCycle("Quarterly") == .quarterly)
        #expect(AppleIntelligenceEmailScannerService.normalizeBillingCycle("Weekly") == .weekly)

        let sourceEmail = FilteredEmailMessage(
            messageId: "m1",
            accountEmail: "me@icloud.com",
            sender: "billing@adobe.com",
            subject: "Adobe Creative Cloud Receipt",
            dateIso: "2026-12-10",
            bodySnippet: "Charged $59.99 monthly."
        )
        let raw = RawExtractedSubscription(
            title: "Adobe Creative Cloud",
            planDetails: "All Apps",
            amountText: "$59.99",
            currencyText: "$",
            billingCycleText: "Monthly",
            billingDateIso: "invalid-date",
            isRecurring: true,
            suggestedCategory: "cloud & tech",
            suggestedPaymentMethod: "apple pay",
            website: "https://www.adobe.com/account",
            brandColorHex: "#FF0000",
            confidence: 1.5
        )
        let normalized = AppleIntelligenceEmailScannerService.normalizeDetectedSubscription(
            raw,
            sourceEmail: sourceEmail,
            existingCategoryNames: ["Cloud & Tech", "Entertainment"],
            existingPaymentMethods: ["Apple Pay", "Visa"],
            defaultCurrency: "EUR"
        )
        #expect(normalized != nil)
        #expect(normalized?.amount == Decimal(string: "59.99"))
        #expect(normalized?.currencyCode == "USD")
        #expect(normalized?.billingDateIso == "2026-12-10")
        #expect(normalized?.suggestedCategory == "Cloud & Tech")
        #expect(normalized?.suggestedPaymentMethod == "Apple Pay")
        #expect(normalized?.website == "adobe.com")
        #expect(normalized?.confidence == 1.0)
    }

    @Test @MainActor func emailAccountStoreCRUDAndEraseAll() {
        let suiteName = "com.app.payables.emailscanner.tests.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let store = EmailAccountStore(
            defaults: isolatedDefaults,
            keychainService: "com.app.payables.emailscanner.tests.\(UUID().uuidString)"
        )
        defer { store.eraseAll() }

        let account = EmailAccountConfig(
            provider: .icloud,
            email: "user@icloud.com",
            authMode: .imapPassword
        )
        store.upsertAccount(account, secrets: EmailAccountSecrets(password: "abcd-efgh-ijkl-mnop"))
        store.hasAcceptedDisclosure = true
        store.scanWindowMonths = 12

        #expect(store.accounts.count == 1)
        #expect(store.enabledAccounts.count == 1)
        #expect(store.loadSecrets(forAccountID: store.accounts[0].id).password == "abcd-efgh-ijkl-mnop")

        store.setAccountEnabled(id: store.accounts[0].id, enabled: false)
        #expect(store.enabledAccounts.isEmpty)

        store.eraseAll()
        #expect(store.accounts.isEmpty)
        #expect(store.hasAcceptedDisclosure == false)
    }

    // MARK: - Guided iCloud Mail & Share Extension Handoff Tests

    @Test func appleAppSpecificPasswordValidationAndNormalization() {
        #expect(EmailProvider.isValidAppleAppSpecificPassword("abcd-efgh-ijkl-mnop") == true)
        #expect(EmailProvider.isValidAppleAppSpecificPassword("ABCD-EFGH-IJKL-MNOP") == true)
        #expect(EmailProvider.isValidAppleAppSpecificPassword("short-pass") == false)
        #expect(EmailProvider.isValidAppleAppSpecificPassword("1234-5678-9012-3456") == false)

        #expect(EmailProvider.normalizeAppleAppSpecificPassword("  ABCD EFGH IJKL MNOP  ") == "abcd-efgh-ijkl-mnop")
        #expect(EmailProvider.normalizeAppleAppSpecificPassword("abcdefghijklmnop") == "abcd-efgh-ijkl-mnop")
        #expect(EmailProvider.normalizeAppleAppSpecificPassword("custom-secret-123") == "custom-secret-123")
    }

    @Test func sharedEmailHandoffStoreAndDeepLink() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PayablesShareTests_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(SharedEmailHandoffStore.hasPendingItems(directory: tempDir) == false)

        let p1 = SharedEmailPayload(rawContent: "Netflix receipt $15.99 monthly", sourceLabel: "Apple Mail")
        let p2 = SharedEmailPayload(rawContent: "   \n  ", sourceLabel: "Empty") // ignored
        SharedEmailHandoffStore.enqueue([p1, p2], directory: tempDir)

        #expect(SharedEmailHandoffStore.hasPendingItems(directory: tempDir) == true)
        let loaded = SharedEmailHandoffStore.loadPending(directory: tempDir)
        #expect(loaded.count == 1)
        #expect(loaded[0].sourceLabel == "Apple Mail")

        let consumed = SharedEmailHandoffStore.consumePending(directory: tempDir)
        #expect(consumed.count == 1)
        #expect(SharedEmailHandoffStore.hasPendingItems(directory: tempDir) == false)

        // Deep link round-trip
        #expect(WidgetDeepLink.parse(SharedEmailHandoffStore.scanSharedDeepLinkURL) == .scanSharedEmail)
        #expect(WidgetDeepLink.scanSharedEmail.url == SharedEmailHandoffStore.scanSharedDeepLinkURL)
    }

    @Test @MainActor func candidateSelectionSkipsCachedNonBillingAndPrioritizesHighSignalReceipts() {
        let lowSignal = FilteredEmailMessage(
            messageId: "m-low",
            accountEmail: "me@icloud.com",
            sender: "hello@example.com",
            subject: "Monthly newsletter update",
            dateIso: "2026-12-01",
            bodySnippet: "See our latest bill updates."
        )
        let highSignal = FilteredEmailMessage(
            messageId: "m-high",
            accountEmail: "me@icloud.com",
            sender: "billing@netflix.com",
            subject: "Your Netflix receipt for $15.99",
            dateIso: "2026-12-02",
            bodySnippet: "Subscription renewal invoice paid $15.99."
        )
        let cachedNoise = FilteredEmailMessage(
            messageId: "m-cached-noise",
            accountEmail: "me@icloud.com",
            sender: "billing@promo.com",
            subject: "Receipt promo $9.99",
            dateIso: "2026-12-03",
            bodySnippet: "Promotional offer."
        )

        #expect(EmailPreFilter.billingSignalScore(for: highSignal) > EmailPreFilter.billingSignalScore(for: lowSignal))

        let selected = AppleIntelligenceEmailScannerService.selectCandidatesForInference(
            emails: [lowSignal, cachedNoise, highSignal],
            nonBillingCache: ["m-cached-noise": Date().timeIntervalSince1970],
            maxInferences: 1
        )
        #expect(selected.count == 1)
        #expect(selected.first?.messageId == "m-high")
    }
}
