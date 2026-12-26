import Foundation

// Notifications from the phone, and the filter that decides which apps may send them (AppState+Notifications.swift).

func testNotifications() {
    let shopMessage: [String: Any?] = ["type": "notification_posted", "key": "sale", "packageName": "com.example.shop",
                                       "appName": "Shop", "title": "Sale", "text": "Everything must go"]

    test("a notification appears on the Mac, and goes away with the one on the phone") { state in
        let phone = try connectPhone(to: state)
        let notificationCenter = FakeNotificationCenter.shared
        phone.send(shopMessage)
        check("in the window", state.notifications.map(\.title), expected: ["Sale"])
        check("in the Notification Center", notificationCenter.notifications.map(\.content.title),
              expected: ["Shop — Sale"])
        phone.send(["type": "notification_removed", "key": "sale"])
        check("in the window afterwards", state.notifications.count, expected: 0)
        check("in the Notification Center afterwards", notificationCenter.notifications.count, expected: 0)
    }

    test("an unsent reply stays with an updated notification, but not with a new one") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        let key = state.notifications[0].key
        state.replyDrafts[key] = "I am on my"
        phone.send(shopMessage.merging(["text": "Your order is here"]) { $1 })
        check("the text after an update", state.replyDrafts[key], expected: "I am on my")
        phone.send(["type": "notification_removed", "key": key])
        phone.send(shopMessage)
        check("the text for a new notification with the same key", state.replyDrafts[key], expected: nil)
    }

    test("a notification that its app only updates makes no second sound") { state in
        let phone = try connectPhone(to: state)
        for progress in ["10 %", "20 %"] {
            phone.send(["type": "notification_posted", "key": "upload", "packageName": "com.example.drive",
                        "appName": "Drive", "title": "Upload", "text": progress, "alertOnce": true])
            let shown = FakeNotificationCenter.shared.notifications.map(\.content)
            check("in the Notification Center", shown.map(\.body), expected: [progress])
            check("\(progress) makes a sound", shown.map { $0.sound != nil }, expected: [progress == "10 %"])
        }
    }

    test("what was read on the phone while it was away goes away with the next connection") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        phone.send(shopMessage.merging(["key": "coupon", "title": "Coupon"]) { $1 })
        try phone.vanish()
        try phone.connect(to: state)
        phone.send(["type": "notifications_active", "keys": ["coupon", "new on the phone"]])
        check("in the window", state.notifications.map(\.title), expected: ["Coupon"])
        check("in the Notification Center", FakeNotificationCenter.shared.notifications.map(\.content.title),
              expected: ["Shop — Coupon"])
    }

    test("what was read on the phone goes away also after a restart of the app") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        phone.send(shopMessage.merging(["key": "coupon", "title": "Coupon"]) { $1 })
        phone.send(["type": "sms_received", "address": "+90 555 000 00 01", "contactName": "Ayşe", "body": "Hello"])
        try phone.vanish()

        let restartedApp = makeState()
        try phone.connect(to: restartedApp)
        phone.send(["type": "notifications_active", "keys": ["coupon"]])
        check("in the Notification Center", FakeNotificationCenter.shared.notifications.map(\.content.title),
              expected: ["Shop — Coupon", "SMS — Ayşe"])
    }

    test("the newest hundred notifications stay, in the window and in the Notification Center") { state in
        let phone = try connectPhone(to: state)
        for number in 1...101 {
            phone.send(shopMessage.merging(["key": "\(number)", "title": "No. \(number)"]) { $1 })
            if number == 1 { state.replyDrafts["1"] = "I am on my" }
        }
        check("in the window", state.notifications.count, expected: 100)
        let shown = FakeNotificationCenter.shared.notifications.map(\.content.title)
        check("in the Notification Center", shown.count, expected: 100)
        check("the oldest there", shown.first, expected: "Shop — No. 2")
        check("texts for notifications that are gone", state.replyDrafts, expected: [:])
    }

    test("messages and notifications of the earlier phone go away when another one connects") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        phone.send(["type": "sms_received", "address": "+90 555 000 00 01", "contactName": "Ayşe", "body": "Hello"])
        try phone.vanish()

        state.resetPeerIdentityPin()
        _ = try connectPhone(to: state)
        check("notifications in the window", state.notifications.count, expected: 0)
        check("messages in the window", state.smsMessages.count, expected: 0)
        check("in the Notification Center", FakeNotificationCenter.shared.notifications.map(\.content.title),
              expected: [])
    }

    test("a reply, a click on a button and a dismissal reach the phone with the right notification") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        state.replyToNotification(key: "sale", text: " Until when? ")
        let reply = try phone.receive("notification_reply")
        check("the answered notification", reply.key, expected: "sale")
        check("the answer", reply.text, expected: "Until when?")
        state.performNotificationAction(key: "sale", index: 1)
        let action = try phone.receive("notification_action")
        check("the notification with the button", action.key, expected: "sale")
        check("the button", action.index, expected: 1)
        state.dismissNotification(key: "sale")
        check("the dismissed notification", try phone.receive("notification_dismiss").key, expected: "sale")
    }

    test("a reply to a text message in the Notification Center becomes a text message") { state in
        let phone = try connectPhone(to: state)
        state.replyFromNotificationCenter(key: "sms:+90 555 000 00 01", text: "On my way")
        let request = try phone.receive("sms_send")
        check("the number", request.address, expected: "+90 555 000 00 01")
        check("the text", request.body, expected: "On my way")
    }

    test("nothing of a blocked app, and nothing during do not disturb, gets into the Notification Center") { state in
        let phone = try connectPhone(to: state)
        state.togglePackageBlocked("com.example.shop")
        phone.send(shopMessage) // was already on its way when the user clicked
        check("of a blocked app", FakeNotificationCenter.shared.notifications.count, expected: 0)
        state.togglePackageBlocked("com.example.shop")
        state.dndEnabled = true
        phone.send(shopMessage.merging(["key": "coupon"]) { $1 })
        check("during do not disturb", FakeNotificationCenter.shared.notifications.count, expected: 0)
    }

    test("a reply that the phone cannot deliver comes back with its text") { state in
        let phone = try connectPhone(to: state)
        state.replyFromNotificationCenter(key: "chat", text: "See you at eight")
        let reply = try phone.receive("notification_reply")
        phone.send(["type": "notification_reply_failed", "key": reply.key, "text": reply.text])
        let notifications = FakeNotificationCenter.shared.notifications.map(\.content)
        check("the titles", notifications.map(\.title), expected: ["Reply not sent"])
        check("the texts", notifications.map(\.body), expected: ["See you at eight"])
    }

    test("a blocked app is still in the filter after a restart, and can be allowed again") { state in
        let phone = try connectPhone(to: state)
        phone.send(shopMessage)
        state.togglePackageBlocked("com.example.shop")

        let restartedApp = makeState()
        check("the blocked apps", restartedApp.blockedPackages, expected: ["com.example.shop"])
        check("the names in the filter", restartedApp.knownApps.map(\.appName), expected: ["Shop"])
        restartedApp.togglePackageBlocked("com.example.shop")
        check("the blocked apps in the end", restartedApp.blockedPackages, expected: [])
    }

    test("the phone learns which apps are blocked, at once and with every connection") { state in
        let phone = try connectPhone(to: state)
        check("blocked at first", try phone.receive("notif_filter_sync").blockedPackages, expected: [])
        state.togglePackageBlocked("com.example.shop")
        check("blocked after the click", try phone.receive("notif_filter_sync").blockedPackages,
              expected: ["com.example.shop"])
        try phone.vanish()
        try phone.connect(to: state)
        check("blocked after the next connection", try phone.receive("notif_filter_sync").blockedPackages,
              expected: ["com.example.shop"])
    }
}
