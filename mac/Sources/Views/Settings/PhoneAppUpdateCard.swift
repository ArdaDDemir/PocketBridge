import SwiftUI

/// The version of the phone app next to the one that ships inside the Mac app, and the progress of an
/// update from one to the other (see AppState+PhoneUpdate.swift).
struct PhoneAppUpdateCard: View {
    @ObservedObject var state: AppState

    var body: some View {
        GroupBox("Phone App") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 18) {
                    versionColumn(L("Installed version"), installedVersion)
                    versionColumn(L("Bundled version"), bundledVersion)
                    Spacer()
                    updateButton
                }
                if let progress = state.phoneUpdateProgress {
                    ProgressView(value: progress)
                }
                if !state.phoneUpdateStatus.isEmpty {
                    Text(state.phoneUpdateStatus)
                        .font(.caption)
                        .foregroundColor(state.phoneUpdateNeedsAttention ? .orange : .secondary)
                }
                Text("The new phone version ships inside the Mac app and is installed over Wi-Fi, encrypted, when the phone connects. Some phones ask for your confirmation first, for example those with Android 10 or 11.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(8)
        }
    }

    private var installedVersion: String {
        state.phoneAppVersion.map { String($0) } ?? "—"
    }

    private var bundledVersion: String {
        state.bundledPhoneVersion.map { String($0) } ?? L("None")
    }

    private func versionColumn(_ title: String, _ version: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            // verbatim: a version number must not be shown like an amount ("491.680").
            Text(verbatim: version)
                .font(.system(.body, design: .monospaced))
        }
    }

    /// Without an update, a note that the phone is up to date takes its place. A build without the phone app
    /// inside shows neither, because it has nothing to compare the phone with.
    @ViewBuilder
    private var updateButton: some View {
        if state.phoneUpdateAvailable {
            Button("Update Now") { state.checkPhoneAppUpdate(automatic: false) }
                .buttonStyle(.borderedProminent)
                .disabled(!state.connectionState.isConnected || state.phoneUpdateProgress != nil)
        } else if state.phoneAppVersion != nil && state.bundledPhoneVersion != nil {
            Label("Up to date", systemImage: "checkmark.seal.fill").foregroundColor(.green)
        }
    }
}
