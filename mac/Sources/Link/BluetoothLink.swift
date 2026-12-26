import Foundation
import IOBluetooth

/// The encrypted Bluetooth connection to the phone.
///
/// Every attempt takes the same steps, and `state` follows them: `ServiceLookup` finds the RFCOMM channel
/// of the phone's service, the channel opens, `Handshake` exchanges signed keys, and the session starts.
/// From then on every message travels encrypted, `RFCOMMWriter` sends it and `KeepAlive` watches the
/// phone. After a failure or a lost connection the link tries again, until `disconnect()` is called or
/// the handshake fails a security check.
///
/// `connect` and `send` may be called on any thread. Everything else belongs to the main thread: the callbacks
/// of IOBluetooth are moved there first, and all closures are called there.
final class BluetoothLink: NSObject {

    // MARK: Callbacks

    var onStateChanged: ((ConnectionState) -> Void)?
    /// A message from the phone, already decrypted. `ping` and `pong` stay in the link.
    var onMessage: ((WireMessage) -> Void)?
    var onLog: ((String) -> Void)?
    /// The delay to the phone in milliseconds; nil when the connection ends.
    var onLatencyChanged: ((Int?) -> Void)?
    var onCryptoChanged: ((_ established: Bool, _ safetyCode: String, _ phoneFingerprint: String) -> Void)?
    /// The encrypted session is up: messages can be sent from now on.
    var onSessionReady: (() -> Void)?

    // MARK: State

