import AppKit

private let second: Int64 = 1_000 // the phone sends all times in milliseconds
private let minute = 60 * second
private let hour = 60 * minute
private let day = 24 * hour

/// Made up, not the fingerprint of a real phone.
private let phoneIdentity = String(repeating: "67683312", count: 8)

private func ago(_ duration: Int64) -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000) - duration
}

/// Fills the state as if a phone had been connected for a while. This file holds what is the same in every
/// language; names and texts come from `SampleTexts`.
extension AppState {

    /// - Parameter withFlaws: also shows what can go wrong, see `SnapshotMain`.
    func fillWithSampleData(_ texts: SampleTexts, withFlaws: Bool) {
        fillConnection(texts)
        contacts = texts.contacts.map { ContactItem(name: $0.name, number: $0.number) }
        smsMessages = sampleMessages(texts).sorted { $0.timestamp > $1.timestamp }
        notifications = sampleNotifications(texts)
        knownApps = notifications.map { KnownAppEntry(packageName: $0.packageName, appName: $0.appName) }
        callLog = sampleCallLog(texts)
        fillPhotos()
        transfers = sampleTransfers(withFlaws: withFlaws)
        nowPlaying = NowPlayingInfo(title: texts.song.title, artist: texts.song.artist,
                                    packageName: "com.spotify.music", playing: true)
        fillTestCenter(withFlaws: withFlaws)
        logs = sampleLog(texts, withFlaws: withFlaws)
    }

    // MARK: Connection

    private func fillConnection(_ texts: SampleTexts) {
        let phoneAddress = "02-00-00-00-00-01"
        pairedDevices = [PairedDeviceInfo(address: phoneAddress, name: texts.phoneName, isConnected: true)]
        selectedAddress = phoneAddress
        connectionState = .connected(texts.phoneName)
        remoteDeviceName = texts.phoneName
        demoBluetoothAddress = "02:00:00:00:00:02"
        batteryLevel = 78
        latencyMs = 38
        e2eeEstablished = true
        e2eeSafetyCode = "482 910"
        peerIdentityFingerprint = phoneIdentity
        notificationsAllowed = true
        phoneAppVersion = 491_680
    }

    // MARK: Messages, notifications, calls

    private func sampleMessages(_ texts: SampleTexts) -> [SmsItem] {
        let partner = texts.contacts[0]
        let friend = texts.contacts[1]
        let ages = [44 * minute, 42 * minute, 41 * minute, 40 * minute, 1 * minute, 40 * second]
        let conversation = zip(texts.conversation, ages).enumerated().map { index, message in
            let (body, age) = message
            let isIncoming = index % 2 == 0
            return SmsItem(id: "th-\(index)", address: partner.number, contactName: partner.name, body: body,
                           timestamp: ago(age), incoming: isIncoming, status: isIncoming ? nil : "sent")
        }
        return conversation + [
            SmsItem(id: "rx-bank", address: texts.bankMessage.sender, contactName: nil, body: texts.bankMessage.body,
                    timestamp: ago(3 * minute), incoming: true),
            SmsItem(id: "rx-bill", address: texts.billMessage.sender, contactName: nil, body: texts.billMessage.body,
                    timestamp: ago(3 * hour), incoming: true),
            SmsItem(id: "rx-friend", address: friend.number, contactName: friend.name, body: texts.friendMessage,
                    timestamp: ago(26 * hour), incoming: true)
        ]
    }

    private func sampleNotifications(_ texts: SampleTexts) -> [NotificationItem] {
        let content = texts.notifications
        return [
            NotificationItem(
                key: "n0", packageName: "com.whatsapp", appName: "WhatsApp", title: texts.contacts[2].name,
                text: content.chat, subText: "WhatsApp", timestamp: ago(2 * minute), canReply: true,
                iconData: SampleImages.appIcon(letter: "W", color: .systemGreen)),
            NotificationItem(
                key: "n1", packageName: "com.instagram.android", appName: "Instagram", title: "Instagram",
                text: content.newFollower, subText: content.newFollowerCaption, timestamp: ago(9 * minute),
                canReply: false, iconData: SampleImages.appIcon(letter: "I", color: .systemPink),
                actions: [NotificationActionItem(index: 0, title: content.newFollowerButton)]),
            NotificationItem(
                key: "n2", packageName: "com.google.android.gm", appName: "Gmail", title: content.mailTitle,
                text: content.mail, subText: "", timestamp: ago(38 * minute), canReply: false,
                iconData: SampleImages.appIcon(letter: "M", color: .systemRed)),
            NotificationItem(
                key: "n3", packageName: content.messagesApp.packageName, appName: content.messagesApp.name,
                title: texts.billMessage.sender, text: content.bill, subText: "", timestamp: ago(3 * hour),
                canReply: true, iconData: SampleImages.appIcon(letter: "M", color: .systemBlue)),
            NotificationItem(
                key: "n4", packageName: "com.spotify.music", appName: "Spotify", title: "Spotify",
                text: content.music, subText: "", timestamp: ago(4 * hour), canReply: false,
                iconData: SampleImages.appIcon(letter: "S", color: .systemGreen))
        ]
    }

