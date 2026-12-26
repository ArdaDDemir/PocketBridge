import Foundation

extension BluetoothLink {

    /// How far the connection is. The text in a case is the phone's name, for `failed` the reason.
    enum ConnectionState: Equatable {
        case disconnected
        case queryingSDP(String)
        case connecting(String)
        case handshaking(String)
        case connected(String)
        case failed(String)

        var label: String {
            switch self {
            case .disconnected: return L("Not connected")
            case .queryingSDP(let name): return L("%@: service lookup…", name)
            case .connecting(let name): return L("%@: connecting…", name)
            case .handshaking(let name): return L("%@: encrypted handshake…", name)
            case .connected(let name): return L("Encrypted connection: %@", name)
            case .failed(let reason): return L("Error: %@", reason)
            }
        }

        /// For places that already show the phone's name: leaves it out while connected.
        var shortLabel: String {
            if case .connected = self { return L("Encrypted connection") }
            return label
        }

        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }

        var isAttemptRunning: Bool {
            switch self {
            case .queryingSDP, .connecting, .handshaking: return true
            case .disconnected, .connected, .failed: return false
            }
        }
    }
}