    private(set) var state: ConnectionState = .disconnected {
        didSet {
            // On the main queue like the log lines, so that both arrive in the order they were made.
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.onStateChanged?(self.state)
            }
        }
    }

    let identityStore = IdentityStore()

    /// The phone to stay connected to; nil = not connected on purpose, so nothing is retried.
    private var targetPhone: IOBluetoothDevice?
    private let serviceLookup = ServiceLookup()

    private var channel: IOBluetoothRFCOMMChannel?
    private let codec = FrameCodec()
    private let writer = RFCOMMWriter()
    private var crypto = E2EESession()
    private let keepAlive = KeepAlive()

    private let handshakeTimeout: TimeInterval = 15
    private let handshakeTimer = OneShotTimer()
    /// Why the phone refused, from the plain `error` frame it sends before it closes the channel.
    private var rejectionReason: String?

    /// Seconds to wait before the next attempt; the last value repeats.
    private let retryDelays: [TimeInterval] = [4, 10, 25, 60]
    /// Failures in a row since the user connected or a session was last up.
    private var failedAttempts = 0
    private let retryTimer = OneShotTimer()
    private var connectNotification: IOBluetoothUserNotification?

    /// - Parameter registerConnectNotifications: false for UI snapshots, which install no system hook.
    init(registerConnectNotifications: Bool) {
        super.init()
        wireHelpers()
        if registerConnectNotifications {
            connectNotification = IOBluetoothDevice.register(
                forConnectNotifications: self,
                selector: #selector(handleBluetoothDeviceConnected(_:device:))
            )
        }
    }

    deinit {
        connectNotification?.unregister()
    }

    private func wireHelpers() {
        serviceLookup.onLog = { [weak self] text in self?.log(text) }
        serviceLookup.onFound = { [weak self] phone, channelID in self?.openChannel(channelID, on: phone) }
        serviceLookup.onFailed = { [weak self] logText, reason in
            self?.log(logText)
            self?.attemptFailed(reason)
        }
        writer.onLog = { [weak self] text in self?.log(text) }
        keepAlive.sendPing = { [weak self] timestamp in self?.sendEncrypted(.ping(ts: timestamp)) }
        keepAlive.onRoundTrip = { [weak self] milliseconds in self?.onLatencyChanged?(milliseconds) }
        keepAlive.onNoAnswer = { [weak self] in
            guard let self = self else { return }
            self.log("No answer from the phone for \(Int(self.keepAlive.pongTimeout)) s; reconnecting…")
            self.closeConnection()
            self.scheduleRetry()
        }
    }

    private func log(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(text)
        }
    }

    // MARK: Connecting and disconnecting

    func connect(toAddress address: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.disconnect()
            guard let phone = IOBluetoothDevice(addressString: address) else {
                self.state = .failed(L("Device not found (%@)", address))
                return
            }
            self.targetPhone = phone
            self.failedAttempts = 0
            self.serviceLookup.allowRefresh()
            self.startAttempt(with: phone)
        }
    }

    /// Ends the connection and forgets the phone, so that nothing is retried. The channel is closed when this
    /// returns, because the app may be about to quit.
    func disconnect() {
        targetPhone = nil
        closeConnection()
    }

    /// Ends whatever is going on: a waiting retry, the service lookup, the handshake or the session.
    /// Whether to retry is up to the caller.
    private func closeConnection() {
        retryTimer.cancel()
        serviceLookup.cancel()
        handshakeTimer.cancel()
        rejectionReason = nil
        keepAlive.stop()
        resetSession()
        onLatencyChanged?(nil)
        if let openChannel = channel {
            openChannel.setDelegate(nil)
            openChannel.close()
            channel = nil
        }
        state = .disconnected
    }

    /// Forgets what belongs to one connection: unsent and half received frames, and the session keys.
    private func resetSession() {
        writer.reset()
        codec.reset()
        crypto = E2EESession()
        onCryptoChanged?(false, "", "")
    }

    /// From the service lookup to the end of the session.
    private var isAttemptRunning: Bool { serviceLookup.isRunning || channel != nil }

    private func startAttempt(with phone: IOBluetoothDevice) {
        guard !isAttemptRunning else { return }
        let name = phone.nameOrAddress ?? phone.addressString ?? "Device"
        state = .queryingSDP(name)
        log("Starting SDP query: \(name)")
        serviceLookup.start(on: phone)
    }

    private func openChannel(_ channelID: BluetoothRFCOMMChannelID, on phone: IOBluetoothDevice) {
        state = .connecting(phone.nameOrAddress ?? "Device")
        log("PocketBridge service found (RFCOMM channel \(channelID)); opening…")
        var newChannel: IOBluetoothRFCOMMChannel?
        let status = phone.openRFCOMMChannelAsync(&newChannel, withChannelID: channelID, delegate: self)
        guard status == kIOReturnSuccess else {
            log("Could not open RFCOMM channel (code \(status))")
            attemptFailed(L("Could not open RFCOMM (code %ld)", Int(status)))
            return
        }
        channel = newChannel
        // Covers an open that never completes as well as a phone that never answers the key exchange.
        startHandshakeTimer()
    }

    // MARK: Retrying

    private func attemptFailed(_ reason: String) {
        state = .failed(reason)
        scheduleRetry()
    }

    private func scheduleRetry() {
        guard let phone = targetPhone else { return }
        let delay = retryDelays[min(failedAttempts, retryDelays.count - 1)]
        failedAttempts += 1
        log("\(Int(delay)) seconds until reconnect…")
        retryTimer.start(after: delay) { [weak self] in
            self?.startAttempt(with: phone)
        }
    }

    /// macOS reports every Bluetooth device that connects. If it is our phone, the retry starts now. But macOS also
    /// reports the connection that our own attempt has just made. That is not the return of the phone: if it counted,
    /// the delay between the attempts would never grow while the phone is there without its app.
    @objc private func handleBluetoothDeviceConnected(_ notification: IOBluetoothUserNotification!,
                                                      device: IOBluetoothDevice!) {
        guard let phone = device, let address = phone.addressString else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isAttemptRunning,
                  address == self.targetPhone?.addressString else { return }
            self.log("Target phone came into Bluetooth range; connecting now…")
            self.retryTimer.cancel()
            self.failedAttempts = 0
            self.startAttempt(with: phone)
        }
    }

    // MARK: Handshake

    /// Sends the Mac's half of the key exchange: a new key pair for this connection, signed with the
    /// Mac's permanent identity. The phone's half arrives in `handleHandshakeFrame`.
    private func startHandshake(on openChannel: IOBluetoothRFCOMMChannel) {
        channel = openChannel
        rejectionReason = nil
        startHandshakeTimer()
        resetSession()
        state = .handshaking(phoneName)
        do {
            let offer = try Handshake.offer(for: crypto, signedBy: identityStore)
            log("RFCOMM channel open (MTU=\(openChannel.getMTU())); starting TOFU-signed P-256 ECDH handshake…")
            sendFrame(offer)
        } catch {
            log("SECURITY: could not create the identity signature: \(error.localizedDescription)")
            disconnect()
        }
    }

    private func startHandshakeTimer() {
        handshakeTimer.start(after: handshakeTimeout) { [weak self] in
            guard let self = self, !self.crypto.isEstablished else { return }
            self.log("Phone did not answer the handshake within \(Int(self.handshakeTimeout)) s; retrying.")
            self.closeConnection()
            self.attemptFailed(L("Handshake timed out"))
        }
    }

    /// Only two plain frames are allowed before the session: `key_exchange`, and `error` for a refusal.
    private func handleHandshakeFrame(_ frame: WireMessage) {
        if frame.type == "error" {
            let reason = Handshake.describeRejection(frame)
            log("PHONE REFUSED: \(frame.error ?? "no reason given")") // the detail is in the phone's language
            // The phone closes the channel next; rfcommChannelClosed then schedules the retry.
            rejectionReason = reason
            state = .failed(reason)
            return
        }
        guard frame.type == "key_exchange", frame.pubKey != nil, frame.nonce != nil else {
            log("SECURITY: plain-text packet rejected before E2EE was established (\(frame.type)).")
            closeConnection()
            return
        }
        do {
            let phone = try Handshake.accept(frame, for: crypto, identityStore: identityStore)
            startSession(phoneFingerprint: phone.fingerprint, isNewlyPinned: phone.newlyPinned)
        } catch {
            log("SECURITY ALERT: \(error.localizedDescription)")
            disconnect()
            state = .failed(Handshake.describeFailure(error)) // last, so that the warning stays visible
        }
    }

    // MARK: Session

    private func startSession(phoneFingerprint: String, isNewlyPinned: Bool) {
        handshakeTimer.cancel()
        failedAttempts = 0
        rejectionReason = nil
        state = .connected(phoneName)
        onCryptoChanged?(true, crypto.safetyCode, phoneFingerprint)
        log("E2EE AES-256-GCM + TOFU identity verified! Code: \(crypto.safetyCode), "
            + "Identity: \(phoneFingerprint.prefix(12))\(isNewlyPinned ? " (NEWLY PINNED)" : " (MATCHED)")")
        sendEncrypted(.hello(deviceName: Host.current().localizedName ?? "Mac"))
        onSessionReady?()
        keepAlive.start()
    }

    /// During the session only encrypted envelopes are accepted; a plain frame is never acted on.
    private func handleSessionFrame(_ frame: WireMessage) {
        guard frame.type == "enc", let seq = frame.seq, let ciphertext = frame.ct else {
            log("SECURITY: unencrypted packet rejected inside the encrypted session (\(frame.type)).")
            return
        }
        let json: Data
        do {
            json = try crypto.decrypt(seq: seq, ctBase64: ciphertext)
        } catch {
            // Replayed, altered or damaged. The phone ends the connection in this case, and the Mac must
            // not go on with a session it cannot trust either.
            log("SECURITY: \(error.localizedDescription); reconnecting.")
            closeConnection()
            attemptFailed(L("Invalid encrypted packet received"))
            return
        }
        keepAlive.messageReceived()
        guard let message = codec.decodeJSON(json) else {
            log("Decrypted but the JSON is invalid.")
            return
        }
        switch message.type {
        case "ping": sendEncrypted(.pong(ts: message.ts))
        case "pong": keepAlive.pongReceived()
        default:
            // On the main queue like `state`: the app must know of the connection before its first message arrives.
            DispatchQueue.main.async { [weak self] in self?.onMessage?(message) }
        }
    }

    private var phoneName: String {
        channel?.getDevice()?.nameOrAddress ?? "Phone"
    }

    // MARK: Sending

    /// How much of what was handed to `send` still waits for Bluetooth. Main thread only.
    var unsentBytes: Int { writer.waitingBytes }

    /// Encrypts the message and sends it. Without a session it is dropped, with a line in the event log.
    func send(_ message: WireMessage) {
        if Thread.isMainThread {
            sendEncrypted(message)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.sendEncrypted(message)
            }
        }
    }

    private func sendEncrypted(_ message: WireMessage) {
        guard crypto.isEstablished else {
            log("Could not send message: E2EE not ready yet (\(message.type))")
            return
        }
        guard let json = codec.encodeJSON(message) else {
            log("Could not encode JSON: \(message.type)")
            return
        }
        do {
            let (seq, ciphertext) = try crypto.encrypt(json)
            sendFrame(.encrypted(seq: seq, ct: ciphertext))
        } catch {
            log("Encryption error: \(error.localizedDescription)")
        }
    }

    /// Puts a frame on the wire as it is: an encrypted envelope, or the Mac's half of the key exchange.
    private func sendFrame(_ frame: WireMessage) {
        guard let channel = channel, channel.isOpen() else { return }
        guard let bytes = codec.encode(frame) else {
            log("Could not encode the frame: \(frame.type)")
            return
        }
        writer.write(bytes, to: channel)
    }
}

