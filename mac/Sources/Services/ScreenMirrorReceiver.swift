import Darwin
import Foundation
import QuartzCore

/// Receives the phone's screen as an encrypted video stream over the local Wi-Fi network.
///
/// The Mac opens a server and sends its address and key to the phone through the encrypted Bluetooth
/// channel. The phone connects and streams H.264, which `H264Renderer` decodes and shows.
///
/// The stream is read on a background thread of its own. Published values change on the main thread;
/// `start` and `stop` are called there too.
final class ScreenMirrorReceiver: ObservableObject {

    /// Where mirroring stands.
    enum Phase: Equatable {
        /// `reason` says why the last session ended, unless it was stopped on this Mac.
        case off(reason: String?)
        /// No video has arrived yet, usually because the phone still asks for confirmation.
        case waiting
        case live
        /// The connection was lost, and the phone tries to come back.
        case reconnecting
    }

    @Published private(set) var phase = Phase.off(reason: nil)
    @Published private(set) var resolutionText = ""
    @Published private(set) var fps = 0
    /// Current stream dimensions (rotation-aware); drives the phone frame aspect and tap mapping.
    @Published private(set) var videoSize = CGSize(width: 1080, height: 2340)

    /// Called (throttled) when the decoder needs a keyframe to recover.
    var onRequestKeyframe: (() -> Void)?

    var displayLayer: CALayer { renderer.displayLayer }
    private let renderer = H264Renderer()

    private static let noncePrefix: [UInt8] = [0x4D, 0x49, 0x52, 0x00] // "MIR\0"
    private static let streamMagic = Data([0x4D, 0x49, 0x52, 0x32]) // "MIR2" stream header
    private static let maxFrameBytes = 4_194_304
    /// How long to wait for the phone, which itself goes on trying for 30 seconds.
    private static let phoneTimeoutSeconds = 32
    /// How long a new connection may take until its first frame. Another device in the network could connect and
    /// say nothing, and the phone would wait in line behind it.
    private static let firstFrameTimeoutSeconds = 10

    /// The running session; nil = off. Main thread only.
    private var session: Session?

    /// Everything the phone needs to connect.
    struct Offer {
        let host: String
        let port: Int
        let keyBase64: String
    }

    init() {
        renderer.onVideoSize = { [weak self] width, height in
            DispatchQueue.main.async {
                guard let self = self, self.session != nil else { return }
                self.resolutionText = "\(width)×\(height)"
                self.videoSize = CGSize(width: width, height: height)
            }
        }
        renderer.onFramesPerSecond = { [weak self] framesPerSecond in
            DispatchQueue.main.async { self?.fps = framesPerSecond }
        }
        renderer.onKeyframeNeeded = { [weak self] in self?.onRequestKeyframe?() }
    }

    // MARK: Starting and stopping

