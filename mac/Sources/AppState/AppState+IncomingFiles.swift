import AppKit
import Foundation

// Files from the phone: camera photos, shared files, photos the user asked for, and images from the
// phone's clipboard. They arrive over Wi-Fi or, in chunks, over Bluetooth.

/// What the phone says about a file it is going to send.
struct IncomingFile {
    let transferId: String
    let name: String
    /// 0 = the phone does not know it.
    let size: Int
    let isCameraPhoto: Bool
    /// "file", "photo" (a photo the user asked for) or "clipboard" (not saved, put on the pasteboard).
    let purpose: String
    /// For "photo": the id of the photo being fetched.
    let requestId: String

    /// Clipboard images do not appear in the transfer list.
    var isListed: Bool { purpose != "clipboard" }

    init(_ msg: WireMessage, transferId: String) {
        self.transferId = transferId
        name = AppState.sanitizeFileName(msg.fileName ?? "file.bin")
        size = msg.totalSize ?? 0
        isCameraPhoto = msg.isCameraPhoto ?? false
        purpose = msg.purpose ?? "file"
        requestId = msg.requestId ?? ""
    }
}

/// A file that arrives over Bluetooth and is written chunk by chunk to a temporary file.
struct IncomingTransfer {
    let file: IncomingFile
    let tempURL: URL
    let handle: FileHandle
    /// The attempt over Wi-Fi that has failed before, as it was in the transfer list.
    let wifiAttempt: FileTransferRecord?
    var receivedBytes = 0
}

extension AppState {

    // MARK: Over Wi-Fi

    /// The phone has something to send (a camera photo, a shared file, a photo the Mac asked for)
    /// and wants an address to send it to. The Mac opens an encrypted receiver on its own address
    /// and answers with it; without a local network the phone falls back to Bluetooth.
    func receiveWifiUploadRequest(_ msg: WireMessage) {
        let file = IncomingFile(msg, transferId: msg.transferId ?? UUID().uuidString)
        if file.purpose == "clipboard" { expectClipboardImage(file.transferId) }
        let tempURL = Self.temporaryURL(named: "pocketbridge-wifi", for: file)

        guard let offer = WifiFileTransferServer.startReceiveServer(
            destinationURL: tempURL,
            transferId: file.transferId,
            onProgress: { [weak self] receivedBytes in
                DispatchQueue.main.async {
                    self?.updateTransfer(file.transferId) { $0.transferredBytes = receivedBytes }
                    self?.waitForPhotos()
                }
            },
            onComplete: { [weak self] result in
                DispatchQueue.main.async { self?.wifiReceiveEnded(file, at: tempURL, result) }
            }
        ) else {
            appendLog("[Wi-Fi transfer] No local IP; the phone will fall back to Bluetooth.")
            if file.isListed, file.size > Self.maxBluetoothFileBytes { // it has no other way
                listIncoming(file, viaWifi: true)
                updateTransfer(file.transferId) { $0.failedReason = Self.tooLargeForBluetooth }
            }
            return
        }

        if file.isListed { listIncoming(file, viaWifi: true) }
        bluetooth.send(.wifiFileOffer(
            transferId: offer.transferId,
            direction: "upload",
            host: offer.host,
            port: offer.port,
            keyBase64: offer.keyBase64,
            fileName: file.name,
            mimeType: msg.mimeType ?? "application/octet-stream",
            totalSize: file.size
        ))
        appendLog("[Wi-Fi transfer] Upload channel opened: \(file.name) (\(offer.host):\(offer.port))")
    }

    private func wifiReceiveEnded(_ file: IncomingFile, at tempURL: URL,
                                  _ result: Result<(bytes: Int, sha256: String), Error>) {
        switch result {
        case .success(let received) where received.bytes == 0 && file.size > 0:
            // Only the end marker has come. It is not encrypted, so any device in the network can send it.
            wifiReceiveEnded(file, at: tempURL, .failure(WifiTransferError(text: "the stream ended without data")))
        case .success:
            save(file, from: tempURL)
        case .failure(let error):
            try? FileManager.default.removeItem(at: tempURL)
            appendLog("[Wi-Fi transfer] Receive error: \(error.localizedDescription)")
            // The phone gives up earlier than this Mac and may have sent the file over Bluetooth meanwhile.
            if transfers.contains(where: { $0.id == file.transferId && !$0.viaWifi }) { return }
            updateTransfer(file.transferId) { $0.failedReason = reasonWifiFailed($0, error) }
            // Up to this size it is going to try Bluetooth now, so a photo can still arrive.
            if file.size > Self.maxBluetoothFileBytes { photoFailed(file) }
        }
    }

    private func reasonWifiFailed(_ attempt: FileTransferRecord, _ error: Error) -> String {
        if error is CocoaError { return Self.diskError(error) }
        if !connectionState.isConnected { return L("Bluetooth connection lost") }
        let hasNeverStarted = attempt.transferredBytes == 0
        if hasNeverStarted, attempt.totalSize > Self.maxBluetoothFileBytes { return Self.tooLargeForBluetooth }
        return Self.reasonForUser(error)
    }

