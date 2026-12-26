import SwiftUI

/// Popover of the menu bar icon: the state of the phone, four quick actions and the latest notifications.
struct MenuBarPopoverView: View {
    @ObservedObject var state: AppState
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            phoneCard
            quickActions
            recentNotifications
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    // MARK: Phone

    private var phoneCard: some View {
        HStack(spacing: 12) {
            phoneIcon
            nameAndConnection
            Spacer()
            batteryAndLatency
        }
        .padding(10)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var phoneIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(state.connectionState.isConnected
                      ? Color.accentColor.opacity(0.2)
                      : Color.secondary.opacity(0.15))
                .frame(width: 44, height: 44)
            Image(systemName: state.connectionState.isConnected ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                .font(.title2)
                .foregroundColor(state.connectionState.isConnected ? .accentColor : .secondary)
        }
    }

    private var nameAndConnection: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.remoteDeviceName.isEmpty ? "PocketBridge" : state.remoteDeviceName)
                .font(.headline)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle()
                    .fill(state.connectionState.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(state.connectionState.shortLabel)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true) // otherwise it is cut off instead of wrapped
            }
        }
    }

    @ViewBuilder
    private var batteryAndLatency: some View {
        if let percent = state.batteryLevel, state.connectionState.isConnected {
            VStack(alignment: .trailing, spacing: 2) {
                Label(L("%ld%%", percent), systemImage: state.isCharging ? "battery.100.bolt" : "battery.75")
                    .font(.caption.bold())
                if let milliseconds = state.latencyMs {
                    Text(L("%ld ms", milliseconds))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    // MARK: Quick actions

    private var quickActions: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            QuickTileButton(
                title: state.autoClipboardSync ? L("Universal Clipboard") : L("Clipboard Off"),
                icon: "doc.on.clipboard.fill",
                isActive: state.autoClipboardSync && state.connectionState.isConnected,
                help: L("Universal Clipboard (automatic Mac → phone sync)")
            ) {
                state.autoClipboardSync.toggle()
            }

            QuickTileButton(
                title: L("Send File"),
                icon: "paperplane.fill",
                isActive: false
            ) {
                state.pickAndSendFile()
            }
            .disabled(!state.connectionState.isConnected)

            QuickTileButton(
                title: state.isFindingPhone ? L("Stop") : L("Ring Phone"),
                icon: "bell.and.waves.left.and.right.fill",
                isActive: state.isFindingPhone,
                activeTint: .red,
                help: state.isFindingPhone ? L("Stop Ringing") : L("Ring Phone")
            ) {
                state.toggleFindPhone()
            }
            .disabled(!state.connectionState.isConnected)

            QuickTileButton(
                title: L("Media"),
                icon: "playpause.fill",
                isActive: false,
                help: L("Play / pause media on the phone")
            ) {
                state.sendMediaControl("play_pause")
            }
            .disabled(!state.connectionState.isConnected)
        }
    }

    // MARK: Notifications

    private var recentNotifications: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent Notifications")
                .font(.caption.bold())
                .foregroundColor(.secondary)
            if state.notifications.isEmpty {
                Text("No notifications yet.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(state.notifications.prefix(3)) { item in
                    notificationRow(item)
                }
            }
        }
    }

    private func notificationRow(_ item: NotificationItem) -> some View {
        HStack(spacing: 8) {
            AppIconBadge(data: item.iconData, fallbackName: item.appName, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title.isEmpty ? item.appName : item.title)
                    .font(.caption.bold())
                    .lineLimit(1)
                Text(item.text)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Open Main Window", action: onOpenMain)
                .buttonStyle(.borderedProminent)
            Spacer()
            Button("Quit", action: onQuit)
                .buttonStyle(.borderless)
                .foregroundColor(.secondary)
        }
    }
}

/// One tile of the quick actions: a symbol and a short title on a colored background while active.
private struct QuickTileButton: View {
    let title: String
    let icon: String
    let isActive: Bool
    /// Background while active.
    var activeTint: Color = .accentColor
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.callout)
                    .foregroundColor(isActive ? .white : .accentColor)
                Text(title)
                    .font(.caption.bold())
                    .foregroundColor(isActive ? .white : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(isActive ? activeTint : Color.secondary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(TooltipModifier(text: help))
    }
}

/// Tooltip for a view that does not always have one. `.help` creates a tooltip area even for an empty
/// text, so it is only applied when there is something to show.
private struct TooltipModifier: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if text.isEmpty {
            content
        } else {
            content.help(text)
        }
    }
}
