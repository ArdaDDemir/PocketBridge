import Foundation

// Large files go over Wi-Fi, which is much faster than Bluetooth. When that fails, they go over Bluetooth after all.

/// From this size on, the Mac prefers Wi-Fi.
private let largeContent = sampleBytes(512 * 1024)

func testFilesOverWifi() {
    test("a large file goes to the phone over Wi-Fi") { state in
        let phone = try connectPhone(to: state)
        state.sendFile(at: try makeFile("holiday.mp4", largeContent))

        let stream = try PhoneWifiStream(forFile: phone.receive("wifi_file_offer"))
        check("the phone has the same bytes", try stream.receiveFile() == largeContent, expected: true)
        try run(until: "the list shows the file as sent") { state.transfers[0].completed }
        check("the list says that it went over Wi-Fi", state.transfers[0].viaWifi, expected: true)
        check("files sent over Bluetooth", phone.messages("file_start").count, expected: 0)
    }

    test("a large file goes to the phone over Bluetooth when Wi-Fi fails") { state in
        let phone = try connectPhone(to: state)
        state.sendFile(at: try makeFile("concert.mp4", largeContent))

        try PhoneWifiStream(forFile: phone.receive("wifi_file_offer")).hangUp()
        check("the phone has the same bytes", try phone.receiveFile().content == largeContent, expected: true)
        try run(until: "the list shows the file as sent") { state.transfers[0].completed }
        check("the list says that it went over Wi-Fi", state.transfers[0].viaWifi, expected: false)
    }

    test("a file that is too large for Bluetooth fails with the true reason when Wi-Fi fails") { state in
        let phone = try connectPhone(to: state)
        let film = try makeFile("long-film.mp4", Data(count: 26 * 1024 * 1024))
        state.sendFile(at: film)
        let brokenStream = try PhoneWifiStream(forFile: phone.receive("wifi_file_offer"))
        try run(until: "a part of the file is on its way") { state.transfers[0].transferredBytes > 0 }
        brokenStream.hangUp()
        try run(until: "the list shows the file as failed") { state.transfers[0].failedReason != nil }
        check("the reason while the phone is connected", state.transfers[0].failedReason,
              expected: "Wi-Fi connection lost")

        state.sendFile(at: film)
        let stream = try PhoneWifiStream(forFile: phone.receive("wifi_file_offer"))
        try phone.vanish()
        stream.hangUp()
        try run(until: "the list shows the second attempt as failed") { state.transfers[0].failedReason != nil }
        check("the reason when the phone is gone", state.transfers[0].failedReason,
              expected: "Bluetooth connection lost")
    }

    test("only four files at a time go to the phone over Wi-Fi") { state in
        let phone = try connectPhone(to: state)
        for number in 1...6 {
            state.sendFile(at: try makeFile("clip-\(number).mp4", largeContent))
        }
        state.sendFile(at: try makeFile("copied-photo.png", largeContent), purpose: "clipboard")
        run(for: 0.2)
        let offers = phone.messages("wifi_file_offer")
        check("the names, with the image that does not wait", offers.map(\.fileName),
              expected: ["clip-1.mp4", "clip-2.mp4", "clip-3.mp4", "clip-4.mp4", "copied-photo.png"])

        for offer in offers.prefix(2) {
            _ = try PhoneWifiStream(forFile: offer).receiveFile()
        }
        try run(until: "the next file is offered") { phone.messages("wifi_file_offer").count > offers.count }
        check("the next one", phone.messages("wifi_file_offer").last?.fileName, expected: "clip-5.mp4")
    }

    test("a large file from the phone is saved with all its bytes") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "wifi_upload_request", "transferId": UUID().uuidString, "fileName": "waterfall.mp4",
                    "totalSize": largeContent.count])
        try PhoneWifiStream(forFile: phone.receive("wifi_file_offer")).sendFile(largeContent)
        try run(until: "the list shows the file as received") { state.transfers[0].completed }
        check("the saved file has the same bytes", savedFile("waterfall.mp4", in: state) == largeContent,
              expected: true)
    }

    test("a file from the phone that is too large for Bluetooth fails with the true reason") { state in
        let phone = try connectPhone(to: state)
        let sameNetworkNeeded = "Files over 25 MB need both devices on the same Wi-Fi network."
        let film: [String: Any?] = ["type": "wifi_upload_request", "transferId": "film-1", "fileName": "film.mp4",
                                    "totalSize": 40 * 1024 * 1024]
        phone.send(film)
        _ = try phone.receive("wifi_file_offer")
        // The phone cannot connect. It gives the file up with a start that names no size, and an end.
        phone.sendFile("film.mp4", Data(), transferId: "film-1", ok: false)
        check("the reason when the phone cannot reach the Mac", state.transfers.map(\.failedReason),
              expected: [sameNetworkNeeded])

        let macAddress = LANSocket.ownAddress
        LANSocket.ownAddress = { nil }
        defer { LANSocket.ownAddress = macAddress }
        phone.send(film.merging(["transferId": "film-2"]) { $1 })
        check("the reason when the Mac has no network", state.transfers.map(\.failedReason),
              expected: [sameNetworkNeeded, sameNetworkNeeded])
        phone.sendFile("film.mp4", Data(), transferId: "film-2", ok: false)
        check("the reasons in the end", state.transfers.map(\.failedReason),
              expected: [sameNetworkNeeded, sameNetworkNeeded])
    }

    test("a large file from the phone fails with the true reason when the phone is gone") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "wifi_upload_request", "transferId": UUID().uuidString, "fileName": "ballet.mp4",
                    "totalSize": 40 * 1024 * 1024])
        let stream = try PhoneWifiStream(forFile: phone.receive("wifi_file_offer"))
        try phone.vanish()
        stream.hangUp()
        try run(until: "the list shows a failure") { state.transfers[0].failedReason != nil }
        check("the reason in the list", state.transfers[0].failedReason, expected: "Bluetooth connection lost")
    }

    test("when the Mac cannot write a large file from the phone, the list says so") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        // With a folder in its place, the file can be written as little as on a full disk.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketbridge-wifi-\(transferId).part")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        phone.send(["type": "wifi_upload_request", "transferId": transferId, "fileName": "opera.mp4",
                    "totalSize": 40 * 1024 * 1024])
        _ = try PhoneWifiStream(forFile: phone.receive("wifi_file_offer"))
        try run(until: "the list shows a failure") { state.transfers[0].failedReason != nil }
        phone.sendFile("opera.mp4", Data(), transferId: transferId, ok: false)
        let reason = state.transfers[0].failedReason ?? "none"
        check("the list speaks of the disk (\(reason))", reason.hasPrefix("Could not write to disk"), expected: true)
        check("the list names the temporary file (\(reason))", reason.contains(transferId), expected: false)
    }

    test("a connection that ends without any data is not taken for the file") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.send(["type": "wifi_upload_request", "transferId": transferId, "fileName": "sunset.jpg",
                    "totalSize": largeContent.count])
        // The end is not encrypted: another device in the network could send it.
        try PhoneWifiStream(forFile: phone.receive("wifi_file_offer")).sendEnd()
        try run(until: "the list shows a failure") { state.transfers[0].failedReason != nil }
        check("a file was saved", savedFile("sunset.jpg", in: state) != nil, expected: false)

        phone.sendFile("sunset.jpg", largeContent, transferId: transferId)
        check("the phone's own attempt over Bluetooth", savedFile("sunset.jpg", in: state) == largeContent,
              expected: true)
    }

    test("a file that fails over Wi-Fi and comes over Bluetooth is one entry in the list") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.send(["type": "wifi_upload_request", "transferId": transferId, "fileName": "beach.jpg",
                    "totalSize": largeContent.count])
        let offer = try phone.receive("wifi_file_offer")
        check("entries while the Mac waits for Wi-Fi", state.transfers.count, expected: 1)

        phone.sendFile("beach.jpg", largeContent, transferId: transferId)
        check("entries after the file came over Bluetooth", state.transfers.count, expected: 1)
        check("the saved file has the same bytes", savedFile("beach.jpg", in: state) == largeContent, expected: true)

        // The Mac waits longer for Wi-Fi than the phone. Its own failure comes when the file has long been saved.
        try PhoneWifiStream(forFile: offer).hangUp()
        try run(until: "the Mac gives up on Wi-Fi") { state.hasLogged("[Wi-Fi transfer] Receive error") }
        check("the file is still shown as received", state.transfers.map(\.completed), expected: [true])
        check("the reason for a failure", state.transfers[0].failedReason, expected: nil)
    }
}
