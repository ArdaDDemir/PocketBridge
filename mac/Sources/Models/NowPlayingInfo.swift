import Foundation

/// What the phone's media player is playing. All texts are empty when nothing is.
struct NowPlayingInfo: Equatable {
    var title = ""
    var artist = ""
    var packageName = ""
    var playing = false

    var isEmpty: Bool { title.isEmpty && artist.isEmpty }
}
