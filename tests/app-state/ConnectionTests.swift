import AppKit
import IOBluetooth

// Connecting: the encrypted session, and which phone the Mac trusts. The encryption itself is tested in tests/interop,
// against the classes of the real phone app.

/// A phone in the Bluetooth settings of the Mac, on which PocketBridge does not run.
private final class PairedPhone: IOBluetoothDevice {
    /// Keeps every phone until the program ends, for the same reason as `FakeChannel`.
    private static var allPhones: [PairedPhone] = []
    private var address = ""

    static func make(address: String) -> PairedPhone {
        let phone = PairedPhone()
        phone.address = address
        allPhones.append(phone)
        return phone
    }

    override var addressString: String! { address }
    /// The answer comes when a test calls `sdpQueryComplete`.
    override func performSDPQuery(_ target: Any!) -> IOReturn { kIOReturnSuccess }
    override func getServiceRecord(for uuid: IOBluetoothSDPUUID!) -> IOBluetoothSDPServiceRecord! { nil }
}

func testConnecting() {
    test("after the key exchange, everything the Mac sends is encrypted") { state in
        let phone = try connectPhone(to: state)
        _ = try phone.receive("contacts_request")
        check("the first frame", phone.frameTypes.first, expected: "key_exchange")
        check("the types of all others", Set(phone.frameTypes.dropFirst()), expected: ["enc"])
    }

    test("the Mac and the phone show the same safety code") { state in
        let phone = try connectPhone(to: state)
        check("the session is shown as encrypted", state.e2eeEstablished, expected: true)
        check("the safety code", state.e2eeSafetyCode, expected: phone.safetyCode)
    }

    test("a late answer about the phone that was chosen before does not count for the one chosen now") { _ in
        let earlierPhone = PairedPhone.make(address: "00-00-5e-00-53-01")
        let phone = PairedPhone.make(address: "00-00-5e-00-53-02")
        let lookup = ServiceLookup()
        lookup.start(on: earlierPhone)
        lookup.cancel()
        lookup.start(on: phone)
        lookup.sdpQueryComplete(earlierPhone, status: kIOReturnError)
        run(for: 0.1)
        check("the Mac still waits for the phone chosen now", lookup.isRunning, expected: true)
        lookup.sdpQueryComplete(phone, status: kIOReturnError)
        try run(until: "the answer about that phone ends the lookup") { !lookup.isRunning }
    }

    test("the connection is closed at once, because nothing can wait when the app quits") { state in
        let phone = try connectPhone(to: state)
        state.disconnect()
        check("the phone is connected", phone.isConnected, expected: false)
    }

    test("choosing another phone ends what goes on with the earlier one, and forgets what is known about it") { state in
        let phone = FakePhone()
        try phone.connect(to: state, hello: ["deviceName": "Pixel", "appVersion": 20, "battery": 81])
        state.handsFree.onStatusChanged?(true, false, "connected") // for a real link, macOS needs a real phone
        state.selectPhone("00-00-5e-00-53-02")
        try run(until: "the connection has ended") { !state.connectionState.isConnected }
        check("calls go through the Mac", state.hfpConnected, expected: false)
        check("the name", state.remoteDeviceName, expected: "")
        check("the version of the phone app", state.phoneAppVersion, expected: nil)
        check("the battery level", state.batteryLevel, expected: nil)
    }

    test("a phone that is busy sending a long file is not taken for a lost one") { _ in
        let keepAlive = KeepAlive(pongTimeout: 1)
        var isLost = false
        keepAlive.onNoAnswer = { isLost = true }
        keepAlive.start() // sends a ping, whose answer now waits behind the file
        var lastMessage = Date()
        var longestSilence: TimeInterval = 0
        for _ in 1...15 {
            run(for: 0.1)
            keepAlive.messageReceived()
            longestSilence = max(longestSilence, Date().timeIntervalSince(lastMessage))
            lastMessage = Date()
        }
        // On a very busy computer, one of these steps can take longer than the timeout. That is a real silence.
        if longestSilence < keepAlive.pongTimeout {
            check("the phone counts as lost during the file", isLost, expected: false)
        }
        try run(until: "a phone that sends nothing any more counts as lost") { isLost }
    }

    test("the Mac goes on asking whether the phone is there while the dialog for choosing files is open") { _ in
        _ = NSApplication.shared // without it, the run loop does not know the mode of dialogs
        let keepAlive = KeepAlive(pingInterval: 0.1)
        defer { keepAlive.stop() }
        var pings = 0
        keepAlive.sendPing = { _ in pings += 1 }
        keepAlive.start() // sends the first ping
        try run(until: "a second ping is sent", mode: .modalPanel) { pings > 1 }
    }

    test("a message that is not encrypted is ignored") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "status", "battery": 81])
        var forged = WireMessage(type: "status")
        forged.battery = 5
        phone.sendUnencrypted(forged)
        phone.send(["type": "status", "charging": true])
        check("the message after it has arrived", state.isCharging, expected: true)
        check("the battery level", state.batteryLevel, expected: 81)
    }

    test("a message before the key exchange ends the connection") { state in
        let phone = FakePhone()
        var status = WireMessage(type: "status")
        status.battery = 81
        phone.messageBeforeKeyExchange = status
        try phone.connect(to: state)
        check("the phone is connected", state.connectionState.isConnected, expected: false)
        check("the battery level", state.batteryLevel, expected: nil)
    }

    test("a frame with an impossible length is dropped, and does not hold up the next one") { _ in
        let codec = FrameCodec()
        let length = withUnsafeBytes(of: UInt32(PocketBridgeConstants.maxFrameSize + 1).bigEndian) { Data($0) }
        check("messages in it", codec.feed(length).count, expected: 0)
        guard let frame = codec.encode(WireMessage(type: "ping")) else { return fail("no frame") }
        check("the next message", codec.feed(frame).map(\.type), expected: ["ping"])
    }

    test("a packet that cannot be decrypted ends the connection") { state in
        let phone = try connectPhone(to: state)
        phone.sendUnencrypted(.encrypted(seq: 1000, ct: sampleBytes(64).base64EncodedString()))
        try run(until: "the connection has ended") { !state.connectionState.isConnected }
    }

    test("the phone is remembered, also after a restart of the app") { state in
        let phone = try connectPhone(to: state)
        check("the identity in the Security tab", state.peerIdentityFingerprint, expected: phone.fingerprint)
        try phone.vanish()

        let restartedApp = makeState()
        try phone.connect(to: restartedApp)
        check("the phone is welcome", restartedApp.connectionState.isConnected, expected: true)
        try run(until: "the event log says that it is the known phone") { restartedApp.hasLogged("(MATCHED)") }
    }

    test("another phone gets nothing but a refusal, and the warning about it stays") { state in
        try connectPhone(to: state).vanish()
        let otherPhone = FakePhone()
        try otherPhone.connect(to: state)
        check("messages to the other phone", otherPhone.received.count, expected: 0)
        try run(until: "a warning is shown") { state.connectionState.label.contains("Security warning") }
        let warning = state.connectionState
        run(for: 0.3)
        check("what is shown a moment later", state.connectionState, expected: warning)
    }

    test("another phone is welcome after the user has reset the pinned identity") { state in
        try connectPhone(to: state).vanish()
        state.resetPeerIdentityPin()
        let newPhone = try connectPhone(to: state)
        check("the identity in the Security tab", state.peerIdentityFingerprint, expected: newPhone.fingerprint)
    }
}
