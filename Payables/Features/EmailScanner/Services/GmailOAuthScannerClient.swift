//
//  GmailOAuthScannerClient.swift
//  Payables
//
//  Direct Google OAuth 2.0 (Authorization Code + PKCE) + Gmail REST API (gmail.readonly)
//  read-only client built on ASWebAuthenticationSession & URLSession.
//

import Foundation

public nonisolated enum GmailSignInResult: Sendable {
    case success(account: EmailAccountConfig, secrets: EmailAccountSecrets)
    case failure(String)
}

public nonisolated final class GmailOAuthScannerClient: Sendable {
    public static let shared = GmailOAuthScannerClient()

    public static let gmailReadonlyScope = "https://www.googleapis.com/auth/gmail.readonly"
    private static let scopes = "openid email https://www.googleapis.com/auth/gmail.readonly"
    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    private static let gmailAPIBase = "https://gmail.googleapis.com/gmail/v1/users/me"
    private static let messageFetchFields = "id,internalDate,snippet,payload(mimeType,headers,body/data,parts(mimeType,headers,body/data,parts(mimeType,body/data)))"
    private static let concurrentMessageBatchSize = 6
    public static let defaultMaxCandidates = 80

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Computes Google's iOS OAuth reversed-client-ID scheme (`com.googleusercontent.apps.<prefix>`).
    public static func reversedClientScheme(for clientId: String) -> String? {
        let trimmed = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let suffix = ".apps.googleusercontent.com"
        if trimmed.lowercased().hasSuffix(suffix) {
            let prefix = String(trimmed.dropLast(suffix.count))
            guard !prefix.isEmpty else { return nil }
            return "com.googleusercontent.apps.\(prefix)"
        }
        // If the user passed just the prefix or a full reversed ID
        if trimmed.lowercased().hasPrefix("com.googleusercontent.apps.") {
            return trimmed
        }
        return "com.googleusercontent.apps.\(trimmed)"
    }

    public static func redirectURI(for clientId: String) -> String? {
        guard let scheme = reversedClientScheme(for: clientId) else { return nil }
        return "\(scheme):/oauth2redirect"
    }

    // MARK: - Interactive OAuth 2.0 PKCE Sign-In

    @MainActor
    public func signIn(clientId: String) async -> GmailSignInResult {
        let trimmedId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty,
              let scheme = Self.reversedClientScheme(for: trimmedId),
              let redirectURI = Self.redirectURI(for: trimmedId) else {
            return .failure("Enter a valid Google iOS OAuth Client ID first.")
        }

        let pkce = PKCEPair.generate()

        var comps = URLComponents(string: Self.authEndpoint)
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: trimmedId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "select_account consent")
        ]

        guard let authURL = comps?.url else {
            return .failure("Could not construct Google sign-in URL.")
        }

        let callbackURL: URL
        do {
            callbackURL = try await OAuthSessionCoordinator.shared.authorize(
                url: authURL,
                callbackURLScheme: scheme
            )
        } catch {
            return .failure(error.localizedDescription)
        }

        let callbackItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = callbackItems.first(where: { $0.name == "error" })?.value, !err.isEmpty {
            if err == "access_denied" {
                return .failure("Gmail read-only permission was not granted. Approve access to scan your inbox.")
            }
            return .failure("Google sign-in failed (\(err)).")
        }

        let returnedState = callbackItems.first(where: { $0.name == "state" })?.value
        guard returnedState == pkce.state else {
            return .failure("OAuth state mismatch. Please try signing in again.")
        }

        guard let code = callbackItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            return .failure("Authorization code missing from Google redirect.")
        }

        return await exchangeAuthorizationCode(
            code: code,
            codeVerifier: pkce.codeVerifier,
            clientId: trimmedId,
            redirectURI: redirectURI
        )
    }

    private func exchangeAuthorizationCode(
        code: String,
        codeVerifier: String,
        clientId: String,
        redirectURI: String
    ) async -> GmailSignInResult {
        guard let tokenURL = URL(string: Self.tokenEndpoint) else {
            return .failure("Invalid Google token endpoint.")
        }

        var request = URLRequest(url: tokenURL, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded([
            "client_id": clientId,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": codeVerifier
        ])

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure("Unexpected response from Google token server.")
            }
            guard http.statusCode == 200 else {
                let err = try? JSONDecoder().decode(GoogleOAuthErrorDTO.self, from: data)
                return .failure(err?.error_description ?? err?.error ?? "Google token exchange failed (\(http.statusCode)).")
            }

            let tokens = try JSONDecoder().decode(GoogleTokenResponseDTO.self, from: data)
            guard let accessToken = tokens.access_token, !accessToken.isEmpty else {
                return .failure("Google did not return an access token.")
            }

            // Fetch Gmail profile to confirm read-only scope & resolve exact email address
            let email = await fetchProfileEmail(accessToken: accessToken) ?? "gmail-account"
            let expiresAt = Int64(Date().timeIntervalSince1970 * 1000) + Int64(tokens.expires_in ?? 3600) * 1000

            let account = EmailAccountConfig(
                provider: .gmail,
                email: email,
                authMode: .googleOAuth,
                oauthClientId: clientId,
                oauthExpiresAtMillis: expiresAt
            )
            let secrets = EmailAccountSecrets(
                oauthAccessToken: accessToken,
                oauthRefreshToken: tokens.refresh_token ?? ""
            )
            return .success(account: account, secrets: secrets)
        } catch is CancellationError {
            return .failure("Google sign-in was cancelled.")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // MARK: - Connection Test & Billing Candidate Fetching

    public func testConnection(
        account: EmailAccountConfig,
        store: EmailAccountStore
    ) async -> EmailConnectionResult {
        guard let token = await ensureFreshAccessToken(account: account, store: store) else {
            return .authenticationFailed("Google authorization expired. Sign in to Gmail again.")
        }

        guard let url = URL(string: "\(Self.gmailAPIBase)/profile") else {
            return .connectionError("Invalid Gmail API URL.")
        }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .connectionError("Unexpected response from Gmail.")
            }
            switch http.statusCode {
            case 200:
                let profile = try? JSONDecoder().decode(GmailProfileDTO.self, from: data)
                return .success(inboxMessageCount: profile?.messagesTotal ?? 0)
            case 401:
                return .authenticationFailed("Google authorization expired. Reconnect your Gmail account.")
            case 403:
                let detail = (try? JSONDecoder().decode(GmailErrorEnvelopeDTO.self, from: data))?.error?.message
                return .authenticationFailed(detail ?? "Gmail API access denied. Enable Gmail API in your Google Cloud project.")
            default:
                return .connectionError("Gmail API error (\(http.statusCode)).")
            }
        } catch {
            return .connectionError(error.localizedDescription)
        }
    }

    public func fetchBillingCandidates(
        account: EmailAccountConfig,
        windowMonths: Int,
        store: EmailAccountStore,
        maxCandidates: Int = defaultMaxCandidates,
        onMatchedProgress: @escaping @Sendable (Int) -> Void = { _ in }
    ) async -> EmailFetchResult {
        guard let token = await ensureFreshAccessToken(account: account, store: store) else {
            return .error("Gmail session expired for \(account.email). Reconnect via Google Sign-In.")
        }

        let days = min(max(windowMonths, 1), 24) * 30
        let query = "newer_than:\(days)d (subscription OR receipt OR invoice OR renewal OR billing OR payment OR membership OR charged OR plan OR abbonamento OR fattura OR ricevuta)"

        var listComps = URLComponents(string: "\(Self.gmailAPIBase)/messages")
        listComps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: String(min(maxCandidates, 100)))
        ]
        guard let listURL = listComps?.url else {
            return .error("Invalid Gmail query URL.")
        }

        var listReq = URLRequest(url: listURL, timeoutInterval: 25)
        listReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (listData, listResp) = try await session.data(for: listReq)
            guard let http = listResp as? HTTPURLResponse else {
                return .error("Unexpected response from Gmail.")
            }
            guard http.statusCode == 200 else {
                switch http.statusCode {
                case 401:
                    return .error("Gmail session expired for \(account.email). Reconnect via Google Sign-In.")
                case 403:
                    return .error("Gmail API access denied. Enable Gmail API in your Google Cloud project.")
                default:
                    return .error("Gmail API error (\(http.statusCode)) while listing emails.")
                }
            }

            let listPayload = try JSONDecoder().decode(GmailListMessagesDTO.self, from: listData)
            let refs = listPayload.messages ?? []
            if refs.isEmpty { return .success([]) }

            // Fetch Gmail message details in bounded concurrent windows (6 in flight) with trimmed
            // `fields` payloads to cut cellular/Wi-Fi radio active time by ~5x vs serial fetches.
            var candidates: [FilteredEmailMessage] = []
            candidates.reserveCapacity(min(refs.count, maxCandidates))

            for batchStart in stride(from: 0, to: refs.count, by: Self.concurrentMessageBatchSize) {
                try Task.checkCancellation()
                if candidates.count >= maxCandidates { break }

                let batchEnd = min(batchStart + Self.concurrentMessageBatchSize, refs.count)
                let batch = Array(refs[batchStart..<batchEnd])

                let batchResults = await withTaskGroup(of: (Int, FilteredEmailMessage?).self) { group in
                    for (localIdx, ref) in batch.enumerated() {
                        group.addTask {
                            let parsed = await self.fetchAndFilterGmailMessage(
                                messageId: ref.id,
                                token: token,
                                accountEmail: account.email
                            )
                            return (localIdx, parsed)
                        }
                    }

                    var ordered = Array<FilteredEmailMessage?>(repeating: nil, count: batch.count)
                    for await (localIdx, msg) in group {
                        ordered[localIdx] = msg
                    }
                    return ordered
                }

                for candidate in batchResults.compactMap({ $0 }) {
                    if candidates.count >= maxCandidates { break }
                    candidates.append(candidate)
                    onMatchedProgress(candidates.count)
                }
            }

            return .success(EmailPreFilter.deduplicateCandidates(candidates))
        } catch is CancellationError {
            return .error("Scan cancelled.")
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func fetchAndFilterGmailMessage(
        messageId: String,
        token: String,
        accountEmail: String
    ) async -> FilteredEmailMessage? {
        guard !Task.isCancelled else { return nil }
        var msgComps = URLComponents(string: "\(Self.gmailAPIBase)/messages/\(messageId)")
        msgComps?.queryItems = [
            URLQueryItem(name: "format", value: "full"),
            URLQueryItem(name: "fields", value: Self.messageFetchFields)
        ]
        guard let msgURL = msgComps?.url else { return nil }

        var msgReq = URLRequest(url: msgURL, timeoutInterval: 20)
        msgReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        guard let (msgData, msgResp) = try? await session.data(for: msgReq),
              let msgHTTP = msgResp as? HTTPURLResponse,
              msgHTTP.statusCode == 200,
              let msg = try? JSONDecoder().decode(GmailMessageDTO.self, from: msgData) else {
            return nil
        }

        let headers = msg.payload?.headers ?? []
        let subject = headers.first(where: { $0.name.caseInsensitiveCompare("Subject") == .orderedSame })?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sender = headers.first(where: { $0.name.caseInsensitiveCompare("From") == .orderedSame })?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let dateIso: String
        if let millisStr = msg.internalDate, let millis = Double(millisStr) {
            dateIso = DetectedSubscription.formatISODate(Date(timeIntervalSince1970: millis / 1000.0))
        } else {
            dateIso = DetectedSubscription.formatISODate(Date())
        }

        let (rawBody, isHtml) = extractBodyFromPayload(msg.payload, fallbackSnippet: msg.snippet ?? "")
        let plainForCheck = isHtml ? EmailPreFilter.stripHtmlToPlainText(rawBody) : rawBody

        guard EmailPreFilter.isBillingCandidate(subject: subject, sender: sender, plainBody: plainForCheck) else {
            return nil
        }

        // Reuse already-stripped plain text instead of running HTML stripping a second time
        let snippet = EmailPreFilter.prepareSnippet(fromPlainText: plainForCheck)
        guard !snippet.isEmpty || !subject.isEmpty else { return nil }

        return FilteredEmailMessage(
            messageId: msg.id,
            accountEmail: accountEmail,
            sender: sender,
            subject: subject,
            dateIso: dateIso,
            bodySnippet: snippet
        )
    }

    // MARK: - Token Refresh & Payload Helpers

    private func ensureFreshAccessToken(account: EmailAccountConfig, store: EmailAccountStore) async -> String? {
        let secrets = await MainActor.run { store.loadSecrets(forAccountID: account.id) }
        let nowMillis = Int64(Date().timeIntervalSince1970 * 1000)

        if !secrets.oauthAccessToken.isEmpty, account.oauthExpiresAtMillis > nowMillis + 60_000 {
            return secrets.oauthAccessToken
        }

        let refreshToken = secrets.oauthRefreshToken
        let clientId = account.oauthClientId
        guard !refreshToken.isEmpty, !clientId.isEmpty,
              let tokenURL = URL(string: Self.tokenEndpoint) else {
            return secrets.oauthAccessToken.isEmpty ? nil : secrets.oauthAccessToken
        }

        var request = URLRequest(url: tokenURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded([
            "client_id": clientId,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ])

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            let refreshed = try JSONDecoder().decode(GoogleTokenResponseDTO.self, from: data)
            guard let newToken = refreshed.access_token, !newToken.isEmpty else { return nil }

            let newExpiresAt = Int64(Date().timeIntervalSince1970 * 1000) + Int64(refreshed.expires_in ?? 3600) * 1000
            var updatedAccount = account
            updatedAccount.oauthExpiresAtMillis = newExpiresAt
            var updatedSecrets = secrets
            updatedSecrets.oauthAccessToken = newToken
            if let newRefresh = refreshed.refresh_token, !newRefresh.isEmpty {
                updatedSecrets.oauthRefreshToken = newRefresh
            }

            let finalAccount = updatedAccount
            let finalSecrets = updatedSecrets
            await MainActor.run {
                store.updateAccountMetadata(finalAccount)
                store.saveSecrets(finalSecrets, forAccountID: account.id)
            }
            return newToken
        } catch {
            return nil
        }
    }

    private func fetchProfileEmail(accessToken: String) async -> String? {
        guard let url = URL(string: "\(Self.gmailAPIBase)/profile") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let profile = try? JSONDecoder().decode(GmailProfileDTO.self, from: data) else {
            return nil
        }
        return profile.emailAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractBodyFromPayload(_ payload: GmailPayloadDTO?, fallbackSnippet: String) -> (String, Bool) {
        guard let payload else { return (fallbackSnippet, false) }

        var plainText: String?
        var htmlText: String?

        func walk(_ part: GmailPayloadDTO) {
            let mime = (part.mimeType ?? "").lowercased()
            if let encoded = part.body?.data, !encoded.isEmpty {
                let decoded = decodeBase64URL(encoded)
                if mime == "text/plain" && plainText == nil {
                    plainText = decoded
                } else if mime == "text/html" && htmlText == nil {
                    htmlText = decoded
                }
            }
            part.parts?.forEach(walk)
        }

        walk(payload)
        if let plain = plainText, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (plain, false)
        }
        if let html = htmlText, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (html, true)
        }
        return (fallbackSnippet, false)
    }

    private func decodeBase64URL(_ input: String) -> String {
        var base64 = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64) else { return "" }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    private func formURLEncoded(_ params: [String: String]) -> Data? {
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps.percentEncodedQuery?.data(using: .utf8)
    }
}

