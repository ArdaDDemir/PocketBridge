import CryptoKit
import Foundation

/// The end-to-end encryption between Mac and phone. One object serves one connection.
///
/// - Every connection has new P-256 ECDH keys, so a key that leaks later does not open what was sent
///   before (forward secrecy).
/// - HKDF-SHA256 derives two AES-256 keys from the shared secret, one per direction: "M2A" from the Mac
///   to the phone and "A2M" from the phone to the Mac.
/// - Every message has a sequence number. It is part of the AES-GCM nonce, and only numbers higher than
///   the last one are accepted, so a recorded message cannot be played back.
/// - Both devices show the same six-digit safety code. If the codes match, nobody sits in between.
///
/// Not thread-safe: BluetoothLink uses it on the main thread only. The counterpart in the phone app is
/// E2EECrypto.java. This file must not use anything else from the app, because the tests compile it
/// without the rest.
final class E2EESession {
    enum CryptoError: Error, LocalizedError {
        case notEstablished
        case invalidPublicKey
        case invalidNonce
        case replayDetected
        case decryptFailed

        var errorDescription: String? {
            switch self {
            case .notEstablished: return "Encrypted session not established yet"
            case .invalidPublicKey: return "Invalid ECDH public key"
            case .invalidNonce: return "Invalid handshake nonce"
            case .replayDetected: return "Replayed/stale packet sequence rejected"
            case .decryptFailed: return "AES-256-GCM decrypt/verify error"
            }
        }
    }

    private static let tagSize = 16

    private let privateKey = P256.KeyAgreement.PrivateKey()
    private let localNonce: Data
    private var sendKey: SymmetricKey?
    private var receiveKey: SymmetricKey?
    private var lastSentSequence: UInt64 = 0
    private var lastReceivedSequence: UInt64 = 0

    private(set) var isEstablished = false
    /// Six digits, such as "123 456". Empty until the session is established.
    private(set) var safetyCode = ""

    init() {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        localNonce = Data(bytes)
    }

    // MARK: Key exchange

    var localPublicKeyBase64: String {
        privateKey.publicKey.x963Representation.base64EncodedString()
    }

    var localNonceBase64: String {
        localNonce.base64EncodedString()
    }

    /// Derives the session keys and the safety code from the phone's half of the key exchange: its
    /// public key for this connection (65 bytes, X9.63) and its nonce (16 bytes).
    func establish(peerPublicKeyBase64: String, peerNonceBase64: String) throws {
        guard let peerKeyBytes = Data(base64Encoded: peerPublicKeyBase64), peerKeyBytes.count == 65 else {
            throw CryptoError.invalidPublicKey
        }
        guard let peerNonce = Data(base64Encoded: peerNonceBase64), peerNonce.count == 16 else {
            throw CryptoError.invalidNonce
        }
        let peerKey = try P256.KeyAgreement.PublicKey(x963Representation: peerKeyBytes)
        let sharedSecret = try privateKey.sharedSecretFromKeyAgreement(with: peerKey)

        // Both devices hash the same bytes in the same order: first the Mac's, then the phone's.
        let nonces = localNonce + peerNonce
        let publicKeys = privateKey.publicKey.x963Representation + peerKeyBytes
        let salt = Data(SHA256.hash(data: nonces))
        sendKey = Self.deriveKey(label: "PocketBridge-M2A-v1", from: sharedSecret, salt: salt)
        receiveKey = Self.deriveKey(label: "PocketBridge-A2M-v1", from: sharedSecret, salt: salt)
        safetyCode = Self.safetyCode(for: publicKeys + nonces)

        lastSentSequence = 0
        lastReceivedSequence = 0
        isEstablished = true
    }

    private static func deriveKey(label: String, from sharedSecret: SharedSecret, salt: Data) -> SymmetricKey {
        sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: Data(label.utf8),
            outputByteCount: 32
        )
    }

    /// The first four bytes of the hash as a number, of which the last six digits are shown.
    private static func safetyCode(for transcript: Data) -> String {
        let number = SHA256.hash(data: transcript).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let code = number % 1_000_000
        return String(format: "%03d %03d", code / 1000, code % 1000)
    }

    // MARK: Messages

    /// Returns the message's sequence number and, as Base64, the ciphertext followed by the tag.
    func encrypt(_ plaintext: Data) throws -> (seq: UInt64, ctBase64: String) {
        guard isEstablished, let key = sendKey else {
            throw CryptoError.notEstablished
        }
        lastSentSequence += 1
        let nonce = try Self.nonce(prefix: "M2A\0", sequence: lastSentSequence)
        let box = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        return (lastSentSequence, (box.ciphertext + box.tag).base64EncodedString())
    }

    func decrypt(seq: UInt64, ctBase64: String) throws -> Data {
        guard isEstablished, let key = receiveKey else {
            throw CryptoError.notEstablished
        }
        guard seq > lastReceivedSequence else {
            throw CryptoError.replayDetected
        }
        guard let sealed = Data(base64Encoded: ctBase64), sealed.count >= Self.tagSize else {
            throw CryptoError.decryptFailed
        }
        let box = try AES.GCM.SealedBox(
            nonce: Self.nonce(prefix: "A2M\0", sequence: seq),
            ciphertext: sealed.dropLast(Self.tagSize),
            tag: sealed.suffix(Self.tagSize)
        )
        do {
            let plaintext = try AES.GCM.open(box, using: key)
            lastReceivedSequence = seq
            return plaintext
        } catch {
            throw CryptoError.decryptFailed
        }
    }

    /// 12 bytes: four for the direction, eight for the sequence number (big-endian).
    private static func nonce(prefix: String, sequence: UInt64) throws -> AES.GCM.Nonce {
        var bytes = Data(prefix.utf8)
        withUnsafeBytes(of: sequence.bigEndian) { bytes.append(contentsOf: $0) }
        return try AES.GCM.Nonce(data: bytes)
    }

    // MARK: Hashing

    /// The SHA-256 hash of `data` in lowercase hexadecimal digits.
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
