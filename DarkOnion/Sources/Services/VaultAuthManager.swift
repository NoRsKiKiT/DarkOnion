import Foundation
import LocalAuthentication
import Combine

@MainActor
final class VaultAuthManager: ObservableObject {
    static let shared = VaultAuthManager()

    @Published private(set) var isUnlocked: Bool = false
    @Published var lastError: String?
    @Published var showPrivacyShield: Bool = false

    private var backgroundedAt: Date?

    private init() {}

    func lock() {
        isUnlocked = false
        lastError = nil
    }

    func handleScenePhaseChange(isActive: Bool, isBackground: Bool) {
        let settings = AppSettings.shared
        if isBackground {
            backgroundedAt = Date()
            if settings.appSwitcherPrivacyBlur {
                showPrivacyShield = true
            }
            if settings.vaultAutoLockTimeout == .immediate {
                lock()
            }
        } else if !isActive {
            if settings.appSwitcherPrivacyBlur {
                showPrivacyShield = true
            }
        } else {
            showPrivacyShield = false
            if let bgDate = backgroundedAt, settings.vaultFaceIDEnabled {
                let elapsed = Date().timeIntervalSince(bgDate)
                if elapsed >= Double(settings.vaultAutoLockTimeout.rawValue) {
                    lock()
                }
            }
            backgroundedAt = nil
        }
    }

    var biometryLabel: String {
        let ctx = LAContext()
        var err: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Код-пароль"
        }
    }

    func authenticate(reason: String? = nil) async -> Bool {
        let settings = AppSettings.shared
        if !settings.vaultFaceIDEnabled {
            isUnlocked = true
            return true
        }

        let context = LAContext()
        context.localizedCancelTitle = "Отмена"
        context.localizedFallbackTitle = "Код-пароль"
        var error: NSError?

        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        guard context.canEvaluatePolicy(policy, error: &error) else {
            lastError = "На устройстве не настроен Face ID или код-пароль."
            // Fail-closed: do not silently bypass when biometrics check explicitly fails unless user disables Face ID in Settings
            return false
        }

        let prompt = reason ?? "Откройте приватную папку «\(settings.effectiveVaultName)»"
        do {
            let success = try await context.evaluatePolicy(policy, localizedReason: prompt)
            if success {
                isUnlocked = true
                lastError = nil
                Haptics.success()
            }
            return success
        } catch let laError as LAError {
            if laError.code != .userCancel && laError.code != .appCancel {
                lastError = laError.localizedDescription
                Haptics.error()
            }
            return false
        } catch {
            lastError = error.localizedDescription
            Haptics.error()
            return false
        }
    }
}
