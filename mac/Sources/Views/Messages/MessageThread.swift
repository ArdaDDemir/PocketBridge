import AppKit
import SwiftUI

/// One conversation: who it is with, and below that all messages with a separator between days.
struct MessageThread: View {
    @ObservedObject var state: AppState
    let conversation: SmsConversation

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            messageList
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ContactAvatar(name: conversation.displayName, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(conversation.displayName).font(.headline)
                Text(conversation.address).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if conversation.address.isPhoneNumber {
                Button {
                    state.sendCallAction("dial", number: conversation.address)
                } label: {
                    Image(systemName: "phone")
                }
                .named(L("Dial on Phone"))
                .disabled(!state.connectionState.isConnected)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// Opens at the newest message, and scrolls to it again when another one arrives.
    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(conversation.messages.enumerated()), id: \.element.id) { index, message in
                        if isFirstOfDay(at: index) {
                            DaySeparator(date: message.date)
                        }
                        MessageBubble(message: message)
                            .id(message.id)
                    }
                }
                .padding(14)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: conversation.messages.count) { _, _ in
                if let newestId = conversation.messages.last?.id {
                    proxy.scrollTo(newestId, anchor: .bottom)
                }
            }
        }
    }

    private func isFirstOfDay(at index: Int) -> Bool {
        guard index > 0 else { return true }
        return !Calendar.current.isDate(conversation.messages[index].date,
                                        inSameDayAs: conversation.messages[index - 1].date)
    }
}

/// One message with its picture and time: gray on the left when it came in, green on the right when it
/// went out.
private struct MessageBubble: View {
    let message: SmsItem

    var body: some View {
        HStack {
            if !message.incoming { Spacer(minLength: 70) }
            VStack(alignment: message.incoming ? .leading : .trailing, spacing: 2) {
                if let imageData = message.imageData, let image = NSImage(data: imageData) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 190, maxHeight: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Text(message.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.incoming ? Color.secondary.opacity(0.18) : Color.green)
                    .foregroundColor(message.incoming ? .primary : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(message.date, style: .time)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                if let caption = message.statusCaption {
                    // The network's verdict on a message that was sent from the Mac.
                    Text(caption)
                        .font(.caption2)
                        .foregroundColor(message.status == "failed" ? Color.red : Color.secondary)
                }
            }
            if message.incoming { Spacer(minLength: 70) }
        }
    }
}
