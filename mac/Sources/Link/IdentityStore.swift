import CryptoKit
import Foundation

/// The permanent identity of this Mac, and the one of the phone, which is remembered ("pinned") on the
/// first connection: trust on first use, or TOFU.
///
/// An identity is a P-256 key pair. Both devices sign their half of every key exchange with it. A phone
/// that shows another identity than the pinned one is refused, because somebody could be in between.
/// Only the user can clear the pin, for example after the phone app was installed again.
///
/// The counterpart in the phone app is IdentityStore.java. The tests compile this file together with
/// E2EECrypto.swift, but without the rest of the app.
final class IdentityStore {
    enum IdentityError: Error, LocalizedError {
        case invalidKey
        case invalidSignature
        case fingerprintMismatch(expected: String, actual: String)

        var errorDescription: String? {
            switch self {
            case .invalidKey: return "Invalid persistent device identity key"
            case .invalidSignature: return "Persistent device identity signature invalid (possible MITM)"
            case .fingerprintMismatch(let expected, let actual):
                return "the phone shows another identity than the pinned one! "
                    + "Expected=\(expected.prefix(12)), Actual=\(actual.prefix(12))"
            }
        }
    }

    private static let pinDefaultsKey = "pinnedPeerIdentityFingerprint"

    private let signingKey: P256.Signing.PrivateKey
    /// Only set by tests. The Mac's key is then kept in this folder and the pin in memory, so that a test
    /// touches neither the app's key nor its settings.
    private let storageDir: URL?
    private var inMemoryPin: String?

    init(storageDir: URL? = nil) {
        self.storageDir = storageDir
        self.signingKey = Self.loadOrCreateKey(in: storageDir ?? Self.defaultStorageDir)
    }

    // MARK: This Mac

    var localIdPublicKeyBase64: String {
        signingKey.publicKey.x963Representation.base64EncodedString()
    }

    var localFingerprint: String {
        Self.fingerprint(of: signingKey.publicKey.x963Representation)
    }

    /// Signs the Mac's public key and nonce for this connection. The signature has the raw 64-byte form
    /// (r and s, IEEE P1363) that the phone expects.
    func signHandshake(ephemeralPubKeyBase64: String, nonceBase64: String) throws -> String {
        guard let ephemeralKey = Data(base64Encoded: ephemeralPubKeyBase64), ephemeralKey.count == 65,
              let nonce = Data(base64Encoded: nonceBase64), nonce.count == 16 else {
            throw IdentityError.invalidKey
        }
        let signature = try signingKey.signature(for: Self.signedBytes(ephemeralKey: ephemeralKey, nonce: nonce))
        return signature.rawRepresentation.base64EncodedString()
    }

    // MARK: The phone

    /// Checks the phone's signature and compares its identity with the pinned one. Without a pin, the
    /// identity is pinned now.
    func verifyAndPinPeer(
        peerIdPubKeyBase64: String,
        ephemeralPubKeyBase64: String,
        nonceBase64: String,
        signatureBase64: String
    ) throws -> (fingerprint: String, newlyPinned: Bool) {
        guard let identityKeyBytes = Data(base64Encoded: peerIdPubKeyBase64), identityKeyBytes.count == 65,
              let ephemeralKey = Data(base64Encoded: ephemeralPubKeyBase64), ephemeralKey.count == 65,
              let nonce = Data(base64Encoded: nonceBase64), nonce.count == 16,
              let signatureBytes = Data(base64Encoded: signatureBase64), signatureBytes.count == 64 else {
            throw IdentityError.invalidKey
        }
        let identityKey = try P256.Signing.PublicKey(x963Representation: identityKeyBytes)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: signatureBytes)
        let signedBytes = Self.signedBytes(ephemeralKey: ephemeralKey, nonce: nonce)
        guard identityKey.isValidSignature(signature, for: signedBytes) else {
            throw IdentityError.invalidSignature
        }

        let fingerprint = Self.fingerprint(of: identityKeyBytes)
        guard let pinned = pinnedPeerFingerprint else {
            pinnedPeerFingerprint = fingerprint
            return (fingerprint, true)
        }
        guard pinned == fingerprint else {
            throw IdentityError.fingerprintMismatch(expected: pinned, actual: fingerprint)
        }
        return (fingerprint, false)
    }

    func clearPinnedPeer() {
        pinnedPeerFingerprint = nil
    }

    /// Identity of the only phone that may connect; nil if none is pinned.
    private(set) var pinnedPeerFingerprint: String? {
        get {
            if storageDir != nil { return inMemoryPin }
            return UserDefaults.standard.string(forKey: Self.pinDefaultsKey)
        }
        set {
            if storageDir != nil {
                inMemoryPin = newValue
            } else if let fingerprint = newValue {
                UserDefaults.standard.set(fingerprint, forKey: Self.pinDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pinDefaultsKey)
            }
        }
    }

    // MARK: Helpers

    private static func fingerprint(of publicKey: Data) -> String {
        E2EESession.sha256Hex(publicKey)
    }

    /// What a device signs: a fixed label, its public key for this connection and its nonce.
    private static func signedBytes(ephemeralKey: Data, nonce: Data) -> Data {
        Data("PocketBridge-ID-v4".utf8) + ephemeralKey + nonce
    }

    private static var defaultStorageDir: URL {
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return applicationSupport.appendingPathComponent("PocketBridge", isDirectory: true)
    }

    private static func loadOrCreateKey(in folder: URL) -> P256.Signing.PrivateKey {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let keyFile = folder.appendingPathComponent("device_identity_p256.key")
        if let existing = try? Data(contentsOf: keyFile),
           let key = try? P256.Signing.PrivateKey(rawRepresentation: existing) {
            return key
        }
        let newKey = P256.Signing.PrivateKey()
        try? newKey.rawRepresentation.write(to: keyFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
        return newKey
    }
}
