import Foundation
import Security
import CryptoKit
import UIKit

// MARK: - Hardware-Backed Keychain Helper (This Device Only)

enum KeychainVault {
    private static let service = "com.darkonion.browser.vault"

    static func saveData(_ data: Data, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func loadData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func saveString(_ value: String, account: String) {
        if value.isEmpty {
            delete(account: account)
            return
        }
        if let data = value.data(using: .utf8) {
            _ = saveData(data, account: account)
        }
    }

    static func loadString(account: String) -> String {
        guard let data = loadData(account: account), let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

// MARK: - AES-256-GCM Encrypted Persistence (CryptoKit + Keychain Master Key)

enum SecureCryptoBox {
    private static let masterKeyAccount = "master.aes256.key.v1"

    private static func masterKey() -> SymmetricKey {
        if let raw = KeychainVault.loadData(account: masterKeyAccount), raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let data = Data(bytes)
        _ = KeychainVault.saveData(data, account: masterKeyAccount)
        return SymmetricKey(data: data)
    }

    static func seal(_ plaintext: Data) -> Data? {
        do {
            let sealed = try AES.GCM.seal(plaintext, using: masterKey())
            return sealed.combined
        } catch {
            return nil
        }
    }

    static func open(_ combined: Data) -> Data? {
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: masterKey())
        } catch {
            return nil
        }
    }

    static func saveEncrypted<T: Encodable>(_ value: T, forKey key: String) {
        guard let json = try? JSONEncoder().encode(value),
              let sealed = seal(json) else { return }
        UserDefaults.standard.set(sealed, forKey: key + ".enc")
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func loadEncrypted<T: Codable>(_ type: T.Type, forKey key: String) -> T? {
        let d = UserDefaults.standard
        if let sealed = d.data(forKey: key + ".enc"),
           let json = open(sealed),
           let decoded = try? JSONDecoder().decode(T.self, from: json) {
            return decoded
        }
        // Seamless one-time migration from legacy plaintext UserDefaults key
        if let legacy = d.data(forKey: key),
           let decoded = try? JSONDecoder().decode(T.self, from: legacy) {
            saveEncrypted(decoded, forKey: key)
            return decoded
        }
        return nil
    }
}

// MARK: - Directory Encryption & iCloud Backup Exclusion

enum FileProtectionHelper {
    static func hardenDirectory(_ url: URL, excludeFromBackup: Bool = true, protection: FileProtectionType = .complete) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [
                .protectionKey: protection
            ])
        } else {
            try? fm.setAttributes([.protectionKey: protection], ofItemAtPath: url.path)
        }
        if excludeFromBackup {
            var mutable = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutable.setResourceValues(values)
        }
    }
}

// MARK: - Sensitive Clipboard Guard (Local-Only + 30s Auto-Expire)

@MainActor
enum ClipboardGuard {
    static func copySensitive(_ value: String, expiresIn seconds: TimeInterval = 30) {
        guard !value.isEmpty else { return }
        UIPasteboard.general.setItems(
            [[UIPasteboard.typeAutomatic: value]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(seconds)
            ]
        )
        Haptics.light()
    }
}
