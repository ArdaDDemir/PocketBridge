import Foundation

/// One text or picture message.
///
/// Three kinds live side by side in the message list, told apart by their id: records of the phone's
/// message database, messages the phone pushed the moment they arrived ("rx-…"), and messages sent from
/// this Mac ("local-…"). The last two are copies: the same message is, or soon will be, in the database of
/// the phone.
struct SmsItem: Codable, Identifiable, Equatable {
    let id: String
    let address: String
    let contactName: String?
    let body: String
    let timestamp: Int64
    let incoming: Bool
    var imageBase64: String?
    /// Only for messages sent from the Mac: "sending", "sent", "failed" or "unknown" (the verdict of
    /// the mobile network). nil for everything that comes from the phone.
    var status: String?
    var statusDetail: String?

    init(
        id: String,
        address: String,
        contactName: String?,
        body: String,
        timestamp: Int64,
        incoming: Bool,
        imageBase64: String? = nil,
        status: String? = nil,
        statusDetail: String? = nil
    ) {
        self.id = id
        self.address = address
        self.contactName = contactName
        self.body = body
        self.timestamp = timestamp
        self.incoming = incoming
        self.imageBase64 = imageBase64
        self.status = status
        self.statusDetail = statusDetail
    }

    // MARK: Where the message comes from

    static func sentFromMacId(requestId: String) -> String { "local-\(requestId)" }
    static func newPushedId() -> String { "rx-\(UUID().uuidString)" }

    var isSentFromMac: Bool { id.hasPrefix("local-") }

    /// true for a record of the phone's message database, false for the two kinds of copies.
    var isPhoneRecord: Bool { !isSentFromMac && !id.hasPrefix("rx-") }

    /// true for a record from the phone's table of picture messages (MMS).
    var isPictureMessage: Bool { id.hasPrefix("mms-") }

    /// true for a text from this Mac if nobody has told yet whether the network took it.
    var isUnconfirmed: Bool { status == "sending" || status == "unknown" }

    /// Whether this copy and a record of the phone are the same message.
    func isCopy(of record: SmsItem) -> Bool {
        // The phone only lists what was really sent.
        if status == "failed" { return false }
        // The clocks of the Mac, the phone and the network differ. A message to the phone can also be on its
        // way for days; the copy then has the time it was sent, and the record the time it arrived.
        let delay = record.timestamp - timestamp
        let aMinute: Int64 = 60 * 1000
        let aDay = 24 * 60 * aMinute
        // A text that was perhaps never sent must not vanish behind an earlier one with the same words.
        let earliest = isUnconfirmed ? -5 * aMinute : -aDay
        return incoming == record.incoming && body == record.body
            && delay > earliest && (incoming || delay < aDay)
            && address.normalizedAddress == record.address.normalizedAddress
    }

    // MARK: Presentation

    /// Delivery status shown under the bubble; nil once the message is sent, or when it came from the phone.
    var statusCaption: String? {
        guard isSentFromMac, let status = status else { return nil }
        switch status {
        case "sending": return L("Sending…")
        case "failed": return statusDetail.map { L("Not delivered — %@", $0) } ?? L("Not delivered")
        case "unknown": return statusDetail ?? L("No confirmation")
        default: return nil
        }
    }

    var displayName: String {
        if let name = contactName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return address
    }

    var date: Date { Date(millisecondsSince1970: timestamp) }

    var imageData: Data? {
        imageBase64.flatMap { Data(base64Encoded: $0) }
    }
}
