import Foundation

/// Values both devices must agree on. The phone's copy is in `Protocol.java`.
enum PocketBridgeConstants {
    /// The Bluetooth service the phone offers: a0a8e3e5-97e3-4ef7-b94e-2d44b8e2c6a0
    static let serviceUUIDBytes: [UInt8] = [
        0xa0, 0xa8, 0xe3, 0xe5,
        0x97, 0xe3,
        0x4e, 0xf7,
        0xb9, 0x4e,
        0x2d, 0x44, 0xb8, 0xe2, 0xc6, 0xa0
    ]
    static let protocolVersion = 4
    /// Largest JSON payload of one frame.
    static let maxFrameSize = 1_048_576
    /// File bytes per `file_chunk` message, counted before Base64 and encryption make them bigger.
    static let fileChunkBytes = 32_768
}
