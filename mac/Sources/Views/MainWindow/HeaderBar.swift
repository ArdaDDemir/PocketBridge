import SwiftUI

/// Top of the main window: choosing and connecting the phone on the left, the state of the link on the right,
/// and below them why the phone could not be connected.
struct HeaderBar: View {
    @ObservedObject var state: AppState
    /// Why the last attempt to connect failed. It stays while the app tries again, so that the user has time to
    /// read it and the page below does not jump with every attempt.
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                connectionDot
                phonePicker
                refreshButton
                connectButtons

                Spacer()

                encryptionBadge
                latency
                battery
                connectionStatus
            }
            failureRow
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onChange(of: state.connectionState, initial: true) {
            switch state.connectionState {
            case .failed(let reason): failure = reason
            case .disconnected, .connected: failure = nil
            case .queryingSDP, .connecting, .handshaking: break // trying again
            }
        }
    }

    // MARK: Left side: choosing and connecting the phone

    private var connectionDot: some View {
        Circle()
            .fill(state.connectionState.isConnected ? Color.green : Color.orange)
            .frame(width: 10, height: 10)
    }

    private var phonePicker: some View {
        Picker("Android Phone", selection: Binding(
            get: { state.selectedAddress },
            set: { state.selectPhone($0) }
        )) {
            // The saved phone is missing after it was removed in the Bluetooth settings, or without the Bluetooth
            // permission. A picker without a row for its selection is blank.
            if !state.pairedDevices.contains(where: { $0.address == state.selectedAddress }) {
                Text(state.selectedAddress.isEmpty ? L("No paired Bluetooth device") : L("Phone not found"))
                    .tag(state.selectedAddress)
            }
            ForEach(state.pairedDevices) { device in
                Text(verbatim: "\(device.name) (\(device.address))").tag(device.address)
            }
        }
        .labelsHidden()
        .frame(maxWidth: 280)
    }

    private var refreshButton: some View {
        Button {
            state.refreshPairedDevices()
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .named(L("Refresh paired Bluetooth devices"))
    }

    @ViewBuilder
    private var connectButtons: some View {
        if state.connectionState.isConnected {
            Button("Disconnect") {
                state.disconnect()
            }
        } else {
            Button("Connect") {
                state.connectSelected()
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.selectedAddress.isEmpty || state.connectionState.isAttemptRunning)
            // Also after a failure, because the app then waits a while and tries again, without end.
            if state.connectionState != .disconnected {
                Button("Cancel") {
                    state.disconnect()
                }
                .help("Stop trying to connect")
            }
        }
    }

    // MARK: Right side: state of the link

    @ViewBuilder
    private var encryptionBadge: some View {
        if state.e2eeEstablished && !state.e2eeSafetyCode.isEmpty {
            Label(L("E2EE %@", state.e2eeSafetyCode), systemImage: "lock.shield.fill")
                .font(.system(.caption, design: .monospaced).bold())
                .foregroundColor(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14))
                .clipShape(Capsule())
                .help("P-256 ECDH + AES-256-GCM end-to-end encryption is active. The code must match the 6-digit code shown on the phone.")
        }
    }

    @ViewBuilder
    private var latency: some View {
        if let milliseconds = state.latencyMs, state.connectionState.isConnected {
            Text(L("%ld ms", milliseconds))
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var battery: some View {
        if let percent = state.batteryLevel, state.connectionState.isConnected {
            Label(L("%ld%%", percent), systemImage: state.isCharging ? "battery.100.bolt" : "battery.75")
                .font(.callout)
                .foregroundColor(.secondary)
        }
    }

    /// Only while not connected (searching, connecting). Once connected, the green dot, the encryption badge
    /// and the phone picker already say so. A failure has a row of its own.
    @ViewBuilder
    private var connectionStatus: some View {
        switch state.connectionState {
        case .connected, .failed:
            EmptyView()
        case .disconnected, .queryingSDP, .connecting, .handshaking:
            Text(state.connectionState.label)
                .font(.callout)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
                .help(state.connectionState.label)
        }
    }

    // MARK: Below: what went wrong

    /// As wide as the window, because some reasons are whole sentences that say what to do.
    @ViewBuilder
    private var failureRow: some View {
        if let failure = failure {
            Label {
                Text(failure)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
            }
            .font(.callout)
        }
    }
}
