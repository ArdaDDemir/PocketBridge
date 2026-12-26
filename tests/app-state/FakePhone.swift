import Foundation
import IOBluetooth

/// A phone inside this program. It does by itself what the phone app does for every connection: it shakes hands,
/// encrypts and answers pings. Everything else it only sends when a test tells it to.
///
/// Every object is another phone with an identity of its own, and can connect again and again.
final class FakePhone {
    /// What the Mac has sent since the phone connected, decrypted.
    private(set) var received: [WireMessage] = []
    /// The types of the frames in which it came, before decryption.
    private(set) var frameTypes: [String] = []

    private let identity = IdentityStore(storageDir: home.appendingPathComponent("phone-\(UUID().uuidString)"))
    private var mac: AppState?
    private var channel: FakeChannel?
    private var codec = FrameCodec()
    private var session: PhoneSession?
    /// What the phone tells about itself with every connection; nil = nothing, which is enough for most tests.
    private var hello: [String: Any?]?
    /// Sent as it is before the key exchange, which the phone app never does.
    var messageBeforeKeyExchange: WireMessage?
    /// How many messages of a type `receive` has returned.
    private var returnedMessages: [String: Int] = [:]

    /// The phone notices at once when the Mac closes the connection.
    var isConnected: Bool { channel?.isOpen() == true }
    var fingerprint: String { identity.localFingerprint }
    var safetyCode: String? { session?.safetyCode }

    // MARK: Connecting

    /// Returns when the Mac shows the phone as connected and has handled `hello`, or has refused the phone and closed
    /// the channel.
    /// - Parameter hello: the fields of the message `hello`, which follows the key exchange at once, as in the phone
    ///   app; nil = the phone sends none.
    func connect(to state: AppState, hello: [String: Any?]? = nil) throws {
        let newChannel = FakeChannel(link: state.bluetooth) { [weak self] bytes in self?.takeIn(bytes) }
        let handledBefore = handledMessages
        mac = state
        channel = newChannel
        self.hello = hello
        codec = FrameCodec()
        received = []
        frameTypes = []
        returnedMessages = [:]
        newChannel.open()
        try run(until: "the Mac accepts or refuses the phone") {
            let hasHandledHello = hello == nil || handledMessages > handledBefore
            return state.connectionState.isConnected && hasHandledHello || !newChannel.isOpen()
        }
    }

    /// The connection is lost, for example because the phone is out of range. Returns when the Mac has noticed it.
    func vanish() throws {
        channel?.lose()
        channel = nil
        session = nil
        try run(until: "the Mac notices that the phone is gone") { mac?.connectionState.isConnected == false }
    }

    // MARK: Messages from the phone

    /// Sends a message, written as in docs/PROTOCOL.md, and returns when the Mac has handled it.
    func send(_ fields: [String: Any?]) {
        let handledBefore = handledMessages
        do {
            try sendEncrypted(fields)
            try run(until: "the Mac has handled it") { handledMessages > handledBefore }
        } catch {
            fail("a message from the phone, \"\(fields["type"] as? String ?? "")\": \(error)")
        }
    }

    /// Sends a message as it is, which the phone app never does during a session, and does not wait.
    func sendUnencrypted(_ message: WireMessage) {
        sendFrame(message)
    }

    private func sendEncrypted(_ fields: [String: Any?]) throws {
        guard let session = session else { throw TestError(description: "the phone is not connected") }
        let json = try JSONSerialization.data(withJSONObject: fields.compactMapValues { $0 })
        let (seq, ciphertext) = try session.encrypt(json)
        sendFrame(.encrypted(seq: seq, ct: ciphertext))
    }

    private func sendFrame(_ frame: WireMessage) {
        if let bytes = codec.encode(frame) { channel?.deliver(bytes) }
    }

    /// Sends a file over Bluetooth.
    /// - Parameters:
    ///   - announcedSize: the size in `file_start`; nil = the real one.
    ///   - ok: false = the phone gives up after the last chunk.
    ///   - moreFields: fields of `file_start` that only some files have, such as `purpose`.
    func sendFile(_ name: String, _ content: Data, transferId: String = UUID().uuidString, announcedSize: Int? = nil,
                  ok: Bool = true, moreFields: [String: Any?] = [:]) {
        let start: [String: Any?] = ["type": "file_start", "transferId": transferId, "fileName": name,
                                     "totalSize": announcedSize ?? content.count]
        send(start.merging(moreFields) { $1 })
        let chunkSize = 32_768
        for (index, offset) in stride(from: 0, to: content.count, by: chunkSize).enumerated() {
            let chunk = content.dropFirst(offset).prefix(chunkSize)
            send(["type": "file_chunk", "transferId": transferId, "index": index,
                  "dataBase64": chunk.base64EncodedString()])
        }
        send(["type": "file_end", "transferId": transferId, "ok": ok])
    }

    // MARK: Messages from the Mac

    /// All messages of one type.
    func messages(_ type: String) -> [WireMessage] {
        received.filter { $0.type == type }
    }

    /// Waits for the next message of this type. Each call returns another one, in the order in which they came.
    func receive(_ type: String) throws -> WireMessage {
        let index = returnedMessages[type, default: 0]
        try run(until: "the phone receives \"\(type)\"") { messages(type).count > index }
        returnedMessages[type] = index + 1
        return messages(type)[index]
    }

