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
/// Not for tests and sample data: when another program than the installed app asks for the key, macOS
/// asks the user for the keychain password.
enum EncryptedCache {
    private static let keychainService = "com.ardademir.pocketbridge.cache"
    private static let keychainAccount = "cache-key-v1"

    /// Read from the keychain once, on first use. nil = access was refused. The app then goes on without
    /// the cache until it is started again: asking for every file would mean one password prompt after
    /// the other.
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
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        // Access denied, or the user cancelled: the key exists and must not be replaced.
        guard status == errSecItemNotFound else { return nil }

        let newKey = SymmetricKey(size: .bits256)
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrLabel as String: "PocketBridge cache key",
            kSecValueData as String: newKey.withUnsafeBytes { Data($0) }
        ]
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? newKey : nil
    }
}
