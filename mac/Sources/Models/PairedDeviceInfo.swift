import Foundation

/// A device paired with this Mac in the system's Bluetooth settings.
struct PairedDeviceInfo: Identifiable, Hashable {
    let address: String
    let name: String
    /// Connected at the Bluetooth level; says nothing about a PocketBridge session.
    let isConnected: Bool

    var id: String { address }
}
