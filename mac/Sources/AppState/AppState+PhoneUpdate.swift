import Foundation

// Pushing the Android app that is bundled with the Mac app to the phone. The phone installs it
// itself; for that, the user has to give it the "Install unknown apps" permission once.

extension AppState {

    /// APK bundled by build_mac.sh (Contents/Resources/PocketBridge.apk + .version).
    var bundledPhoneVersion: Int64? {
        guard let url = Bundle.main.url(forResource: "PocketBridge", withExtension: "version"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return Int64(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var phoneUpdateAvailable: Bool {
        guard let bundled = bundledPhoneVersion, let phone = phoneAppVersion else { return false }
        return bundled > phone
    }

    /// Sends the bundled APK to the phone when it is newer.
    ///
    /// A failed attempt (phone on mobile data, other network, timeout) is retried with backoff
    /// while connected, and at once when the phone reports that it joined Wi-Fi. It is not retried
    /// while the phone waits for the user's confirmation, which Android 10 and 11 want before every update.
    func checkPhoneAppUpdate(automatic: Bool) {
        if notePhoneUpdateInstalled() { return }
        guard connectionState.isConnected, phoneUpdateAvailable,
              let bundled = bundledPhoneVersion,
              let apkURL = Bundle.main.url(forResource: "PocketBridge", withExtension: "apk") else { return }

        // Automatic runs yield to one in flight and never interrupt the install confirmation;
        // a run started by the user starts over.
        if automatic && (phoneUpdateInFlight || phoneUpdateWaitingForUser) { return }
        if !automatic {
            phoneUpdateWaitingForUser = false
            phoneUpdateRetryCount = 0
        }
        // The phone may be on a metered connection: wait for Wi-Fi rather than push an APK.
        if automatic && phoneOnWifi == false {
            phoneUpdateProgress = nil
            phoneUpdateNeedsAttention = false
            phoneUpdateStatus = L("The phone is on mobile data; the update will be sent by itself once it joins Wi-Fi.")
            return
        }

        phoneUpdateRetryWork?.cancel()
        phoneUpdateRetryWork = nil
        phoneUpdateAttemptedVersion = bundled
        phoneUpdateInFlight = true
        startUpdateTransfer(apkURL: apkURL, version: bundled)
    }

    /// Ends the retry cycle once the phone reports the version that was pushed to it.
    private func notePhoneUpdateInstalled() -> Bool {
        guard connectionState.isConnected, let reported = phoneAppVersion,
              let attempted = phoneUpdateAttemptedVersion,
              !phoneUpdateAvailable, reported >= attempted else { return false }
        phoneUpdateProgress = nil
        phoneUpdateNeedsAttention = false
        phoneUpdateStatus = L("Phone app updated (version %ld).", reported)
        appendLog("[Update] Phone app updated (version \(reported)).")
        phoneUpdateAttemptedVersion = nil
        resetPhoneUpdateRetry()
        return true
    }

    /// Offers the APK over the local Wi-Fi network; progress and the outcome update the banner.
    private func startUpdateTransfer(apkURL: URL, version bundled: Int64) {
        guard let apk = try? Data(contentsOf: apkURL, options: .mappedIfSafe) else {
            phoneUpdateInFlight = false
            appendLog("[Update] Could not read the bundled phone app.")
            return
        }
        let sha256 = E2EESession.sha256Hex(apk)
        let totalSize = apk.count
        phoneUpdateAttempt += 1
        let attempt = phoneUpdateAttempt
        phoneUpdateNeedsAttention = false
        phoneUpdateProgress = 0
        phoneUpdateStatus = L("Updating phone app (%ld → %ld)…", phoneAppVersion ?? 0, bundled)
        appendLog("[Update] Updating the phone app (\(phoneAppVersion ?? 0) → \(bundled))…")

        let offer = WifiFileTransferServer.startSendServer(
            fileURL: apkURL,
            transferId: "app-update-\(bundled)",
            onProgress: { [weak self] sentBytes in
                self?.onMainThread(during: attempt) {
                    $0.phoneUpdateProgress = totalSize > 0 ? Double(sentBytes) / Double(totalSize) : nil
                }
            },
            onComplete: { [weak self] result in
                self?.onMainThread(during: attempt) { $0.updateTransferEnded(result) }
            }
        )
        guard let offer = offer else {
            phoneUpdateInFlight = false
            phoneUpdateProgress = nil
            phoneUpdateStatus =
                L("No local Wi-Fi found on the Mac for the update (Mac and phone must be on the same network).")
            schedulePhoneUpdateRetry()
            return
        }
        bluetooth.send(.appUpdateOffer(host: offer.host, port: offer.port, keyBase64: offer.keyBase64,
                                       sha256: sha256, totalSize: totalSize, appVersion: bundled))
    }

    /// For the news of the server, which waits 20 seconds for the phone. By then the phone may have answered that it
    /// cannot install the update, or a new session may have begun: the attempt is over, and its news with it.
    private func onMainThread(during attempt: Int, _ change: @escaping (AppState) -> Void) {
        DispatchQueue.main.async {
            if self.phoneUpdateAttempt == attempt { change(self) }
        }
    }

    private func updateTransferEnded(_ result: Result<Int, Error>) {
        phoneUpdateInFlight = false
        switch result {
        case .success:
            phoneUpdateStatus = L("Sent to the phone; installing…")
        case .failure(let error):
            phoneUpdateProgress = nil
            phoneUpdateStatus = L("Could not send the update: %@", Self.reasonForUser(error))
            appendLog("[Update] Could not send the update: \(error.localizedDescription)")
            schedulePhoneUpdateRetry()
        }
    }

    /// The phone's answer to the offer, or the outcome of the install. Either ends the attempt.
    /// `needs_confirmation` ends the automatic attempts: a user who then says no on the phone should not be asked again
    /// and again. They go on after a click on Update Now, with another phone, or after a restart of the app.
    func receiveAppUpdateResult(_ msg: WireMessage) {
        let detail = msg.detail ?? ""
        phoneUpdateAttempt += 1
        phoneUpdateInFlight = false
        phoneUpdateProgress = nil
        phoneUpdateStatus = Self.updateStatusText(code: msg.error ?? "", msg: msg, detail: detail)
        phoneUpdateNeedsAttention = (msg.error == "install_permission" || msg.error == "needs_confirmation")
        appendLog("[Update] \(detail)")
        switch msg.error {
        case "needs_confirmation":
            phoneUpdateWaitingForUser = true
        case "no_wifi":
            phoneOnWifi = false // retried as soon as the phone reports Wi-Fi
        case "failed", "install_permission":
            schedulePhoneUpdateRetry()
        default:
            break
        }
    }

    /// Backoff: 1, 3, 10 min, then every 15 min while connected and an update is pending.
    private func schedulePhoneUpdateRetry() {
        guard phoneUpdateRetryWork == nil, !phoneUpdateWaitingForUser else { return }
        let delays: [TimeInterval] = [60, 180, 600]
        let delay = phoneUpdateRetryCount < delays.count ? delays[phoneUpdateRetryCount] : 900
        phoneUpdateRetryCount += 1
        if phoneUpdateRetryCount >= 3 { phoneUpdateNeedsAttention = true }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.phoneUpdateRetryWork = nil
            guard self.connectionState.isConnected, self.phoneUpdateAvailable else { return }
            self.checkPhoneAppUpdate(automatic: true)
        }
        phoneUpdateRetryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        appendLog("[Update] \(Int(delay / 60)) min until retry.")
    }

    private func resetPhoneUpdateRetry() {
        phoneUpdateRetryWork?.cancel()
        phoneUpdateRetryWork = nil
        phoneUpdateRetryCount = 0
        phoneUpdateInFlight = false
        phoneUpdateWaitingForUser = false
    }

    /// For the choice of another phone: its app has a version of its own, and may need an update of its own.
    func forgetPhoneUpdate() {
        resetPhoneUpdateRetry()
        phoneUpdateAttempt += 1 // an attempt that is still running is over
        phoneUpdateAttemptedVersion = nil
        phoneAppVersion = nil
        phoneUpdateStatus = ""
        phoneUpdateProgress = nil
        phoneUpdateNeedsAttention = false
    }

    /// The phone reports update results with a status code. The banner text is built here so that it
    /// follows the Mac's language; the phone's own (English) detail is only the fallback.
    private static func updateStatusText(code: String, msg: WireMessage, detail: String) -> String {
        switch code {
        case "up_to_date": return L("Up to date")
        case "install_permission":
            return L("The phone is not allowed to install the update yet. On the phone, open PocketBridge → Permissions → App update permission.")
        case "no_wifi":
            return L("The phone is not on Wi-Fi; the update will be sent automatically once it connects to Wi-Fi.")
        case "needs_confirmation":
            return L("Waiting for the 'Update' confirmation on the phone")
        case "installing":
            return msg.appVersion.map { L("Installing update (version %ld).", $0) } ?? detail
        case "failed":
            return (msg.message ?? "").isEmpty ? detail : L("Update failed: %@", msg.message ?? "")
        default:
            return detail
        }
    }
}
