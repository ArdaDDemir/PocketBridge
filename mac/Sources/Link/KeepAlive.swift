import Foundation

/// Notices when the phone stops answering during a session, and measures the delay to it.
///
/// Bluetooth reports a lost link by itself, so a ping every few minutes is enough and both radios can
/// stay in their low-power sniff mode in between. The phone closes a connection that has been silent for
/// 400 seconds: the interval must stay well below that. Main thread only.
final class KeepAlive {
    private let pingInterval: TimeInterval
    /// How long the phone may take to answer a ping.
    let pongTimeout: TimeInterval

    /// Sends a `ping` message with this time stamp (milliseconds since 1970).
    var sendPing: ((Int64) -> Void)?
    /// The time between ping and pong, in milliseconds.
    var onRoundTrip: ((Int) -> Void)?
    /// Nothing came from the phone after a ping, neither the pong nor anything else.
    var onNoAnswer: (() -> Void)?

    private var pingTimer: Timer?
    private let pongTimer = OneShotTimer()
    /// When the ping that is still unanswered was sent.
    private var pendingPingTime: Int64?

    init(pingInterval: TimeInterval = 150, pongTimeout: TimeInterval = 15) {
        self.pingInterval = pingInterval
        self.pongTimeout = pongTimeout
    }

    /// Sends the first ping right away.
    func start() {
        pingTimer?.invalidate()
        let timer = Timer(timeInterval: pingInterval, repeats: true) { [weak self] _ in
            self?.ping()
        }
        timer.tolerance = 20 // lets macOS coalesce the wake-up with other timers
        RunLoop.main.add(timer, forMode: .common) // so that it goes on while the dialog for choosing files is open
        pingTimer = timer
        ping()
    }

    func stop() {
        pingTimer?.invalidate()
        pingTimer = nil
        pongTimer.cancel()
        pendingPingTime = nil
    }

    /// Every message shows that the phone is there. While it sends a long file, its pong waits behind the file.
    func messageReceived() {
        if pendingPingTime != nil { waitForAnswer() }
    }

    func pongReceived() {
        pongTimer.cancel()
        if let sentAt = pendingPingTime {
            let milliseconds = Int(Date().millisecondsSince1970 - sentAt)
            // A pong that had to wait behind a file says nothing about the delay to the phone.
            if milliseconds < Int(pongTimeout) * 1000 { onRoundTrip?(max(1, milliseconds)) }
        }
        pendingPingTime = nil
    }

    private func ping() {
        let now = Date().millisecondsSince1970
        pendingPingTime = now
        sendPing?(now)
        waitForAnswer()
    }

    private func waitForAnswer() {
        pongTimer.start(after: pongTimeout) { [weak self] in
            self?.onNoAnswer?()
        }
    }
}
