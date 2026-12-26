import SwiftUI

/// The Notifications tab: everything the phone forwarded, each with its own buttons and a reply field.
struct NotificationsTabView: View {
    @ObservedObject var state: AppState
    @State private var isFilterSheetShown = false
    /// Notifications whose reply field is open; the others only show the Reply button. The text itself is in
    /// `AppState.replyDrafts`, where it stays while the user looks at another tab.
    @State private var replyingKeys: Set<String> = []
    @FocusState private var focusedReplyKey: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if state.dndEnabled {
                doNotDisturbStrip
            }
            if state.notifications.isEmpty {
                emptyState
            } else {
                notificationList
            }
        }
        .onAppear { replyingKeys = Set(state.replyDrafts.keys) } // the user is back from another tab
        .onChange(of: state.notifications.map(\.key)) { _, keys in replyingKeys.formIntersection(keys) }
    }

    private var header: some View {
        HStack {
            Text("Notifications from Phone")
                .font(.title2.weight(.bold))
            Spacer()
            Button {
                isFilterSheetShown = true
            } label: {
                Label("Filter", systemImage: state.blockedPackages.isEmpty
                      ? "line.3.horizontal.decrease.circle"
                      : "line.3.horizontal.decrease.circle.fill")
            }
            .help("Per-app notification filter and Do Not Disturb")
            Text(state.notificationsAllowed ? L("Notification Center: On") : L("Notification permission off"))
                .font(.caption)
                .foregroundColor(state.notificationsAllowed ? .green : .orange)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .sheet(isPresented: $isFilterSheetShown) {
            NotificationFilterSheet(state: state)
        }
    }

    private var doNotDisturbStrip: some View {
        Text("Do Not Disturb is on — notifications are muted but still appear in the list")
            .font(.caption)
            .foregroundColor(.purple)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(6)
            .background(Color.purple.opacity(0.1))
    }

    private var emptyState: some View {
        EmptyStateView(
            icon: "bell.slash",
            title: L("No notifications yet"),
            detail: state.connectionState.isConnected
                ? L("Incoming notifications appear here and in Notification Center with their real app icons.")
                : L("Once connected, notifications appear here and in Notification Center."),
            maxTextWidth: 380
        )
    }

    // MARK: List

    private var notificationList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(state.notifications) { item in
                    card(for: item)
                }
            }
            .padding(14)
        }
    }

    private func card(for item: NotificationItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content(of: item)
            if !item.actions.isEmpty || item.canReply {
                actionButtons(for: item)
            }
            if item.canReply, replyingKeys.contains(item.key) {
                replyField(for: item)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func content(of item: NotificationItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AppIconBadge(data: item.iconData, fallbackName: item.appName, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(item.appName).font(.caption.bold()).foregroundColor(.accentColor)
                    Spacer()
                    Text(item.date.listLabel).font(.caption2).foregroundColor(.secondary)
                    Button {
                        state.dismissNotification(key: item.key)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .named(L("Dismiss notification"))
                }
                if item.hasOwnTitle {
                    Text(item.title).font(.subheadline.bold())
                }
                if !item.text.isEmpty {
                    Text(item.text).font(.body)
                }
            }
        }
    }

    /// The buttons the notification has on the phone, and Reply when it accepts an answer.
    private func actionButtons(for item: NotificationItem) -> some View {
        HStack(spacing: 6) {
            ForEach(item.actions, id: \.self) { action in
                Button(action.title) {
                    state.performNotificationAction(key: item.key, index: action.index)
                }
                .controlSize(.small)
                .disabled(!state.connectionState.isConnected)
                .help(L("On phone: %@", action.title))
            }
            if item.canReply {
                Button {
                    replyingKeys.insert(item.key)
                    focusedReplyKey = item.key
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                .controlSize(.small)
                .disabled(!state.connectionState.isConnected)
            }
        }
        .padding(.leading, 44)
    }

    // MARK: Replying

    private func replyField(for item: NotificationItem) -> some View {
        HStack(spacing: 6) {
            TextField("Your reply…", text: Binding(
                get: { state.replyDrafts[item.key] ?? "" },
                set: { state.replyDrafts[item.key] = $0.isEmpty ? nil : $0 }
            ))
            .textFieldStyle(.roundedBorder)
            .focused($focusedReplyKey, equals: item.key)
            .onSubmit { sendReply(to: item) }
            Button("Send") {
                sendReply(to: item)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!canSendReply(to: item))
            Button {
                closeReply(to: item)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .named(L("Cancel"))
        }
        .padding(.leading, 44)
    }

    private func canSendReply(to item: NotificationItem) -> Bool {
        let text = (state.replyDrafts[item.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return state.connectionState.isConnected && !text.isEmpty
    }

    /// Return in the text field ends up here as well, even while the button is disabled.
    private func sendReply(to item: NotificationItem) {
        guard canSendReply(to: item) else { return }
        state.replyToNotification(key: item.key, text: state.replyDrafts[item.key] ?? "")
        closeReply(to: item)
    }

    /// Also forgets the text. Otherwise the field would be open again after a look at another tab.
    private func closeReply(to item: NotificationItem) {
        state.replyDrafts[item.key] = nil
        replyingKeys.remove(item.key)
    }
}
