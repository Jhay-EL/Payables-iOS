//
//  EmailPreFilter.swift
//  Payables
//
//  Local pre-filter, HTML sanitizer, PII redactor, candidate deduplicator,
//  and RFC 5322 / MIME (.eml) parser for the on-device AI Email Scanner.
//

import Foundation

public nonisolated enum EmailPreFilter {
    public static let maxSnippetLength = 1_500

    /// Keywords used both for mailbox search and local billing candidate scoring.
    public static let billingKeywords: [String] = [
        "subscription",
        "receipt",
        "invoice",
        "renewal",
        "renewed",
        "auto-renew",
        "billing",
        "payment received",
        "payment confirmation",
        "monthly plan",
        "annual plan",
        "yearly plan",
        "membership",
        "your order",
        "charged",
        "statement",
        "bill",
        "plan renewed",
        "upcoming charge",
        "trial ending",
        "abbonamento",
        "fattura",
        "ricevuta",
        "rinnovo"
    ]

    /// Strong negative signals for non-subscription noise (OTPs, shipping, password resets).
    private static let noiseSubjectPatterns: [String] = [
        "verification code",
        "security code",
        "one-time password",
        "reset your password",
        "password reset",
        "sign-in attempt",
        "login alert",
        "new sign-in",
        "confirm your email",
        "verify your email",
        "has shipped",
        "out for delivery",
        "delivered:"
    ]

    private static let currencyOrAmountRegex = try! NSRegularExpression(
        pattern: #"(?:€|\$|£|¥|₱|₹|CHF|EUR|USD|GBP|CAD|AUD|PHP|JPY|INR)\s*\d[\d,.]*|\d[\d,.]*\s*(?:€|\$|£|EUR|USD|GBP|PHP|CHF|INR)"#,
        options: [.caseInsensitive]
    )

    private static let scriptStyleRegex = try! NSRegularExpression(
        pattern: #"<(script|style|head|noscript)[^>]*>[\s\S]*?</\1>"#,
        options: [.caseInsensitive]
    )

    private static let htmlBreakRegex = try! NSRegularExpression(
        pattern: #"<(?:br|p|div|tr|li|h[1-6])[^>]*>"#,
        options: [.caseInsensitive]
    )

    private static let htmlTagRegex = try! NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: []
    )

    private static let urlRegex = try! NSRegularExpression(
        pattern: #"https?://\S+"#,
        options: [.caseInsensitive]
    )

    private static let multiWhitespaceRegex = try! NSRegularExpression(
        pattern: #"[ \t\f\r]+"#,
        options: []
    )

    private static let multiNewlineRegex = try! NSRegularExpression(
        pattern: #"\n{3,}"#,
        options: []
    )

    // PII redaction patterns
    // 13-19 digit card numbers with optional spaces/hyphens, preserving last 4 digits
    private static let cardNumberRegex = try! NSRegularExpression(
        pattern: #"\b(?:\d[ -]?){9,15}(\d{4})\b"#,
        options: []
    )

    // IBANs (2 letters + 2 digits + 11..30 alphanumerics/spaces)
    private static let ibanRegex = try! NSRegularExpression(
        pattern: #"\b[A-Z]{2}\d{2}[A-Z0-9 ]{11,30}\b"#,
        options: []
    )

    // OTP / security codes near keywords
    private static let otpRegex = try! NSRegularExpression(
        pattern: #"\b(code|otp|pin|passcode|verification)\s*(?:is|:|#)?\s*\d{4,8}\b"#,
        options: [.caseInsensitive]
    )

    private static let replyPrefixRegex = try! NSRegularExpression(
        pattern: #"^(re|fwd|fw):\s*"#,
        options: [.caseInsensitive]
    )

    private static let emailDomainRegex = try! NSRegularExpression(
        pattern: #"[\w.+-]+@([\w.-]+)"#,
        options: []
    )

    private static let rfc2047Regex = try! NSRegularExpression(
        pattern: #"=\?([^?]+)\?([BbQq])\?([^?]+)\?="#,
        options: []
    )

    private static let mimeBoundaryRegex = try! NSRegularExpression(
        pattern: #"boundary\s*=\s*"?([^";\s]+)"?"#,
        options: [.caseInsensitive]
    )

    private static let rfc2822DateLock = NSLock()
    private static let rfc2822DateFormatters: [DateFormatter] = {
        let formats = [
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm Z",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd"
        ]
        return formats.map { fmt in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = fmt
            return df
        }
    }()

    // MARK: - Candidate Classification

    /// Returns true if the email looks like a billing/subscription receipt or invoice.
    public static func isBillingCandidate(subject: String, sender: String, plainBody: String) -> Bool {
        let lowerSubject = subject.lowercased()
        if noiseSubjectPatterns.contains(where: { lowerSubject.contains($0) }) {
            return false
        }

        let combinedHeader = "\(lowerSubject) \(sender.lowercased())"
        let hasHeaderKeyword = billingKeywords.contains(where: { combinedHeader.contains($0) })
        let hasAmount = hasMatch(currencyOrAmountRegex, in: subject) || hasMatch(currencyOrAmountRegex, in: plainBody)

        if hasHeaderKeyword && hasAmount { return true }
        if hasHeaderKeyword && plainBody.count >= 20 { return true }

        let lowerBody = plainBody.lowercased()
        let hasBodyKeyword = billingKeywords.contains(where: { lowerBody.contains($0) })
        return hasBodyKeyword && hasAmount
    }

    // MARK: - HTML Sanitization & PII Redaction

    /// Strips HTML, scripts/styles, tracking URLs, and excess whitespace from an email body.
    public static func stripHtmlToPlainText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        var text = replacing(scriptStyleRegex, in: raw, with: " ")
        text = replacing(htmlBreakRegex, in: text, with: "\n")
        text = replacing(htmlTagRegex, in: text, with: " ")
        text = decodeBasicHtmlEntities(text)
        text = replacing(urlRegex, in: text, with: "[link]")
        text = replacing(multiWhitespaceRegex, in: text, with: " ")
        text = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
        text = replacing(multiNewlineRegex, in: text, with: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Masks sensitive financial identifiers (card numbers, IBANs, OTP codes) locally before on-device AI runs.
    public static func redactPii(_ text: String) -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }

        var redacted = replacingMatches(cardNumberRegex, in: text) { match, source in
            let last4Range = match.range(at: 1)
            let last4 = (source as NSString).substring(with: last4Range)
            return "****-****-\(last4)"
        }

        redacted = replacing(ibanRegex, in: redacted, with: "[REDACTED_IBAN]")

        redacted = replacingMatches(otpRegex, in: redacted) { match, source in
            let keywordRange = match.range(at: 1)
            let keyword = (source as NSString).substring(with: keywordRange)
            return "\(keyword): [REDACTED]"
        }

        return redacted
    }

    /// Cleans, redacts, and truncates an email body to `maxLength` characters.
    public static func prepareSnippet(
        rawBody: String,
        isHtml: Bool,
        maxLength: Int = maxSnippetLength
    ) -> String {
        let plain: String
        if isHtml {
            plain = stripHtmlToPlainText(rawBody)
        } else {
            var cleaned = replacing(urlRegex, in: rawBody, with: "[link]")
            cleaned = replacing(multiWhitespaceRegex, in: cleaned, with: " ")
            cleaned = replacing(multiNewlineRegex, in: cleaned, with: "\n\n")
            plain = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return prepareSnippet(fromPlainText: plain, maxLength: maxLength)
    }

    /// Redacts PII and truncates an already-normalized plain-text email body without
    /// re-running HTML stripping (avoids double-processing HTML emails during inbox scans).
    public static func prepareSnippet(
        fromPlainText plainText: String,
        maxLength: Int = maxSnippetLength
    ) -> String {
        var cleaned = replacing(urlRegex, in: plainText, with: "[link]")
        cleaned = replacing(multiWhitespaceRegex, in: cleaned, with: " ")
        cleaned = replacing(multiNewlineRegex, in: cleaned, with: "\n\n")
        let normalized = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        let redacted = redactPii(normalized)
        if redacted.count <= maxLength {
            return redacted
        }
        return String(redacted.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Scores how strongly a pre-filtered email resembles a recurring bill or receipt so
    /// on-device AI extraction can prioritize high-confidence receipts first.
    public static func billingSignalScore(for email: FilteredEmailMessage) -> Int {
        let lowerSubject = email.subject.lowercased()
        let lowerSender = email.sender.lowercased()
        let lowerBody = email.bodySnippet.lowercased()

        var score = 0
        if hasMatch(currencyOrAmountRegex, in: email.subject) { score += 4 }
        if hasMatch(currencyOrAmountRegex, in: email.bodySnippet) { score += 3 }

        let strongTerms = ["receipt", "invoice", "subscription", "renewal", "renewed", "auto-renew", "charged", "billing", "payment confirmation", "fattura", "ricevuta", "abbonamento"]
        for term in strongTerms {
            if lowerSubject.contains(term) { score += 3 }
            else if lowerBody.contains(term) { score += 1 }
        }
        if lowerSender.contains("billing") || lowerSender.contains("receipt") || lowerSender.contains("invoice") || lowerSender.contains("payments") {
            score += 2
        }
        return score
    }

    /// Deduplicates near-identical emails (same sender domain + normalized subject + same date).
    public static func deduplicateCandidates(_ messages: [FilteredEmailMessage]) -> [FilteredEmailMessage] {
        var seen = Set<String>()
        var result: [FilteredEmailMessage] = []
        result.reserveCapacity(messages.count)

        for msg in messages {
            let senderKey = extractDomainOrSender(msg.sender)
            let lowered = msg.subject.lowercased()
            let withoutReply = replacing(replyPrefixRegex, in: lowered, with: "")
            let subjectKey = replacing(multiWhitespaceRegex, in: withoutReply, with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let key = "\(senderKey)|\(subjectKey)|\(msg.dateIso)"
            if seen.insert(key).inserted {
                result.append(msg)
            }
        }
        return result
    }

    public static func extractDomainOrSender(_ sender: String) -> String {
        let ns = sender as NSString
        let range = NSRange(location: 0, length: ns.length)
        if let match = emailDomainRegex.firstMatch(in: sender, options: [], range: range),
           match.numberOfRanges > 1 {
            let domain = ns.substring(with: match.range(at: 1))
            return domain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return sender.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - RFC 5322 / MIME (.eml) & Pasted Email Parser

    /// Parses either a raw RFC 5322 / MIME `.eml` email or plain pasted receipt text into a redacted `FilteredEmailMessage`.
    public static func parseRawEmailOrEML(
        _ rawContent: String,
        sourceLabel: String = "Imported Email",
        defaultDate: Date = Date()
    ) -> FilteredEmailMessage? {
        let normalized = rawContent
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        let (headers, rawBody) = splitHeadersAndBody(normalized)
        let hasEmailHeaders = headers["from"] != nil || headers["subject"] != nil || headers["content-type"] != nil

        let subject: String
        let sender: String
        let dateIso: String
        let bodyText: String
        let isHtml: Bool

        if hasEmailHeaders {
            subject = decodeRFC2047(headers["subject"] ?? sourceLabel).trimmingCharacters(in: .whitespacesAndNewlines)
            sender = decodeRFC2047(headers["from"] ?? sourceLabel).trimmingCharacters(in: .whitespacesAndNewlines)
            dateIso = parseRFC2822DateISO(headers["date"]) ?? DetectedSubscription.formatISODate(defaultDate)

            let contentType = headers["content-type"] ?? "text/plain"
            let transferEncoding = headers["content-transfer-encoding"] ?? ""
            let extracted = extractMIMEBody(rawBody: rawBody, contentType: contentType, transferEncoding: transferEncoding)
            bodyText = extracted.text
            isHtml = extracted.isHtml
        } else {
            // Plain pasted email / receipt text
            let lines = normalized.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            let firstNonEmpty = lines.first(where: { !$0.isEmpty }) ?? sourceLabel
            subject = String(firstNonEmpty.prefix(120))
            sender = sourceLabel
            dateIso = DetectedSubscription.formatISODate(defaultDate)
            let looksHtml = normalized.lowercased().contains("<html") || normalized.lowercased().contains("<body") || normalized.lowercased().contains("<table")
            bodyText = normalized
            isHtml = looksHtml
        }

        let snippet = prepareSnippet(rawBody: bodyText, isHtml: isHtml)
        guard !snippet.isEmpty || !subject.isEmpty else { return nil }

        return FilteredEmailMessage(
            messageId: headers["message-id"] ?? UUID().uuidString,
            accountEmail: sourceLabel,
            sender: sender,
            subject: subject,
            dateIso: dateIso,
            bodySnippet: snippet
        )
    }

    /// Decodes RFC 2047 encoded-word header sequences (`=?UTF-8?B?...?=` and `=?UTF-8?Q?...?=`).
    public static func decodeRFC2047(_ input: String) -> String {
        guard input.contains("=?") else { return input }

        let ns = input as NSString
        let matches = rfc2047Regex.matches(in: input, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }

        var output = ""
        var cursor = 0
        for match in matches {
            let matchRange = match.range
            if matchRange.location > cursor {
                let between = ns.substring(with: NSRange(location: cursor, length: matchRange.location - cursor))
                // Per RFC 2047, linear whitespace strictly between two adjacent encoded-words is ignored.
                if cursor == 0 || !between.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    output += between
                }
            }

            let encodingType = ns.substring(with: match.range(at: 2)).uppercased()
            let payload = ns.substring(with: match.range(at: 3))

            if encodingType == "B", let data = Data(base64Encoded: payload),
               let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                output += decoded
            } else if encodingType == "Q" {
                let spaceRestored = payload.replacingOccurrences(of: "_", with: " ")
                output += decodeQuotedPrintable(spaceRestored)
            } else {
                output += ns.substring(with: matchRange)
            }

            cursor = matchRange.location + matchRange.length
        }

        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    public static func decodeQuotedPrintable(_ input: String) -> String {
        let unfolded = input
            .replacingOccurrences(of: "=\r\n", with: "")
            .replacingOccurrences(of: "=\n", with: "")

        var bytes: [UInt8] = []
        let utf8 = Array(unfolded.utf8)
        bytes.reserveCapacity(utf8.count)

        var i = 0
        while i < utf8.count {
            if utf8[i] == UInt8(ascii: "="), i + 2 < utf8.count,
               let hi = hexVal(utf8[i + 1]), let lo = hexVal(utf8[i + 2]) {
                bytes.append((hi << 4) | lo)
                i += 3
            } else {
                bytes.append(utf8[i])
                i += 1
            }
        }
        return String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1) ?? unfolded
    }

    public static func extractMIMEBody(
        rawBody: String,
        contentType: String,
        transferEncoding: String,
        depth: Int = 0
    ) -> (text: String, isHtml: Bool) {
        if depth > 4 {
            return (rawBody, contentType.lowercased().contains("html"))
        }

        let lowerCT = contentType.lowercased()
        if lowerCT.contains("multipart/"), let boundary = extractBoundary(from: contentType) {
            let delimiter = "--\(boundary)"
            let parts = rawBody.components(separatedBy: delimiter)

            var plainCandidate: String?
            var htmlCandidate: String?

            for part in parts.dropFirst() {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.hasPrefix("--") { continue }

                let (partHeaders, partBody) = splitHeadersAndBody(part.trimmingCharacters(in: .newlines))
                let partCT = (partHeaders["content-type"] ?? "text/plain").lowercased()
                let partTE = partHeaders["content-transfer-encoding"] ?? ""
                let disposition = (partHeaders["content-disposition"] ?? "").lowercased()
                if disposition.contains("attachment") { continue }

                if partCT.contains("multipart/") {
                    let nested = extractMIMEBody(
                        rawBody: partBody,
                        contentType: partHeaders["content-type"] ?? partCT,
                        transferEncoding: partTE,
                        depth: depth + 1
                    )
                    if !nested.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if !nested.isHtml && plainCandidate == nil {
                            plainCandidate = nested.text
                        } else if nested.isHtml && htmlCandidate == nil {
                            htmlCandidate = nested.text
                        }
                    }
                } else if partCT.contains("text/plain") && plainCandidate == nil {
                    let decoded = decodeBodyPayload(partBody, transferEncoding: partTE)
                    if !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        plainCandidate = decoded
                    }
                } else if partCT.contains("text/html") && htmlCandidate == nil {
                    let decoded = decodeBodyPayload(partBody, transferEncoding: partTE)
                    if !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        htmlCandidate = decoded
                    }
                }
            }

            if let plainCandidate { return (plainCandidate, false) }
            if let htmlCandidate { return (htmlCandidate, true) }
        }

        let decoded = decodeBodyPayload(rawBody, transferEncoding: transferEncoding)
        let isHtml = lowerCT.contains("text/html") || decoded.lowercased().contains("<html") || decoded.lowercased().contains("<body")
        return (decoded, isHtml)
    }

    public static func parseRFC2822DateISO(_ headerValue: String?) -> String? {
        guard var value = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        // Strip trailing parenthetical timezone label e.g. "(UTC)" or "(PST)"
        if let parenStart = value.firstIndex(of: "(") {
            value = String(value[..<parenStart]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        rfc2822DateLock.lock()
        defer { rfc2822DateLock.unlock() }
        for formatter in rfc2822DateFormatters {
            if let date = formatter.date(from: value) {
                return DetectedSubscription.formatISODate(date)
            }
        }
        return nil
    }

    // MARK: - Internal MIME Helpers

    public static func splitHeadersAndBody(_ normalizedText: String) -> (headers: [String: String], body: String) {
        let separatorRange = normalizedText.range(of: "\n\n")
        let headerBlock: String
        let body: String
        if let separatorRange {
            headerBlock = String(normalizedText[..<separatorRange.lowerBound])
            body = String(normalizedText[separatorRange.upperBound...])
        } else {
            headerBlock = normalizedText
            body = ""
        }

        // Unfold RFC 5322 folded headers (continuation lines starting with space or tab)
        var unfoldedLines: [String] = []
        for line in headerBlock.components(separatedBy: "\n") {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                unfoldedLines.append(line)
            }
        }

        var headers: [String: String] = [:]
        for line in unfoldedLines {
            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let name = line[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, headers[name] == nil {
                headers[name] = value
            }
        }
        return (headers, body)
    }

    private static func extractBoundary(from contentType: String) -> String? {
        let ns = contentType as NSString
        guard let match = mimeBoundaryRegex.firstMatch(in: contentType, options: [], range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private static func decodeBodyPayload(_ rawBody: String, transferEncoding: String) -> String {
        let enc = transferEncoding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if enc == "base64" {
            let cleaned = rawBody.components(separatedBy: .whitespacesAndNewlines).joined()
            if let data = Data(base64Encoded: cleaned),
               let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                return text
            }
        } else if enc == "quoted-printable" {
            return decodeQuotedPrintable(rawBody)
        }
        return rawBody
    }

    private static func hexVal(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
        default: return nil
        }
    }

    private static func decodeBasicHtmlEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&euro;", with: "€")
            .replacingOccurrences(of: "&pound;", with: "£")
            .replacingOccurrences(of: "&yen;", with: "¥")
    }

    private static func hasMatch(_ regex: NSRegularExpression, in text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    private static func replacingMatches(
        _ regex: NSRegularExpression,
        in text: String,
        transform: (NSTextCheckingResult, String) -> String
    ) -> String {
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }

        var result = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            result += transform(match, text)
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            result += ns.substring(from: cursor)
        }
        return result
    }
}
