import SwiftUI

/// One row of the conversation list: avatar, name, and the time and beginning of the last message.
struct ConversationRow: View {
    let conversation: SmsConversation

    var body: some View {
        HStack(spacing: 10) {
            ContactAvatar(name: conversation.displayName, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(conversation.displayName)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Spacer()
                    if let last = conversation.lastMessage {
                        LastMessageDate(date: last.date)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Text(conversation.lastMessage?.body ?? "")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }
}

/// When the last message was sent: `Date.listLabel`, but with the weekday for days within the last week.
private struct LastMessageDate: View {
    let date: Date

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter
    }()

    private var text: String {
        if date.relativeDayName == nil,
           let weekAgo = Calendar.current.date(byAdding: .day, value: -6, to: Date()), date > weekAgo {
            return Self.weekdayFormatter.string(from: date)
        }
        return date.listLabel
    }

    var body: some View {
        Text(text)
    }
}
