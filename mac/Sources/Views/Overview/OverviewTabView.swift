import SwiftUI

/// The Overview tab: the phone at a glance, shortcuts for media, links and clipboard, and the latest
/// notifications.
struct OverviewTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if state.phoneUpdateProgress != nil || state.phoneUpdateNeedsAttention {
                    PhoneUpdateBanner(state: state)
                }
                PhoneSummaryCard(state: state)
                HStack(alignment: .top, spacing: 14) {
                    MediaCard(state: state)
                    LinksAndClipboardCard(state: state)
                }
                recentNotifications
            }
            .padding(18)
        }
    }

    private var recentNotifications: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Notifications")
                .font(.headline)
            if state.notifications.isEmpty {
                Text(noNotificationsHint)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(state.notifications.prefix(5)) { item in
                    notificationRow(item)
                }
            }
        }
    }

    private var noNotificationsHint: String {
        state.connectionState.isConnected
            ? L("Incoming notifications appear here and in Notification Center with their real app icons.")
            : L("Once connected, phone notifications appear here and in Notification Center with their real app icons.")
    }

    private func notificationRow(_ item: NotificationItem) -> some View {
        HStack(spacing: 10) {
            AppIconBadge(data: item.iconData, fallbackName: item.appName, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(item.appName).font(.caption.bold()).foregroundColor(.accentColor)
                    Spacer()
                    Text(item.date.listLabel).font(.caption2).foregroundColor(.secondary)
                }
                Text(item.summaryLine)
                    .font(.callout)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Progress of an automatic update of the phone app, or what the user has to do to let it continue.
private struct PhoneUpdateBanner: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: state.phoneUpdateNeedsAttention
                  ? "exclamationmark.triangle.fill"
                  : "arrow.down.circle.fill")
                .foregroundColor(state.phoneUpdateNeedsAttention ? .orange : .accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.phoneUpdateStatus).font(.callout)
                if let progress = state.phoneUpdateProgress { ProgressView(value: progress) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }
}