    /// A file that has come over Bluetooth.
    struct ReceivedFile {
        let name: String?
        let announcedSize: Int?
        let content: Data
        /// What the Mac says at the end: true = this was the whole file.
        let ok: Bool?
    }

    /// Waits until the next file has come over Bluetooth.
    func receiveFile() throws -> ReceivedFile {
        let start = try receive("file_start")
        let end = try receive("file_end")
        let chunks = messages("file_chunk").filter { $0.transferId == start.transferId }
        check("the numbers of the chunks", chunks.map(\.index), expected: Array(0..<chunks.count))
        let content = chunks.compactMap { Data(base64Encoded: $0.dataBase64 ?? "") }.reduce(Data(), +)
        return ReceivedFile(name: start.fileName, announcedSize: start.totalSize, content: content, ok: end.ok)
    }

    // MARK: What it does by itself

    private func takeIn(_ bytes: Data) {
        for frame in codec.feed(bytes) {
            frameTypes.append(frame.type)
            do {
                if frame.type == "key_exchange" {
                    try shakeHands(frame)
                } else {
                    try handle(frame)
                }
            } catch {
                fail("the phone refuses a frame of the type \"\(frame.type)\": \(error)")
                channel?.lose() // it hangs up, like the phone app
            }
        }
    }

    /// Checks the Mac's identity, as the phone app does, and answers with the phone's half of the key exchange.
    private func shakeHands(_ offer: WireMessage) throws {
        let macKey = offer.pubKey ?? "", macNonce = offer.nonce ?? ""
        _ = try identity.verifyAndPinPeer(peerIdPubKeyBase64: offer.idPubKey ?? "", ephemeralPubKeyBase64: macKey,
                                          nonceBase64: macNonce, signatureBase64: offer.idSig ?? "")
        let newSession = try PhoneSession(macPublicKeyBase64: macKey, macNonceBase64: macNonce)
        let signature = try identity.signHandshake(ephemeralPubKeyBase64: newSession.publicKeyBase64,
                                                   nonceBase64: newSession.nonceBase64)
        session = newSession
        if let message = messageBeforeKeyExchange { sendFrame(message) }
        sendFrame(.keyExchange(pubKey: newSession.publicKeyBase64, nonce: newSession.nonceBase64,
                               idPubKey: identity.localIdPublicKeyBase64, idSig: signature))
        if let hello = hello { try sendEncrypted(hello.merging(["type": "hello"]) { $1 }) }
    }

    private func handle(_ frame: WireMessage) throws {
        guard let session = session, let seq = frame.seq, let ciphertext = frame.ct else {
            throw TestError(description: "it is not encrypted")
        }
        let json = try session.decrypt(seq: seq, ctBase64: ciphertext)
        let message = try JSONDecoder().decode(WireMessage.self, from: json)
        received.append(message)
        if message.type == "ping" { try sendEncrypted(["type": "pong", "ts": message.ts]) }
    }
}

/// The Bluetooth channel between the Mac app and a `FakePhone`. The app uses it like a real one, but nothing leaves
/// this program. As with Bluetooth, everything travels in small pieces, one after the other.
private final class FakeChannel: IOBluetoothRFCOMMChannel {
    /// Keeps every channel until the program ends. When one is freed, macOS looks for its Bluetooth service, which the
    /// sandbox denies, and sometimes waits for it for ever.
    private static var allChannels: [FakeChannel] = []

    private weak var link: BluetoothLink?
    /// Called on the main thread with every piece from the Mac.
    private let onBytesFromMac: (Data) -> Void
    private var isUp = true

    init(link: BluetoothLink, onBytesFromMac: @escaping (Data) -> Void) {
        self.link = link
        self.onBytesFromMac = onBytesFromMac
        super.init()
        Self.allChannels.append(self)
    }

    // MARK: What the phone does with it

    func open() {
        link?.rfcommChannelOpenComplete(self, status: kIOReturnSuccess)
    }

    func deliver(_ bytes: Data) {
        for start in stride(from: 0, to: bytes.count, by: Int(getMTU())) {
            var piece = bytes.dropFirst(start).prefix(Int(getMTU()))
            piece.withUnsafeMutableBytes { link?.rfcommChannelData(self, data: $0.baseAddress, length: $0.count) }
        }
    }

    func lose() {
        isUp = false
        link?.rfcommChannelClosed(self)
    }

    // MARK: What the app calls

    override func getMTU() -> BluetoothRFCOMMMTU { 990 }
    override func isOpen() -> Bool { isUp }
    override func getDevice() -> IOBluetoothDevice! { nil }
    override func setDelegate(_ delegate: Any!) -> IOReturn { kIOReturnSuccess }

    override func close() -> IOReturn {
        isUp = false
        return kIOReturnSuccess
    }

    override func writeAsync(_ data: UnsafeMutableRawPointer!, length: UInt16,
                             refcon: UnsafeMutableRawPointer!) -> IOReturn {
        let piece = Data(bytes: data, count: Int(length)) // the app may reuse its buffer after this call
        DispatchQueue.main.async { [self] in
            guard isUp else { return }
            onBytesFromMac(piece)
            link?.rfcommChannelWriteComplete(self, refcon: nil, status: kIOReturnSuccess)
        }
        return kIOReturnSuccess
    }
}
