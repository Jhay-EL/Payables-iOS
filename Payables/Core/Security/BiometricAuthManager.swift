//
//  BiometricAuthManager.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import Foundation
import Observation
import LocalAuthentication
import OSLog

@Observable
@MainActor
final class BiometricAuthManager {
    static let shared = BiometricAuthManager()

    var isUnlocked: Bool = false
    var isAuthenticating: Bool = false
    var biometryName: String = "Biometrics"
    private var shouldSuppressNextAutoLock: Bool = false

    private init() {
        updateBiometryType()
    }

    /// Prevents biometric auto-lock from firing once when returning from a system sheet (e.g. OAuth sign-in).
    func suppressNextAutoLock() {
        shouldSuppressNextAutoLock = true
    }

    func consumeAutoLockSuppression() -> Bool {
        guard shouldSuppressNextAutoLock else { return false }
        shouldSuppressNextAutoLock = false
        return true
    }

    func updateBiometryType() {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            switch context.biometryType {
            case .faceID:
                biometryName = "Face ID"
            case .touchID:
                biometryName = "Touch ID"
            case .opticID:
                biometryName = "Optic ID"
            default:
                #if os(macOS)
                biometryName = "Mac Password"
                #else
                biometryName = "Biometrics"
                #endif
            }
        } else {
            #if os(macOS)
            if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithCompanion, error: &error) {
                biometryName = "Apple Watch"
            } else {
                biometryName = "Mac Password"
            }
            #else
            biometryName = "Passcode / Password"
            #endif
        }
    }

    var canAuthenticateOnDevice: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    func authenticate(reason: String = "Unlock Payables to view your subscriptions and billing records.") async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let context = LAContext()
        context.localizedCancelTitle = "Cancel"

        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            #if os(macOS)
            return false
            #else
            isUnlocked = true
            return true
            #endif
        }

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
            isUnlocked = success
            return success
        } catch {
            AppLogger.security.error("Authentication failed or cancelled: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }
}
