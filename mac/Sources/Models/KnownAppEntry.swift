import Foundation

/// An app of the phone in the notification filter: it has sent a notification, or it is blocked.
struct KnownAppEntry: Identifiable, Equatable {
    let packageName: String
    let appName: String
    var id: String { packageName }
}
