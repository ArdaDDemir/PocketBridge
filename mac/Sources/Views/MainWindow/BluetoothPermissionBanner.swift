import SwiftUI

/// Shown when the macOS Bluetooth permission was denied: macOS never asks again by itself.
struct BluetoothPermissionBanner: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bluetooth permission off").font(.subheadline.bold())
                Text("PocketBridge cannot connect to the phone. Reset the permission (the app restarts and asks again) or turn it on in System Settings.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("System Settings") { state.openBluetoothPrivacySettings() }
            Button("Reset Permission and Ask Again") { state.resetBluetoothPermissionAndRelaunch() }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }
}
