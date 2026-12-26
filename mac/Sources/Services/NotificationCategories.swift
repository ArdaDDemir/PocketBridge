import Foundation
import UserNotifications

/// The sets of buttons that can appear under a notification. macOS calls such a set a category: it must
/// be registered before a notification refers to it by its identifier.
final class NotificationCategories {
    private static let replyable = "POCKETBRIDGE_REPLYABLE"
    private static let basic = "POCKETBRIDGE_BASIC"
    static let message = "POCKETBRIDGE_MESSAGE"
    static let call = "POCKETBRIDGE_CALL"
    static let file = "POCKETBRIDGE_FILE"
    static let otp = "POCKETBRIDGE_OTP"

    /// The identifiers of the buttons, as they come back when the user clicks one.
    enum Action {
        static let reply = "ACTION_REPLY"
        static let dismiss = "ACTION_DISMISS"
        static let answerCall = "ACTION_CALL_ANSWER"
        static let rejectCall = "ACTION_CALL_REJECT"
        static let revealFile = "ACTION_REVEAL_FILE"
        static let copyCode = "ACTION_COPY_OTP"
        /// A button that comes from the phone; its index in the Android notification follows.
        static let phoneButtonPrefix = "PHONE_BUTTON_"
    }

    private var fixedCategories: [UNNotificationCategory] = []
    /// Categories with buttons from the phone, by identifier.
    private var phoneButtonCategories: [String: UNNotificationCategory] = [:]

    func registerFixedCategories() {
        fixedCategories = Self.makeFixedCategories()
        register()
    }

    /// The category for a notification from the phone. Every distinct set of buttons, such as "Mark as
    /// read" and "Mute", gets a category, which is used again for later notifications with the same set.
    func identifier(for item: NotificationItem) -> String {
        guard !item.actions.isEmpty else { return item.canReply ? Self.replyable : Self.basic }

        let buttons = item.actions.map { "\($0.index):\($0.title)" }.joined(separator: "|")
        let signature = (item.canReply ? "R|" : "") + buttons
        let identifier = "PHONE_BUTTONS_\(E2EESession.sha256Hex(Data(signature.utf8)).prefix(16))"
        guard phoneButtonCategories[identifier] == nil else { return identifier }

        var actions: [UNNotificationAction] = item.canReply ? [Self.makeReplyAction()] : []
        for button in item.actions {
            actions.append(UNNotificationAction(identifier: "\(Action.phoneButtonPrefix)\(button.index)",
                                                title: button.title, options: []))
        }
        actions.append(Self.makeDismissAction())
        if phoneButtonCategories.count >= 40 { phoneButtonCategories.removeAll() } // keep the registry small
        phoneButtonCategories[identifier] = Self.makeCategory(identifier, actions, reportsDismissal: true)
        register()
        return identifier
    }

    /// macOS always replaces the complete set.
    private func register() {
        let categories = fixedCategories + Array(phoneButtonCategories.values)
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
    }

    private static func makeFixedCategories() -> [UNNotificationCategory] {
        let answer = UNNotificationAction(identifier: Action.answerCall, title: L("Answer"), options: [.foreground])
        let reject = UNNotificationAction(identifier: Action.rejectCall, title: L("Reject"), options: [.destructive])
        let reveal = UNNotificationAction(identifier: Action.revealFile, title: L("Show in Finder"),
                                          options: [.foreground])
        let copyCode = UNNotificationAction(identifier: Action.copyCode, title: L("Copy Code"), options: [])
        return [
            makeCategory(replyable, [makeReplyAction(), makeDismissAction()], reportsDismissal: true),
            makeCategory(basic, [makeDismissAction()], reportsDismissal: true),
            makeCategory(message, [makeReplyAction()]),
            makeCategory(call, [answer, reject]),
            makeCategory(file, [reveal]),
            makeCategory(otp, [copyCode])
        ]
    }

    /// - Parameter reportsDismissal: true = the app is told when the user closes the notification, so
    ///   that it can also disappear on the phone.
    private static func makeCategory(_ identifier: String, _ actions: [UNNotificationAction],
                                     reportsDismissal: Bool = false) -> UNNotificationCategory {
        UNNotificationCategory(identifier: identifier, actions: actions, intentIdentifiers: [],
                               options: reportsDismissal ? [.customDismissAction] : [])
    }

    private static func makeReplyAction() -> UNNotificationAction {
        UNTextInputNotificationAction(identifier: Action.reply, title: L("Reply"), options: [],
                                      textInputButtonTitle: L("Send"), textInputPlaceholder: L("Write a reply…"))
    }

    private static func makeDismissAction() -> UNNotificationAction {
        UNNotificationAction(identifier: Action.dismiss, title: L("Dismiss on Phone"), options: [.destructive])
    }
}
