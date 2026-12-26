import Foundation

// Every message from the phone, once decrypted, arrives here and is handed to the feature that
// owns it. The switch below is the complete list of message types the Mac understands; the type
// strings are part of the wire protocol (docs/PROTOCOL.md).

extension AppState {

    func handleIncoming(_ msg: WireMessage) {
        switch msg.type {

        // Session and phone status
        case "hello": receiveHello(msg)
        case "status": receiveStatus(msg)
        case "app_update_result": receiveAppUpdateResult(msg)

        // Pushed by the phone as things happen
        case "notification_posted": receiveNotification(msg)
        case "notification_removed": receiveNotificationRemoval(msg)
        case "notifications_active": receiveActiveNotifications(msg)
        case "sms_received": receiveSms(msg)
        case "call_state": receiveCallState(msg)
        case "clipboard_set": receiveClipboardSet(msg)
        case "media_state": receiveMediaState(msg)
        case "handoff_open": receiveHandoff(msg)

        // Replies to requests the Mac sent earlier
        case "call_log_response": receiveCallLog(msg)
        case "photos_list_response": receivePhotoList(msg)
        case "contacts_response": receiveContacts(msg)
        case "sms_list_response": receiveSmsList(msg)
        case "sms_send_result": receiveSmsSendResult(msg)
        case "notification_reply_failed": receiveFailedReply(msg)

        // File transfer
        case "wifi_upload_request": receiveWifiUploadRequest(msg)
        case "file_start": beginIncomingBluetoothFile(msg)
        case "file_chunk": receiveFileChunk(msg)
        case "file_end": finishIncomingBluetoothFile(msg)

        // Test Center
        case "selftest_res":
            selfTestRunner.handleIncomingResponse(msg)
        case "selftest_trigger":
            appendLog("[Test Center] End-to-end test triggered from the phone.")
            runAllDiagnostics()

        default:
            appendLog("[Protocol] Unknown message type: \(msg.type)")
        }
    }
}

private extension AppState {

    /// First message of every session: who the phone is and what state it is in.
    func receiveHello(_ msg: WireMessage) {
        remoteDeviceName = msg.deviceName ?? L("Android Phone")
        batteryLevel = msg.battery
        isCharging = msg.charging ?? false
        phoneAppVersion = msg.appVersion
        phoneOnWifi = msg.onWifi
        isFindingPhone = msg.ringing ?? false
        phoneUpdateAttempt += 1 // an attempt of the session before is over, even if its server still waits
        phoneUpdateInFlight = false
        onMenuBarNeedsUpdate?()
        appendLog("[Handshake] \(remoteDeviceName) connected (battery: \(batteryLevel.map { "\($0)%" } ?? "?"))")
        checkPhoneAppUpdate(automatic: true)
    }

    /// Sent when something about the phone has changed, with only the fields that changed. Joining Wi-Fi
    /// matters: an update that was held back because the phone was on mobile data is sent as soon as that happens.
    func receiveStatus(_ msg: WireMessage) {
        if let battery = msg.battery { batteryLevel = battery }
        if let charging = msg.charging { isCharging = charging }
        if let ringing = msg.ringing { isFindingPhone = ringing }
        if let onWifi = msg.onWifi {
            let hasJoinedWifi = onWifi && phoneOnWifi == false
            phoneOnWifi = onWifi
            if hasJoinedWifi {
                appendLog("[Update] Phone joined Wi-Fi.")
                phoneUpdateRetryWork?.cancel()
                phoneUpdateRetryWork = nil
                checkPhoneAppUpdate(automatic: true)
            }
        }
        onMenuBarNeedsUpdate?()
    }
}
