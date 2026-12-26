import Foundation
import IOBluetooth

/// Sends frames over an RFCOMM channel, which takes at most one MTU per write: cuts them into pieces and
/// writes one piece at a time. Main thread only.
final class RFCOMMWriter {
    var onLog: ((String) -> Void)?

    private var waitingPieces: [Data] = []
    private var isWriting = false

    var waitingBytes: Int { waitingPieces.reduce(0) { $0 + $1.count } }

    func write(_ frame: Data, to channel: IOBluetoothRFCOMMChannel) {
        let pieceSize = max(64, Int(channel.getMTU()))
        var offset = 0
        while offset < frame.count {
            let end = min(offset + pieceSize, frame.count)
            waitingPieces.append(frame.subdata(in: offset..<end))
            offset = end
        }
        writeNextPiece(to: channel)
    }

    /// The channel's delegate calls this when macOS has finished a write, also after an error.
    func writeCompleted(on channel: IOBluetoothRFCOMMChannel?) {
        isWriting = false
        writeNextPiece(to: channel)
    }

    /// Drops everything that has not been written yet.
    func reset() {
        waitingPieces.removeAll()
        isWriting = false
    }

    private func writeNextPiece(to channel: IOBluetoothRFCOMMChannel?) {
        guard !isWriting, !waitingPieces.isEmpty, let channel = channel, channel.isOpen() else { return }
        let piece = waitingPieces.removeFirst()
        isWriting = true
        let status = piece.withUnsafeBytes { bytes -> IOReturn in
            guard let start = bytes.baseAddress else { return kIOReturnBadArgument }
            // writeAsync copies the bytes, so the pointer only has to be valid during this call.
            return channel.writeAsync(UnsafeMutableRawPointer(mutating: start), length: UInt16(bytes.count),
                                      refcon: nil)
        }
        if status != kIOReturnSuccess {
            isWriting = false
            onLog?("writeAsync failed (code \(status))")
        }
    }
}
