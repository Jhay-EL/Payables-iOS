//
//  OAuthSessionCoordinator.swift
//  Payables
//
//  Native Apple ASWebAuthenticationSession + PKCE (RFC 7636) helper supporting
//  iOS, iPadOS, macOS, and visionOS with zero third-party SDK dependencies.
//

import AuthenticationServices
import CryptoKit
import Foundation
import Security

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public nonisolated struct PKCEPair: Sendable {
    public let codeVerifier: String
    public let codeChallenge: String
    public let state: String

    public static func generate() -> PKCEPair {
        let verifier = randomURLSafeString(byteCount: 32)
        let challenge = sha256CodeChallenge(for: verifier)
        let state = UUID().uuidString
        return PKCEPair(codeVerifier: verifier, codeChallenge: challenge, state: state)
    }

    public static func sha256CodeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        if status == errSecSuccess {
            return base64URLEncode(Data(bytes))
        }
        return base64URLEncode(Data((UUID().uuidString + UUID().uuidString).utf8))
    }
}

public nonisolated enum OAuthSessionError: LocalizedError, Sendable {
    case cancelled
    case invalidAuthURL
    case missingCallbackURL
    case presentationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Sign-in was cancelled."
        case .invalidAuthURL:
            return "Could not construct the sign-in URL."
        case .missingCallbackURL:
            return "Sign-in did not return an authorization callback."
        case .presentationFailed(let detail):
            return detail
        }
    }
}

@MainActor
public final class OAuthSessionCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    public static let shared = OAuthSessionCoordinator()

    private var activeSession: ASWebAuthenticationSession?

    private override init() {
        super.init()
    }

    /// Presents Apple's native system web authentication sheet and returns the redirect callback URL.
    public func authorize(
        url: URL,
        callbackURLScheme: String,
        prefersEphemeralWebBrowserSession: Bool = false
    ) async throws -> URL {
        BiometricAuthManager.shared.suppressNextAutoLock()

        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callback: .customScheme(callbackURLScheme)
            ) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.activeSession = nil
                    if let error {
                        let nsError = error as NSError
                        if nsError.domain == ASWebAuthenticationSessionErrorDomain,
                           nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                            continuation.resume(throwing: OAuthSessionError.cancelled)
                        } else {
                            continuation.resume(throwing: OAuthSessionError.presentationFailed(error.localizedDescription))
                        }
                        return
                    }
                    guard let callbackURL else {
                        continuation.resume(throwing: OAuthSessionError.missingCallbackURL)
                        return
                    }
                    continuation.resume(returning: callbackURL)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = prefersEphemeralWebBrowserSession
            self.activeSession = session

            if !session.start() {
                self.activeSession = nil
                continuation.resume(throwing: OAuthSessionError.presentationFailed("Could not open the sign-in sheet."))
            }
        }
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstWindow = scenes.flatMap(\.windows).first {
            return firstWindow
        }
        if let firstScene = scenes.first {
            return UIWindow(windowScene: firstScene)
        }
        return ASPresentationAnchor()
        #elseif canImport(AppKit)
        return NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first
            ?? NSWindow()
        #else
        return ASPresentationAnchor()
        #endif
    }
}