// MARK: - IOBluetoothRFCOMMChannelDelegate

extension BluetoothLink: IOBluetoothRFCOMMChannelDelegate {

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard error == kIOReturnSuccess else {
                self.log("RFCOMM open error (code \(error))")
                self.handshakeTimer.cancel()
                self.channel = nil
                self.attemptFailed(L("Connection refused (code %ld)", Int(error)))
                return
            }
            self.startHandshake(on: rfcommChannel)
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!,
                           length dataLength: Int) {
        guard let pointer = dataPointer, dataLength > 0 else { return }
        let bytes = Data(bytes: pointer, count: dataLength) // the buffer is only valid during this call
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            for frame in self.codec.feed(bytes) {
                // The frame before may have closed the channel, for example if it was not decryptable.
                guard self.channel === rfcommChannel else { break }
                if self.crypto.isEstablished {
                    self.handleSessionFrame(frame)
                } else {
                    self.handleHandshakeFrame(frame)
                }
            }
        }
    }

    func rfcommChannelWriteComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!,
                                    status error: IOReturn) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if error != kIOReturnSuccess {
                self.log("RFCOMM write error (code \(error))")
            }
            self.writer.writeCompleted(on: self.channel)
        }
    }

    /// The phone has closed the channel, or the link was lost. Not called after `closeConnection`.
    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.log("RFCOMM channel closed.")
            self.handshakeTimer.cancel()
            self.keepAlive.stop()
            self.channel = nil
            self.resetSession()
            self.onLatencyChanged?(nil)
            if let reason = self.rejectionReason {
                self.state = .failed(reason)
            } else {
                self.state = .disconnected
            }
            self.scheduleRetry()
        }
    }
}
