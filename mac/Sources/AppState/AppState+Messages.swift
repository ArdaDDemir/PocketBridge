import Foundation

// SMS and MMS: sending from the Mac, delivery confirmations, and syncing and caching the phone's
// message list.

extension AppState {

    /// Messages grouped by contact, newest conversation first.
    var conversations: [SmsConversation] {
        let grouped = Dictionary(grouping: smsMessages) { $0.address.normalizedAddress }
        return grouped.map { id, messages in
            let sorted = messages.sorted { $0.timestamp < $1.timestamp }
            let canonicalAddress = sorted.last?.address ?? ""
            let name = sorted.reversed().first(where: { ($0.contactName ?? "").isEmpty == false })?.contactName
                ?? contactName(for: canonicalAddress)
                ?? canonicalAddress
            return SmsConversation(id: id, address: canonicalAddress, displayName: name, messages: sorted)
        }.sorted { lhs, rhs in
            (lhs.lastMessage?.timestamp ?? 0) > (rhs.lastMessage?.timestamp ?? 0)
        }
    }

    // MARK: Sending

    /// Sends a text from the Mac and shows it at once. The network's verdict arrives later and is shown in
    /// the bubble by `receiveSmsSendResult`. Android then stores the message with the others of the phone, so
    /// it comes back with one of the next lists; see `merge`.
    func sendSms(to address: String, body: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !trimmed.isEmpty else { return }
        guard isPhoneReachable(for: "SMS") else { return }
        let requestId = UUID().uuidString
        bluetooth.send(.smsSend(requestId: requestId, address: address, body: trimmed))
        let messageId = SmsItem.sentFromMacId(requestId: requestId)
        let optimistic = SmsItem(
            id: messageId,
            address: address,
            contactName: contactName(for: address),
            body: trimmed,
            timestamp: Date().millisecondsSince1970,
            incoming: false,
            status: "sending"
        )
        smsMessages.append(optimistic)
        appendLog("[SMS] Sending → \(address)")

        // If the connection drops the result may never arrive; do not stay stuck on "sending".
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.smsResultTimeout) { [weak self] in
            guard let self = self else { return }
            guard let index = self.smsMessages.firstIndex(where: { $0.id == messageId }),
                  self.smsMessages[index].status == "sending" else { return }
            self.smsMessages[index].status = "unknown"
            self.smsMessages[index].statusDetail = L("No confirmation from the phone")
            self.appendLog("[SMS] No delivery confirmation → \(address)")
        }
    }

    /// How long to wait for the phone before a message is shown as unconfirmed. The phone allows
    /// two minutes for the network; if the link dropped in between, the Mac keeps its own copy.
    private static let smsResultTimeout: TimeInterval = 150

    /// The phone reports in two steps: "queued" (handed to the network), then the network's verdict
    /// for all parts: "sent" / "failed" / "unknown". Older phone apps only send `ok`.
    func receiveSmsSendResult(_ msg: WireMessage) {
        let state = msg.state ?? (msg.ok == true ? "sent" : "failed")
        let error = msg.error
        var address = ""
        if let messageId = msg.requestId.map(SmsItem.sentFromMacId),
           let index = smsMessages.firstIndex(where: { $0.id == messageId }) {
            address = smsMessages[index].address
            switch state {
            case "queued":
                appendLog("[SMS] Handed to the network; waiting for delivery confirmation → \(address)")
                return
            case "sent":
                smsMessages[index].status = "sent"
                smsMessages[index].statusDetail = nil
            case "failed":
                smsMessages[index].status = "failed"
                smsMessages[index].statusDetail = error
            default:
                smsMessages[index].status = "unknown"
                smsMessages[index].statusDetail = error
            }
        }
        let suffix = address.isEmpty ? "" : " → \(address)"
        switch state {
        case "sent": appendLog("[SMS] Sent (network confirmed)\(suffix).")
        case "failed": appendLog("[SMS] Not sent\(suffix): \(error ?? "unknown error")")
        default: appendLog("[SMS] No delivery confirmation\(suffix). \(error ?? "")")
        }
    }

    // MARK: Receiving and syncing

    /// The refresh button of the Messages tab: asks the phone for its newest messages.
    func requestSmsRefresh() {
        bluetooth.send(.smsListRequest(limit: 80))
    }

    /// A message that just arrived on the phone.
    func receiveSms(_ msg: WireMessage) {
        let timestamp = msg.timestamp ?? Date().millisecondsSince1970
        let sms = SmsItem(
            id: SmsItem.newPushedId(),
            address: msg.address ?? L("Unknown"),
            contactName: msg.contactName ?? contactName(for: msg.address ?? ""),
            body: msg.body ?? "",
            timestamp: timestamp,
            incoming: true
        )
        smsMessages.append(sms)
        inspectForOtp(text: sms.body, source: L("SMS — %@", sms.displayName))
        // The notification of the phone's messages app is better than one of our own: it can be dismissed there,
        // it goes away when the message is read, and the user can mute it.
        if !dndEnabled && msg.announced != true {
            notificationBridge.postIncomingSms(sms)
        }
        appendLog("[SMS] New message: \(sms.displayName)")
    }

    /// The answer to a list request: `permission` when the phone app may not read messages, otherwise the
    /// newest messages of the phone, or (when the request carried a timestamp) only what is newer than that.
    func receiveSmsList(_ msg: WireMessage) {
        smsPermissionMissing = msg.error == "permission"
        guard !smsPermissionMissing, let list = msg.messages else { return }
        if let since = msg.ts, since > 0 {
            guard !list.isEmpty else { return }
            smsMessages = Self.merge(list, into: smsMessages)
            appendLog("[SMS] \(list.count) new SMS/MMS received.")
        } else {
            smsMessages = Self.merge(list, into: Self.withoutDeleted(smsMessages, accordingTo: list))
            appendLog("[SMS] \(list.count) SMS/MMS synced.")
        }
        if let omitted = msg.omittedPreviews, omitted > 0 {
            appendLog("[SMS] \(omitted) MMS previews skipped because they did not fit in one encrypted frame.")
        }
    }

    // MARK: Merging

    /// Puts messages of the phone into the list of the Mac, newest first.
    ///
    /// Of some messages the Mac has a copy of its own: of those it sent, and of those the phone pushed the
    /// moment they arrived. The record of the phone takes the place of such a copy.
    private static func merge(_ list: [SmsItem], into messages: [SmsItem]) -> [SmsItem] {
        var records = Dictionary(messages.filter(\.isPhoneRecord).map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        var copies = messages.filter { !$0.isPhoneRecord }
        for var record in list {
            let known = records[record.id]
            // The phone leaves out pictures when the list gets too long for one frame. The Mac may have them already.
            record.imageBase64 = record.imageBase64 ?? known?.imageBase64
            records[record.id] = record
            // A record that the Mac knew before cannot be a text sent from the Mac since. But the push of an incoming
            // message can come after its record.
            let candidates = known == nil ? copies : copies.filter(\.incoming)
            // The same words can be sent several times, so each record stands for only one copy.
            if let copy = bestMatch(for: record, among: candidates) {
                copies.removeAll { $0.id == copy.id }
            }
        }
        return (Array(records.values) + copies).sorted { ($0.timestamp, $0.id) > ($1.timestamp, $1.id) }
    }

    private static func bestMatch(for record: SmsItem, among copies: [SmsItem]) -> SmsItem? {
        let candidates = copies.filter { $0.isCopy(of: record) }
        // A text without a confirmation may never have left the phone, so the others come first.
        let confirmed = candidates.filter { !$0.isUnconfirmed }
        return (confirmed.isEmpty ? candidates : confirmed)
            .min { abs($0.timestamp - record.timestamp) < abs($1.timestamp - record.timestamp) }
    }

    /// Leaves out what was deleted on the phone: messages that are missing in a complete list although it goes
    /// back further. About messages older than the list, nothing is known, so they stay.
    private static func withoutDeleted(_ messages: [SmsItem], accordingTo list: [SmsItem]) -> [SmsItem] {
        let listedIds = Set(list.map(\.id))
        // The phone reads text and picture messages from two tables, each with a limit of its own.
        let oldestText = list.filter { !$0.isPictureMessage }.map(\.timestamp).min() ?? 0
        let oldestPicture = list.filter(\.isPictureMessage).map(\.timestamp).min() ?? 0
        return messages.filter { message in
            !message.isPhoneRecord || listedIds.contains(message.id)
                || message.timestamp < (message.isPictureMessage ? oldestPicture : oldestText)
        }
    }

    // MARK: Encrypted cache

    private static let smsCacheLimit = 500

    func loadSmsCache() {
        guard var list = EncryptedCache.load([SmsItem].self, from: "sms") else { return }
        var changed = false
        for index in list.indices where list[index].status == "sending" {
            // The app quit before the network answered.
            list[index].status = "unknown"
            list[index].statusDetail = L("No confirmation before the app quit")
            changed = true
        }
        smsMessages = list
        if changed { scheduleSmsCacheSave() }
    }

    /// Debounced: bursts of incoming messages are written once.
    func scheduleSmsCacheSave() {
        smsCacheSaveWorkItem?.cancel()
        let snapshot = smsMessages
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(Self.smsCacheLimit)
        let item = DispatchWorkItem { [weak self] in
            self?.saveCache(Array(snapshot), as: "sms")
        }
        smsCacheSaveWorkItem = item
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5, execute: item)
    }
}
