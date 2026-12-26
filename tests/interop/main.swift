import Foundation

// The Mac against the phone: the Swift classes of the Mac app and the Java classes of the phone app shake hands,
// exchange encrypted packets and send each other a file, as two processes on this computer.
//
// The Java half is JavaPeer.java, which this program starts. Both follow the same script and exchange one
// "name value" line per step over the stdin and stdout of the Java process. This side compares the results.
//
// usage: interop <java> <class path of JavaPeer> <folder for temporary files>

// MARK: Reporting

var checks = 0
var failures = 0

/// Compares one result and goes on after a difference, so that one run shows everything that is broken.
func check<Value: Equatable>(_ what: String, _ actual: Value, expected: Value) {
    checks += 1
    if actual == expected {
        print("ok      \(what)")
    } else {
        failures += 1
        print("FAILED  \(what)\n        expected: \(expected)\n        got:      \(actual)")
    }
}

/// Ends the test when the two sides cannot follow their script any further.
func stop(_ reason: String) -> Never {
    print("FAILED  \(reason)")
    exit(1)
}

/// What the action returns, or the name of the error it throws.
func outcome(_ action: () throws -> String) -> String {
    do {
        return try action()
    } catch {
        return "\(error)"
    }
}

// MARK: The two sides

/// The phone's half of the test: JavaPeer in a process of its own.
final class Phone {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(java: String, classPath: String) throws {
        process.executableURL = URL(fileURLWithPath: java)
        process.arguments = ["-cp", classPath, "com.ardademir.pocketbridge.link.JavaPeer"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
    }

    func send(_ name: String, _ value: String) throws {
        try input.fileHandleForWriting.write(contentsOf: Data("\(name) \(value)\n".utf8))
    }

    /// Waits for the next line, which has to carry the expected name: otherwise the two sides are out of step.
    func receive(_ name: String) throws -> String {
        var bytes = Data()
        while let byte = try output.fileHandleForReading.read(upToCount: 1), byte != Data("\n".utf8) {
            bytes.append(byte)
        }
        let line = String(decoding: bytes, as: UTF8.self)
        guard line.hasPrefix("\(name) ") else {
            stop("expected \"\(name)\" from the phone side, got \(line.isEmpty ? "nothing: it has ended" : line)")
        }
        return String(line.dropFirst(name.count + 1))
    }

    func waitForExitCode() -> Int32 {
        process.waitUntilExit()
        return process.terminationStatus
    }
}

/// Lets the test wait for the completion block of a file transfer, which runs on a background queue.
final class Completion<Value> {
    private let done = DispatchSemaphore(value: 0)
    private var result: Result<Value, Error>?

    func finish(_ result: Result<Value, Error>) {
        self.result = result
        done.signal()
    }

