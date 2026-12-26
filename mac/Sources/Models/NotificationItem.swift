import Foundation

/// A notification the phone has forwarded to the Mac.
struct NotificationItem: Identifiable, Equatable {
    /// Android's key of the notification; an update arrives with the same key.
    let key: String
    let packageName: String
    let appName: String
    let title: String
    let text: String
    let subText: String
    let timestamp: Int64
    let canReply: Bool
    let iconData: Data?
    var actions: [NotificationActionItem] = []

    var id: String { key }
    var date: Date { Date(millisecondsSince1970: timestamp) }
}

/// A button of a notification, such as "Mark as read". Reply is not among them: it needs a text field
/// and is announced by `NotificationItem.canReply`.
struct NotificationActionItem: Codable, Equatable, Hashable {
    /// Position among the notification's buttons on the phone; tells the phone which one to press.
    let index: Int
    let title: String
}
