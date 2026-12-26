import Foundation

// Files from the phone to the Mac (AppState+IncomingFiles.swift). They are saved in Downloads/PocketBridge.

func testFilesFromPhone() {
    test("the app deletes what is left of transfers that its end has cut off, and nothing else") { _ in
        // The real folder is no place for this test: an app that is running may have files there.
        let folder = home.appendingPathComponent("temporary files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for name in ["pocketbridge-bluetooth-1.part", "pocketbridge-wifi-2.part", "pocketbridge-clipboard-3.png",
                     "film.part", "pocketbridge.txt"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        AppState.removeUnfinishedFiles(in: folder)
        check("the files", try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(),
              expected: ["film.part", "pocketbridge.txt"])
    }

    test("a file from the phone is saved with all its bytes") { state in
        let phone = try connectPhone(to: state)
        let content = sampleBytes(100_000)
        phone.sendFile("ticket.pdf", content)
        check("the list shows the file as received", state.transfers.map(\.completed), expected: [true])
        check("the saved file has the same bytes", savedFile("ticket.pdf", in: state) == content, expected: true)
    }

    test("macOS is told that a file comes from another device") { state in
        let phone = try connectPhone(to: state)
        phone.sendFile("setup.command", Data("#!/bin/sh".utf8))
        let file = state.receivedFilesFolderURL.appendingPathComponent("setup.command")
        let quarantine = try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        check("the file is marked as downloaded", quarantine != nil, expected: true)
    }

    test("a file never replaces an older one with the same name") { state in
        let phone = try connectPhone(to: state)
        phone.sendFile("scan.pdf", Data("old".utf8))
        phone.sendFile("scan.pdf", Data("new".utf8))
        check("the older file", savedFile("scan.pdf", in: state), expected: Data("old".utf8))
        check("the newer file", savedFile("scan-2.pdf", in: state), expected: Data("new".utf8))
    }

    test("a file name from the phone cannot lead to another folder") { state in
        let phone = try connectPhone(to: state)
        phone.sendFile("../../Library/escaped.txt", sampleBytes(10))
        check("the file is in the usual folder", savedFile("escaped.txt", in: state), expected: sampleBytes(10))
    }

    test("an incomplete file is not saved") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.sendFile("half.pdf", sampleBytes(600), transferId: transferId, announcedSize: 1000)
        let reason = state.transfers[0].failedReason ?? "none"
        check("the list says that it is incomplete (\(reason))", reason.hasPrefix("File incomplete"), expected: true)
        check("a file was saved", savedFile("half.pdf", in: state) != nil, expected: false)
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }

    test("a file that is announced as too large for Bluetooth is not received") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.send(["type": "file_start", "transferId": transferId, "fileName": "opera.mp4",
                    "totalSize": 26 * 1024 * 1024])
        phone.send(["type": "file_chunk", "transferId": transferId, "index": 0,
                    "dataBase64": sampleBytes(100).base64EncodedString()])
        check("the list", state.transfers.map(\.fileName), expected: [])
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }

    test("a file that is larger than announced is not saved") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.sendFile("endless.bin", sampleBytes(100_000), transferId: transferId, announcedSize: 1000)
        check("the reason in the list", state.transfers[0].failedReason, expected: "Declared size exceeded")
        check("a file was saved", savedFile("endless.bin", in: state) != nil, expected: false)
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }

    test("a file that cannot be saved leaves nothing behind, and the list says why") { state in
        let phone = try connectPhone(to: state)
        let folder = state.receivedFilesFolderURL.path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        let transferId = UUID().uuidString
        phone.sendFile("unsaved.pdf", sampleBytes(600), transferId: transferId)
        let reason = state.transfers[0].failedReason ?? "none"
        check("the list speaks of the disk (\(reason))", reason.hasPrefix("Could not write to disk"), expected: true)
        check("the list names the temporary file (\(reason))", reason.contains(transferId), expected: false)
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }

    test("a file that the phone gives up is not saved") { state in
        let phone = try connectPhone(to: state)
        let transferId = UUID().uuidString
        phone.sendFile("given-up.pdf", sampleBytes(600), transferId: transferId, ok: false)
        check("the reason in the list", state.transfers[0].failedReason, expected: "Phone aborted the transfer")
        check("a file was saved", savedFile("given-up.pdf", in: state) != nil, expected: false)
        check("what is left of it", try partialFiles(of: transferId), expected: [])
    }
}
