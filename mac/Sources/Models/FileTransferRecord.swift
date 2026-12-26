import Foundation

/// One line of the transfer list: a file on its way to or from the phone, or one that has arrived.
struct FileTransferRecord: Identifiable, Equatable {
    let id: String
    let fileName: String
    let totalSize: Int
    var transferredBytes = 0
    let incoming: Bool
    var viaWifi: Bool
    var localURL: URL?
    var completed = false
    var failedReason: String?

    var progress: Double {
        guard totalSize > 0 else { return completed ? 1.0 : 0.0 }
        return min(1.0, Double(transferredBytes) / Double(totalSize))
    }
}
