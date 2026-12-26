import AppKit
import UniformTypeIdentifiers

/// What a photo tile hands over when it is dragged: the real file when it is already downloaded,
/// otherwise a promise that downloads the photo once the drop target asks for it.
enum PhotoDragProvider {
    static func make(state: AppState, photo: PhonePhotoItem) -> NSItemProvider {
        if let url = state.photoLocalURLs[photo.id], let fileProvider = NSItemProvider(contentsOf: url) {
            return fileProvider
        }
        let provider = NSItemProvider()
        provider.suggestedName = photo.name
        let type = UTType(mimeType: photo.mime ?? "image/jpeg") ?? .jpeg
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [],
                                            visibility: .all) { completion in
            // This can be called on any thread; AppState belongs to the main thread.
            DispatchQueue.main.async {
                state.withPhotoFile(photo.id) { url in
                    if let url = url {
                        completion(url, false, nil)
                    } else {
                        completion(nil, false, downloadError)
                    }
                }
            }
            return nil
        }
        return provider
    }

    private static var downloadError: NSError {
        NSError(domain: "PocketBridge", code: 1,
                userInfo: [NSLocalizedDescriptionKey: L("Could not fetch the photo from the phone")])
    }
}
