import Foundation

/// One photo of the phone's gallery: its details and a small thumbnail. The full-size file is only
/// fetched when the user asks for it.
struct PhonePhotoItem: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let ts: Int64
    let size: Int64
    /// Width and height in pixels, named like their JSON keys.
    let w: Int
    let h: Int
    let mime: String?
    let thumbBase64: String?

    var date: Date { Date(millisecondsSince1970: ts) }
}
