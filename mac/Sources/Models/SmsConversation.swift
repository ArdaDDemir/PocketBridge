import Foundation

/// One conversation: every message exchanged with one number, oldest first.
struct SmsConversation: Identifiable {
    /// The number in one form (`normalizedAddress`): it stays the same when the next message comes
    /// with another spelling of the number.
    let id: String
    /// The number, or the name of a service, as the newest message has it.
    let address: String
    let displayName: String
    let messages: [SmsItem]

    var lastMessage: SmsItem? { messages.last }
}
