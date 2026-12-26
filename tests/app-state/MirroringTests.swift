import Foundation

// Mirroring the phone's screen (AppState+ScreenMirroring.swift, ScreenMirrorReceiver.swift). These tests are about the
// connection: the "pictures" that the phone sends here are no video, and the app draws nothing.

private let picture = Data("a picture of the screen".utf8)

/// Starts mirroring and lets the phone send its first picture.
private func startMirroring(_ state: AppState, with phone: FakePhone) throws
    -> (request: WireMessage, stream: PhoneWifiStream) {
    state.startMirroring()
    let request = try phone.receive("mirror_start_request")
    let stream = try PhoneWifiStream(forScreen: request, firstFrame: 1)
    try stream.send(picture)
    try run(until: "mirroring is live") { state.screenMirror.phase == .live }
    return (request, stream)
}

func testMirroring() {
    test("mirroring waits for the phone, and is live with the first picture") { state in
        let phone = try connectPhone(to: state)
        state.startMirroring()
        check("the phase before the phone has answered", state.screenMirror.phase, expected: .waiting)
        let stream = try PhoneWifiStream(forScreen: phone.receive("mirror_start_request"), firstFrame: 1)
        try stream.send(picture)
        try run(until: "mirroring is live") { state.screenMirror.phase == .live }
    }

    test("when mirroring is ended on the phone, the Mac says so") { state in
        let phone = try connectPhone(to: state)
        try startMirroring(state, with: phone).stream.sendEnd()
        try run(until: "mirroring has ended") { state.screenMirror.phase != .live }
        check("the phase", state.screenMirror.phase, expected: .off(reason: "Mirroring was ended on the phone."))
    }

    test("mirroring goes on when the phone comes back after a lost connection") { state in
        let phone = try connectPhone(to: state)
        let (request, stream) = try startMirroring(state, with: phone)
        stream.hangUp()
        try run(until: "the Mac waits for the phone to come back") { state.screenMirror.phase == .reconnecting }
        try PhoneWifiStream(forScreen: request, firstFrame: 2).send(picture)
        try run(until: "mirroring is live again") { state.screenMirror.phase == .live }
    }

    test("a stream that starts with an old number is refused, because it may be a recording") { state in
        let phone = try connectPhone(to: state)
        let (request, stream) = try startMirroring(state, with: phone)
        stream.hangUp()
        try run(until: "the Mac waits for the phone to come back") { state.screenMirror.phase == .reconnecting }
        let recording = try PhoneWifiStream(forScreen: request, firstFrame: 1)
        try? recording.send(picture) // fails if the Mac has already hung up
        try run(until: "the event log warns about it") { state.hasLogged("SECURITY: rewound stream sequence rejected") }
        check("the phase", state.screenMirror.phase, expected: .reconnecting)
    }

    test("mirroring can be stopped on the Mac") { state in
        let phone = try connectPhone(to: state)
        _ = try startMirroring(state, with: phone)
        state.stopMirroring()
        _ = try phone.receive("mirror_stop")
        run(for: 0.2) // the stream ends in the background, which must not look like a lost connection
        check("the phase", state.screenMirror.phase, expected: .off(reason: nil))
    }

    test("mirroring can be started again right after it was stopped") { state in
        let phone = try connectPhone(to: state)
        _ = try startMirroring(state, with: phone)
        state.stopMirroring()
        state.startMirroring()
        run(for: 0.2) // the end of the first stream must not change the second session
        check("the phase of the second session", state.screenMirror.phase, expected: .waiting)
        let stream = try PhoneWifiStream(forScreen: phone.receive("mirror_start_request"), firstFrame: 1)
        try stream.send(picture)
        try run(until: "mirroring is live again") { state.screenMirror.phase == .live }
    }
}
