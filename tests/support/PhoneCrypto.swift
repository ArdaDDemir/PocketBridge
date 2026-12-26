import CryptoKit
import Foundation

// The phone's side of the encryption, for tests in Swift. It is written after docs/PROTOCOL.md and uses none of the
// classes of the Mac app: if one of them changes so that the phone app could not follow, a test fails.

/// AES-256-GCM as every channel uses it. The nonce is four letters, which stand for the channel and its direction,
/// and the number of the packet.
struct PhoneCipher {
    private static let tagSize = 16

    let key: SymmetricKey
    let noncePrefix: String

    /// Returns the ciphertext followed by the tag.
    func seal(_ plaintext: Data, number: UInt64) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key, nonce: nonce(for: number))
        return box.ciphertext + box.tag
    }

    func open(_ sealed: Data, number: UInt64) throws -> Data {
        let box = try AES.GCM.SealedBox(nonce: nonce(for: number), ciphertext: sealed.dropLast(Self.tagSize),
                                        tag: sealed.suffix(Self.tagSize))
        return try AES.GCM.open(box, using: key)
    }

    private func nonce(for number: UInt64) throws -> AES.GCM.Nonce {
        var bytes = Data(noncePrefix.utf8)
        withUnsafeBytes(of: number.bigEndian) { bytes.append(contentsOf: $0) }
        return try AES.GCM.Nonce(data: bytes)
    }
}

/// The phone's end of one encrypted Bluetooth connection: the counterpart of `E2EESession` on the Mac, and what
/// E2EECrypto.java is in the phone app.
final class PhoneSession {
    /// The phone's half of the key exchange.
    let publicKeyBase64: String
    let nonceBase64: String
    /// Six digits, such as "123 456". The Mac has to show the same.
    let safetyCode: String

    private let macToPhone: PhoneCipher
    private let phoneToMac: PhoneCipher
    private var lastSentSequence: UInt64 = 0
    private var lastReceivedSequence: UInt64 = 0

    /// Derives the keys from the Mac's half of the key exchange and a new half of the phone.
    init(macPublicKeyBase64: String, macNonceBase64: String) throws {
        let macPublicKey = Data(base64Encoded: macPublicKeyBase64) ?? Data()
        let macNonce = Data(base64Encoded: macNonceBase64) ?? Data()
        let privateKey = P256.KeyAgreement.PrivateKey()
        let publicKey = privateKey.publicKey.x963Representation
        let nonce = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        publicKeyBase64 = publicKey.base64EncodedString()
        nonceBase64 = nonce.base64EncodedString()

        let secret = try privateKey.sharedSecretFromKeyAgreement(with: .init(x963Representation: macPublicKey))
        let salt = Data(SHA256.hash(data: macNonce + nonce))
        func key(_ label: String) -> SymmetricKey {
            secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data(label.utf8),
                                           outputByteCount: 32)
        }
        macToPhone = PhoneCipher(key: key("PocketBridge-M2A-v1"), noncePrefix: "M2A\0")
        phoneToMac = PhoneCipher(key: key("PocketBridge-A2M-v1"), noncePrefix: "A2M\0")

        let transcript = SHA256.hash(data: macPublicKey + publicKey + macNonce + nonce)
        let code = transcript.prefix(4).reduce(0) { $0 << 8 | Int($1) } % 1_000_000
        safetyCode = String(format: "%03d %03d", code / 1000, code % 1000)
    }

    func encrypt(_ plaintext: Data) throws -> (seq: UInt64, ctBase64: String) {
        lastSentSequence += 1
        return (lastSentSequence, try phoneToMac.seal(plaintext, number: lastSentSequence).base64EncodedString())
    }

    /// Like the phone app, it refuses a packet whose number is not higher than the last one.
    func decrypt(seq: UInt64, ctBase64: String) throws -> Data {
        guard seq > lastReceivedSequence else { throw RepeatedNumber(number: seq) }
        let plaintext = try macToPhone.open(Data(base64Encoded: ctBase64) ?? Data(), number: seq)
        lastReceivedSequence = seq
        return plaintext
    }

    struct RepeatedNumber: Error {
        let number: UInt64
    }
}
