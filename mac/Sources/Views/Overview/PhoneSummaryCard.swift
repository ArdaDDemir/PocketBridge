import SwiftUI

/// The phone's name, connection, battery and latency, with the buttons that take a photo and ring the phone.
struct PhoneSummaryCard: View {
    @ObservedObject var state: AppState

    /// Brand orange, the same two colors as the background of the app icon (brand/gen_assets.py).
    private static let brandOrange = LinearGradient(
        colors: [Color(red: 1.0, green: 0.42, blue: 0.18), Color(red: 0.91, green: 0.28, blue: 0.06)],
        startPoint: .top,
        endPoint: .bottom
    )

    var body: some View {
        HStack(spacing: 16) {
            phoneIcon
            nameAndDetails
            Spacer()
            takePhotoButton
            ringButton
        }
        .padding(16)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var phoneIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Self.brandOrange)
                .frame(width: 64, height: 64)
            Image(systemName: "iphone.gen3")
                .font(.system(size: 30))
                .foregroundColor(.white)
        }
    }

    private var nameAndDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(state.remoteDeviceName.isEmpty ? L("Android Phone") : state.remoteDeviceName)
                .font(.title2.bold())
            Text(state.connectionState.shortLabel)
                .font(.subheadline)
                .foregroundColor(state.connectionState.isConnected ? .green : .secondary)
            HStack(spacing: 12) {
                if let percent = state.batteryLevel {
                    Label(state.isCharging ? L("Battery: %ld%% (charging)", percent) : L("Battery: %ld%%", percent),
                          systemImage: state.isCharging ? "bolt.fill" : "battery.75")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let milliseconds = state.latencyMs {
                    Label(L("Latency: %ld ms", milliseconds), systemImage: "wave.3.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var takePhotoButton: some View {
        Button {
            state.requestCameraPhoto()
        } label: {
            Label("Take Photo", systemImage: "camera.fill")
        }
        .disabled(!state.connectionState.isConnected)
    }

    private var ringButton: some View {
        Button {
            state.toggleFindPhone()
        } label: {
            Label(state.isFindingPhone ? L("Stop Ringing") : L("Ring Phone"),
                  systemImage: "bell.and.waves.left.and.right.fill")
        }
        .buttonStyle(.borderedProminent)
        .tint(state.isFindingPhone ? .red : .accentColor)
        .disabled(!state.connectionState.isConnected)
    }
}