    // MARK: Over Bluetooth

    /// A file announces itself: check the declared size and open a temporary file for it.
    func beginIncomingBluetoothFile(_ msg: WireMessage) {
        guard let id = msg.transferId else { return }
        let file = IncomingFile(msg, transferId: id)
        // The limits are checked up front so a bogus header cannot reserve endless space; the
        // chunks are counted again while they arrive.
        guard file.size >= 0, file.size <= Self.maxBluetoothBytes(for: file),
              incomingTransfers[id] == nil else { return }
        let tempURL = Self.temporaryURL(named: "pocketbridge-bluetooth", for: file)
        guard !FileManager.default.fileExists(atPath: tempURL.path),
              FileManager.default.createFile(atPath: tempURL.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: tempURL) else { return }
        incomingTransfers[id] = IncomingTransfer(file: file, tempURL: tempURL, handle: handle,
                                                 wifiAttempt: transfers.first { $0.id == id })
        if file.purpose == "clipboard" { expectClipboardImage(id) }
        if file.isListed {
            listIncoming(file, viaWifi: false)
            appendLog("[File BT] Receiving encrypted: \(file.name) (\(Self.formatBytes(file.size)))")
        }
    }

    /// Writes one chunk to disk. The declared total and the Bluetooth limit are checked with every
    /// chunk; when the phone exceeds them, or the disk is full, the transfer is cancelled.
    func receiveFileChunk(_ msg: WireMessage) {
        guard let id = msg.transferId, let transfer = incomingTransfers[id],
              let base64 = msg.dataBase64, let chunk = Data(base64Encoded: base64) else { return }
        let declared = transfer.file.size
        let limit = declared > 0 ? declared : Self.maxBluetoothBytes(for: transfer.file)
        let receivedBytes = transfer.receivedBytes + chunk.count
        guard receivedBytes <= limit else {
            failIncomingTransfer(id: id, reason: L("Declared size exceeded"), logText: "declared size exceeded")
            return
        }
        do {
            try transfer.handle.write(contentsOf: chunk)
        } catch {
            failIncomingTransfer(id: id, reason: Self.diskError(error), logText: error.localizedDescription)
            return
        }
        incomingTransfers[id]?.receivedBytes = receivedBytes
        updateTransfer(id) { $0.transferredBytes = receivedBytes }
        waitForPhotos()
    }

    private static func maxBluetoothBytes(for file: IncomingFile) -> Int {
        file.purpose == "clipboard" ? maxClipboardImageBytes : maxBluetoothFileBytes
    }

    /// The phone says the file is complete: a short file is an error, a complete one is saved.
    func finishIncomingBluetoothFile(_ msg: WireMessage) {
        guard let id = msg.transferId else { return }
        guard msg.ok != false else {
            failIncomingTransfer(id: id, reason: reasonPhoneGaveUp(id), logText: "the phone aborted the transfer")
            return
        }
        guard let transfer = incomingTransfers.removeValue(forKey: id) else { return }
        let file = transfer.file
        try? transfer.handle.close()
        if file.size > 0, transfer.receivedBytes != file.size {
            try? FileManager.default.removeItem(at: transfer.tempURL)
            updateTransfer(id) {
                $0.failedReason = L("File incomplete (%@ / %@)", Self.formatBytes(transfer.receivedBytes),
                                    Self.formatBytes(file.size))
            }
            appendLog("[File BT] \(file.name): incomplete, \(transfer.receivedBytes) of \(file.size) bytes arrived")
            photoFailed(file)
            return
        }
        save(file, from: transfer.tempURL)
    }

    /// The phone does not say why it gives a file up. But a file that is too large for Bluetooth can only have failed
    /// because of Wi-Fi.
    private func reasonPhoneGaveUp(_ id: String) -> String {
        guard let wifiAttempt = incomingTransfers[id]?.wifiAttempt,
              wifiAttempt.totalSize > Self.maxBluetoothFileBytes else { return L("Phone aborted the transfer") }
        return wifiAttempt.failedReason ?? Self.tooLargeForBluetooth
    }

    /// Gives up on a file on its way in: closes the handle, deletes the partial file and marks
    /// the transfer as failed.
    /// - Parameter logText: the reason in English, for the event log.
    private func failIncomingTransfer(id: String, reason: String, logText: String) {
        guard let transfer = incomingTransfers.removeValue(forKey: id) else { return }
        let file = transfer.file
        try? transfer.handle.close()
        try? FileManager.default.removeItem(at: transfer.tempURL)
        photoFailed(file)
        updateTransfer(id) { $0.failedReason = reason }
        appendLog("[File BT] Receive cancelled (\(file.name)): \(logText)")
    }

