import Foundation

/// One phone number from the phone's address book. A contact with several numbers appears once for each.
struct ContactItem: Codable, Identifiable, Equatable, Hashable {
    let name: String
    let number: String

    var id: String { "\(name)|\(number)" }
}
