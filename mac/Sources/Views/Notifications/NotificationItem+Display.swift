import Foundation

// How the lists of the Mac app word a notification.

extension NotificationItem {

    /// False when the title is empty or only repeats the app name; showing both would read
    /// "Instagram: Instagram …".
    var hasOwnTitle: Bool {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.caseInsensitiveCompare(appName) != .orderedSame
    }

    /// The notification in one line: "title: text", or only the text when the title says nothing new.
    var summaryLine: String {
        hasOwnTitle ? "\(title.trimmingCharacters(in: .whitespaces)): \(text)" : text
    }
}
