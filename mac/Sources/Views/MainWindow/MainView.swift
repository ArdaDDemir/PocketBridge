import SwiftUI

/// The tabs of the main window, in the order of the sidebar.
enum AppTab: String, CaseIterable, Identifiable {
    case overview, messages, notifications, calls, photos, transfer, mirror, diagnostics, settings, logs

    var id: String { rawValue }

    /// Name shown in the sidebar. It follows the language; the identity (`rawValue`) does not.
    var title: String {
        switch self {
        case .overview: return L("Overview")
        case .messages: return L("Messages")
        case .notifications: return L("Notifications")
        case .calls: return L("Calls")
        case .photos: return L("Photos")
        case .transfer: return L("Files & Links")
        case .mirror: return L("Screen Mirroring")
        case .diagnostics: return L("Test Center")
        case .settings: return L("Security")
        case .logs: return L("Log")
        }
    }

    /// SF Symbol shown next to the name.
    var icon: String {
        switch self {
        case .overview: return "sparkles.rectangle.stack.fill"
        case .messages: return "message.fill"
        case .notifications: return "bell.badge.fill"
        case .calls: return "phone.fill"
        case .photos: return "photo.on.rectangle.angled"
        case .transfer: return "arrow.up.arrow.down.circle.fill"
        case .mirror: return "rectangle.on.rectangle.angled"
        case .diagnostics: return "checkmark.shield.fill"
        case .settings: return "gearshape.fill"
        case .logs: return "terminal.fill"
        }
    }
}

/// The main window: the header, banners for things that need attention now, the sidebar and the selected tab.
struct MainView: View {
    @ObservedObject var state: AppState
    @State private var selectedTab: AppTab

    init(state: AppState, initialTab: AppTab = .overview) {
        self.state = state
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(state: state)
            Divider()
            banners
            HStack(spacing: 0) {
                Sidebar(state: state, selectedTab: $selectedTab)
                Divider()
                selectedTabView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 580)
    }

    /// Visible above every tab: missing Bluetooth permission, a call in progress, a captured one-time code.
    @ViewBuilder
    private var banners: some View {
        if state.bluetoothPermissionDenied {
            BluetoothPermissionBanner(state: state)
            Divider()
        }
        if let call = state.activeCall {
            IncomingCallBanner(call: call, state: state)
            Divider()
        }
        if let otp = state.lastOtp {
            OtpBannerCard(
                otp: otp,
                onCopy: { state.copyLastOtp() },
                onDismiss: { state.lastOtp = nil }
            )
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var selectedTabView: some View {
        switch selectedTab {
        case .overview:
            OverviewTabView(state: state)
        case .messages:
            MessagesTabView(state: state)
        case .notifications:
            NotificationsTabView(state: state)
        case .calls:
            CallsTabView(state: state)
        case .photos:
            PhotosTabView(state: state)
        case .transfer:
            FilesTabView(state: state)
        case .mirror:
            MirrorTabView(state: state, receiver: state.screenMirror)
        case .diagnostics:
            DiagnosticsTabView(state: state)
        case .settings:
            SettingsTabView(state: state)
        case .logs:
            LogsTabView(state: state)
        }
    }
}

/// Left column of the main window: the list of tabs, and below it the clipboard switch and this Mac's
/// Bluetooth address.
private struct Sidebar: View {
    @ObservedObject var state: AppState
    @Binding var selectedTab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            tabs
            clipboardAndAddress
                .padding([.horizontal, .bottom], 10)
        }
        .frame(width: 185)
        .background(.ultraThinMaterial)
    }

    /// Banners can leave too little room for all tabs in a low window. Then the tabs scroll; otherwise the sidebar
    /// would push the header out of the window.
    private var tabs: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(AppTab.allCases) { tab in
                    tabButton(tab)
                }
            }
            .padding(10)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func tabButton(_ tab: AppTab) -> some View {
        Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.icon)
                    .frame(width: 18)
                    .foregroundColor(selectedTab == tab ? .accentColor : .secondary)
                Text(tab.title)
                    .font(.subheadline.weight(selectedTab == tab ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if tab == .notifications && !state.notifications.isEmpty {
                    notificationCount
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selectedTab == tab ? Color.accentColor.opacity(0.15) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle()) // otherwise only the icon and the text react to clicks
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
    }

    private var notificationCount: some View {
        Text(verbatim: String(state.notifications.count))
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.2))
            .clipShape(Capsule())
    }

    private var clipboardAndAddress: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Clipboard Sync", isOn: $state.autoClipboardSync)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Divider()

            Text("Mac Bluetooth Address")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(state.localMacBluetoothAddress)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
