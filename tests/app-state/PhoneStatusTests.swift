import Foundation

// What the phone tells about itself, in `hello` and later in `status` (AppState+IncomingMessages.swift).

func testPhoneStatus() {
    test("a status changes only what it mentions") { state in
        let phone = FakePhone()
        try phone.connect(to: state, hello: ["deviceName": "Pixel", "battery": 81, "charging": true])
        phone.send(["type": "status", "battery": 80])
        check("the name of the phone", state.remoteDeviceName, expected: "Pixel")
        check("the battery level", state.batteryLevel, expected: 80)
        check("the battery is shown as charging", state.isCharging, expected: true)
    }

    test("the phone is shown as ringing until it says that it has stopped") { state in
        let phone = try connectPhone(to: state)
        state.toggleFindPhone()
        check("what the phone is asked to do", try phone.receive("find_phone").action, expected: "start")
        phone.send(["type": "status", "ringing": true])
        check("the phone is shown as ringing", state.isFindingPhone, expected: true)
        phone.send(["type": "status", "ringing": false]) // somebody has found it
        check("the phone is shown as ringing afterwards", state.isFindingPhone, expected: false)
    }

    test("a phone that is still ringing is shown as ringing after the next connection") { state in
        let phone = try connectPhone(to: state)
        state.toggleFindPhone()
        try phone.vanish()
        try phone.connect(to: state, hello: ["ringing": true])
        check("the phone is shown as ringing", state.isFindingPhone, expected: true)
    }
}
