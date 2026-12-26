import Foundation

// The list of recent calls (AppState+Calls.swift).

/// A call on the phone. Android lists it when it ends, but with the time it began.
private struct PhoneCall {
    let id: String
    let minutesAgo: Int64

    var beginning: Int64 { Date().millisecondsSince1970 - minutesAgo * 60_000 }
}

/// Answers the next request for the call log like the phone does: with the calls that began after the time in it.
private func answerCallLogRequest(at phone: FakePhone, with calls: [PhoneCall]) throws {
    let since = try phone.receive("call_log_request").ts ?? 0
    let list = calls.filter { $0.beginning > since }.map { call -> [String: Any] in
        ["id": call.id, "number": "+905550000001", "type": "incoming", "ts": call.beginning, "duration": 60]
    }
    phone.send(["type": "call_log_response", "calls": list, "ts": since])
}

func testCalls() {
    let longCall = PhoneCall(id: "long", minutesAgo: 60)
    let missedCall = PhoneCall(id: "missed", minutesAgo: 50) // while the user was on the long one
    let newCall = PhoneCall(id: "new", minutesAgo: 5)

    test("a long call is listed, although one that began later was listed before it") { state in
        let phone = try connectPhone(to: state)
        try answerCallLogRequest(at: phone, with: [missedCall])
        check("during the long call", state.callLog.map(\.id), expected: ["missed"])
        try phone.vanish()
        try phone.connect(to: state)
        try answerCallLogRequest(at: phone, with: [newCall, missedCall, longCall])
        check("after the next connection", state.callLog.map(\.id), expected: ["new", "missed", "long"])
    }

    test("the refresh button removes the calls that were deleted on the phone") { state in
        let phone = try connectPhone(to: state)
        try answerCallLogRequest(at: phone, with: [newCall, missedCall, longCall])
        state.requestCallLogRefresh()
        try answerCallLogRequest(at: phone, with: [newCall, longCall])
        check("the calls", state.callLog.map(\.id), expected: ["new", "long"])
    }
}
