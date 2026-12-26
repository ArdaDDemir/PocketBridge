import Foundation

// Text messages (AppState+Messages.swift), and the one-time codes in them. tests/otp checks which codes are found.

/// The answer of the phone to a request for its newest messages.
private func listOfPhone(_ messages: [(id: String, body: String, minutesAgo: Int64)]) -> [String: Any?] {
    ["type": "sms_list_response", "ts": 0, "messages": messages.map { message -> [String: Any] in
        ["id": message.id, "address": "+905550000001", "body": message.body, "incoming": message.body != "On my way",
         "timestamp": Date().millisecondsSince1970 - message.minutesAgo * 60_000]
    }]
}

func testMessages() {
    test("a message is shown as being sent until the network has confirmed it") { state in
        let phone = try connectPhone(to: state)
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        check("the status at first", state.smsMessages.map(\.status), expected: ["sending"])

        let request = try phone.receive("sms_send")
        check("the number", request.address, expected: "+90 555 000 00 01")
        check("the text", request.body, expected: "On my way")
        phone.send(["type": "sms_send_result", "requestId": request.requestId, "state": "queued", "ok": true])
        check("the status while the network has it", state.smsMessages.map(\.status), expected: ["sending"])
        phone.send(["type": "sms_send_result", "requestId": request.requestId, "state": "sent", "ok": true])
        check("the status after the confirmation", state.smsMessages.map(\.status), expected: ["sent"])
    }

    test("a message that the network refuses is shown as failed, with the reason") { state in
        let phone = try connectPhone(to: state)
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        phone.send(["type": "sms_send_result", "requestId": try phone.receive("sms_send").requestId,
                    "state": "failed", "ok": false, "error": "No service"])
        check("the status", state.smsMessages.map(\.status), expected: ["failed"])
        check("the reason", state.smsMessages.map(\.statusDetail), expected: ["No service"])
    }

    test("messages from one number are one conversation, however the number is written") { state in
        let phone = try connectPhone(to: state)
        for address in ["+90 555 000 00 01", "0555 000 00 01", "5550000001", "+90 555 000 00 02"] {
            phone.send(["type": "sms_received", "address": address, "body": "Hello"])
        }
        check("messages in each conversation", state.conversations.map(\.messages.count).sorted(), expected: [1, 3])
    }

    test("a message that was sent from the Mac stays one message when the phone lists it too") { state in
        let phone = try connectPhone(to: state)
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        phone.send(["type": "sms_send_result", "requestId": try phone.receive("sms_send").requestId,
                    "state": "sent", "ok": true])
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 0)]))
        check("the messages", state.smsMessages.map(\.id), expected: ["101"])
    }

    test("a message that arrives by itself after the phone has listed it is shown once") { state in
        let phone = try connectPhone(to: state)
        phone.send(listOfPhone([("101", "Hello", minutesAgo: 0)]))
        phone.send(["type": "sms_received", "address": "+905550000001", "body": "Hello"])
        phone.send(listOfPhone([("101", "Hello", minutesAgo: 0)]))
        check("the messages", state.smsMessages.map(\.id), expected: ["101"])
    }

    test("a message whose confirmation got lost is shown once after the next connection") { state in
        let phone = try connectPhone(to: state)
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        _ = try phone.receive("sms_send")
        try phone.vanish()
        try phone.connect(to: state)
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 0)]))
        check("the messages", state.smsMessages.map(\.id), expected: ["101"])
    }

    test("a message without a confirmation is not taken for an earlier one with the same words") { state in
        let phone = try connectPhone(to: state)
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 1)]))
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 1)]))
        check("next to one that the Mac knew before", state.smsMessages.map(\.status), expected: ["sending", nil])
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 1), ("100", "On my way", minutesAgo: 180)]))
        check("next to one from this morning", state.smsMessages.map(\.status), expected: ["sending", nil, nil])
        phone.send(listOfPhone([("102", "On my way", minutesAgo: 0), ("101", "On my way", minutesAgo: 1),
                                ("100", "On my way", minutesAgo: 180)]))
        check("when the phone has sent it as well", state.smsMessages.map(\.id), expected: ["102", "101", "100"])
    }

    test("of two messages with the same words, the one without a confirmation keeps its note") { state in
        let phone = try connectPhone(to: state)
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        _ = try phone.receive("sms_send")
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        phone.send(["type": "sms_send_result", "requestId": try phone.receive("sms_send").requestId,
                    "state": "sent", "ok": true])
        // The clock of this phone is a minute behind, so the time says nothing about which of the two it is.
        phone.send(listOfPhone([("101", "On my way", minutesAgo: 1)]))
        check("the messages", state.smsMessages.map(\.status), expected: ["sending", nil])
    }

    test("a message that was deleted on the phone goes away, and those before the list stay") { state in
        let phone = try connectPhone(to: state)
        phone.send(listOfPhone([("1", "Old", minutesAgo: 90), ("2", "Deleted later", minutesAgo: 60),
                                ("3", "New", minutesAgo: 30)]))
        // The phone lists only its newest messages. So nothing is known about the first one.
        phone.send(listOfPhone([("3", "New", minutesAgo: 30), ("4", "Before it", minutesAgo: 70)]))
        check("the messages", state.smsMessages.map(\.id), expected: ["3", "4", "1"])
    }

    test("a picture stays when the phone leaves it out of a later list") { state in
        let phone = try connectPhone(to: state)
        let picture = sampleBytes(100).base64EncodedString()
        let message: [String: Any] = ["id": "mms-7", "address": "+905550000001", "body": "Look", "incoming": true,
                                      "timestamp": Date().millisecondsSince1970, "imageBase64": picture]
        phone.send(["type": "sms_list_response", "ts": 0, "messages": [message]])
        // With many pictures, the list would be too long for one frame.
        let withoutPicture = message.filter { $0.key != "imageBase64" }
        phone.send(["type": "sms_list_response", "ts": 0, "messages": [withoutPicture], "omittedPreviews": 1])
        check("the picture is still there", state.smsMessages.map { $0.imageBase64 == picture }, expected: [true])
    }

    test("without the permission to read messages, the Mac says so and keeps those it has") { state in
        let phone = try connectPhone(to: state)
        phone.send(listOfPhone([("1", "Hello", minutesAgo: 5)]))
        phone.send(["type": "sms_list_response", "error": "permission"])
        check("the permission is shown as missing", state.smsPermissionMissing, expected: true)
        check("the messages", state.smsMessages.map(\.id), expected: ["1"])
        phone.send(listOfPhone([("1", "Hello", minutesAgo: 5)]))
        check("the permission is shown as missing afterwards", state.smsPermissionMissing, expected: false)
    }

    test("a message gets no notification of its own when the phone sends the one of its messages app") { state in
        let phone = try connectPhone(to: state)
        let message: [String: Any?] = ["type": "sms_received", "address": "+90 555 000 00 01", "body": "Hello"]
        phone.send(message.merging(["announced": true]) { $1 })
        check("notifications", FakeNotificationCenter.shared.notifications.count, expected: 0)
        phone.send(message)
        check("notifications when the phone cannot send that one", FakeNotificationCenter.shared.notifications.count,
              expected: 1)
    }

    test("a one-time code is offered to the user, but stays out of the event log") { state in
        let phone = try connectPhone(to: state)
        phone.send(["type": "sms_received", "address": "MYBANK", "body": "Your verification code is 482910"])
        check("the code from the message", state.lastOtp?.code, expected: "482910")
        phone.send(["type": "notification_posted", "key": "mail", "packageName": "com.example.mail", "appName": "Mail",
                    "title": "New sign-in", "text": "731904 is your verification code"])
        check("the code from the notification", state.lastOtp?.code, expected: "731904")
        phone.send(["type": "notification_posted", "key": "bank", "packageName": "com.example.bank", "appName": "Bank",
                    "title": "640152 is your verification code"])
        check("the code from the title", state.lastOtp?.code, expected: "640152")
        check("codes in the event log", ["482910", "731904", "640152"].filter(state.hasLogged), expected: [])
    }

    test("a one-time code that comes as a message and as a notification alerts only once") { state in
        let phone = try connectPhone(to: state)
        let text = "Your verification code is 482910"
        phone.send(["type": "sms_received", "address": "MYBANK", "body": text, "announced": true])
        phone.send(["type": "notification_posted", "key": "sms", "packageName": "com.example.messages",
                    "appName": "Messages", "title": "MYBANK", "text": text])
        check("the alerts", FakeNotificationCenter.shared.alerts.map(\.content.title),
              expected: ["Verification code: 482910", "Messages — MYBANK"])
    }
}
