import Foundation

// Measures the receive path of the Mac. receive_path.sh compiles and starts it, and says why it exists.

let mac = E2EESession()
let phone = try PhoneSession(macPublicKeyBase64: mac.localPublicKeyBase64, macNonceBase64: mac.localNonceBase64)
try mac.establish(peerPublicKeyBase64: phone.publicKeyBase64, peerNonceBase64: phone.nonceBase64)
let phoneCodec = FrameCodec()
let macCodec = FrameCodec()

/// Sends one message from the phone to the Mac, with the same steps on the Mac as in BluetoothLink. The phone's
/// half is part of the measured time, so the real cost on the Mac is even lower.
func roundTrip(_ message: WireMessage) throws -> WireMessage? {
    guard let plaintext = phoneCodec.encodeJSON(message) else { fatalError("the message cannot be encoded") }
    let packet = try phone.encrypt(plaintext)
    guard let frame = phoneCodec.encode(.encrypted(seq: packet.seq, ct: packet.ctBase64)) else {
        fatalError("the frame cannot be encoded")
    }

    let received = macCodec.feed(frame)
    guard received.count == 1, received[0].type == "enc", let seq = received[0].seq, let ct = received[0].ct else {
        fatalError("expected one encrypted frame, got \(received.count) frames")
    }
    return macCodec.decodeJSON(try mac.decrypt(seq: seq, ctBase64: ct))
}

/// Repeats the action and prints its average and its longest duration.
func measure(_ what: String, iterations: Int, _ action: () throws -> Void) rethrows {
    for _ in 0..<2 { try action() } // the first runs are slower and do not count
    var total: UInt64 = 0
    var longest: UInt64 = 0
    for _ in 0..<iterations {
        let start = DispatchTime.now().uptimeNanoseconds
        try action()
        let duration = DispatchTime.now().uptimeNanoseconds - start
        total += duration
        longest = max(longest, duration)
    }
    print(String(format: "average %5.0f us, slowest %5.0f us  %@",
                 Double(total) / Double(iterations) / 1000, Double(longest) / 1000, what))
}

// The chunk size of a transfer over Bluetooth.
let chunk = Data((0..<PocketBridgeConstants.fileChunkBytes).map { _ in UInt8.random(in: 0...255) })
let chunkMessage = WireMessage.fileChunk(transferId: UUID().uuidString, index: 1,
                                         dataBase64: chunk.base64EncodedString())
try measure("32 KB chunk of a file", iterations: 2000) {
    guard let message = try roundTrip(chunkMessage), Data(base64Encoded: message.dataBase64 ?? "") == chunk else {
        fatalError("the chunk did not arrive")
    }
}

// Large answers, which come once per request. They stay below the size limit of a frame.
var smsMessage = WireMessage(type: "sms_list_response")
smsMessage.messages = (0..<4).map { number in
    SmsItem(id: "m\(number)", address: "555000\(number)", contactName: nil, body: String(repeating: "a", count: 300),
            timestamp: 1_700_000_000_000 + Int64(number), incoming: true,
            imageBase64: String(repeating: "Q", count: 96 * 1024))
}
try measure("list of messages with 4 photo previews (~420 KB)", iterations: 30) {
    guard try roundTrip(smsMessage)?.messages?.count == 4 else { fatalError("the messages did not arrive") }
}

var contactsMessage = WireMessage(type: "contacts_response")
contactsMessage.contacts = (0..<1500).map { number in
    ContactItem(name: "Kişi \(number) Adı Soyadı", number: "+90 532 000 00 \(number % 100)")
}
try measure("1500 contacts (~100 KB)", iterations: 100) {
    guard try roundTrip(contactsMessage)?.contacts?.count == 1500 else { fatalError("the contacts did not arrive") }
}

let smallMessage = WireMessage(type: "status")
try measure("small message (status)", iterations: 5000) { _ = try roundTrip(smallMessage) }
