import Foundation

/// One message between the Mac and the phone; travels as JSON.
///
/// A single struct covers all messages: `type` says which one it is, and only the fields that belong
/// to that type are set. Unset fields are left out of the JSON and unknown keys are ignored, so an app
/// can talk to an older or newer one on the other side.
///
/// The property names, here and in the `Codable` models used below, are the JSON keys. They are part of
/// the protocol (docs/PROTOCOL.md) and must match the phone app.
///
/// `WireMessage+Factories.swift` builds the messages the Mac sends; `AppState+IncomingMessages.swift`
/// lists the ones it receives.
struct WireMessage: Codable {
    var type: String

    // MARK: Handshake and encryption

    /// The session's temporary key and nonce.
    var pubKey: String?
    var nonce: String?
    /// The device's permanent identity key and its signature over the two fields above.
    var idPubKey: String?
    var idSig: String?
    /// Encrypted envelope (`enc`): message counter and ciphertext.
    var seq: UInt64?
    var ct: String?

    // MARK: Device and connection status

    var deviceName: String?
    var platform: String?
    var protocolVersion: Int?
    var appVersion: Int64?
    var battery: Int?
    var charging: Bool?
    var onWifi: Bool?
    /// The phone is ringing because the user is looking for it (`find_phone`).
    var ringing: Bool?

    // MARK: Used by several features

    /// Ties an answer to the request it belongs to.
    var requestId: String?
    /// Milliseconds since 1970. In `ping` and `pong` the time the ping was sent; in list requests and
    /// their answers the point from which entries are wanted (newer ones, or older ones for photos).
    var ts: Int64?
    /// Largest number of entries a list request asks for.
    var limit: Int?
    /// Position of a file chunk, or of the notification button to press.
    var index: Int?
    /// What to do, for calls, media, finding the phone and mirroring input.
    var action: String?
    /// Call: ringing | offhook | idle. `sms_send_result`: queued | sent | failed | unknown.
    var state: String?
    var ok: Bool?
    /// A code or a readable text, depending on the message.
    var error: String?
    var detail: String?
    /// Hash of a contact list, a test payload or the phone app update.
    var sha256: String?

    // MARK: Notifications

    var key: String?
    /// `notifications_active`: the keys of all notifications that exist on the phone.
    var keys: [String]?
    var packageName: String?
    var appName: String?
    var title: String?
    /// Also the text of a clipboard, of typed mirroring input and of a test.
    var text: String?
    var subText: String?
    var timestamp: Int64?
    var canReply: Bool?
    /// The app does not want to alert again when it updates this notification.
    var alertOnce: Bool?
    var iconBase64: String?
    var actions: [NotificationActionItem]?
    var blockedPackages: [String]?

    // MARK: Messages and contacts

    var messages: [SmsItem]?
    /// `sms_list_response`: pictures left out because the answer would not have fit into one frame.
    var omittedPreviews: Int?
    var address: String?
    var contactName: String?
    var body: String?
    /// `sms_received`: the messages app of the phone announces this message itself, with a notification.
    var announced: Bool?
    var contacts: [ContactItem]?

    // MARK: Calls

    var calls: [CallLogItem]?
    var number: String?

    // MARK: Clipboard, links and media

    /// `clipboard_set`: the content is a secret such as a password. The receiver marks its own
    /// clipboard the same way.
    var sensitive: Bool?
    var url: String?
    var artist: String?
    var playing: Bool?

    // MARK: Photos and files

    var photos: [PhonePhotoItem]?
    var transferId: String?
    var fileName: String?
    var mimeType: String?
    var totalSize: Int?
    var dataBase64: String?
    /// Why a file is transferred: file (default) | clipboard | photo.
    var purpose: String?
    var isCameraPhoto: Bool?

    // MARK: Wi-Fi channel for files, mirroring and the phone app update

    /// Seen from the phone: download | upload.
    var direction: String?
    var host: String?
    var port: Int?
    var keyBase64: String?

    // MARK: Screen mirroring input

    /// tap | swipe | text | key | nav
    var inputKind: String?
    /// Positions are fractions (0–1) of the phone's screen.
    var x1: Double?
    var y1: Double?
    var x2: Double?
    var y2: Double?

    // MARK: Phone app update

    /// `app_update_result`: the raw error message; the banner text is built on the Mac from it.
    var message: String?

    // MARK: Test Center

    var testId: String?
    var testName: String?
    var safetyCode: String?
    var permissions: [String: Bool]?
}
