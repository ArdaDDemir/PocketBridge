import SwiftUI

/// The Screen Mirroring tab: a drawn phone that shows the live screen of the real one, and a sidebar
/// with the state of the stream and a short guide to the controls.
///
/// The drawn phone takes the aspect ratio of the video, so it turns together with the real one. As
/// long as there is no video, the reason is shown on top of its screen.
struct MirrorTabView: View {
    @ObservedObject var state: AppState
    /// Always `state.screenMirror`. The tab observes it directly because `AppState` does not announce
    /// changes inside the objects it owns.
    @ObservedObject var receiver: ScreenMirrorReceiver

    private var phase: ScreenMirrorReceiver.Phase { receiver.phase }

    private var isOff: Bool {
        if case .off = phase { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 0) {
            phoneArea
            Divider()
            sidebar
                .frame(width: 300)
        }
    }

    // MARK: Phone

    /// The drawn phone and its navigation buttons, centered in the space next to the sidebar.
    private var phoneArea: some View {
        GeometryReader { geometry in
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                // The rest of the space is for the bezel, the navigation buttons and a margin.
                phone(fitting: CGSize(width: geometry.size.width - 48, height: geometry.size.height - 110))
                navigationButtons
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            LinearGradient(colors: [Color.secondary.opacity(0.06), Color.secondary.opacity(0.14)],
                           startPoint: .top, endPoint: .bottom)
        )
        .clipped() // otherwise the shadow of the phone falls on the header bar
    }

    /// The drawn phone, with a screen that is as large as `available` allows.
    private func phone(fitting available: CGSize) -> some View {
        // An empty video size would break the division below; 9 : 19.5 is a common phone shape.
        let video = receiver.videoSize.width > 0 ? receiver.videoSize : CGSize(width: 9, height: 19.5)
        let aspectRatio = video.width / video.height
        let screen = screenSize(aspectRatio: aspectRatio, fitting: available)
        let isLandscape = aspectRatio > 1
        let screenCorner: CGFloat = isLandscape ? 30 : 38
        let bezel: CGFloat = 10

        return ZStack {
            RoundedRectangle(cornerRadius: screenCorner + bezel, style: .continuous)
                .fill(Color(white: 0.08))
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            RoundedRectangle(cornerRadius: screenCorner + bezel, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.25), Color.white.opacity(0.05)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            screenContent
                .frame(width: screen.width, height: screen.height)
                .clipShape(RoundedRectangle(cornerRadius: screenCorner, style: .continuous))
        }
        .frame(width: screen.width + bezel * 2, height: screen.height + bezel * 2)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: isLandscape)
    }

    /// The largest size of this aspect ratio that fits into `available`, but at least 200 points on
    /// the side that limits it.
    private func screenSize(aspectRatio: CGFloat, fitting available: CGSize) -> CGSize {
        let height = max(200, available.height)
        let width = height * aspectRatio
        guard width > available.width else { return CGSize(width: width, height: height) }
        let limitedWidth = max(200, available.width)
        return CGSize(width: limitedWidth, height: limitedWidth / aspectRatio)
    }

    /// The video, with mouse and keyboard input going back to the phone, below the phase overlay.
    private var screenContent: some View {
        ZStack {
            Color.black
            if !isOff {
                MirrorSurfaceView(
                    receiver: receiver,
                    onTap: { x, y in state.sendMirrorTap(x: x, y: y) },
                    onSwipe: { x1, y1, x2, y2 in state.sendMirrorSwipe(x1: x1, y1: y1, x2: x2, y2: y2) },
                    onText: { text in state.sendMirrorText(text) },
                    onKey: { key in
                        // Esc does the same as the Back button below the phone.
                        if key == "back" { state.sendMirrorNav("back") } else { state.sendMirrorKey(key) }
                    }
                )
            }
            phaseOverlay
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var phaseOverlay: some View {
        switch phase {
        case .live:
            EmptyView()
        case .off(let reason):
            startPrompt(afterEndBecause: reason)
        case .waiting:
            StatusMessage(icon: "hand.tap", title: L("Waiting for confirmation on phone"),
                          detail: L("Allow screen sharing on the phone. Choose the entire screen if Android asks."))
        case .reconnecting:
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                StatusMessage(
                    icon: "wifi.exclamationmark",
                    title: L("Reconnecting…"),
                    detail: L("The Wi-Fi connection dropped. The stream continues by itself once the phone is back.")
                )
            }
        }
    }

    /// - Parameter reason: why the last session ended, if that needs an explanation.
    private func startPrompt(afterEndBecause reason: String?) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.white.opacity(0.8))
            Text("See your phone screen on your Mac")
                .font(.headline)
                .foregroundColor(.white)
            Text("Video streams end-to-end encrypted over local Wi-Fi.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
            startButton(label: startLabel.frame(width: 170))
            if !state.connectionState.isConnected {
                Text("Connect to the phone first").font(.caption2).foregroundColor(.orange)
            } else if let reason = reason {
                Text(reason).font(.caption2).foregroundColor(.orange)
            }
        }
        .padding(20)
    }

    private var navigationButtons: some View {
        HStack(spacing: 6) {
            NavPill(icon: "chevron.backward", name: L("Back")) { state.sendMirrorNav("back") }
            NavPill(icon: "circle", name: L("Home")) { state.sendMirrorNav("home") }
            NavPill(icon: "square.on.square", name: L("Recent apps")) { state.sendMirrorNav("recents") }
            NavPill(icon: "bell", name: L("Notification panel")) { state.sendMirrorNav("notifications") }
        }
        .padding(6)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .disabled(phase != .live)
        .opacity(phase == .live ? 1 : 0.45)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Screen Mirroring").font(.title2.weight(.bold))
                    StatusPill(phase: phase)
                }
                HStack(spacing: 10) {
                    StatTile(title: L("Resolution"),
                             value: receiver.resolutionText.isEmpty ? "—" : receiver.resolutionText)
                    StatTile(title: "FPS", value: phase == .live ? "\(receiver.fps)" : "—")
                }
                StatTile(title: L("Encryption"), value: "H.264 · AES-256-GCM")
                startOrStopButton
                controlsGuide
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private var startOrStopButton: some View {
        if !isOff {
            Button(role: .destructive) {
                state.stopMirroring()
            } label: {
                Label("Stop Mirroring", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
        } else {
            startButton(label: startLabel.frame(maxWidth: .infinity))
        }
    }

    private var controlsGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Controls").font(.headline)
            TipRow(icon: "cursorarrow.click", text: L("Clicking the video taps the phone."))
            TipRow(icon: "hand.draw", text: L("Dragging swipes."))
            TipRow(icon: "keyboard",
                   text: L("Tap a text field on the phone and type with the Mac keyboard. ⌘V pastes, Esc goes back."))
            TipRow(icon: "rotate.right",
                   text: L("Rotate the phone and the video switches between landscape and portrait by itself."))
            TipRow(icon: "wifi", text: L("If Wi-Fi drops briefly, the stream reconnects by itself."))
            TipRow(icon: "figure.wave",
                   text: L("For touch input, PocketBridge must be on under Accessibility on the phone."))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }

    // MARK: Start button

    /// The same button on the phone's screen and in the sidebar; only the width of the label differs.
    private func startButton(label: some View) -> some View {
        Button {
            state.startMirroring()
        } label: {
            label
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!state.connectionState.isConnected)
    }

    private var startLabel: some View {
        Label("Start Mirroring", systemImage: "play.fill")
    }
}

