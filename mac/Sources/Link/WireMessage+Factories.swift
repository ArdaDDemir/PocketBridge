import Foundation

/// The messages the Mac sends, one function per message. The type strings and the fields that are set
/// are part of the protocol (docs/PROTOCOL.md).
extension WireMessage {

    // MARK: Session

    static func keyExchange(pubKey: String, nonce: String, idPubKey: String, idSig: String) -> WireMessage {
        var msg = WireMessage(type: "key_exchange")
        msg.pubKey = pubKey
        msg.nonce = nonce
        msg.idPubKey = idPubKey
        msg.idSig = idSig
        msg.protocolVersion = PocketBridgeConstants.protocolVersion
        return msg
    }

    static func encrypted(seq: UInt64, ct: String) -> WireMessage {
        var msg = WireMessage(type: "enc")
        msg.seq = seq
        msg.ct = ct
        return msg
    }

    static func hello(deviceName: String) -> WireMessage {
        var msg = WireMessage(type: "hello")
        msg.deviceName = deviceName
        msg.platform = "macos"
        msg.protocolVersion = PocketBridgeConstants.protocolVersion
        return msg
    }

    static func ping(ts: Int64) -> WireMessage {
        var msg = WireMessage(type: "ping")
        msg.ts = ts
        return msg
    }

    static func pong(ts: Int64?) -> WireMessage {
        var msg = WireMessage(type: "pong")
        msg.ts = ts
        return msg
    }

    // MARK: Notifications

    static func notifFilterSync(_ blocked: [String]) -> WireMessage {
        var msg = WireMessage(type: "notif_filter_sync")
        msg.blockedPackages = blocked
        return msg
    }

    static func notificationReply(key: String, text: String) -> WireMessage {
        var msg = WireMessage(type: "notification_reply")
        msg.key = key
        msg.text = text
        return msg
    }

    static func notificationAction(key: String, index: Int) -> WireMessage {
        var msg = WireMessage(type: "notification_action")
        msg.key = key
        msg.index = index
        return msg
    }

    static func notificationDismiss(key: String) -> WireMessage {
        var msg = WireMessage(type: "notification_dismiss")
        msg.key = key
        return msg
    }

    // MARK: Messages and contacts

    /// - Parameter since: newest message timestamp the Mac already has; the phone then sends
    ///   only newer messages (delta). nil = full latest list.
    static func smsListRequest(limit: Int, since: Int64? = nil) -> WireMessage {
        var msg = WireMessage(type: "sms_list_request")
        msg.limit = limit
        if let since = since, since > 0 { msg.ts = since }
        return msg
    }

    static func smsSend(requestId: String, address: String, body: String) -> WireMessage {
        var msg = WireMessage(type: "sms_send")
        msg.requestId = requestId
        msg.address = address
        msg.body = body
        return msg
    }

    /// - Parameter cachedHash: SHA-256 of the cached contact list; the phone answers with the
    ///   hash only (no list) when nothing changed.
    static func contactsRequest(limit: Int, cachedHash: String? = nil) -> WireMessage {
        var msg = WireMessage(type: "contacts_request")
        msg.limit = limit
        msg.sha256 = cachedHash
        return msg
    }

    // MARK: Calls

    /// - Parameter since: the phone sends only calls that began after this time (ms); nil for the whole list.
    static func callLogRequest(limit: Int, since: Int64? = nil) -> WireMessage {
        var msg = WireMessage(type: "call_log_request")
        msg.limit = limit
        if let since = since, since > 0 { msg.ts = since }
        return msg
    }

    static func callAction(_ action: String, number: String = "") -> WireMessage {
        var msg = WireMessage(type: "call_action")
        msg.action = action
        msg.number = number
        return msg
    }

    // MARK: Clipboard, links, media and other quick actions

    static func clipboardSet(_ text: String, sensitive: Bool = false) -> WireMessage {
        var msg = WireMessage(type: "clipboard_set")
        msg.text = text
        if sensitive { msg.sensitive = true }
        return msg
    }

    static func handoffOpen(url: String) -> WireMessage {
        var msg = WireMessage(type: "handoff_open")
        msg.url = url
        msg.title = ""
        return msg
    }

    static func mediaControl(_ action: String) -> WireMessage {
        var msg = WireMessage(type: "media_control")
        msg.action = action
        return msg
    }

    static func findPhone(_ action: String) -> WireMessage {
        var msg = WireMessage(type: "find_phone")
        msg.action = action
        return msg
    }

    static func cameraCaptureRequest() -> WireMessage {
        WireMessage(type: "camera_capture_request")
    }

    // MARK: Photos

