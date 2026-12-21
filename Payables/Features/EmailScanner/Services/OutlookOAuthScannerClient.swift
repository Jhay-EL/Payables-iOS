//
//  OutlookOAuthScannerClient.swift
//  Payables
//
//  Direct Microsoft OAuth 2.0 (Authorization Code + PKCE) + Microsoft Graph Mail.Read
//  read-only client built on ASWebAuthenticationSession & URLSession.
//

import Foundation

public nonisolated enum OutlookSignInResult: Sendable {
    case success(account: EmailAccountConfig, secrets: EmailAccountSecrets)
    case failure(String)
}

public nonisolated final class OutlookOAuthScannerClient: Sendable {
    public static let shared = OutlookOAuthScannerClient()

    public static let redirectScheme = "payables"
    public static let redirectURI = "payables://oauth/outlook"
    private static let authEndpoint = "https://login.microsoftonline.com/common/oauth2/v2.0/authorize"
    private static let tokenEndpoint = "https://login.microsoftonline.com/common/oauth2/v2.0/token"
    private static let graphAPIBase = "https://graph.microsoft.com/v1.0/me"
    private static let scopes = "openid email offline_access https://graph.microsoft.com/Mail.Read"
    public static let defaultMaxCandidates = 80

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Interactive OAuth 2.0 PKCE Sign-In

    @MainActor
    public func signIn(clientId: String) async -> OutlookSignInResult {
        let trimmedId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            return .failure("Enter your Microsoft Azure Application (client) ID first.")
        }

        let pkce = PKCEPair.generate()

        var comps = URLComponents(string: Self.authEndpoint)
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: trimmedId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_mode", value: "query"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "prompt", value: "select_account")
        ]

        guard let authURL = comps?.url else {
            return .failure("Could not construct Microsoft sign-in URL.")
        }

        let callbackURL: URL
        do {
            callbackURL = try await OAuthSessionCoordinator.shared.authorize(
                url: authURL,
                callbackURLScheme: Self.redirectScheme
            )
        } catch {
            return .failure(error.localizedDescription)
        }

        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = items.first(where: { $0.name == "error" })?.value, !err.isEmpty {
            let desc = items.first(where: { $0.name == "error_description" })?.value
            return .failure(desc ?? "Microsoft sign-in cancelled (\(err)).")
        }

        let returnedState = items.first(where: { $0.name == "state" })?.value
        guard returnedState == pkce.state else {
            return .failure("OAuth state mismatch. Please try signing in again.")
        }

        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            return .failure("Authorization code missing from Microsoft redirect.")
        }

        return await exchangeAuthorizationCode(
            code: code,
            codeVerifier: pkce.codeVerifier,
            clientId: trimmedId
        )
    }

    private func exchangeAuthorizationCode(
        code: String,
        codeVerifier: String,
        clientId: String
    ) async -> OutlookSignInResult {
        guard let tokenURL = URL(string: Self.tokenEndpoint) else {
            return .failure("Invalid Microsoft token endpoint.")
        }

        var request = URLRequest(url: tokenURL, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded([
            "client_id": clientId,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": codeVerifier,
            "scope": Self.scopes
        ])

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure("Unexpected response from Microsoft token server.")
            }
            guard http.statusCode == 200 else {
                let err = try? JSONDecoder().decode(MicrosoftErrorDTO.self, from: data)
                return .failure(err?.error_description ?? "Token exchange failed (\(http.statusCode)).")
            }

            let tokens = try JSONDecoder().decode(MicrosoftTokenDTO.self, from: data)
            guard let accessToken = tokens.access_token, !accessToken.isEmpty else {
                return .failure("Microsoft did not return an access token.")
            }

            let email = await fetchUserEmail(accessToken: accessToken) ?? "outlook-account"
            let expiresAt = Int64(Date().timeIntervalSince1970 * 1000) + Int64(tokens.expires_in ?? 3600) * 1000

            let account = EmailAccountConfig(
                provider: .outlook,
                email: email,
                authMode: .microsoftOAuth,
                oauthClientId: clientId,
                oauthExpiresAtMillis: expiresAt
            )
            let secrets = EmailAccountSecrets(
                oauthAccessToken: accessToken,
                oauthRefreshToken: tokens.refresh_token ?? ""
            )
            return .success(account: account, secrets: secrets)
        } catch is CancellationError {
            return .failure("Microsoft sign-in was cancelled.")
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
            return .authenticationFailed("Microsoft session expired. Reconnect your Outlook account.")
        }

        guard let url = URL(string: "\(Self.graphAPIBase)/mailFolders/inbox") else {
            return .connectionError("Invalid Microsoft Graph URL.")
        }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .connectionError("Unexpected response from Microsoft Graph.")
            }
            switch http.statusCode {
            case 200:
                let folder = try? JSONDecoder().decode(MicrosoftMailFolderDTO.self, from: data)
                return .success(inboxMessageCount: folder?.totalItemCount ?? 0)
            case 401:
                return .authenticationFailed("Microsoft authorization expired. Reconnect Outlook.")
            default:
                return .connectionError("Microsoft Graph error (\(http.statusCode)).")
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
            return .error("Microsoft session expired for \(account.email). Reconnect Outlook in settings.")
        }

        let clampedMonths = min(max(windowMonths, 1), 24)
        let cutoffDate = Calendar(identifier: .gregorian).date(byAdding: .month, value: -clampedMonths, to: Date()) ?? Date()
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]
        let cutoffIso = isoFormatter.string(from: cutoffDate)

        var comps = URLComponents(string: "\(Self.graphAPIBase)/messages")
        comps?.queryItems = [
            URLQueryItem(name: "$top", value: String(min(maxCandidates, 100))),
            URLQueryItem(name: "$select", value: "id,subject,from,receivedDateTime,body,bodyPreview"),
            URLQueryItem(name: "$filter", value: "receivedDateTime ge \(cutoffIso)"),
            URLQueryItem(name: "$orderby", value: "receivedDateTime desc")
        ]
        guard let url = comps?.url else {
            return .error("Invalid Microsoft Graph query URL.")
        }

        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // Request compact plain-text bodies from Microsoft Graph to cut network payload
        // size by ~5-10x and avoid client-side HTML regex stripping on large marketing emails.
        request.setValue(#"outlook.body-content-type="text""#, forHTTPHeaderField: "Prefer")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .error("Unexpected response from Microsoft Graph.")
            }
            guard http.statusCode == 200 else {
                if http.statusCode == 401 {
                    return .error("Microsoft session expired for \(account.email). Reconnect Outlook.")
                }
                return .error("Microsoft Graph error (\(http.statusCode)) while reading mail.")
            }

            let payload = try JSONDecoder().decode(MicrosoftMessagesResponseDTO.self, from: data)
            var candidates: [FilteredEmailMessage] = []

            for msg in payload.value ?? [] {
                try Task.checkCancellation()
                if candidates.count >= maxCandidates { break }

                let subject = msg.subject?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let senderName = msg.from?.emailAddress?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let senderAddr = msg.from?.emailAddress?.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let sender: String
                if !senderName.isEmpty && !senderAddr.isEmpty {
                    sender = "\(senderName) <\(senderAddr)>"
                } else {
                    sender = senderAddr.isEmpty ? senderName : senderAddr
                }

                let dateIso: String
                if let rcv = msg.receivedDateTime, rcv.count >= 10 {
                    dateIso = String(rcv.prefix(10))
                } else {
                    dateIso = DetectedSubscription.formatISODate(Date())
                }

                let isHtml = msg.body?.contentType?.caseInsensitiveCompare("html") == .orderedSame
                let rawBody = (msg.body?.content?.isEmpty == false ? msg.body?.content : nil) ?? (msg.bodyPreview ?? "")
                let plainForCheck = isHtml ? EmailPreFilter.stripHtmlToPlainText(rawBody) : rawBody

                guard EmailPreFilter.isBillingCandidate(subject: subject, sender: sender, plainBody: plainForCheck) else {
                    continue
                }

                // Reuse already-stripped plain text instead of stripping HTML twice
                let snippet = EmailPreFilter.prepareSnippet(fromPlainText: plainForCheck)
                guard !snippet.isEmpty || !subject.isEmpty else { continue }

                candidates.append(
                    FilteredEmailMessage(
                        messageId: msg.id,
                        accountEmail: account.email,
                        sender: sender,
                        subject: subject,
                        dateIso: dateIso,
                        bodySnippet: snippet
                    )
                )
                onMatchedProgress(candidates.count)
            }

            return .success(EmailPreFilter.deduplicateCandidates(candidates))
        } catch is CancellationError {
            return .error("Scan cancelled.")
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: - Token Refresh & Helpers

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
            "refresh_token": refreshToken,
            "scope": Self.scopes
        ])

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            let refreshed = try JSONDecoder().decode(MicrosoftTokenDTO.self, from: data)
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

    private func fetchUserEmail(accessToken: String) async -> String? {
        guard let url = URL(string: Self.graphAPIBase) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let user = try? JSONDecoder().decode(MicrosoftUserDTO.self, from: data) else {
            return nil
        }
        if let mail = user.mail?.trimmingCharacters(in: .whitespacesAndNewlines), !mail.isEmpty {
            return mail
        }
        if let upn = user.userPrincipalName?.trimmingCharacters(in: .whitespacesAndNewlines), !upn.isEmpty {
            return upn
        }
        return nil
    }

    private func formURLEncoded(_ params: [String: String]) -> Data? {
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps.percentEncodedQuery?.data(using: .utf8)
    }
}

