import Foundation

/// The call that is ringing or in progress on the phone.
struct CallInfo: Equatable {
    let state: String // ringing | offhook | idle
    let number: String
    let contactName: String?

    var displayName: String {
        if let name = contactName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return number.isEmpty ? L("Unknown Number") : number
    }
}

/// One entry of the phone's call log.
struct CallLogItem: Codable, Identifiable, Equatable {
    let id: String
    let number: String
    let name: String?
    let type: String // incoming | outgoing | missed | rejected | blocked | voicemail
    let ts: Int64
    let duration: Int64 // seconds

    var date: Date { Date(millisecondsSince1970: ts) }
    var isMissed: Bool { type == "missed" || type == "rejected" || type == "blocked" }
}
