import AppKit
import Foundation
import UniformTypeIdentifiers

// Files from the Mac to the phone, and the list of transfers. Files from the phone: see
// AppState+IncomingFiles.swift.
//
// Small files travel as chunks inside the encrypted Bluetooth channel. From 512 KB on, both sides try
// an encrypted stream over the local Wi-Fi network first and fall back to Bluetooth when the other
// device cannot be reached there.
//
// When there are many files, most of them wait for their turn: over Bluetooth they go one after the other,
// over Wi-Fi four at a time.

/// A file that is sent to the phone, or waits for its turn.
struct OutgoingFile {
    let transferId = UUID().uuidString
    let url: URL
    let mimeType: String
    let size: Int
    /// "file" (saved in Downloads on the phone) or "clipboard" (put on the phone's clipboard).
    let purpose: String

    var name: String { url.lastPathComponent }
    /// Clipboard images do not appear in the transfer list.
    var isListed: Bool { purpose == "file" }
    /// A clipboard image does not wait behind files. Minutes later, it would replace what was copied since.
    var waitsForItsTurn: Bool { purpose == "file" }

    private let pasteboardCount = NSPasteboard.general.changeCount
    /// A clipboard image is outdated as soon as something else is copied, on either device.
    var isOutdated: Bool { purpose == "clipboard" && NSPasteboard.general.changeCount != pasteboardCount }

    /// Called when the file is sent, or given up. The file of a clipboard image was only made for that.
    func deleteIfTemporary() {
        if purpose == "clipboard" { try? FileManager.default.removeItem(at: url) }
    }
}

private struct ConnectionLostError: LocalizedError {
    var errorDescription: String? { L("Bluetooth connection lost") }
}

extension AppState {

    /// Largest single file that travels over Bluetooth (same limit as in the phone app).
    static let maxBluetoothFileBytes = 25 * 1024 * 1024
    /// What the transfer list says when a larger one finds no way over Wi-Fi.
    static var tooLargeForBluetooth: String { L("Files over 25 MB need both devices on the same Wi-Fi network.") }
    /// From this size on, the Mac tries the Wi-Fi stream first.
    private static let wifiPreferredMinBytes = 512 * 1024
    /// So many files go over Wi-Fi at the same time. Each of them needs three open files or connections, and macOS
    /// lets an app have no more than 256.
    private static let maxFilesOnWifi = 4
    /// The next chunk of a file has to wait while Bluetooth still has more than this to send.
    private static let maxUnsentBluetoothBytes = 64 * 1024

    // MARK: Sending