// MARK: - Microsoft Graph DTOs

private nonisolated struct MicrosoftErrorDTO: Decodable {
    let error: String?
    let error_description: String?
}

private nonisolated struct MicrosoftTokenDTO: Decodable {
    let access_token: String?
    let refresh_token: String?
    let expires_in: Int?
}

private nonisolated struct MicrosoftUserDTO: Decodable {
    let mail: String?
    let userPrincipalName: String?
}

private nonisolated struct MicrosoftMailFolderDTO: Decodable {
    let totalItemCount: Int?
}

private nonisolated struct MicrosoftMessagesResponseDTO: Decodable {
    let value: [MicrosoftMessageDTO]?
}

private nonisolated struct MicrosoftMessageDTO: Decodable {
    let id: String
    let subject: String?
    let receivedDateTime: String?
    let bodyPreview: String?
    let from: MicrosoftRecipientDTO?
    let body: MicrosoftItemBodyDTO?
}

private nonisolated struct MicrosoftRecipientDTO: Decodable {
    let emailAddress: MicrosoftEmailAddressDTO?
}

private nonisolated struct MicrosoftEmailAddressDTO: Decodable {
    let name: String?
    let address: String?
}

private nonisolated struct MicrosoftItemBodyDTO: Decodable {
    let contentType: String?
    let content: String?
}