/// What the phone's screen says while mirroring is on but no video arrives.
private struct StatusMessage: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large).environment(\.colorScheme, .dark) // white, also in light mode
            Image(systemName: icon).font(.title2).foregroundColor(.white.opacity(0.85))
            Text(title).font(.headline).foregroundColor(.white)
            Text(detail)
                .font(.caption)
                .foregroundColor(.white.opacity(0.65))
                .frame(maxWidth: 220)
        }
        .padding(20)
    }
}

/// One of the phone's navigation keys, as a button below the drawn phone.
private struct NavPill: View {
    let icon: String
    let name: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 44, height: 30)
                .background(Capsule().fill(Color.primary.opacity(isHovering ? 0.12 : 0)))
        }
        .buttonStyle(.plain)
        .named(name)
        .onHover { isHovering = $0 }
    }
}

/// The current phase in a word, with a dot in its color.
private struct StatusPill: View {
    let phase: ScreenMirrorReceiver.Phase

    private var text: String {
        switch phase {
        case .off: return L("Off")
        case .waiting: return L("Waiting")
        case .live: return L("Live")
        case .reconnecting: return L("Reconnecting")
        }
    }

    private var color: Color {
        switch phase {
        case .off: return .gray
        case .waiting: return .blue
        case .live: return .green
        case .reconnecting: return .orange
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.15)))
    }
}

/// A small card with one fact about the stream.
private struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.system(.callout, design: .rounded).weight(.semibold)).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }
}

/// One entry of the guide to the controls.
private struct TipRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 18).foregroundColor(.accentColor)
            Text(text).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
