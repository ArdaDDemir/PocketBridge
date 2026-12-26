import CryptoKit
import Foundation
import Security

/// Keeps what the phone has sent (contacts, messages, call log) on disk, encrypted, so that the phone
/// only has to send what is new on the next connection.
///
/// The files are ~/Library/Application Support/PocketBridge/<name>.enc, readable by the user only and
/// sealed with AES-256-GCM. The key is generated once and kept in the login keychain (this device only),
/// never on disk next to the data.
///
/// macOS lets only the build that created the key read it, unless the app is signed with a Developer ID. For any
/// other build it would ask the user for the keychain password, so every update would begin with that question.
/// Instead, a new build replaces the key without asking. The files of the build before are then unreadable, and the
/// phone sends their content again.
///
/// Not for tests and sample data: they would replace the key of the installed app.
enum EncryptedCache {
    private static let keychainService = "com.ardademir.pocketbridge.cache"
    private static let keychainAccount = "cache-key-v1"

    /// Read from the keychain once, on first use. nil = the keychain is locked or does not work. The app then goes on
    /// without the cache until it is started again.
    private static let key: SymmetricKey? = loadOrCreateKey()

    static func save<T: Encodable>(_ value: T, as name: String) {
        guard let key = key,
              let plain = try? JSONEncoder().encode(value),
              let sealed = try? AES.GCM.seal(plain, using: key).combined else { return }
        let url = fileURL(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? sealed.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: fileURL(name)),
              let key = key,
              let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return try? JSONDecoder().decode(type, from: plain)
    }

    private static func fileURL(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent("PocketBridge", isDirectory: true).appendingPathComponent("\(name).enc")
    }

    private static func loadOrCreateKey() -> SymmetricKey? {
        // Deprecated, but the only switch that is known to work for the login keychain.
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }

        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        let query = identity.merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]) { $1 }
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess:
            guard let data = item as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            break
        case errSecAuthFailed: // the key of another build
            guard SecItemDelete(identity as CFDictionary) == errSecSuccess else { return nil }
        default: // for example a locked keychain: the key may be readable next time
            return nil
        }

        let newKey = SymmetricKey(size: .bits256)
        let add = identity.merging([
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrLabel as String: "PocketBridge cache key",
            kSecValueData as String: newKey.withUnsafeBytes { Data($0) }
        ]) { $1 }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? newKey : nil
    }
}
