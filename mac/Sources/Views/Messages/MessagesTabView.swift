import SwiftUI

/// The Messages tab: the conversations on the left; on the right the selected one, or a new message.
struct MessagesTabView: View {
    @ObservedObject var state: AppState
    @State private var selectedConversationId: SmsConversation.ID?
    @State private var isComposingNew = false
    /// What was typed into the field "To", or the number of the contact that was picked.
    @State private var newRecipient = ""
    @State private var lastPickedContact: ContactItem?
    /// The newest conversation is selected by itself as soon as there is one. When the user clears the
    /// selection later, it is not forced on them again.
    @State private var didAutoSelect = false

    private var selectedConversation: SmsConversation? {
        guard let id = selectedConversationId else { return nil }
        return state.conversations.first { $0.id == id }
    }

    /// The recipient of the new message, as long as the number was not changed by hand afterwards.
    private var pickedContact: ContactItem? {
        lastPickedContact?.number == newRecipient ? lastPickedContact : nil
    }

    var body: some View {
        HStack(spacing: 0) {
            listColumn
                .frame(width: 255)

            Divider()

            detailColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Left column

    private var listColumn: some View {
        VStack(spacing: 0) {
            listHeader
            if state.smsPermissionMissing && !state.conversations.isEmpty {
                Text(permissionHint) // the messages from before are still there, but no new ones come
                    .font(.caption)
                    .foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .bottom], 10)
            }
            Divider()
            conversationList
        }
    }

    private var listHeader: some View {
        HStack {
            Text("Messages")
                .font(.headline)
            Spacer()
            Button {
                isComposingNew = true
                selectedConversationId = nil
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .named(L("New SMS"))
            Button {
                state.requestSmsRefresh()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
            .disabled(!state.connectionState.isConnected)
            .named(L("Refresh SMS list from phone"))
        }
        .padding(10)
    }

    private var conversationList: some View {
        List(state.conversations, selection: $selectedConversationId) { conversation in
            ConversationRow(conversation: conversation)
        }
        .onAppear(perform: autoSelectNewest)
        .onChange(of: state.conversations.count) { _, _ in autoSelectNewest() }
        .onChange(of: selectedConversationId) { _, newId in
            if newId != nil {
                isComposingNew = false
            }
        }
    }

    private func autoSelectNewest() {
        guard !didAutoSelect, !isComposingNew, let newest = state.conversations.first else { return }
        selectedConversationId = newest.id
        didAutoSelect = true
    }

    // MARK: Right column

    private var detailColumn: some View {
        VStack(spacing: 0) {
            if isComposingNew {
                recipientPicker
            } else if let conversation = selectedConversation {
                MessageThread(state: state, conversation: conversation)
                    .id(conversation.id) // a list of its own for each, which opens at its newest message
            } else {
                emptyState
            }

            if isComposingNew || selectedConversation?.address.isPhoneNumber == true {
                Divider()
                composer
            } else if selectedConversation != nil {
                Text("This sender cannot be answered.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(10)
            }
        }
    }

    /// Takes the place of the conversation while a new message is being written.
    @ViewBuilder
    private var recipientPicker: some View {
        HStack {
            Text("To:")
                .foregroundColor(.secondary)
            TextField("Type a name or number…", text: $newRecipient)
                .textFieldStyle(.roundedBorder)
        }
        .padding(10)
        Divider()
        VStack(alignment: .leading, spacing: 6) {
            if !state.contacts.isEmpty {
                Text("Contacts")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
            }
            ContactPickerList(contacts: state.searchContacts(newRecipient)) { contact in
                newRecipient = contact.number
                lastPickedContact = contact
            }
        }
        .padding(.horizontal, 10)
        Spacer()
        if let contact = pickedContact {
            Text(L("Selected: %@ (%@)", contact.name, contact.number))
                .font(.caption)
                .foregroundColor(.accentColor)
        }
        Spacer()
    }

    @ViewBuilder
    private var emptyState: some View {
        if !state.connectionState.isConnected {
            placeholder("antenna.radiowaves.left.and.right", L("Phone not connected"),
                        L("Once connected, your messages appear here, end-to-end encrypted."))
        } else if !state.conversations.isEmpty {
            placeholder("bubble.left.and.bubble.right", L("Choose a conversation"),
                        L("Choose a conversation on the left or start a new text message."))
        } else if state.smsPermissionMissing {
            placeholder("lock.fill", L("SMS permission required"), permissionHint)
        } else {
            placeholder("bubble.left.and.bubble.right", L("No messages"),
                        L("No messages found on the phone. Use the button at the top left to write a new one."))
        }
    }

    private func placeholder(_ icon: String, _ title: String, _ detail: String) -> some View {
        EmptyStateView(icon: icon, title: title, detail: detail, maxTextWidth: 300)
    }

    private var permissionHint: String {
        L("On the phone, open PocketBridge → Permissions → App permissions and allow SMS.")
    }

    // MARK: Writing

    /// Text field and send button.
    private var composer: some View {
        HStack(spacing: 8) {
            TextField(isComposingNew ? L("Text Message") : L("Your message…"), text: draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit { sendDraft() }
            Button {
                sendDraft()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .foregroundColor(canSend ? .green : .secondary)
            .disabled(!canSend)
            .named(L("Send"))
        }
        .padding(10)
    }

    /// The unsent text of the selected conversation, or of the new message.
    private var draft: Binding<String> {
        let key = isComposingNew ? "" : selectedConversationId ?? ""
        return Binding(get: { state.smsDrafts[key] ?? "" }, set: { state.smsDrafts[key] = $0 })
    }

    /// Where the message goes; nil while a new one has no valid recipient, for example half a name.
    private var recipientAddress: String? {
        guard isComposingNew else { return selectedConversation?.address }
        let typed = newRecipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return pickedContact != nil || typed.isPhoneNumber ? typed : nil
    }

    private var canSend: Bool {
        state.connectionState.isConnected
            && !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && recipientAddress != nil
    }

    private func sendDraft() {
        guard canSend, let address = recipientAddress else { return }
        state.sendSms(to: address, body: draft.wrappedValue)
        draft.wrappedValue = ""
        if isComposingNew {
            isComposingNew = false
            newRecipient = ""
            selectedConversationId = address.normalizedAddress
        }
    }
}
