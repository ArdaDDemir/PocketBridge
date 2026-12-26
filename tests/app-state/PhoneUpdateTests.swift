import Foundation

// The Mac app has a phone app inside, and sends it to a phone with an older one (AppState+PhoneUpdate.swift).

private let bundledVersion: Int64 = 20
/// Only the phone would notice that this is no app.
private let bundledApp = sampleBytes(200_000)

/// Puts the phone app where the Mac app looks for it: for a program without a bundle, this is the folder of the
/// program. To be called before the tests, because macOS remembers which files it has found there.
func bundlePhoneApp() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    try Data("\(bundledVersion)\n".utf8).write(to: folder.appendingPathComponent("PocketBridge.version"))
    try bundledApp.write(to: folder.appendingPathComponent("PocketBridge.apk"))
}

func testPhoneUpdate() {
    /// Connects a phone that has the version before the one inside the Mac app.
    func connectOlderPhone(to state: AppState, onWifi: Bool) throws -> FakePhone {
        let phone = FakePhone()
        try phone.connect(to: state, hello: ["appVersion": bundledVersion - 1, "onWifi": onWifi])
        return phone
    }

    test("a phone with an older app gets the new one as soon as it connects") { state in
        let phone = try connectOlderPhone(to: state, onWifi: true)
        let offer = try phone.receive("app_update_offer")
        check("the version", offer.appVersion, expected: bundledVersion)
        check("the checksum", offer.sha256, expected: E2EESession.sha256Hex(bundledApp))
        check("the phone has the same bytes", try PhoneWifiStream(forFile: offer).receiveFile() == bundledApp,
              expected: true)
    }

    test("a phone with the same app or a newer one gets nothing") { state in
        let phone = FakePhone()
        for version in [bundledVersion, bundledVersion + 1] {
            try phone.connect(to: state, hello: ["appVersion": version, "onWifi": true])
            run(for: 0.2)
            check("offers to version \(version)", phone.messages("app_update_offer").count, expected: 0)
            try phone.vanish()
        }
    }

    test("on mobile data, the update waits until the phone is on Wi-Fi") { state in
        let phone = try connectOlderPhone(to: state, onWifi: false)
        run(for: 0.2)
        check("offers on mobile data", phone.messages("app_update_offer").count, expected: 0)
        phone.send(["type": "status", "onWifi": true])
        _ = try phone.receive("app_update_offer")
    }

    test("while the user of the phone decides about an update, it is not offered again") { state in
        let phone = try connectOlderPhone(to: state, onWifi: true)
        _ = try phone.receive("app_update_offer")
        phone.send(["type": "app_update_result", "ok": false, "error": "needs_confirmation"])
        phone.send(["type": "status", "onWifi": false])
        phone.send(["type": "status", "onWifi": true]) // the moment at which the Mac otherwise tries again
        run(for: 0.2)
        check("offers", phone.messages("app_update_offer").count, expected: 1)
    }

    test("an update that waits for the user of one phone does not hold up the next phone") { state in
        let phone = try connectOlderPhone(to: state, onWifi: true)
        _ = try phone.receive("app_update_offer")
        phone.send(["type": "app_update_result", "ok": false, "error": "needs_confirmation"])
        check("the window asks for attention", state.phoneUpdateNeedsAttention, expected: true)

        state.selectPhone("00-00-5e-00-53-02")
        try run(until: "the connection has ended") { !state.connectionState.isConnected }
        check("the window asks for attention when another phone is chosen", state.phoneUpdateNeedsAttention,
              expected: false)
        check("what it says about the update", state.phoneUpdateStatus, expected: "")
        state.resetPeerIdentityPin()
        _ = try connectOlderPhone(to: state, onWifi: true).receive("app_update_offer")
    }

    test("the reason why the phone cannot install the update stays in the window") { state in
        let phone = try connectOlderPhone(to: state, onWifi: true)
        let stream = try PhoneWifiStream(forFile: phone.receive("app_update_offer"))
        phone.send(["type": "app_update_result", "ok": false, "error": "install_permission"])
        let reason = state.phoneUpdateStatus
        check("the reason speaks of the permission", reason.contains("permission"), expected: true)
        stream.hangUp() // the transfer has failed as well, but that is no news
        run(for: 0.2)
        check("what is shown a moment later", state.phoneUpdateStatus, expected: reason)
    }
}
