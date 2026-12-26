import AppKit
import Foundation

// Notifications from the phone: the list in the window, the Mac Notification Center, the per-app
// filter, and one-time codes spotted in the text.

extension AppState {

    // MARK: Per-app filter

    /// Blocks or unblocks an app. The phone keeps the same list and stops forwarding that app's
    /// notifications, so they no longer reach the Mac at all.
    func togglePackageBlocked(_ packageName: String) {
        if blockedPackages.contains(packageName) {
            blockedPackages.remove(packageName)
        } else {
            blockedPackages.insert(packageName)
        }
        UserDefaults.standard.set(Array(blockedPackages), forKey: "blockedNotifPackages")
        let blockedNames = knownApps.filter { blockedPackages.contains($0.packageName) }
            .map { ($0.packageName, $0.appName) }
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: blockedNames), forKey: "blockedNotifAppNames")
        syncNotificationFilterToPhone()
    }

    /// A blocked app sends nothing any more, so the filter would not know it after a restart, and it could
    /// never be unblocked.
    func loadBlockedApps() {
        let names = UserDefaults.standard.dictionary(forKey: "blockedNotifAppNames") as? [String: String] ?? [:]
        for packageName in blockedPackages {
            rememberApp(packageName: packageName, appName: names[packageName] ?? packageName)
        }
    }

    func syncNotificationFilterToPhone() {
        guard connectionState.isConnected else { return }
        bluetooth.send(.notifFilterSync(Array(blockedPackages)))
    }

    // MARK: Buttons, replies, dismissing

    func performNotificationAction(key: String, index: Int) {
        guard isPhoneReachable(for: "Notification") else { return }
        bluetooth.send(.notificationAction(key: key, index: index))
        appendLog("[Notification] Button forwarded to the phone.")
    }

    func replyToNotification(key: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, isPhoneReachable(for: "Notification") else { return }
        bluetooth.send(.notificationReply(key: key, text: trimmed))
        appendLog("[Notification] Reply sent.")
    }

    /// The text field of a notification in the Notification Center. For a text message, `key` is "sms:"
    /// and the phone number; the reply is then an SMS of its own.
    func replyFromNotificationCenter(key: String, text: String) {
        guard connectionState.isConnected else {
            // The text field is gone already: give the text back instead of losing it silently.
            notificationBridge.postReplyNotSent(text, reason: L("Phone not connected"))
            appendLog("[Notification] Reply not sent: phone not connected.")
            return
        }
        if key.hasPrefix("sms:") {
            sendSms(to: String(key.dropFirst(4)), body: text)
        } else {
            replyToNotification(key: key, text: text)
        }
    }

    /// The notification was read or dismissed on the phone in the meantime, or its app no longer takes a reply.
    func receiveFailedReply(_ msg: WireMessage) {
        notificationBridge.postReplyNotSent(msg.text ?? "", reason: L("This notification can no longer be answered"))
        appendLog("[Notification] Reply not sent: the notification can no longer be answered on the phone.")
    }

    func dismissNotification(key: String) {
        removeNotification(key: key)
        bluetooth.send(.notificationDismiss(key: key))
    }

    // MARK: From the phone

    func receiveNotification(_ msg: WireMessage) {
        guard let key = msg.key else { return }
        let packageName = msg.packageName ?? ""
        let appName = msg.appName ?? (packageName.isEmpty ? L("App") : packageName)
        rememberApp(packageName: packageName, appName: appName)

        let item = NotificationItem(
            key: key,
            packageName: packageName,
            appName: appName,
            title: msg.title ?? "",
            text: msg.text ?? "",
            subText: msg.subText ?? "",
            timestamp: msg.timestamp ?? Date().millisecondsSince1970,
            canReply: msg.canReply ?? false,
            iconData: icon(from: msg, packageName: packageName),
            actions: msg.actions ?? []
        )
        let earlier = notifications.first { $0.key == key }
        notifications.removeAll { $0.key == key } // an update replaces the earlier notification
        notifications.insert(item, at: 0)
        if notifications.count > 100, let oldest = notifications.last { removeNotification(key: oldest.key) }

        // Apps like to send the same notification again. By then the user may have copied something else, which
        // the code must not replace.
        if item.title != earlier?.title || item.text != earlier?.text {
            inspectForOtp(text: "\(item.title) \(item.text)", source: item.appName)
        }
        if !dndEnabled && !blockedPackages.contains(packageName) {
            notificationBridge.post(item, quietly: earlier != nil && msg.alertOnce == true)
        }
        // A one-time code can be in the title. As in `inspectForOtp`, it stays out of the log.
        let hasCode = OtpExtractor.extract(from: "\(item.title) \(item.text)") != nil
        appendLog("[Notification] \(item.appName)" + (hasCode ? "" : ": \(item.title)"))
    }

    /// The per-app filter offers every app that has sent a notification.
    private func rememberApp(packageName: String, appName: String) {
        let app = KnownAppEntry(packageName: packageName, appName: appName)
        guard !packageName.isEmpty, !knownApps.contains(app) else { return }
        knownApps.removeAll { $0.packageName == packageName } // under an older name
        knownApps.append(app)
        knownApps.sort { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    /// Only the first notification of an app carries its icon; later ones reuse the cached one.
    private func icon(from msg: WireMessage, packageName: String) -> Data? {
        let received = msg.iconBase64.flatMap { Data(base64Encoded: $0) }
        guard !packageName.isEmpty else { return received }
        if let received = received { appIconCache[packageName] = received }
        return appIconCache[packageName]
    }

    func receiveNotificationRemoval(_ msg: WireMessage) {
        guard let key = msg.key else { return }
        removeNotification(key: key)
    }

    /// Comes at the start of a session: what was read or dismissed on the phone in the meantime goes here too.
    func receiveActiveNotifications(_ msg: WireMessage) {
        guard let keys = msg.keys.map(Set.init) else { return }
        for item in notifications where !keys.contains(item.key) {
            removeNotification(key: item.key)
        }
        // After a restart of this app, the earlier ones are only in the Notification Center.
        notificationBridge.removeNotifications(except: keys)
    }

    private func removeNotification(key: String) {
        notifications.removeAll { $0.key == key }
        replyDrafts[key] = nil // the app may use the key again, for a notification that this text does not belong to
        notificationBridge.remove(key: key)
    }

    // MARK: One-time codes

    /// Puts the last captured code on the clipboard.
    func copyLastOtp() {
        guard let otp = lastOtp else { return }
        putOnClipboard([otp.code as NSString])
        appendLog("[OTP] Verification code copied to the clipboard.")
    }

    /// Called for every notification and text message; does nothing unless a new code is found.
    func inspectForOtp(text: String, source: String) {
        guard let code = OtpExtractor.extract(from: text) else { return }
        // A code by SMS comes twice: as the message, and in the notification of the phone's messages app.
        if let last = lastOtp, last.code == code, Date().timeIntervalSince(last.detectedAt) < 60 { return }
        let detected = DetectedOtp(code: code, source: source, detectedAt: Date())
        lastOtp = detected
        if autoCopyOtp { putOnClipboard([code as NSString]) }
        if !dndEnabled {
            notificationBridge.postOtpDetected(code: code, source: source, autoCopied: autoCopyOtp)
        }
        // The code itself stays out of the log, which is made to be copied into a bug report.
        appendLog("[OTP] Verification code captured (\(source))\(autoCopyOtp ? " [copied to clipboard]" : "")")
        onMenuBarNeedsUpdate?()
    }
}