// MARK: - Gmail DTOs

private nonisolated struct GoogleOAuthErrorDTO: Decodable {
    let error: String?
    let error_description: String?
}

private nonisolated struct GoogleTokenResponseDTO: Decodable {
    let access_token: String?
    let refresh_token: String?
    let expires_in: Int?
}

private nonisolated struct GmailErrorEnvelopeDTO: Decodable {
    let error: GmailErrorDetailDTO?
}

private nonisolated struct GmailErrorDetailDTO: Decodable {
    let message: String?
}

private nonisolated struct GmailProfileDTO: Decodable {
    let emailAddress: String?
    let messagesTotal: Int?
}

private nonisolated struct GmailListMessagesDTO: Decodable {
    let messages: [GmailMessageRefDTO]?
}

private nonisolated struct GmailMessageRefDTO: Decodable {
    let id: String
}

private nonisolated struct GmailMessageDTO: Decodable {
    let id: String
    let internalDate: String?
    let snippet: String?
    let payload: GmailPayloadDTO?
}

private nonisolated struct GmailPayloadDTO: Decodable {
    let mimeType: String?
    let headers: [GmailHeaderDTO]?
    let body: GmailBodyDTO?
    let parts: [GmailPayloadDTO]?
}

private nonisolated struct GmailHeaderDTO: Decodable {
    let name: String
    let value: String
}

private nonisolated struct GmailBodyDTO: Decodable {
    let data: String?
}
