import AppKit
import Foundation

// The phone's recent photos: paging through thumbnails and fetching full-size files.

extension AppState {

    // MARK: Listing

    /// First page (reset) or the next older page.
    func requestPhotos(reset: Bool) {
        guard !isDemo, connectionState.isConnected, !photosLoading else { return }
        if !reset && !photosHasMore { return }
        photosLoading = true
        photosRequestToken += 1
        let token = photosRequestToken
        let before = reset ? nil : phonePhotos.last?.ts
        bluetooth.send(.photosListRequest(limit: 24, before: before))
        // Do not leave the spinner on if the phone never answers.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if self?.photosRequestToken == token { self?.photosLoading = false }
        }
    }

    func receivePhotoList(_ msg: WireMessage) {
        photosLoading = false
        if msg.error == "permission" {
            photosPermissionMissing = true
            return
        }
        photosPermissionMissing = false
        let page = msg.photos ?? []
        // An answer that carries a timestamp is the next older page; otherwise it is the first. A page can
        // be cut short by its size, so the end of the list is only reached when nothing new comes.
        let isNextPage = (msg.ts ?? 0) > 0
        if isNextPage {
            let known = Set(phonePhotos.map(\.id))
            let older = page.filter { !known.contains($0.id) }
            phonePhotos.append(contentsOf: older)
            photosHasMore = !older.isEmpty
        } else {
            phonePhotos = page
            photosHasMore = !page.isEmpty
            let ids = Set(page.map(\.id))
            photoThumbs = photoThumbs.filter { ids.contains($0.key) } // no flicker on refresh
        }
        var thumbs = photoThumbs
        for photo in page where thumbs[photo.id] == nil {
            if let base64 = photo.thumbBase64, let data = Data(base64Encoded: base64),
               let image = NSImage(data: data) {
                thumbs[photo.id] = image
            }
        }
        photoThumbs = thumbs // one UI update per page, not one per photo
        for photo in page where photoLocalURLs[photo.id] == nil {
            if let url = fileFromEarlierSession(photo) { photoLocalURLs[photo.id] = url }
        }
    }

    /// The connection is gone: what was asked for will not come any more.
    func abandonPhotoRequests() {
        photosLoading = false
        for id in photoFetching { finishPhotoFetch(id, url: nil) }
    }

    // MARK: Full-size files

    /// Full-size photo on disk, downloading it first when needed (Wi-Fi when possible).
    /// `completion` runs on the main thread with nil if the download failed or timed out.
    func withPhotoFile(_ id: String, completion: @escaping (URL?) -> Void) {
        if let url = photoLocalURLs[id], FileManager.default.fileExists(atPath: url.path) {
            completion(url)
            return
        }
        if let photo = phonePhotos.first(where: { $0.id == id }), let url = fileFromEarlierSession(photo) {
            photoLocalURLs[id] = url
            completion(url)
            return
        }
        photoWaiters[id, default: []].append(completion)
        guard !photoFetching.contains(id) else { return } // already on its way
        guard connectionState.isConnected else {
            finishPhotoFetch(id, url: nil)
            return
        }
        photoFetching.insert(id)
        bluetooth.send(.photoFetchRequest(id: id))
        waitForPhotos()
    }

    /// Gives up on the photos that were asked for when nothing arrives for 90 seconds. Every piece of a file starts
    /// this time again: over Bluetooth a large photo takes minutes, and several files share the connection.
    func waitForPhotos() {
        guard !photoFetching.isEmpty else { return }
        photoTimer.start(after: 90) { [weak self] in
            guard let self = self, !self.photoFetching.isEmpty else { return }
            self.appendLog("[Photos] Download timed out.")
            for id in self.photoFetching { self.finishPhotoFetch(id, url: nil) }
        }
    }

    /// The downloaded file of a photo, recognized by its name and size, because `photoLocalURLs` does
    /// not outlive the app.
    private func fileFromEarlierSession(_ photo: PhonePhotoItem) -> URL? {
        let url = receivedFilesFolderURL.appendingPathComponent(Self.sanitizeFileName(photo.name))
        guard photo.size > 0, Self.fileSize(at: url) == Int(photo.size) else { return nil }
        return url
    }

    /// Hands the result to everyone who asked for this photo in the meantime.
    func finishPhotoFetch(_ id: String, url: URL?) {
        photoFetching.remove(id)
        if let url = url {
            photoLocalURLs[id] = url
        } else {
            appendLog("[Photos] Could not fetch \(phonePhotos.first { $0.id == id }?.name ?? "the photo").")
        }
        let waiters = photoWaiters.removeValue(forKey: id) ?? []
        waiters.forEach { $0(url) }
    }

    func downloadPhoto(_ id: String) {
        withPhotoFile(id) { _ in }
    }

    func copyPhoto(_ id: String) {
        withPhotoFile(id) { [weak self] url in
            if let url = url { self?.copyImageFileToPasteboard(url) }
        }
    }

    func revealPhoto(_ id: String) {
        withPhotoFile(id) { url in
            if let url = url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    /// "Open in Preview": in this app, even if the user has set another one for pictures.
    func openPhoto(_ id: String) {
        withPhotoFile(id) { url in
            guard let url = url,
                  let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview")
            else { return }
            NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func copyImageFileToPasteboard(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        putOnClipboard([image, url as NSURL])
        appendLog("[Photos] Copied to clipboard: \(url.lastPathComponent)")
    }
}
