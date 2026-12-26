import Foundation

// Without a connection, nothing may look as if it had worked.

func testNotConnected() {
    test("without a connection, the phone is not shown as ringing") { state in
        state.toggleFindPhone()
        check("the phone is shown as ringing", state.isFindingPhone, expected: false)
    }

    test("without a connection, the event log never claims that something was sent") { state in
        state.toggleFindPhone()
        state.sendMediaControl("next")
        state.sendHandoffURL("example.com")
        state.requestCameraPhoto()
        state.sendCallAction("dial", number: "+90 555 000 00 01")
        state.performNotificationAction(key: "chat", index: 0)
        state.replyToNotification(key: "chat", text: "On my way")
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        check("lines in the event log", state.logs.count, expected: 8)
        check("lines that do not say that the phone is missing",
              state.logs.filter { !$0.hasSuffix("Could not send: phone not connected.") }, expected: [])
    }

    test("without a connection, a message does not appear in its conversation") { state in
        state.sendSms(to: "+90 555 000 00 01", body: "On my way")
        check("messages", state.smsMessages.count, expected: 0)
    }

    test("a file that is chosen after the connection has ended appears in the list as not sent") { state in
        state.sendFile(at: try makeFile("unsent.txt", sampleBytes(10)))
        check("the files in the list", state.transfers.map(\.fileName), expected: ["unsent.txt"])
        check("the reason in the list", state.transfers.first?.failedReason, expected: "Phone not connected")
    }

    test("without a connection, a reply from the Notification Center comes back with its text") { state in
        state.replyFromNotificationCenter(key: "chat", text: "See you at eight")
        let notifications = FakeNotificationCenter.shared.notifications.map(\.content)
        check("the titles", notifications.map(\.title), expected: ["Reply not sent"])
        check("the texts", notifications.map(\.body), expected: ["See you at eight"])
    }
}