    /// "Send File" in the menu bar and window: asks for files and sends each of them.
    func pickAndSendFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Send to Phone")
        if panel.runModal() == .OK {
            for url in panel.urls {
                sendFile(at: url)
            }
        }
    }

    /// Sends one file to the phone.
    /// - Parameter purpose: "file" (saved in Downloads on the phone, listed in transfers) or
    ///   "clipboard" (put on the phone clipboard, not listed).
    func sendFile(at url: URL, purpose: String = "file", mimeOverride: String? = nil) {
        let mimeType = mimeOverride ?? UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
        let file = OutgoingFile(url: url, mimeType: mimeType ?? "application/octet-stream",
                                size: Self.fileSize(at: url) ?? 0, purpose: purpose)
        if file.isListed {
            transfers.insert(FileTransferRecord(id: file.transferId, fileName: file.name, totalSize: file.size,
                                                incoming: false, viaWifi: false, localURL: url), at: 0)
        }
        if let problem = reasonNotToSend(url) {
            sendFailed(file, problem)
        } else if file.size < Self.wifiPreferredMinBytes {
            sendFileOverBluetooth(file)
        } else if file.waitsForItsTurn {
            filesWaitingForWifi.append(file)
            sendNextFilesOverWifi()
        } else {
            sendFileOverWifi(file)
        }
    }

    /// Sends the waiting files that there is room for.
    private func sendNextFilesOverWifi() {
        while filesOnWifi < Self.maxFilesOnWifi, !filesWaitingForWifi.isEmpty {
            sendFileOverWifi(filesWaitingForWifi.removeFirst())
        }
    }

    /// Offers the file to the phone as an encrypted stream over the local Wi-Fi network, which is much faster than
    /// Bluetooth and has no size limit. If the phone cannot be reached there, wifiSendEnded falls back to Bluetooth.
    private func sendFileOverWifi(_ file: OutgoingFile) {
        guard let offer = startWifiSend(file) else {
            // The Mac is not on a local network.
            sendFileOverBluetooth(file)
            return
        }
        filesOnWifi += 1
        updateTransfer(file.transferId) { $0.viaWifi = true }
        if file.isListed {
            appendLog("[Wi-Fi transfer] Encrypted offer sent: \(file.name) (\(Self.formatBytes(file.size)))")
        }
        bluetooth.send(.wifiFileOffer(
            transferId: offer.transferId,
            direction: "download",
            host: offer.host,
            port: offer.port,
            keyBase64: offer.keyBase64,
            fileName: file.name,
            mimeType: file.mimeType,
            totalSize: file.size,
            purpose: file.purpose
        ))
    }

    /// Starts the Wi-Fi sender and follows its progress. Returns nil when the Mac has no local
    /// network to serve on.
    private func startWifiSend(_ file: OutgoingFile) -> WifiFileTransferServer.Offer? {
        WifiFileTransferServer.startSendServer(
            fileURL: file.url,
            transferId: file.transferId,
            onProgress: { [weak self] sentBytes in
                DispatchQueue.main.async {
                    self?.updateTransfer(file.transferId) { $0.transferredBytes = sentBytes }
                }
            },
            onComplete: { [weak self] result in
                DispatchQueue.main.async { self?.wifiSendEnded(file, result) }
            }
        )
    }

    private func wifiSendEnded(_ file: OutgoingFile, _ result: Result<Int, Error>) {
        switch result {
        case .success(let sentBytes):
            updateTransfer(file.transferId) {
                $0.transferredBytes = sentBytes
                $0.completed = true
            }
            appendLog("[Wi-Fi transfer] Sent: \(file.name) (\(Self.formatBytes(sentBytes)))")
            file.deleteIfTemporary()
        case .failure where file.isOutdated:
            appendLog("[Clipboard] The image did not reach the phone over Wi-Fi, and something newer was copied since.")
            file.deleteIfTemporary()
        case .failure(let error) where file.size <= Self.maxBluetoothFileBytes:
            // It can still make it over Bluetooth; a larger file cannot.
            appendLog("[Wi-Fi transfer] Unreachable (\(error.localizedDescription)); falling back to Bluetooth…")
            sendFileOverBluetooth(file)
        case .failure(let error):
            appendLog("[Wi-Fi transfer] Error: \(error.localizedDescription)")
            // If the phone has fetched a part of the file, the two are in the same network.
            let hasStarted = transfers.contains { $0.id == file.transferId && $0.transferredBytes > 0 }
            let reason = hasStarted ? Self.reasonForUser(error) : Self.tooLargeForBluetooth
            sendFailed(file, connectionState.isConnected ? reason : L("Bluetooth connection lost"))
        }
        filesOnWifi -= 1
        sendNextFilesOverWifi()
    }

    /// Streams the file in chunks through the encrypted Bluetooth channel, after the files that already wait for it.
    private func sendFileOverBluetooth(_ file: OutgoingFile) {
        guard file.size <= Self.maxBluetoothFileBytes else {
            sendFailed(file, Self.tooLargeForBluetooth)
            return
        }
        updateTransfer(file.transferId) {
            $0.viaWifi = false
            $0.transferredBytes = 0
        }
        let queue = file.waitsForItsTurn ? bluetoothFileQueue : DispatchQueue.global(qos: .userInitiated)
        queue.async { [weak self] in
            guard let self = self else { return }
            let result = Result { try self.streamOverBluetooth(file) }
            DispatchQueue.main.async { self.bluetoothSendEnded(file, result) }
        }
    }

    /// Reads the file chunk by chunk and hands each one to Bluetooth when it has room. Without waiting, the
    /// whole file would queue up within seconds, and everything else, pings included, behind it.
    /// Runs in the background.
    private func streamOverBluetooth(_ file: OutgoingFile) throws {
        let handle = try FileHandle(forReadingFrom: file.url)
        defer { try? handle.close() }
        try waitForBluetooth(maxUnsentBytes: Self.maxUnsentBluetoothBytes)
        DispatchQueue.main.async {
            self.appendLog("[File BT] Sending encrypted: \(file.name) (\(Self.formatBytes(file.size)))")
        }
        bluetooth.send(.fileStart(transferId: file.transferId, fileName: file.name, mimeType: file.mimeType,
                                  totalSize: file.size, purpose: file.purpose))
        var index = 0
        var sentBytes = 0
        while let chunk = try handle.read(upToCount: PocketBridgeConstants.fileChunkBytes), !chunk.isEmpty {
            try waitForBluetooth(maxUnsentBytes: Self.maxUnsentBluetoothBytes)
            bluetooth.send(.fileChunk(transferId: file.transferId, index: index,
                                      dataBase64: chunk.base64EncodedString()))
            index += 1
            sentBytes += chunk.count
            let sentSoFar = sentBytes
            DispatchQueue.main.async {
                self.updateTransfer(file.transferId) { $0.transferredBytes = sentSoFar }
            }
        }
        bluetooth.send(.fileEnd(transferId: file.transferId, ok: true))
        try waitForBluetooth(maxUnsentBytes: 0)
    }

    /// Blocks a background thread until at most `limit` bytes still wait for Bluetooth. Throws when the
    /// connection ends, because what was waiting is lost with it.
    private func waitForBluetooth(maxUnsentBytes limit: Int) throws {
        while true {
            let unsentBytes = try DispatchQueue.main.sync {
                guard connectionState.isConnected else { throw ConnectionLostError() }
                return bluetooth.unsentBytes
            }
            if unsentBytes <= limit { return }
            Thread.sleep(forTimeInterval: 0.015)
        }
    }

    private func bluetoothSendEnded(_ file: OutgoingFile, _ result: Result<Void, Error>) {
        switch result {
        case .success:
            updateTransfer(file.transferId) {
                $0.transferredBytes = file.size
                $0.completed = true
            }
            appendLog("[File BT] Transfer complete: \(file.name)")
            file.deleteIfTemporary()
        case .failure(let error):
            if connectionState.isConnected {
                bluetooth.send(.fileEnd(transferId: file.transferId, ok: false)) // the phone drops what it has
            }
            sendFailed(file, error.localizedDescription)
        }
    }

    private func sendFailed(_ file: OutgoingFile, _ reason: String) {
        updateTransfer(file.transferId) { $0.failedReason = reason }
        appendLog("[File] Not sent: \(file.name)")
        file.deleteIfTemporary()
    }

    /// Called when the session closes. The files that wait for Bluetooth notice it themselves, see waitForBluetooth.
    func abortFilesWaitingForWifi() {
        let files = filesWaitingForWifi
        filesWaitingForWifi = []
        files.forEach { sendFailed($0, L("Bluetooth connection lost")) }
    }

    // MARK: Transfer list

    /// What the transfer list says about an error. The texts of the Wi-Fi code are made for the event log.
    static func reasonForUser(_ error: Error) -> String {
        error is WifiTransferError ? L("Wi-Fi connection lost") : error.localizedDescription
    }

    /// Changes the list entry of a transfer, if it has one (clipboard transfers are not listed).
    func updateTransfer(_ id: String, _ change: (inout FileTransferRecord) -> Void) {
        if let index = transfers.firstIndex(where: { $0.id == id }) {
            change(&transfers[index])
        }
    }

    // MARK: Temporary files

    /// Deletes what is left of files whose transfer the end of the app has cut off: parts of files from the phone,
    /// which can take gigabytes, and copied images that were on their way to it.
    static func removeUnfinishedFiles(in folder: URL = FileManager.default.temporaryDirectory) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names {
            let isPartOfFile = name.hasPrefix("pocketbridge-") && name.hasSuffix(".part")
            let isCopiedImage = name.hasPrefix("pocketbridge-clipboard-")
            if isPartOfFile || isCopiedImage {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    // MARK: File names and sizes

    /// What the user is told about something that cannot be sent; nil = it can.
    private func reasonNotToSend(_ url: URL) -> String? {
        // The connection can end while the user is still choosing the file.
        guard connectionState.isConnected else { return L("Phone not connected") }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
            return L("Folders cannot be sent. Compress the folder first.")
        }
        return FileManager.default.isReadableFile(atPath: url.path) ? nil : L("The file cannot be read.")
    }

    /// nil = there is no such file, or it may not be read. A symbolic link has the size of the file it leads to.
    static func fileSize(at url: URL) -> Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        return (attributes?[.size] as? NSNumber)?.intValue
    }

    /// Strips any path from a name that came from the phone.
    static func sanitizeFileName(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw).lastPathComponent
        let cleaned = base.replacingOccurrences(of: "[/:\\\\]", with: "_", options: .regularExpression)
        return cleaned.isEmpty ? "file.bin" : cleaned
    }
}
