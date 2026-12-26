import SwiftUI

/// One photo in the grid. A click opens the preview and dragging copies the photo to the Mac. Under the
/// pointer the tile offers its most common actions; the context menu has all of them.
struct PhotoTile: View {
    @ObservedObject var state: AppState
    let photo: PhonePhotoItem
    let onOpen: () -> Void
    @State private var isHovering = false

    /// The full-size photo on this Mac, nil until it is downloaded.
    private var localURL: URL? { state.photoLocalURLs[photo.id] }
    private var isFetching: Bool { state.photoFetching.contains(photo.id) }
    /// All actions except the preview need the file: it has to be on this Mac, or the phone has to be connected.
    private var canGetFile: Bool { localURL != nil || state.connectionState.isConnected }

    var body: some View {
        // A fixed square that the image fills: scaledToFill must not decide the cell size,
        // otherwise tiles overlap and clicks land on the neighbor.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { thumbnail }
            .overlay(alignment: .bottom) {
                if isHovering && !isFetching && canGetFile { hoverActions }
            }
            .overlay(alignment: .topTrailing) { statusBadge }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .brightness(isHovering ? 0.04 : 0)
            .onHover { isHovering = $0 }
            .onTapGesture(perform: onOpen)
            .accessibilityElement()
            .accessibilityLabel(photo.name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, onOpen) // VoiceOver does not know the tap gesture
            .onDrag { PhotoDragProvider.make(state: state, photo: photo) }
            .contextMenu {
                Button("Preview") { onOpen() }
                Group {
                    Button("Copy to Clipboard") { state.copyPhoto(photo.id) }
                    Button(downloadOrRevealTitle) { downloadOrReveal() }
                    Button("Open in Preview") { state.openPhoto(photo.id) }
                }
                .disabled(!canGetFile)
            }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = state.photoThumbs[photo.id] {
            Image(nsImage: image).resizable().interpolation(.medium).scaledToFill()
        } else {
            Color.secondary.opacity(0.12)
                .overlay(Image(systemName: "photo").foregroundColor(.secondary))
        }
    }

    private var hoverActions: some View {
        HStack(spacing: 6) {
            TileButton(icon: "doc.on.doc", name: L("Copy to Clipboard")) { state.copyPhoto(photo.id) }
            TileButton(icon: localURL == nil ? "arrow.down" : "folder", name: downloadOrRevealTitle) {
                downloadOrReveal()
            }
            Spacer()
        }
        .padding(6)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
    }

    /// A spinner while the photo is being downloaded, a check mark once it is on this Mac.
    @ViewBuilder
    private var statusBadge: some View {
        if isFetching {
            ProgressView().controlSize(.small)
                .environment(\.colorScheme, .dark) // white, also in light mode
                .padding(5)
                .background(Circle().fill(.black.opacity(0.45)))
                .padding(5)
        } else if localURL != nil {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.green)
                .shadow(radius: 2)
                .padding(5)
        }
    }

    // MARK: Download, or show in Finder once downloaded

    private var downloadOrRevealTitle: String {
        localURL == nil ? L("Download") : L("Show in Finder")
    }

    private func downloadOrReveal() {
        if localURL == nil { state.downloadPhoto(photo.id) } else { state.revealPhoto(photo.id) }
    }
}

/// A small round button on top of a tile.
private struct TileButton: View {
    let icon: String
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(0.5)))
        }
        .buttonStyle(.plain)
        .named(name)
    }
}
