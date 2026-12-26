import Foundation

/// The signed key exchange (docs/PROTOCOL.md) that opens every connection, as the Mac sees it: what it
/// sends, how it checks the phone's answer, and what it tells the user when the phone refuses.
enum Handshake {

    /// The Mac's half: its key pair for this connection, signed with its permanent identity.
    static func offer(for session: E2EESession, signedBy identityStore: IdentityStore) throws -> WireMessage {
        let signature = try identityStore.signHandshake(
            ephemeralPubKeyBase64: session.localPublicKeyBase64,
            nonceBase64: session.localNonceBase64
        )
        return .keyExchange(
            pubKey: session.localPublicKeyBase64,
            nonce: session.localNonceBase64,
            idPubKey: identityStore.localIdPublicKeyBase64,
            idSig: signature
        )
    }

    /// Checks the phone's half and establishes the session with it. Throws if the phone does not prove
    /// its identity, or if that identity is not the pinned one. The first phone ever seen is pinned.
    static func accept(_ answer: WireMessage, for session: E2EESession,
                       identityStore: IdentityStore) throws -> (fingerprint: String, newlyPinned: Bool) {
        guard let phoneKey = answer.pubKey, let phoneNonce = answer.nonce,
              let identityKey = answer.idPubKey, let signature = answer.idSig,
              !identityKey.isEmpty, !signature.isEmpty else {
            throw IdentityStore.IdentityError.invalidSignature
        }
        let phone = try identityStore.verifyAndPinPeer(
            peerIdPubKeyBase64: identityKey,
            ephemeralPubKeyBase64: phoneKey,
            nonceBase64: phoneNonce,
            signatureBase64: signature
        )
        try session.establish(peerPublicKeyBase64: phoneKey, peerNonceBase64: phoneNonce)
        return phone
    }

    /// What the user is told when `accept` throws. The event log gets the technical text of the error.
    static func describeFailure(_ error: Error) -> String {
        if case IdentityStore.IdentityError.fingerprintMismatch = error {
            return L("Security warning: this is not the phone that was paired. If you set it up again, reset the pinned identity in the Security tab.")
        }
        return L("The phone could not prove its identity.")
    }

    /// Text for the plain `error` frame the phone sends before it closes the channel.
    static func describeRejection(_ frame: WireMessage) -> String {
        switch frame.error {
        case "not_authorized":
            return L("The phone does not know this Mac: tap Pair New Mac on the phone and connect again")
        case "identity_changed":
            return L("The saved Mac identity on the phone is different: tap Pair New Mac on the phone and connect again")
        case "handshake_timeout":
            return L("Phone closed the handshake after a timeout")
        case "bad_handshake":
            return L("Phone refused the handshake: %@", frame.detail ?? L("invalid packet"))
        default:
            return L("Phone refused the connection: %@", frame.detail ?? frame.error ?? L("unknown reason"))
        }
    }
}
