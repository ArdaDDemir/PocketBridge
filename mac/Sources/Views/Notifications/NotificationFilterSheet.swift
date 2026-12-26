import SwiftUI

/// The sheet behind the Filter button of the Notifications tab: mutes the Mac altogether or turns
/// single apps off. An app that is off is filtered on the phone already, so its notifications no
/// longer reach the Mac (see `togglePackageBlocked`).
struct NotificationFilterSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Per-App Notification Filter")
                    .font(.headline)
                Spacer()
                Button("Close") { dismiss() }
            }
            Toggle("Do Not Disturb (mute all Mac notifications)", isOn: $state.dndEnabled)
            Divider()
            if state.knownApps.isEmpty {
                Text("Apps appear here as notifications arrive from your phone; turn off the ones you do not want.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 16)
            } else {
                List(state.knownApps) { app in
                    appToggle(app)
                }
            }
        }
        .padding(16)
        .frame(width: 420, height: 380)
    }

    /// On means that notifications of this app are shown.
    private func appToggle(_ app: KnownAppEntry) -> some View {
        Toggle(isOn: Binding(
            get: { !state.blockedPackages.contains(app.packageName) },
            set: { _ in state.togglePackageBlocked(app.packageName) }
        )) {
            VStack(alignment: .leading, spacing: 1) {
                Text(app.appName).font(.subheadline.bold())
                Text(app.packageName).font(.caption2).foregroundColor(.secondary)
            }
        }
    }
}