    func wait() throws -> Value {
        done.wait()
        return try result!.get()
    }
}

// MARK: The script

/// The steps of a real handshake: exchange signed keys, pin the phone's identity, derive the session keys.
func shakeHands(with phone: Phone, folder: URL) throws -> E2EESession {
    let session = E2EESession()
    let identity = IdentityStore(storageDir: folder.appendingPathComponent("mac-identity"))
    let phoneKey = try phone.receive("publicKey")
    let phoneNonce = try phone.receive("nonce")
    let phoneIdentityKey = try phone.receive("identityKey")
    let phoneSignature = try phone.receive("identitySignature")

    func pin(_ identityKey: String, _ signature: String) throws -> String {
        let result = try identity.verifyAndPinPeer(peerIdPubKeyBase64: identityKey, ephemeralPubKeyBase64: phoneKey,
                                                   nonceBase64: phoneNonce, signatureBase64: signature)
        return "\(result.fingerprint) newlyPinned=\(result.newlyPinned)"
    }
    let phoneFingerprint = E2EESession.sha256Hex(Data(base64Encoded: phoneIdentityKey) ?? Data())
    check("Mac verifies and pins the phone's identity", outcome { try pin(phoneIdentityKey, phoneSignature) },
          expected: "\(phoneFingerprint) newlyPinned=true")

    // Another phone, with a valid signature of its own for the same handshake.
    let impostor = IdentityStore(storageDir: folder.appendingPathComponent("impostor-identity"))
    let impostorSignature = try impostor.signHandshake(ephemeralPubKeyBase64: phoneKey, nonceBase64: phoneNonce)
    check("Mac rejects a phone with another identity",
          outcome { try pin(impostor.localIdPublicKeyBase64, impostorSignature) },
          expected: "fingerprintMismatch(expected: \"\(phoneFingerprint)\", actual: \"\(impostor.localFingerprint)\")")
    // The identity key is no secret: it is sent before the encryption starts. Only its owner can sign with it.
    check("Mac rejects the phone's identity with the signature of another phone",
          outcome { try pin(phoneIdentityKey, impostorSignature) }, expected: "invalidSignature")

    try phone.send("publicKey", session.localPublicKeyBase64)
    try phone.send("nonce", session.localNonceBase64)
    try phone.send("identityKey", identity.localIdPublicKeyBase64)
    try phone.send("identitySignature", identity.signHandshake(ephemeralPubKeyBase64: session.localPublicKeyBase64,
                                                               nonceBase64: session.localNonceBase64))
    check("phone verifies and pins the Mac's identity", try phone.receive("mac"),
          expected: "\(identity.localFingerprint) newlyPinned=true")
    check("phone rejects a Mac with another identity", try phone.receive("impostor"), expected: "SecurityException")
    check("phone rejects the Mac's identity with the signature of another Mac", try phone.receive("forgery"),
          expected: "SecurityException")
    check("phone accepts another Mac while its pairing window is open",
          try phone.receive("newMac").hasSuffix(" newlyPinned=true"), expected: true)

    try session.establish(peerPublicKeyBase64: phoneKey, peerNonceBase64: phoneNonce)
    check("both show the same safety code", try phone.receive("safetyCode"), expected: session.safetyCode)
    return session
}

/// One packet from the Mac to the phone. The letters outside ASCII catch a wrong text encoding.
func checkPacketToPhone(_ phone: Phone, session: E2EESession) throws {
    let text = "Mac-Gizli-SMS-ğüşiöçĞÜŞİÖÇ-998877"
    let packet = try session.encrypt(Data(text.utf8))
    let packetBytes = Data(base64Encoded: packet.ctBase64) ?? Data()
    let isReadable = packet.ctBase64.contains("Gizli") || packetBytes.range(of: Data("Gizli".utf8)) != nil
    check("the packet does not contain the readable text", isReadable, expected: false)

    try phone.send("sequence", String(packet.seq))
    try phone.send("ciphertext", packet.ctBase64)
    check("phone rejects the Mac's packet with one changed bit", try phone.receive("changedPacket"),
          expected: "AEADBadTagException")
    check("phone decrypts the Mac's packet", try phone.receive("packet"), expected: text)
    check("phone rejects the same packet again", try phone.receive("replayedPacket"), expected: "SecurityException")
    // With the same number, two packets would have the same nonce, and that breaks AES-GCM.
    check("Mac gives the next packet the next number", try session.encrypt(Data()).seq, expected: packet.seq + 1)
}

/// The same in the other direction.
func checkPacketFromPhone(_ phone: Phone, session: E2EESession) throws {
    let text = "Android-Yanıt-ğüşiöçĞÜŞİÖÇ-E2EE-OK"
    try phone.send("reply", text)
    let sequence = UInt64(try phone.receive("sequence")) ?? 0
    let ciphertext = try phone.receive("ciphertext")
    check("phone gives the next packet the next number", try phone.receive("nextSequence"),
          expected: String(sequence + 1))
    var changedBytes = Data(base64Encoded: ciphertext) ?? Data(count: 1)
    changedBytes[0] ^= 1
    let changed = changedBytes.base64EncodedString()

    func decrypt(_ sequence: UInt64, _ ciphertext: String) throws -> String {
        String(decoding: try session.decrypt(seq: sequence, ctBase64: ciphertext), as: UTF8.self)
    }
    check("Mac rejects the phone's packet with one changed bit", outcome { try decrypt(sequence, changed) },
          expected: "decryptFailed")
    check("Mac decrypts the phone's packet", outcome { try decrypt(sequence, ciphertext) }, expected: text)
    check("Mac rejects the same packet again", outcome { try decrypt(sequence, ciphertext) },
          expected: "replayDetected")
    check("Mac rejects the changed packet under a new sequence number", outcome { try decrypt(sequence + 1, changed) },
          expected: "decryptFailed")
}

/// The phone downloads 1 MB from the Mac over the encrypted Wi-Fi stream.
func checkFileToPhone(_ phone: Phone, folder: URL) throws {
    var content = [UInt8](repeating: 0, count: 1_048_576)
    _ = SecRandomCopyBytes(kSecRandomDefault, content.count, &content)
    let file = folder.appendingPathComponent("to-phone.bin")
    try Data(content).write(to: file)

    let transfer = Completion<Int>()
    try sendOffer(WifiFileTransferServer.startSendServer(
        fileURL: file, transferId: "to-phone",
        onProgress: { _ in }, onComplete: transfer.finish), to: phone)
    check("phone downloads 1 MB from the Mac over Wi-Fi (SHA-256)", try phone.receive("sha256"),
          expected: E2EESession.sha256Hex(Data(content)))
    check("Mac reports the bytes it sent", outcome { String(try transfer.wait()) }, expected: String(content.count))

    let secondTransfer = Completion<Int>()
    try sendOffer(WifiFileTransferServer.startSendServer(
        fileURL: file, transferId: "too-large",
        onProgress: { _ in }, onComplete: secondTransfer.finish), to: phone)
    check("phone refuses a file that is larger than allowed", try phone.receive("tooLarge"),
          expected: "SecurityException")
}

/// The phone leaves in the middle of a download. A program that writes to a closed connection is ended by the
/// system unless the socket says otherwise, so this step runs with the signal handling of a normal app.
func checkAbandonedDownload(_ phone: Phone, folder: URL) throws {
    signal(SIGPIPE, SIG_DFL)
    let transfer = Completion<Int>()
    try sendOffer(WifiFileTransferServer.startSendServer(
        fileURL: folder.appendingPathComponent("to-phone.bin"), transferId: "abandoned",
        onProgress: { _ in }, onComplete: transfer.finish), to: phone)
    let result = outcome { String(try transfer.wait()) }
    check("Mac survives a download that the phone leaves", result.contains("TCP write error"), expected: true)
    signal(SIGPIPE, SIG_IGN)
}

/// The phone uploads 1 MB to the Mac over the encrypted Wi-Fi stream.
func checkFileFromPhone(_ phone: Phone, folder: URL) throws {
    let file = folder.appendingPathComponent("from-phone.bin")
    let transfer = Completion<(bytes: Int, sha256: String)>()
    try sendOffer(WifiFileTransferServer.startReceiveServer(
        destinationURL: file, transferId: "from-phone",
        onProgress: { _ in }, onComplete: transfer.finish), to: phone)
    let sentHash = try phone.receive("sha256")
    check("Mac receives 1 MB from the phone over Wi-Fi (SHA-256)", outcome { try transfer.wait().sha256 },
          expected: sentHash)
    check("Mac has saved the same bytes", outcome { E2EESession.sha256Hex(try Data(contentsOf: file)) },
          expected: sentHash)
}

/// Tells the phone where to connect, as the wifi_file_offer message does in the app.
func sendOffer(_ offer: WifiFileTransferServer.Offer?, to phone: Phone) throws {
    guard let offer = offer else { stop("the Mac could not open a port for the transfer") }
    try phone.send("port", String(offer.port))
    try phone.send("key", offer.keyBase64)
}

// Line by line, so that nothing is lost if the program crashes.
setvbuf(stdout, nil, _IOLBF, 0)
// If the phone side dies, writing to it has to end in an error message and not kill this program.
signal(SIGPIPE, SIG_IGN)
// Ends the test if both sides should ever wait for each other.
alarm(60)
// The transfers over Wi-Fi stay inside this computer.
LANSocket.ownAddress = { "127.0.0.1" }

do {
    let folder = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
    let phone = try Phone(java: CommandLine.arguments[1], classPath: CommandLine.arguments[2])
    let session = try shakeHands(with: phone, folder: folder)
    try checkPacketToPhone(phone, session: session)
    try checkPacketFromPhone(phone, session: session)
    try checkFileToPhone(phone, folder: folder)
    try checkAbandonedDownload(phone, folder: folder)
    try checkFileFromPhone(phone, folder: folder)
    check("phone side ends without an error (exit code)", phone.waitForExitCode(), expected: 0)
} catch {
    stop("unexpected error: \(error)")
}

print(failures == 0 ? "all \(checks) checks passed" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