    /// - Parameter before: paging cursor, the oldest photo's timestamp of the previous page.
    static func photosListRequest(limit: Int, before: Int64? = nil) -> WireMessage {
        var msg = WireMessage(type: "photos_list_request")
        msg.limit = limit
        if let before = before, before > 0 { msg.ts = before }
        return msg
    }

    static func photoFetchRequest(id: String) -> WireMessage {
        var msg = WireMessage(type: "photo_fetch_request")
        msg.requestId = id
        return msg
    }

    // MARK: Files

    static func wifiFileOffer(
        transferId: String,
        direction: String,
        host: String,
        port: Int,
        keyBase64: String,
        fileName: String,
        mimeType: String,
        totalSize: Int,
        purpose: String? = nil
    ) -> WireMessage {
        var msg = WireMessage(type: "wifi_file_offer")
        msg.purpose = purpose
        msg.transferId = transferId
        msg.direction = direction
        msg.host = host
        msg.port = port
        msg.keyBase64 = keyBase64
        msg.fileName = fileName
        msg.mimeType = mimeType
        msg.totalSize = totalSize
        return msg
    }

    static func fileStart(transferId: String, fileName: String, mimeType: String, totalSize: Int,
                          purpose: String? = nil) -> WireMessage {
        var msg = WireMessage(type: "file_start")
        msg.purpose = purpose
        msg.transferId = transferId
        msg.fileName = fileName
        msg.mimeType = mimeType
        msg.totalSize = totalSize
        msg.isCameraPhoto = false
        return msg
    }

    static func fileChunk(transferId: String, index: Int, dataBase64: String) -> WireMessage {
        var msg = WireMessage(type: "file_chunk")
        msg.transferId = transferId
        msg.index = index
        msg.dataBase64 = dataBase64
        return msg
    }

    static func fileEnd(transferId: String, ok: Bool) -> WireMessage {
        var msg = WireMessage(type: "file_end")
        msg.transferId = transferId
        msg.ok = ok
        return msg
    }

    // MARK: Screen mirroring

    static func mirrorStartRequest(host: String, port: Int, keyBase64: String) -> WireMessage {
        var msg = WireMessage(type: "mirror_start_request")
        msg.host = host
        msg.port = port
        msg.keyBase64 = keyBase64
        return msg
    }

    static func mirrorStop() -> WireMessage {
        WireMessage(type: "mirror_stop")
    }

    /// Ask the phone's encoder for an immediate keyframe (decoder recovery).
    static func mirrorKeyframe() -> WireMessage {
        WireMessage(type: "mirror_keyframe")
    }

    static func mirrorTap(x: Double, y: Double) -> WireMessage {
        var msg = WireMessage(type: "mirror_input")
        msg.inputKind = "tap"
        msg.x1 = x
        msg.y1 = y
        return msg
    }

    static func mirrorSwipe(x1: Double, y1: Double, x2: Double, y2: Double) -> WireMessage {
        var msg = WireMessage(type: "mirror_input")
        msg.inputKind = "swipe"
        msg.x1 = x1
        msg.y1 = y1
        msg.x2 = x2
        msg.y2 = y2
        return msg
    }

    static func mirrorText(_ text: String) -> WireMessage {
        var msg = WireMessage(type: "mirror_input")
        msg.inputKind = "text"
        msg.text = text
        return msg
    }

    /// - Parameter key: "enter" or "backspace".
    static func mirrorKey(_ key: String) -> WireMessage {
        var msg = WireMessage(type: "mirror_input")
        msg.inputKind = "key"
        msg.action = key
        return msg
    }

    /// - Parameter action: "back", "home", "recents" or "notifications".
    static func mirrorNav(_ action: String) -> WireMessage {
        var msg = WireMessage(type: "mirror_input")
        msg.inputKind = "nav"
        msg.action = action
        return msg
    }

    // MARK: Phone app update

    /// Offers the APK that is bundled inside the Mac app.
    static func appUpdateOffer(host: String, port: Int, keyBase64: String, sha256: String,
                               totalSize: Int, appVersion: Int64) -> WireMessage {
        var msg = WireMessage(type: "app_update_offer")
        msg.host = host
        msg.port = port
        msg.keyBase64 = keyBase64
        msg.sha256 = sha256
        msg.totalSize = totalSize
        msg.appVersion = appVersion
        return msg
    }

    // MARK: Test Center

    static func selfTestRequest(
        testId: String,
        testName: String,
        text: String? = nil,
        dataBase64: String? = nil,
        host: String? = nil,
        port: Int? = nil,
        keyBase64: String? = nil
    ) -> WireMessage {
        var msg = WireMessage(type: "selftest_req")
        msg.testId = testId
        msg.testName = testName
        msg.text = text
        msg.dataBase64 = dataBase64
        msg.host = host
        msg.port = port
        msg.keyBase64 = keyBase64
        return msg
    }
}
