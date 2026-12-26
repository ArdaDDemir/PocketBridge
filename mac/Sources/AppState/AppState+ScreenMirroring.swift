import Foundation

// Live screen mirroring: the phone streams its screen over the local Wi-Fi network (the stream
// itself is handled by ScreenMirrorReceiver.swift). This file starts and stops the session and
// forwards mouse and keyboard input.

extension AppState {

    // MARK: Session

    func startMirroring() {
        guard connectionState.isConnected else {
            appendLog("[Screen] Connect to the phone over Bluetooth before mirroring.")
            return
        }
        guard let offer = screenMirror.start(onLog: { [weak self] line in
            DispatchQueue.main.async { self?.appendLog(line) }
        }) else {
            appendLog("[Screen] Could not start the local Wi-Fi server.")
            return
        }
        bluetooth.send(.mirrorStartRequest(host: offer.host, port: offer.port, keyBase64: offer.keyBase64))
        appendLog("[Screen] Mirroring request sent to the phone (\(offer.host):\(offer.port)).")
    }

    func stopMirroring() {
        screenMirror.stop()
        if connectionState.isConnected {
            bluetooth.send(.mirrorStop())
        }
    }

    // MARK: Input from the Mac

    func sendMirrorTap(x: Double, y: Double) {
        bluetooth.send(.mirrorTap(x: x, y: y))
    }

    func sendMirrorSwipe(x1: Double, y1: Double, x2: Double, y2: Double) {
        bluetooth.send(.mirrorSwipe(x1: x1, y1: y1, x2: x2, y2: y2))
    }

    /// "back", "home", "recents" or "notifications".
    func sendMirrorNav(_ action: String) {
        bluetooth.send(.mirrorNav(action))
    }

    /// Mac keyboard -> focused text field on the phone.
    func sendMirrorText(_ text: String) {
        guard !text.isEmpty else { return }
        bluetooth.send(.mirrorText(text))
    }

    /// A special key: "enter" or "backspace".
    func sendMirrorKey(_ key: String) {
        bluetooth.send(.mirrorKey(key))
    }
}