    /// Called when the session closes: the chunks still missing will never arrive.
    func abortIncomingTransfers() {
        for id in Array(incomingTransfers.keys) {
            failIncomingTransfer(id: id, reason: L("Bluetooth connection lost"), logText: "connection lost")
        }
    }

    // MARK: Saving

    /// Where received files and downloaded photos are saved: ~/Downloads/PocketBridge.
    var receivedFilesFolderURL: URL {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        return downloads.appendingPathComponent("PocketBridge", isDirectory: true)
    }

    /// Shows this folder in the Finder. Before the first file has arrived it does not exist yet.
    func openReceivedFilesFolder() {
        try? FileManager.default.createDirectory(at: receivedFilesFolderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(receivedFilesFolderURL)
    }

    /// Moves a fully received file where it belongs. Clipboard images go to the pasteboard, a
    /// photo the user asked for is handed to the photo panel, everything else to Downloads.
    private func save(_ file: IncomingFile, from tempURL: URL) {
        if file.purpose == "clipboard" {
            applyClipboardImage(file.transferId, from: tempURL)
            return
        }
        try? FileManager.default.createDirectory(at: receivedFilesFolderURL, withIntermediateDirectories: true)
        let savedURL = Self.uniqueDestination(in: receivedFilesFolderURL, fileName: file.name)
        do {
            try FileManager.default.moveItem(at: tempURL, to: savedURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            updateTransfer(file.transferId) { $0.failedReason = Self.diskError(error) }
            appendLog("[File] Save error: \(error.localizedDescription)")
            photoFailed(file)
            return
        }
        Self.markAsDownloaded(savedURL)
        updateTransfer(file.transferId) {
            $0.transferredBytes = Self.fileSize(at: savedURL) ?? 0
            $0.localURL = savedURL
            $0.completed = true
        }
        if file.purpose == "photo" && !file.requestId.isEmpty {
            appendLog("[Photos] Downloaded: \(savedURL.lastPathComponent)")
            finishPhotoFetch(file.requestId, url: savedURL)
            return // user-initiated from the photo panel: no banner
        }
        if file.isCameraPhoto, let image = NSImage(contentsOf: savedURL) {
            putOnClipboard([image])
            appendLog("[Camera] Photo saved AND copied to the Mac clipboard (Cmd+V): \(savedURL.lastPathComponent)")
        } else {
            appendLog("[File] Saved -> \(savedURL.path)")
        }
        if !dndEnabled {
            let title = file.isCameraPhoto ? L("Camera: %@ (copied to clipboard)", file.name) : file.name
            notificationBridge.postFileReceived(fileName: title, url: savedURL)
        }
    }

    /// Tells macOS that the file comes from another device, so that it checks a program or a script before it runs it.
    private static func markAsDownloaded(_ savedURL: URL) {
        var url = savedURL
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload]
        try? url.setResourceValues(values)
    }

    /// `name.ext`, or `name-2.ext`, `name-3.ext`, … when that name is taken.
    private static func uniqueDestination(in folder: URL, fileName: String) -> URL {
        let wanted = folder.appendingPathComponent(fileName)
        if !FileManager.default.fileExists(atPath: wanted.path) { return wanted }
        let stem = wanted.deletingPathExtension().lastPathComponent
        let suffix = wanted.pathExtension.isEmpty ? "" : ".\(wanted.pathExtension)"
        for number in 2...999 {
            let candidate = folder.appendingPathComponent("\(stem)-\(number)\(suffix)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return folder.appendingPathComponent("\(UUID().uuidString)-\(fileName)")
    }

    // MARK: Helpers

    /// If the file is a photo the user asked for: tells the photo panel that it will not come.
    private func photoFailed(_ file: IncomingFile) {
        if !file.requestId.isEmpty { finishPhotoFetch(file.requestId, url: nil) }
    }

    /// What the transfer list says when a file cannot be written. The whole text of the system names the temporary
    /// file, which means nothing to the user.
    private static func diskError(_ error: Error) -> String {
        let error = error as NSError
        let cause = error.underlyingErrors.first as NSError?
        return L("Could not write to disk: %@",
                 error.localizedFailureReason ?? cause?.localizedFailureReason ?? error.localizedDescription)
    }

    /// A file that comes over Bluetooth after Wi-Fi has failed takes the place of the earlier attempt.
    private func listIncoming(_ file: IncomingFile, viaWifi: Bool) {
        transfers.removeAll { $0.id == file.transferId }
        transfers.insert(FileTransferRecord(id: file.transferId, fileName: file.name, totalSize: file.size,
                                            incoming: true, viaWifi: viaWifi), at: 0)
    }

    /// The transfer id comes from the phone: it is kept free of path separators and "..".
    private static func temporaryURL(named prefix: String, for file: IncomingFile) -> URL {
        let cleaned = file.transferId.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let id = cleaned.isEmpty ? UUID().uuidString : String(cleaned.prefix(64))
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(id).part")
    }
}
