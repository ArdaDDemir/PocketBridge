import Foundation

/// Turns messages into frames and back. A frame is a 4-byte big-endian length followed by that many
/// bytes of JSON.
///
/// Bluetooth delivers the frames in pieces of any size, so the codec keeps the unfinished rest between
/// calls. Not thread-safe: the link uses it on the main thread only.
final class FrameCodec {
    private var buffer = Data()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// nil when the message is larger than the other side accepts.
    func encode(_ message: WireMessage) -> Data? {
        guard let payload = try? encoder.encode(message),
              payload.count <= PocketBridgeConstants.maxFrameSize else {
            return nil
        }
        var lengthBE = UInt32(payload.count).bigEndian
        var framed = Data(bytes: &lengthBE, count: 4)
        framed.append(payload)
        return framed
    }

    /// The message without a length in front, as it goes into the encrypted envelope.
    func encodeJSON(_ message: WireMessage) -> Data? {
        try? encoder.encode(message)
    }

    func decodeJSON(_ data: Data) -> WireMessage? {
        try? decoder.decode(WireMessage.self, from: data)
    }

    /// Takes in the next piece of the stream and returns the messages it completes. A frame that is not
    /// a valid message is skipped; an impossible length means the stream is out of step, so everything
    /// received so far is dropped.
    func feed(_ chunk: Data) -> [WireMessage] {
        buffer.append(chunk)
        var messages: [WireMessage] = []
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            if length <= 0 || length > PocketBridgeConstants.maxFrameSize {
                buffer.removeAll()
                break
            }
            if buffer.count < 4 + length {
                break
            }
            let payload = buffer.subdata(in: 4..<(4 + length))
            buffer.removeSubrange(0..<(4 + length))
            if let message = decodeJSON(payload) {
                messages.append(message)
            }
        }
        return messages
    }

    func reset() {
        buffer.removeAll()
    }
}
