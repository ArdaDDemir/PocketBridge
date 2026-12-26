import AppKit
import Foundation
import UserNotifications

/// Shows what happens on the phone in the Mac's Notification Center, and reports what the user does
/// there: replies, clicked buttons, dismissed notifications.
final class NotificationBridge: NSObject {
    /// The key identifies the phone's notification; for a text message it is "sms:" and the phone number.
    var onReply: ((_ key: String, _ text: String) -> Void)?
    var onDismiss: ((_ key: String) -> Void)?
    var onCopyCode: ((_ code: String) -> Void)?
    /// A button that comes from the phone, by its index in the Android notification.
    var onButton: ((_ key: String, _ index: Int) -> Void)?
    /// `answer` or `reject`.
    var onCallAction: ((_ action: String) -> Void)?
    var onPermissionChanged: ((_ granted: Bool) -> Void)?

    private static let incomingCallIdentifier = "pocketbridge:incoming-call"

    private let categories = NotificationCategories()
    /// nil until the user has answered the question of macOS.
    private var isAllowed: Bool? {
        didSet {
            if let isAllowed = isAllowed, isAllowed != oldValue { onPermissionChanged?(isAllowed) }
        }
    }

    /// Registers the buttons and asks the user for permission to show notifications.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        categories.registerFixedCategories()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            DispatchQueue.main.async { self?.isAllowed = granted }
        }
    }

    /// Looks the permission up again: the user can change it in System Settings at any time, and macOS does not
    /// tell the app.
    func refreshPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            guard settings.authorizationStatus != .notDetermined else { return }
            DispatchQueue.main.async { self?.isAllowed = settings.authorizationStatus == .authorized }
        }
    }

    // MARK: Showing

    /// Shows a notification from the phone; one with the same key is replaced.
    /// - Parameter quietly: true = only change it in the Notification Center, without a banner and a sound.
    func post(_ item: NotificationItem, quietly: Bool = false) {
        let content = UNMutableNotificationContent()
        content.title = item.title.isEmpty ? item.appName : "\(item.appName) — \(item.title)"
        if !item.subText.isEmpty {
            content.subtitle = item.subText
        }
        content.body = item.text.isEmpty ? L("(no content)") : item.text
        content.sound = quietly ? nil : .default
        content.interruptionLevel = quietly ? .passive : .active
        content.threadIdentifier = item.packageName
        content.categoryIdentifier = categories.identifier(for: item)
        content.userInfo = ["key": item.key, "packageName": item.packageName]

        // The icon of the notification itself is always PocketBridge's; the icon of the phone's app goes
        // in as a picture.
        var iconFile: URL?
        if let png = item.iconData, let icon = makeIconAttachment(png: png, packageName: item.packageName) {
            content.attachments = [icon]
            iconFile = icon.url
        }

        let request = UNNotificationRequest(identifier: Self.requestIdentifier(for: item.key), content: content,
                                            trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in
            // macOS has the icon in its own store by now; the temporary files must not pile up.
            if let file = iconFile { try? FileManager.default.removeItem(at: file) }
        }
    }

    func postIncomingSms(_ sms: SmsItem) {
        let content = UNMutableNotificationContent()
        content.title = L("SMS — %@", sms.displayName)
        content.body = sms.body
        content.sound = .default
        content.threadIdentifier = "sms:\(sms.address)"
        if sms.address.isPhoneNumber { content.categoryIdentifier = NotificationCategories.message }
        content.userInfo = ["smsAddress": sms.address]
        show(content, as: "sms:\(sms.id)")
    }

    func postIncomingCall(_ call: CallInfo) {
        let content = UNMutableNotificationContent()
        content.title = L("Incoming Call")
        content.subtitle = call.displayName
        content.body = call.number.isEmpty ? L("Your phone is ringing") : call.number
        content.sound = .default
        content.categoryIdentifier = NotificationCategories.call
        content.userInfo = ["callNumber": call.number]
        show(content, as: Self.incomingCallIdentifier)
    }

    func postOtpDetected(code: String, source: String, autoCopied: Bool) {
        let content = UNMutableNotificationContent()
        content.title = L("Verification code: %@", code)
        content.subtitle = source
        content.body = autoCopied
            ? L("Copied to the Mac clipboard automatically (paste with Cmd+V).")
            : L("Click to copy.")
        content.sound = .default
        content.categoryIdentifier = NotificationCategories.otp
        content.userInfo = ["otpCode": code]
        show(content, as: "otp:\(code)")
    }

    func postFileReceived(fileName: String, url: URL) {
        let content = UNMutableNotificationContent()
        content.title = L("File Received from Phone")
        content.body = fileName
        content.sound = .default
        content.categoryIdentifier = NotificationCategories.file
        content.userInfo = ["filePath": url.path]
        show(content, as: "file:\(UUID().uuidString)")
    }

    /// Gives the text back, because the field it was written in is gone.
    func postReplyNotSent(_ text: String, reason: String) {
        let content = UNMutableNotificationContent()
        content.title = L("Reply not sent")
        content.subtitle = reason
        content.body = text
        content.sound = .default
        show(content, as: "reply:\(UUID().uuidString)")
    }

    private func show(_ content: UNNotificationContent, as identifier: String) {
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Attachments must be files, so the icon is written to the temporary folder first.
    private func makeIconAttachment(png: Data, packageName: String) -> UNNotificationAttachment? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketBridgeIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safeName = packageName.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        let file = folder.appendingPathComponent("\(safeName)-\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: file)
            return try UNNotificationAttachment(identifier: "icon", url: file, options: nil)
        } catch {
            return nil
        }
    }

    // MARK: Removing

    func removeCallNotification() {
        removeDelivered(Self.incomingCallIdentifier)
    }

    func remove(key: String) {
        removeDelivered(Self.requestIdentifier(for: key))
    }

    /// Removes the phone's own notifications, except those with these keys. Others stay, like that of a received file.
    func removeNotifications(except keys: Set<String>) {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        center.getDeliveredNotifications { delivered in
            let outdated = delivered.filter { notification in
                guard let key = notification.request.content.userInfo["key"] as? String else { return false }
                return !keys.contains(key) && notification.date < now // a new one can arrive while macOS answers
            }
            center.removeDeliveredNotifications(withIdentifiers: outdated.map(\.request.identifier))
        }
    }

    /// Removes everything that this app has shown.
    func removeAll() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func removeDelivered(_ identifier: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    private static func requestIdentifier(for key: String) -> String {
        "notif:" + key
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension NotificationBridge: UNUserNotificationCenterDelegate {

    /// Without this, macOS shows no banner while PocketBridge is the active app.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let isQuiet = notification.request.content.interruptionLevel == .passive
        completionHandler(isQuiet ? [.list] : [.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        typealias Action = NotificationCategories.Action
        let info = response.notification.request.content.userInfo
        let key = info["key"] as? String

        switch response.actionIdentifier {
        case Action.reply:
            if let reply = response as? UNTextInputNotificationResponse {
                forwardReply(reply.userText, info: info)
            }
        case let button where button.hasPrefix(Action.phoneButtonPrefix):
            if let key = key, let index = Int(button.dropFirst(Action.phoneButtonPrefix.count)) {
                onButton?(key, index)
            }
        case Action.dismiss, UNNotificationDismissActionIdentifier:
            if let key = key { onDismiss?(key) }
        case Action.answerCall:
            onCallAction?("answer")
        case Action.rejectCall:
            onCallAction?("reject")
        case Action.copyCode, Action.revealFile, UNNotificationDefaultActionIdentifier: // the last one: a plain click
            openOrCopy(info)
        default:
            break
        }
        completionHandler()
    }

    private func forwardReply(_ userText: String, info: [AnyHashable: Any]) {
        let text = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let key = info["key"] as? String {
            onReply?(key, text)
        } else if let address = info["smsAddress"] as? String {
            onReply?("sms:\(address)", text)
        }
    }

    /// Copies the code or shows the file in the Finder, whichever the notification is about.
    private func openOrCopy(_ info: [AnyHashable: Any]) {
        if let code = info["otpCode"] as? String {
            onCopyCode?(code)
        } else if let path = info["filePath"] as? String {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }
}