    /// Opens the server. Returns nil when the Mac has no address on a local network.
    func start(onLog: @escaping (String) -> Void) -> Offer? {
        guard let host = LANSocket.ownAddress(), let (listener, port) = LANSocket.listen(on: host) else {
            end(reason: L("This Mac is not on a local network."))
            return nil
        }
        end(reason: nil) // a session that is still running
        let cipher = WifiChannelCipher(noncePrefix: Self.noncePrefix)
        let session = Session(listener: listener, cipher: cipher, onLog: onLog)
        self.session = session
        phase = .waiting
        renderer.forgetFormat()
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            defer { close(listener) }
            self?.serve(session)
        }
        return Offer(host: host, port: port, keyBase64: cipher.keyBase64)
    }

    func stop() {
        end(reason: nil)
    }

    private func end(reason: String?) {
        session?.stop()
        session = nil
        phase = .off(reason: reason)
        resolutionText = ""
        fps = 0
        renderer.clearPicture()
    }

    /// Changes published values on behalf of a session, unless it is no longer the running one.
    private func update(_ session: Session, _ change: @escaping () -> Void) {
        DispatchQueue.main.async {
            if self.session === session { change() }
        }
    }

    // MARK: Server thread

    /// One mirroring session. The sockets belong to the server thread, which opens and closes them; `stop`
    /// only makes that thread come to its end. So a session that is over can never touch the next one.
    private final class Session {
        let listener: Int32
        let cipher: WifiChannelCipher
        let onLog: (String) -> Void
        /// Number of the last frame shown. Server thread only.
        var lastFrameNumber: UInt64 = 0

        private let lock = NSLock()
        private var isMarkedAsStopped = false
        private var client: Int32?

        init(listener: Int32, cipher: WifiChannelCipher, onLog: @escaping (String) -> Void) {
            self.listener = listener
            self.cipher = cipher
            self.onLog = onLog
        }

        var isStopped: Bool { lock.withLock { isMarkedAsStopped } }

        func stop() {
            lock.withLock {
                isMarkedAsStopped = true
                interruptClient()
            }
        }

        /// The connection the server thread is reading from; nil = none.
        func setClient(_ socket: Int32?) {
            lock.withLock {
                client = socket
                if isMarkedAsStopped { interruptClient() }
            }
        }

        /// Ends the read call the server thread may be blocked in.
        private func interruptClient() {
            if let client = client { Darwin.shutdown(client, SHUT_RDWR) }
        }
    }

    /// Accepts the phone, and keeps accepting until the session ends, so a Wi-Fi drop or a phone-side
    /// restart reconnects on its own.
    private func serve(_ session: Session) {
        while let client = waitForPhone(session) {
            session.setClient(client)
            let hasEnded = showStream(from: client, of: session)
            session.setClient(nil)
            close(client)

            if hasEnded {
                update(session) { self.end(reason: L("Mirroring was ended on the phone.")) }
                return
            }
            if session.lastFrameNumber == 0 { continue } // it was not the phone, or the phone tries again
            update(session) {
                self.phase = .reconnecting
                self.fps = 0
            }
        }
        let reason = session.lastFrameNumber == 0
            ? L("The phone did not connect. Was screen sharing allowed there?")
            : L("The phone could not reconnect.")
        update(session) { self.end(reason: reason) }
    }

    /// The next connection of the phone; nil = it did not come in time, or the session was stopped.
    private func waitForPhone(_ session: Session) -> Int32? {
        for _ in 0..<Self.phoneTimeoutSeconds {
            let isThere = LANSocket.waitForClient(on: session.listener, timeoutSeconds: 1)
            if session.isStopped { return nil }
            if isThere, let client = LANSocket.accept(on: session.listener) {
                LANSocket.enableKeepAlive(for: client)
                LANSocket.setTimeout(seconds: Self.firstFrameTimeoutSeconds, for: client)
                return client
            }
        }
        return nil
    }

    /// Shows the video of one connection until the connection ends.
    ///
    /// Each frame is a 4-byte length, the ciphertext and its tag; a length of 0 ends the stream.
    /// - Returns: true when the phone has ended mirroring; false when the connection was lost or refused
    ///   and the phone may connect again.
    private func showStream(from client: Int32, of session: Session) -> Bool {
        renderer.restartFrameCount()
        do {
            guard let start = try readStreamStart(from: client, of: session) else { return false }
            var pendingLength = start.firstFrameLength
            var frameNumber = start.firstFrameNumber
            var isLive = false

            while !session.isStopped {
                let length = try pendingLength ?? LANSocket.readUInt32(from: client)
                pendingLength = nil
                if length == 0 { return true }
                guard length >= WifiChannelCipher.tagSize && length <= Self.maxFrameBytes else { return false }
                let sealed = try LANSocket.read(Int(length), from: client)
                guard let frame = try? session.cipher.open(sealed, number: frameNumber) else {
                    session.onLog("[Screen] Could not decode a frame (key/sequence mismatch); connection closed.")
                    return false
                }
                if !isLive {
                    isLive = true
                    session.onLog(session.lastFrameNumber == 0
                        ? "[Screen] Encrypted H.264 stream from the phone connected."
                        : "[Screen] Stream reconnected.")
                    LANSocket.setTimeout(seconds: 0, for: client) // from now on, silence only means a still picture
                    update(session) { self.phase = .live }
                }
                session.lastFrameNumber = frameNumber
                frameNumber += 1
                renderer.show(frame)
            }
            return false
        } catch {
            return false
        }
    }

    private struct StreamStart {
        let firstFrameNumber: UInt64
        /// Set when the first bytes already were the length of the first frame.
        let firstFrameLength: UInt32?
    }

    /// Reads how the stream of a new connection starts; nil = refuse the connection.
    ///
    /// A connection starts with "MIR2" and the number of its first frame. The number must move forward,
    /// so a nonce is never accepted twice under the session key (replay / reuse protection). Older phone
    /// builds send no header at all: their first 4 bytes are already the first frame's length. Accept
    /// those only on the first connection (counting from 1), so a nonce is still never accepted twice.
    private func readStreamStart(from client: Int32, of session: Session) throws -> StreamStart? {
        let firstBytes = try LANSocket.read(4, from: client)
        if firstBytes == Self.streamMagic {
            let number = try LANSocket.read(8, from: client).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard number > session.lastFrameNumber else {
                session.onLog("[Screen] SECURITY: rewound stream sequence rejected.")
                return nil
            }
            return StreamStart(firstFrameNumber: number, firstFrameLength: nil)
        }
        guard session.lastFrameNumber == 0 else {
            session.onLog("[Screen] The old phone version does not support reconnecting; update the phone app.")
            return nil
        }
        session.onLog("[Screen] Old phone version (headerless stream) — playing in compatibility mode.")
        return StreamStart(firstFrameNumber: 1, firstFrameLength: firstBytes.reduce(0) { $0 << 8 | UInt32($1) })
    }
}
