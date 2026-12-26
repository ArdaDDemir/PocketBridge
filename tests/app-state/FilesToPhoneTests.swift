import Foundation

// Files from the Mac to the phone (AppState+Files.swift).

func testFilesToPhone() {
    test("a file reaches the phone with all its bytes") { state in
        let phone = try connectPhone(to: state)
        let content = sampleBytes(100_000)
        state.sendFile(at: try makeFile("report.pdf", content))

        let file = try phone.receiveFile()
        check("the name", file.name, expected: "report.pdf")
        check("the announced size", file.announcedSize, expected: content.count)
        check("the phone has the same bytes", file.content == content, expected: true)
        check("the Mac says that the file is complete", file.ok, expected: true)
        try run(until: "the list shows the file as sent") { state.transfers[0].completed }
        check("the bytes counted in the list", state.transfers[0].transferredBytes, expected: content.count)
    }

    test("an empty file reaches the phone") { state in
        let phone = try connectPhone(to: state)
        state.sendFile(at: try makeFile("empty.txt", Data()))

        let file = try phone.receiveFile()
        check("the announced size", file.announcedSize, expected: 0)
        check("the received bytes", file.content.count, expected: 0)
        check("the Mac says that the file is complete", file.ok, expected: true)
        try run(until: "the list shows the file as sent") { state.transfers[0].completed }
        check("the progress bar", state.transfers[0].progress, expected: 1)
    }

    test("a symbolic link is sent as the file it leads to") { state in
        let phone = try connectPhone(to: state)
        let content = sampleBytes(100_000)
        let link = home.appendingPathComponent("link.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: makeFile("original.pdf", content))
        state.sendFile(at: link)

        let file = try phone.receiveFile()
        check("the name", file.name, expected: "link.pdf")
        check("the announced size", file.announcedSize, expected: content.count)
        check("the phone has the same bytes", file.content == content, expected: true)
    }

    test("a folder is not sent, and the list says why") { state in
        let phone = try connectPhone(to: state)
        state.sendFile(at: home)
        check("the reason in the list", state.transfers[0].failedReason,
              expected: "Folders cannot be sent. Compress the folder first.")
        run(for: 0.2)
        check("files announced to the phone", phone.messages("file_start").count, expected: 0)
    }

    test("a file that cannot be read is not sent, and the list says why") { state in
        let phone = try connectPhone(to: state)
        let file = try makeFile("locked.txt", sampleBytes(10))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        state.sendFile(at: file)
        check("the reason in the list", state.transfers[0].failedReason, expected: "The file cannot be read.")
        run(for: 0.2)
        check("files announced to the phone", phone.messages("file_start").count, expected: 0)
    }

    test("without a network, a file that is too large for Bluetooth is not sent") { state in
        let phone = try connectPhone(to: state)
        let macAddress = LANSocket.ownAddress
        LANSocket.ownAddress = { nil }
        defer { LANSocket.ownAddress = macAddress }
        state.sendFile(at: try makeFile("opera.mp4", Data(count: 26 * 1024 * 1024)))
        try run(until: "the list shows the file as failed") { state.transfers.first?.failedReason != nil }
        check("the reason", state.transfers[0].failedReason,
              expected: "Files over 25 MB need both devices on the same Wi-Fi network.")
        check("files announced to the phone", phone.messages("file_start").count, expected: 0)
    }

    test("over Bluetooth, files go to the phone one after the other") { state in
        let phone = try connectPhone(to: state)
        for number in 1...3 {
            state.sendFile(at: try makeFile("page-\(number).pdf", sampleBytes(200_000)))
        }
        _ = try phone.receive("file_chunk")
        check("the progress of the last one, while the first is on its way", state.transfers[0].progress, expected: 0)

        try run(until: "the list shows all files as sent") { state.transfers.allSatisfy(\.completed) }
        check("the names", phone.messages("file_start").map(\.fileName),
              expected: ["page-1.pdf", "page-2.pdf", "page-3.pdf"])
        check("when they began and ended", phone.received.map(\.type).filter { $0 == "file_start" || $0 == "file_end" },
              expected: ["file_start", "file_end", "file_start", "file_end", "file_start", "file_end"])
    }

    test("a copied image does not wait behind files") { state in
        let phone = try connectPhone(to: state)
        for number in 1...5 {
            state.sendFile(at: try makeFile("chapter-\(number).pdf", sampleBytes(400_000)))
        }
        state.sendFile(at: try makeFile("copied.png", sampleBytes(10_000)), purpose: "clipboard")
        try run(until: "the list shows all files as sent") { state.transfers.allSatisfy(\.completed) }
        let image = phone.messages("file_start").first { $0.purpose == "clipboard" }?.transferId
        check("the image arrives last", phone.messages("file_end").last?.transferId == image, expected: false)
    }
}
