import SwiftUI

/// The Photos tab: the phone's photos as a grid of squares, one section per day. A click opens the
/// large preview; dragging a tile out of the window copies the photo to the Mac.
struct PhotosTabView: View {
    @ObservedObject var state: AppState
    /// The photo in the large preview, nil while the preview is closed.
    @State private var previewId: String?
    @State private var tileSize: Double = 150

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .overlay {
            if let id = previewId {
                PhotoPreviewOverlay(state: state, photoId: id) { previewId = $0 }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: previewId)
        .onAppear(perform: loadFirstPhotos)
        .onChange(of: state.connectionState.isConnected) { _, _ in loadFirstPhotos() }
        .onChange(of: state.phonePhotos.map(\.id)) { _, ids in
            // The answer to a refresh only has the newest photos. The preview would be empty without its photo.
            if let id = previewId, !ids.contains(id) { previewId = nil }
        }
    }

    /// Does nothing without a connection; the photos then come as soon as there is one.
    private func loadFirstPhotos() {
        if state.phonePhotos.isEmpty { state.requestPhotos(reset: true) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Photos").font(.title2.weight(.bold))
                Text(subtitle).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            tileSizeSlider
            Button {
                state.openReceivedFilesFolder()
            } label: {
                Image(systemName: "folder")
            }
            .named(L("Show downloaded photos in Finder"))
            refreshButton
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var subtitle: String {
        let downloaded = state.phonePhotos.filter { state.photoLocalURLs[$0.id] != nil }.count
        var parts = [L("%ld photos", state.phonePhotos.count)]
        if downloaded > 0 { parts.append(L("%ld downloaded", downloaded)) }
        parts.append(L("Click: preview · Drag: copy to Mac"))
        return parts.joined(separator: " · ")
    }

    private var tileSizeSlider: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.grid.3x3").font(.caption).foregroundColor(.secondary)
            Slider(value: $tileSize, in: 100...240)
                .frame(width: 110)
                .controlSize(.small)
                .named(L("Thumbnail size"))
            Image(systemName: "square.grid.2x2").font(.caption).foregroundColor(.secondary)
        }
    }

    private var refreshButton: some View {
        Button {
            state.requestPhotos(reset: true)
        } label: {
            if state.photosLoading && !state.phonePhotos.isEmpty {
                ProgressView().controlSize(.small).frame(width: 16, height: 16)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .named(L("Refresh from phone"))
        .disabled(!state.connectionState.isConnected || state.photosLoading)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if state.photosPermissionMissing {
            EmptyStateView(
                icon: "lock.fill",
                title: L("Photos permission required"),
                detail: L("On the phone, open PocketBridge → Permissions → App permissions and allow photos."),
                maxTextWidth: 360
            )
        } else if state.phonePhotos.isEmpty && state.photosLoading {
            ScrollView { skeletonGrid.padding(18) }
        } else if state.phonePhotos.isEmpty {
            EmptyStateView(
                icon: "photo.on.rectangle.angled",
                title: state.connectionState.isConnected ? L("No photos") : L("Phone not connected"),
                detail: state.connectionState.isConnected
                    ? L("No photos found on the phone.")
                    : L("Once connected, your recent photos appear here."),
                maxTextWidth: 360
            )
        } else {
            photoGrid
        }
    }

    private var photoGrid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 3, pinnedViews: [.sectionHeaders]) {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.photos) { photo in
                            PhotoTile(state: state, photo: photo) { previewId = photo.id }
                        }
                    } header: {
                        DayHeader(day: section.day, count: section.photos.count)
                    }
                }
                // Inside the lazy grid, so that it only appears when the user has scrolled down to it.
                Section { EmptyView() } footer: { footer }
            }
            .padding(.horizontal, 14)
        }
    }

    /// Gray squares in place of the first photos while they are on their way.
    private var skeletonGrid: some View {
        LazyVGrid(columns: columns, spacing: 3) {
            ForEach(0..<18, id: \.self) { _ in
                Color.secondary.opacity(0.12)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: tileSize, maximum: tileSize * 1.6), spacing: 3)]
    }

    @ViewBuilder
    private var footer: some View {
        if !state.photosHasMore {
            Text("That's all").font(.caption).foregroundColor(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 18)
        } else if state.connectionState.isConnected {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading older photos…").font(.caption).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .onAppear { state.requestPhotos(reset: false) }
            // A new view for every page: if it is still visible after one, `onAppear` asks for the next.
            .id(state.phonePhotos.count)
        }
    }

    // MARK: Days

    /// The photos of one day; `day` is its midnight.
    private struct DaySection: Identifiable {
        let day: Date
        let photos: [PhonePhotoItem]
        var id: Date { day }
    }

    /// The photos grouped by day. Days and photos stay in the order of the phone's list.
    private var sections: [DaySection] {
        let calendar = Calendar.current
        var days: [Date] = []
        var photosByDay: [Date: [PhonePhotoItem]] = [:]
        for photo in state.phonePhotos {
            let day = calendar.startOfDay(for: photo.date)
            if photosByDay[day] == nil { days.append(day) }
            photosByDay[day, default: []].append(photo)
        }
        return days.map { DaySection(day: $0, photos: photosByDay[$0] ?? []) }
    }
}

/// Title of a section and the number of photos in it.
private struct DayHeader: View {
    let day: Date
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(day.dayHeading).font(.headline)
            Text(verbatim: String(count)).font(.caption).foregroundColor(.secondary)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background(.bar) // stays readable while pinned over the grid
    }
}
