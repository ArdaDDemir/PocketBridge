import Foundation

// The phone is out of range or switched off: the Mac forgets what only the phone could know, and nobody waits for ever.

func testLostPhone() {
    test("battery, music, call and ringing are forgotten when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "status", "battery": 81, "charging": true])
        phone.send(["type": "media_state", "title": "Song", "artist": "Band", "playing": true])
        phone.send(["type": "call_state", "state": "ringing", "number": "+90 555 000 00 01"])
        state.toggleFindPhone()
        check("the battery level before", state.batteryLevel, expected: 81)
        check("the song before", state.nowPlaying.title, expected: "Song")
        check("the call before", state.activeCall?.number, expected: "+90 555 000 00 01")
        check("notifications before", FakeNotificationCenter.shared.notifications.count, expected: 1)
        check("the phone is shown as ringing before", state.isFindingPhone, expected: true)

        try phone.vanish()
        check("the battery level", state.batteryLevel, expected: nil)
        check("the battery is shown as charging", state.isCharging, expected: false)
        check("the music", state.nowPlaying, expected: NowPlayingInfo())
        check("the call", state.activeCall, expected: nil)
        check("notifications about the call", FakeNotificationCenter.shared.notifications.count, expected: 0)
        check("the phone is shown as ringing", state.isFindingPhone, expected: false)
    }

    test("a file on its way to the phone fails with a reason when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        state.sendFile(at: try makeFile("lecture.mp4", sampleBytes(400_000)))
        _ = try phone.receive("file_chunk") // the first of 13
        try phone.vanish()
        try run(until: "the list shows the file as failed") { state.transfers[0].failedReason != nil }
        check("the reason in the list", state.transfers[0].failedReason, expected: "Bluetooth connection lost")
        check("the file is shown as sent", state.transfers[0].completed, expected: false)
    }

    test("files that wait for their turn fail with a reason when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        for number in 1...2 {
            state.sendFile(at: try makeFile("song-\(number).mp3", sampleBytes(400_000)))
        }
        for number in 1...4 {
            state.sendFile(at: try makeFile("scene-\(number).mp4", sampleBytes(512 * 1024)))
        }
        // Too large for Bluetooth, so without this connection it could only fail.
        state.sendFile(at: try makeFile("film.mp4", Data(count: 26 * 1024 * 1024)))
        _ = try phone.receive("file_chunk")
        try phone.vanish()
        try run(until: "the list shows the songs as failed") {
            state.transfers.filter { $0.fileName.hasPrefix("song") }.allSatisfy { $0.failedReason != nil }
        }
        let reasons = state.transfers.filter { !$0.fileName.hasPrefix("scene") }.map(\.failedReason)
        check("the reasons for the film and the songs", reasons,
              expected: Array(repeating: "Bluetooth connection lost", count: 3))
    }

    test("a file on its way from the phone fails with a reason when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.send(["type": "file_start", "transferId": transferId, "fileName": "cut-off.pdf", "totalSize": 1000])
        phone.send(["type": "file_chunk", "transferId": transferId, "index": 0,
                    "dataBase64": sampleBytes(600).base64EncodedString()])
        try phone.vanish()
        check("the reason in the list", state.transfers[0].failedReason, expected: "Bluetooth connection lost")
        check("a file was saved", savedFile("cut-off.pdf", in: state) != nil, expected: false)
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }

    test("whoever waits for a photo is told when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        var answers: [URL?] = []
        state.withPhotoFile("7") { answers.append($0) }
        _ = try phone.receive("photo_fetch_request")
        try phone.vanish()
        check("the answer", answers, expected: [nil])
        check("photos that are shown as loading", state.photoFetching, expected: [])
    }
}