    private func sampleCallLog(_ texts: SampleTexts) -> [CallLogItem] {
        let contacts = texts.contacts
        let calls = [
            (number: contacts[0].number, type: "outgoing", age: 50 * minute, seconds: 183),
            (number: contacts[1].number, type: "missed", age: 3 * hour, seconds: 0),
            (number: texts.unknownNumber, type: "incoming", age: 5 * hour, seconds: 42),
            (number: contacts[2].number, type: "outgoing", age: 26 * hour, seconds: 1_204),
            (number: contacts[texts.yesterdaysCaller].number, type: "incoming", age: 27 * hour, seconds: 96),
            (number: contacts[3].number, type: "rejected", age: 2 * day, seconds: 0),
            (number: texts.landlineNumber, type: "incoming", age: 3 * day, seconds: 7)
        ]
        return calls.enumerated().map { index, call in
            // Without a name, as for a call the phone could not match: the app then looks in the contacts.
            CallLogItem(id: "c\(index)", number: call.number, name: nil, type: call.type, ts: ago(call.age),
                        duration: Int64(call.seconds))
        }
    }

    // MARK: Photos and transfers

    private func fillPhotos() {
        for (index, thumbnail) in SampleImages.photoThumbnails.enumerated() {
            let id = String(1000 + index)
            phonePhotos.append(PhonePhotoItem(
                id: id, name: "2026120\(index % 9 + 1)_\(id).jpg", ts: ago(Int64(index) * 37 * minute),
                size: 2_400_000 + Int64(index) * 111_111, w: 3024, h: 4032, mime: "image/jpeg",
                thumbBase64: thumbnail.base64EncodedString()))
            photoThumbs[id] = NSImage(data: thumbnail)
        }
    }

    private func sampleTransfers(withFlaws: Bool) -> [FileTransferRecord] {
        [
            FileTransferRecord(
                id: "t1", fileName: "20261208_142015.jpg", totalSize: 2_123_160, transferredBytes: 2_123_160,
                incoming: true, viaWifi: true, localURL: nil, completed: true, failedReason: nil),
            // Over Bluetooth a file may have 25 MB at most.
            FileTransferRecord(
                id: "t2", fileName: "Presentation-v3.key", totalSize: 24_000_000,
                transferredBytes: withFlaws ? 21_400_000 : 24_000_000,
                incoming: false, viaWifi: false, localURL: nil, completed: !withFlaws, failedReason: nil),
            FileTransferRecord(
                id: "t3", fileName: "Video-clip.mp4", totalSize: 31_000_000,
                transferredBytes: withFlaws ? 21_000_000 : 31_000_000,
                incoming: true, viaWifi: true, localURL: nil, completed: !withFlaws,
                failedReason: withFlaws ? "Wi-Fi connection lost" : nil)
        ]
    }

    // MARK: Test center and log

    /// A test run that is still going: the first ten tests are done, the last ones wait. The details are
    /// English in every language, like the log.
    private func fillTestCenter(withFlaws: Bool) {
        let results = [
            (detail: "Channel open; device identity verified", milliseconds: 412),
            (detail: "Signed handshake; fingerprint matched", milliseconds: 388),
            (detail: "AES-256-GCM session established; code 482 910", milliseconds: 355),
            (detail: "Round trip 38 ms; text intact", milliseconds: 96),
            (detail: withFlaws ? "Bluetooth and notification permissions granted; SMS sending is off"
                : "Bluetooth, notification, SMS, contacts and call permissions granted", milliseconds: 201),
            (detail: "Test notification delivered to Notification Center", milliseconds: 240),
            (detail: "Test SMS sent and delivery confirmed", milliseconds: 180),
            (detail: "1,240 contacts synced", milliseconds: 1_250),
            (detail: "Clipboard verified over the encrypted channel", milliseconds: 150),
            (detail: "64 KB matched byte for byte (~18 KB/s)", milliseconds: 3_600)
        ]
        for (index, result) in results.enumerated() {
            diagnosticTests[index].status = .passed(result.detail)
            diagnosticTests[index].durationMs = result.milliseconds
        }
        if withFlaws { diagnosticTests[6].status = .warning("SMS can be read; SEND_SMS permission is off") }
        isRunningDiagnostics = true
    }

    private func sampleLog(_ texts: SampleTexts, withFlaws: Bool) -> [String] {
        let partner = texts.contacts[0]
        return [
            "[Mac BT] Address: \(demoBluetoothAddress) | Identity: 0a1b2c3d0a1b…",
            "[BT] PocketBridge service found (RFCOMM channel 1); opening…",
            "[BT] RFCOMM channel open (MTU=998); starting TOFU-signed P-256 ECDH handshake…",
            "[BT] E2EE AES-256-GCM + TOFU identity verified! Code: 482 910, "
                + "Identity: \(phoneIdentity.prefix(12)) (MATCHED)",
            "[SMS] 9 SMS/MMS synced.",
            "[Contacts] 1,240 contacts synced.",
            "[Notification] WhatsApp: \(texts.contacts[2].name)",
            "[SMS] Sending → \(partner.number)",
            withFlaws ? "[SMS] Not sent → \(partner.number): The phone's radio is off (airplane mode)"
                : "[SMS] Delivered → \(partner.number)",
            "[Universal Clipboard] Concealed content (password) was not sent to the phone.",
            "[File] Saved -> ~/Downloads/PocketBridge/20261208_142015.jpg"
        ]
    }
}
