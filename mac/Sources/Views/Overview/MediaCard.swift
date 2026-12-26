import SwiftUI

/// What the phone is playing, with its playback and volume keys.
struct MediaCard: View {
    @ObservedObject var state: AppState

    var body: some View {
        OverviewCard(title: L("Media & Now Playing"), icon: "music.note") {
            nowPlaying
            mediaKeys
        }
    }

    @ViewBuilder
    private var nowPlaying: some View {
        if !state.nowPlaying.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.nowPlaying.title)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                if !state.nowPlaying.artist.isEmpty {
                    Text(state.nowPlaying.artist)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            Text("Nothing playing on the phone")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var mediaKeys: some View {
        HStack(spacing: 12) {
            mediaKey("previous", name: L("Previous Track"), icon: "backward.fill", width: 34)
            mediaKey("play_pause", name: L("Play / Pause"), icon: "playpause.fill", width: 44)
                .buttonStyle(.borderedProminent)
            mediaKey("next", name: L("Next Track"), icon: "forward.fill", width: 34)
            Divider().frame(height: 22)
            mediaKey("volume_down", name: L("Volume Down"), icon: "speaker.wave.1.fill", width: 30)
            mediaKey("volume_up", name: L("Volume Up"), icon: "speaker.wave.3.fill", width: 30)
        }
        .disabled(!state.connectionState.isConnected)
    }

    /// - Parameter action: name of the command as the phone knows it, see `AppState.sendMediaControl`.
    private func mediaKey(_ action: String, name: String, icon: String, width: CGFloat) -> some View {
        Button { state.sendMediaControl(action) } label: {
            Image(systemName: icon).frame(width: width, height: 30)
        }
        .named(name)
    }
}
