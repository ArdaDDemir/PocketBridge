import AppKit
import SwiftUI

/// The large preview that covers the Photos tab. It shows the thumbnail at once and the full photo as
/// soon as that is on this Mac. The arrow keys step through the photos; Esc, the space bar and a click
/// next to the photo close the preview.
struct PhotoPreviewOverlay: View {
    @ObservedObject var state: AppState
    let photoId: String
    /// Called with the id of the photo to show instead, or nil to close the preview.
    let onNavigate: (String?) -> Void
    @State private var fullImage: NSImage?
    /// The photo that `fullImage` belongs to or is being loaded for.
    @State private var loadedId: String?
    @State private var hasFailed = false
    @FocusState private var isFocused: Bool

    private var photo: PhonePhotoItem? { state.phonePhotos.first { $0.id == photoId } }
    private var index: Int? { state.phonePhotos.firstIndex { $0.id == photoId } }

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.88))
                .onTapGesture { close() }

            if let photo = photo {
                VStack(spacing: 0) {
                    topBar(photo)
                    ZStack {
                        image(of: photo)
                        if hasFailed {
                            failureNote
                        } else if fullImage == nil {
                            loadingIndicator
                        }
                        stepButtons
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { load(); isFocused = true }
        .onChange(of: photoId) { _, _ in load() }
        .onChange(of: state.photoLocalURLs[photoId]) { _, _ in
            if hasFailed { load() } // it came after all, over Wi-Fi or because another tab asked for it
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.space) { close(); return .handled }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
    }

    // MARK: Top bar

    private func topBar(_ photo: PhonePhotoItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(photo.name).font(.headline).foregroundColor(.white).lineLimit(1)
                Text(details(photo)).font(.caption).foregroundColor(.white.opacity(0.65))
            }
            Spacer()
            BarButton(icon: "doc.on.doc", name: L("Copy")) { state.copyPhoto(photo.id) }
            BarButton(icon: "folder", name: L("Show in Finder")) { state.revealPhoto(photo.id) }
            BarButton(icon: "arrow.up.forward.app", name: L("Open in Preview")) { state.openPhoto(photo.id) }
            BarButton(icon: "xmark", name: L("Close (Esc)")) { close() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.35))
    }

    /// Date, time, dimensions and file size; the last two only when the phone sent them.
    private func details(_ photo: PhonePhotoItem) -> String {
        var parts = [photo.date.formatted(date: .abbreviated, time: .omitted), photo.date.timeLabel]
        if photo.w > 0 && photo.h > 0 { parts.append("\(photo.w)×\(photo.h)") }
        if photo.size > 0 { parts.append(AppState.formatBytes(Int(photo.size))) }
        return parts.joined(separator: " · ")
    }

    // MARK: Photo

    /// The full photo, or the blurred thumbnail in its place.
    @ViewBuilder
    private func image(of photo: PhonePhotoItem) -> some View {
        if let image = fullImage ?? state.photoThumbs[photo.id] {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .blur(radius: fullImage == nil ? 6 : 0)
                .padding(.horizontal, 60)
                .padding(.vertical, 14)
        }
    }

    private var loadingIndicator: some View {
        VStack(spacing: 8) {
            ProgressView().environment(\.colorScheme, .dark) // white, also in light mode
            Text("Fetching from phone…").font(.caption).foregroundColor(.white.opacity(0.8))
        }
    }

    private var failureNote: some View {
        VStack(spacing: 10) {
            Text("Could not fetch the photo from the phone").font(.callout).foregroundColor(.white)
            Button("Try Again") { load() }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.6)))
    }

    private var stepButtons: some View {
        HStack {
            StepButton(icon: "chevron.left", name: L("Previous Photo"), isEnabled: (index ?? 0) > 0) { step(-1) }
            Spacer()
            StepButton(icon: "chevron.right", name: L("Next Photo"),
                       isEnabled: (index ?? 0) < state.phonePhotos.count - 1) { step(1) }
        }
        .padding(.horizontal, 12)
    }

    // MARK: Actions

    private func close() {
        onNavigate(nil)
    }

    /// Moves to the previous (-1) or next (1) photo, if there is one.
    private func step(_ delta: Int) {
        guard let index = index else { return }
        let next = index + delta
        guard state.phonePhotos.indices.contains(next) else { return }
        onNavigate(state.phonePhotos[next].id)
        // Near the end of the list: fetch older photos before the user gets there.
        if next >= state.phonePhotos.count - 3 { state.requestPhotos(reset: false) }
    }

    /// Loads the full photo; `withPhotoFile` downloads it first if necessary. By the time the file is
    /// there the user may have moved on: a result for another photo than the current one is dropped.
    private func load() {
        let id = photoId
        if loadedId != id { fullImage = nil }
        loadedId = id
        hasFailed = false
        state.withPhotoFile(id) { url in
            guard loadedId == id else { return }
            guard let url = url else {
                hasFailed = true
                return
            }
            // Reading a file of several megabytes must not block the interface.
            DispatchQueue.global(qos: .userInitiated).async {
                let image = NSImage(contentsOf: url)
                DispatchQueue.main.async {
                    guard loadedId == id else { return }
                    fullImage = image
                    hasFailed = image == nil
                }
            }
        }
    }
}

/// A round button in the bar above the photo.
private struct BarButton: View {
    let icon: String
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .named(name)
    }
}

/// The arrow to the previous or next photo. It keeps its place when there is none.
private struct StepButton: View {
    let icon: String
    let name: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .named(name)
        .opacity(isEnabled ? 1 : 0)
        .disabled(!isEnabled)
    }
}
