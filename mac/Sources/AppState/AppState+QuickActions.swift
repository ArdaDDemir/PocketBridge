import AppKit
import Foundation

// Small actions: opening a link on the other device, media control and what is playing, ringing the phone, and
// taking a photo with it.

extension AppState {

    // MARK: Mac → phone

    /// Opens a link on the phone. A bare address such as "example.com" gets https:// in front.
    func sendHandoffURL(_ rawURL: String) {
        var cleaned = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, isPhoneReachable(for: "Handoff") else { return }
        if !cleaned.contains("://") {
            cleaned = "https://" + cleaned
        }
        bluetooth.send(.handoffOpen(url: cleaned))
        appendLog("[Handoff] Opening on the phone: \(cleaned)")
    }

    /// "play_pause", "next", "previous", "volume_up" or "volume_down".
    func sendMediaControl(_ action: String) {
        guard isPhoneReachable(for: "Media") else { return }
        bluetooth.send(.mediaControl(action))
        appendLog("[Media] \(action)")
    }

    /// Makes the phone ring so it can be found; a second call stops the ringing. The phone reports with its next
    /// status when it cannot ring, or when the user stops it there.
    func toggleFindPhone() {
        guard isPhoneReachable(for: "Find phone") else { return }
        let next = !isFindingPhone
        isFindingPhone = next
        bluetooth.send(.findPhone(next ? "start" : "stop"))
        appendLog(next ? "[Find phone] Ring command sent!" : "[Find phone] Stopped.")
    }

    func requestCameraPhoto() {
        guard isPhoneReachable(for: "Camera") else { return }
        bluetooth.send(.cameraCaptureRequest())
        appendLog("[Camera] Phone photo requested — confirm it on the phone.")
    }

    // MARK: Phone → Mac

    /// Opens a link on the Mac. Only web links (http and https) are opened; anything else, such
    /// as a custom URL scheme, is logged and dropped.
    func receiveHandoff(_ msg: WireMessage) {
        if let raw = msg.url, let url = URL(string: raw),
           let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
            NSWorkspace.shared.open(url)
            appendLog("[Handoff] Opened in the Mac browser: \(raw)")
        } else {
            appendLog("[Handoff] Invalid/blocked URL: \(msg.url ?? "")")
        }
    }

    func receiveMediaState(_ msg: WireMessage) {
        nowPlaying = NowPlayingInfo(
            title: msg.title ?? "",
            artist: msg.artist ?? "",
            packageName: msg.packageName ?? "",
            playing: msg.playing ?? false
        )
        onMenuBarNeedsUpdate?()
    }
}
