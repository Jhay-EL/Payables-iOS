//
//  ImapEmailScannerClient.swift
//  Payables
//
//  Pure Swift read-only IMAP4rev1-over-TLS client built on Apple's Network.framework.
//  Strictly uses `EXAMINE INBOX` (read-only) and `BODY.PEEK[...]` so unread flags
//  are never altered and zero messages can be modified or deleted.
//

import Foundation
import Network

public nonisolated enum ImapClientError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case connectionFailed(String)
    case authenticationFailed(String)
    case protocolError(String)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let msg): return msg
        case .connectionFailed(let msg): return msg
        case .authenticationFailed(let msg): return msg
        case .protocolError(let msg): return msg
        case .timeout: return "Timed out waiting for IMAP server response."
        }
    }
}

public nonisolated final class ImapEmailScannerClient: Sendable {
    public static let shared = ImapEmailScannerClient()

    public static let defaultMaxCandidates = 100
    private static let maxRawMessageBytes = 128 * 1024 // Cap body download at 128 KB per email
    private static let headerBatchSize = 25
    private static let headerFieldsSection = "HEADER.FIELDS (FROM SUBJECT DATE MESSAGE-ID CONTENT-TYPE CONTENT-TRANSFER-ENCODING)"

    private static let imapDateLock = NSLock()
    private static let imapSearchDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd-MMM-yyyy"
        return formatter
    }()

    private static let serverSearchSubjectTerms: [String] = [
        "subscription",
        "receipt",
        "invoice",
        "renewal",
        "billing",
        "payment",
        "membership",
        "charged",
        "plan",
        "abbonamento",
        "fattura",
        "ricevuta"
    ]

    public init() {}

    // MARK: - Connection Test

    public func testConnection(account: EmailAccountConfig, password: String) async -> EmailConnectionResult {
        let host = account.effectiveHost
        guard !host.isEmpty else {
            return .connectionError("IMAP host is required.")
        }
        guard !account.email.isEmpty, !password.isEmpty else {
            return .authenticationFailed("Email address and App Password are required.")
        }

        let session = ImapTLSSession(host: host, port: account.effectivePort)
        do {
            try await session.connect()
            defer { Task { await session.close() } }

            try await session.login(username: account.email, password: password)
            let messageCount = try await session.examineInbox()
            await session.logoutQuietly()
            return .success(inboxMessageCount: messageCount)
        } catch let err as ImapClientError {
            switch err {
            case .authenticationFailed(let msg):
                if account.provider == .outlook {
                    return .authenticationFailed("Microsoft no longer supports IMAP App Passwords for Outlook/Hotmail. Connect via \"Continue with Microsoft\" instead.")
                }
                return .authenticationFailed(msg)
            case .connectionFailed(let msg), .invalidEndpoint(let msg), .protocolError(let msg):
                return .connectionError(msg)
            case .timeout:
                return .connectionError("Timed out connecting to \(host):\(account.effectivePort).")
            }
        } catch is CancellationError {
            return .connectionError("Connection cancelled.")
        } catch {
            return .connectionError(error.localizedDescription)
        }
    }

    // MARK: - Fetch Read-Only Billing Candidates

    public func fetchBillingCandidates(
        account: EmailAccountConfig,
        password: String,
        windowMonths: Int,
        maxCandidates: Int = defaultMaxCandidates,
        onMatchedProgress: @escaping @Sendable (Int) -> Void = { _ in }
    ) async -> EmailFetchResult {
        let host = account.effectiveHost
        guard !host.isEmpty else {
            return .error("IMAP host is missing for \(account.displayLabel).")
        }
        guard !account.email.isEmpty, !password.isEmpty else {
            return .error("Missing credentials for \(account.displayLabel).")
        }

        let session = ImapTLSSession(host: host, port: account.effectivePort)
        do {
            try await session.connect()
            defer { Task { await session.close() } }

            try await session.login(username: account.email, password: password)
            _ = try await session.examineInbox()

            let clampedMonths = min(max(windowMonths, 1), 24)
            let cutoffDate = Calendar(identifier: .gregorian).date(byAdding: .month, value: -clampedMonths, to: Date()) ?? Date()
            let imapDateString = Self.formatImapSearchDate(cutoffDate)

            // Try targeted server-side subject search first; fall back to date-only search if server rejects nested OR.
            var uids = (try? await session.searchBillingUIDs(sinceDate: imapDateString, subjectTerms: Self.serverSearchSubjectTerms)) ?? []
            if uids.isEmpty {
                uids = try await session.searchSinceUIDs(sinceDate: imapDateString)
            }
            guard !uids.isEmpty else {
                await session.logoutQuietly()
                return .success([])
            }

            // Process newest UIDs first, bounded to prevent runaway inbox scans
            let orderedUIDs = Array(uids.reversed().prefix(250))
            var candidates: [FilteredEmailMessage] = []

            // Batch header pre-fetching (25 UIDs per round trip) instead of up to 250 serial
            // IMAP commands, dramatically reducing TLS socket & cellular modem active time.
            for batchStart in stride(from: 0, to: orderedUIDs.count, by: Self.headerBatchSize) {
                try Task.checkCancellation()
                if candidates.count >= maxCandidates { break }

                let batchEnd = min(batchStart + Self.headerBatchSize, orderedUIDs.count)
                let batchUIDs = Array(orderedUIDs[batchStart..<batchEnd])
                let batchedHeaders = (try? await session.fetchHeaderBatch(
                    uids: batchUIDs,
                    section: Self.headerFieldsSection
                )) ?? [:]

                for uid in batchUIDs {
                    try Task.checkCancellation()
                    if candidates.count >= maxCandidates { break }

                    // Step 1: Use batched header or fall back cleanly to single-UID peek if omitted by server
                    let headerRaw: String
                    if let cachedHeader = batchedHeaders[uid] {
                        headerRaw = cachedHeader
                    } else if let fallbackHeader = try? await session.fetchBodyPeek(uid: uid, section: Self.headerFieldsSection) {
                        headerRaw = fallbackHeader
                    } else {
                        continue
                    }

                    let normalizedHeader = headerRaw
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n")
                    let (headers, _) = EmailPreFilter.splitHeadersAndBody(normalizedHeader + "\n\n")

                    let subject = EmailPreFilter.decodeRFC2047(headers["subject"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let sender = EmailPreFilter.decodeRFC2047(headers["from"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let dateIso = EmailPreFilter.parseRFC2822DateISO(headers["date"]) ?? DetectedSubscription.formatISODate(Date())

                    // Quick header noise filter before downloading message text
                    let lowerHeader = "\(subject.lowercased()) \(sender.lowercased())"
                    let hasHeaderSignal = EmailPreFilter.billingKeywords.contains(where: { lowerHeader.contains($0) })
                    if !hasHeaderSignal && orderedUIDs.count > 60 {
                        continue
                    }

                    // Step 2: Peek text body (capped at maxRawMessageBytes, leaves \Seen untouched)
                    guard let bodyRaw = try? await session.fetchBodyPeek(uid: uid, section: "TEXT", partialBytes: Self.maxRawMessageBytes) else {
                        continue
                    }

                    let contentType = headers["content-type"] ?? "text/plain"
                    let transferEncoding = headers["content-transfer-encoding"] ?? ""
                    let normalizedBody = bodyRaw
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n")
                    let extracted = EmailPreFilter.extractMIMEBody(
                        rawBody: normalizedBody,
                        contentType: contentType,
                        transferEncoding: transferEncoding
                    )

                    let plainForCheck = extracted.isHtml
                        ? EmailPreFilter.stripHtmlToPlainText(extracted.text)
                        : extracted.text

                    guard EmailPreFilter.isBillingCandidate(subject: subject, sender: sender, plainBody: plainForCheck) else {
                        continue
                    }

                    // Reuse already-stripped plain text instead of running HTML stripping a second time
                    let snippet = EmailPreFilter.prepareSnippet(fromPlainText: plainForCheck)
                    guard !snippet.isEmpty || !subject.isEmpty else { continue }

                    let msgId = headers["message-id"]?.trimmingCharacters(in: .whitespacesAndNewlines)
                    candidates.append(
                        FilteredEmailMessage(
                            messageId: (msgId?.isEmpty == false ? msgId! : "\(account.id)_\(uid)"),
                            accountEmail: account.email,
                            sender: sender,
                            subject: subject,
                            dateIso: dateIso,
                            bodySnippet: snippet
                        )
                    )
                    onMatchedProgress(candidates.count)
                }
            }

            await session.logoutQuietly()
            return .success(EmailPreFilter.deduplicateCandidates(candidates))
        } catch let err as ImapClientError {
            return .error(err.localizedDescription)
        } catch is CancellationError {
            return .error("Scan cancelled.")
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: - Testable Static Protocol Helpers

    public static func formatImapSearchDate(_ date: Date) -> String {
        imapDateLock.lock()
        defer { imapDateLock.unlock() }
        return imapSearchDateFormatter.string(from: date)
    }

    public static func escapeImapQuotedString(_ raw: String) -> String {
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        return "\"\(escaped)\""
    }

    public static func buildSubjectOrClause(terms: [String]) -> String {
        guard !terms.isEmpty else { return "" }
        if terms.count == 1 {
            return "SUBJECT \(escapeImapQuotedString(terms[0]))"
        }
        var clause = "SUBJECT \(escapeImapQuotedString(terms.last!))"
        for term in terms.dropLast().reversed() {
            clause = "OR SUBJECT \(escapeImapQuotedString(term)) \(clause)"
        }
        return clause
    }

    public static func parseSearchResponseUIDs(from lines: [String]) -> [Int] {
        var uids: [Int] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.uppercased().hasPrefix("* SEARCH") else { continue }
            let tokens = trimmed.dropFirst("* SEARCH".count).split(separator: " ")
            for token in tokens {
                if let uid = Int(token) {
                    uids.append(uid)
                }
            }
        }
        return uids
    }

    public static func parseExistsCount(from lines: [String]) -> Int {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("* "), trimmed.uppercased().hasSuffix(" EXISTS") {
                let parts = trimmed.split(separator: " ")
                if parts.count >= 3, let count = Int(parts[1]) {
                    return count
                }
            }
        }
        return 0
    }

    /// Extracts the literal byte length from an IMAP response line ending with `{1234}`.
    public static func parseTrailingLiteralLength(from line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("}"), let openBrace = trimmed.lastIndex(of: "{") else {
            return nil
        }
        let numberPart = trimmed[trimmed.index(after: openBrace)..<trimmed.index(before: trimmed.endIndex)]
        return Int(numberPart)
    }

    /// Extracts the numeric `UID <number>` token from an IMAP `FETCH` response line.
    public static func parseUIDFromFetchLine(_ line: String) -> Int? {
        let upper = line.uppercased()
        var searchStart = upper.startIndex
        while let range = upper.range(of: "UID ", range: searchStart..<upper.endIndex) {
            let validBoundary: Bool
            if range.lowerBound == upper.startIndex {
                validBoundary = true
            } else {
                let prev = upper[upper.index(before: range.lowerBound)]
                validBoundary = prev == " " || prev == "(" || prev == "\t"
            }
            if validBoundary {
                var idx = range.upperBound
                while idx < upper.endIndex && upper[idx] == " " {
                    idx = upper.index(after: idx)
                }
                let digitsStart = idx
                while idx < upper.endIndex && upper[idx].isNumber {
                    idx = upper.index(after: idx)
                }
                if digitsStart < idx, let uid = Int(upper[digitsStart..<idx]) {
                    return uid
                }
            }
            searchStart = range.upperBound
        }
        return nil
    }
}

// MARK: - Low-Level TLS IMAP Actor Session

private actor ImapTLSSession {
    private let host: String
    private let port: Int
    private let queue = DispatchQueue(label: "com.app.payables.imap.tls")

    private var connection: NWConnection?
    private var buffer = Data()
    private var tagCounter = 0

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func connect() async throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            throw ImapClientError.invalidEndpoint("Invalid IMAP port: \(port)")
        }

        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)
        let params = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        self.connection = conn

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let resumed = LockedFlag()
            let timeoutItem = DispatchWorkItem {
                if resumed.trySet() {
                    conn.cancel()
                    continuation.resume(throwing: ImapClientError.timeout)
                }
            }
            queue.asyncAfter(deadline: .now() + 15, execute: timeoutItem)

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if resumed.trySet() {
                        timeoutItem.cancel()
                        continuation.resume(returning: ())
                    }
                case .failed(let error):
                    if resumed.trySet() {
                        timeoutItem.cancel()
                        continuation.resume(throwing: ImapClientError.connectionFailed(error.localizedDescription))
                    }
                case .waiting(let error):
                    if resumed.trySet() {
                        timeoutItem.cancel()
                        conn.cancel()
                        continuation.resume(throwing: ImapClientError.connectionFailed(error.localizedDescription))
                    }
                case .cancelled:
                    if resumed.trySet() {
                        timeoutItem.cancel()
                        continuation.resume(throwing: ImapClientError.connectionFailed("Connection cancelled."))
                    }
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }

        // Read initial IMAP server greeting (* OK ...)
        let greeting = try await readLine()
        if !greeting.uppercased().hasPrefix("* OK") && !greeting.uppercased().hasPrefix("* PREAUTH") {
            throw ImapClientError.connectionFailed("Unexpected IMAP greeting: \(greeting)")
        }
    }

    func login(username: String, password: String) async throws {
        let user = ImapEmailScannerClient.escapeImapQuotedString(username)
        let pass = ImapEmailScannerClient.escapeImapQuotedString(password)
        let (_, statusLine) = try await sendCommand("LOGIN \(user) \(pass)")
        if !isOK(statusLine) {
            throw ImapClientError.authenticationFailed("Authentication failed. Verify your email address and App Password.")
        }
    }

    /// Strictly read-only `EXAMINE INBOX` (never mutates flags or deletes messages).
    func examineInbox() async throws -> Int {
        let (lines, statusLine) = try await sendCommand("EXAMINE INBOX")
        guard isOK(statusLine) else {
            throw ImapClientError.protocolError("Could not open INBOX in read-only mode.")
        }
        return ImapEmailScannerClient.parseExistsCount(from: lines)
    }

    func searchBillingUIDs(sinceDate: String, subjectTerms: [String]) async throws -> [Int] {
        let orClause = ImapEmailScannerClient.buildSubjectOrClause(terms: subjectTerms)
        let (lines, statusLine) = try await sendCommand("UID SEARCH SINCE \(sinceDate) \(orClause)")
        guard isOK(statusLine) else {
            throw ImapClientError.protocolError("IMAP subject search unsupported.")
        }
        return ImapEmailScannerClient.parseSearchResponseUIDs(from: lines)
    }

    func searchSinceUIDs(sinceDate: String) async throws -> [Int] {
        let (lines, statusLine) = try await sendCommand("UID SEARCH SINCE \(sinceDate)")
        guard isOK(statusLine) else {
            throw ImapClientError.protocolError("IMAP date search failed.")
        }
        return ImapEmailScannerClient.parseSearchResponseUIDs(from: lines)
    }

    func fetchBodyPeek(uid: Int, section: String, partialBytes: Int? = nil) async throws -> String {
        let partialSuffix = partialBytes.map { "<0.\($0)>" } ?? ""
        let (literals, statusLine) = try await sendCommandCapturingLiterals("UID FETCH \(uid) (BODY.PEEK[\(section)]\(partialSuffix))")
        guard isOK(statusLine), let firstLiteral = literals.first else {
            throw ImapClientError.protocolError("Failed to fetch message \(uid).")
        }
        return String(data: firstLiteral, encoding: .utf8)
            ?? String(data: firstLiteral, encoding: .isoLatin1)
            ?? ""
    }

    /// Fetches header blocks for a batch of UIDs in a single IMAP round trip (`UID FETCH u1,u2,... (UID BODY.PEEK[...])`).
    func fetchHeaderBatch(uids: [Int], section: String) async throws -> [Int: String] {
        guard !uids.isEmpty else { return [:] }
        let sequenceSet = uids.map(String.init).joined(separator: ",")
        let tag = nextTag()
        try await writeData(Data("\(tag) UID FETCH \(sequenceSet) (UID BODY.PEEK[\(section)])\r\n".utf8))

        var headersByUID: [Int: String] = [:]
        var pendingLiteralWithoutUID: Data? = nil

        while true {
            try Task.checkCancellation()
            let line = try await readLine()
            let lineUID = ImapEmailScannerClient.parseUIDFromFetchLine(line)

            if let pending = pendingLiteralWithoutUID, let uid = lineUID {
                let text = String(data: pending, encoding: .utf8) ?? String(data: pending, encoding: .isoLatin1) ?? ""
                headersByUID[uid] = text
                pendingLiteralWithoutUID = nil
            }

            if let literalLen = ImapEmailScannerClient.parseTrailingLiteralLength(from: line), literalLen > 0 {
                let data = try await readExactBytes(literalLen)
                if let uid = lineUID {
                    let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                    headersByUID[uid] = text
                } else {
                    pendingLiteralWithoutUID = data
                }
            }

            if line.hasPrefix("\(tag) ") {
                guard isOK(line) else {
                    throw ImapClientError.protocolError("Batched header fetch failed.")
                }
                return headersByUID
            }
        }
    }

    func logoutQuietly() async {
        _ = try? await sendCommand("LOGOUT")
    }

    func close() {
        connection?.cancel()
        connection = nil
        buffer.removeAll(keepingCapacity: false)
    }

    // MARK: - Command / Response Framing

    private func nextTag() -> String {
        tagCounter += 1
        return String(format: "A%04d", tagCounter)
    }

    private func isOK(_ statusLine: String) -> Bool {
        let parts = statusLine.split(separator: " ", maxSplits: 2)
        return parts.count >= 2 && parts[1].uppercased() == "OK"
    }

    private func sendCommand(_ command: String) async throws -> (untaggedLines: [String], statusLine: String) {
        let tag = nextTag()
        try await writeData(Data("\(tag) \(command)\r\n".utf8))

        var untagged: [String] = []
        while true {
            try Task.checkCancellation()
            let line = try await readLine()
            if let literalLen = ImapEmailScannerClient.parseTrailingLiteralLength(from: line), literalLen > 0 {
                _ = try await readExactBytes(literalLen)
            }
            if line.hasPrefix("\(tag) ") {
                return (untagged, line)
            }
            untagged.append(line)
        }
    }

    private func sendCommandCapturingLiterals(_ command: String) async throws -> (literals: [Data], statusLine: String) {
        let tag = nextTag()
        try await writeData(Data("\(tag) \(command)\r\n".utf8))

        var literals: [Data] = []
        while true {
            try Task.checkCancellation()
            let line = try await readLine()
            if let literalLen = ImapEmailScannerClient.parseTrailingLiteralLength(from: line), literalLen > 0 {
                let data = try await readExactBytes(literalLen)
                literals.append(data)
            }
            if line.hasPrefix("\(tag) ") {
                return (literals, line)
            }
        }
    }

    private func writeData(_ data: Data) async throws {
        guard let conn = connection else {
            throw ImapClientError.connectionFailed("IMAP connection closed.")
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            conn.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: ImapClientError.connectionFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            })
        }
    }

    private func readLine() async throws -> String {
        let crlf = Data([0x0D, 0x0A])
        while true {
            if let range = buffer.range(of: crlf) {
                let lineData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                return String(data: lineData, encoding: .utf8)
                    ?? String(data: lineData, encoding: .isoLatin1)
                    ?? ""
            }
            try await fillBuffer()
        }
    }

    private func readExactBytes(_ count: Int) async throws -> Data {
        while buffer.count < count {
            try await fillBuffer()
        }
        let endIdx = buffer.index(buffer.startIndex, offsetBy: count)
        let chunk = buffer.subdata(in: buffer.startIndex..<endIdx)
        buffer.removeSubrange(buffer.startIndex..<endIdx)
        return chunk
    }

    private func fillBuffer() async throws {
        guard let conn = connection else {
            throw ImapClientError.connectionFailed("IMAP connection closed.")
        }
        let chunk: Data = try await withCheckedThrowingContinuation { continuation in
            let resumed = LockedFlag()
            let timeoutItem = DispatchWorkItem {
                if resumed.trySet() {
                    continuation.resume(throwing: ImapClientError.timeout)
                }
            }
            queue.asyncAfter(deadline: .now() + 20, execute: timeoutItem)

            conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, isComplete, error in
                if !resumed.trySet() { return }
                timeoutItem.cancel()
                if let error {
                    continuation.resume(throwing: ImapClientError.connectionFailed(error.localizedDescription))
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(throwing: ImapClientError.connectionFailed("IMAP server closed the connection unexpectedly."))
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
        buffer.append(chunk)
    }
}

private nonisolated final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func trySet() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !value else { return false }
        value = true
        return true
    }
}
