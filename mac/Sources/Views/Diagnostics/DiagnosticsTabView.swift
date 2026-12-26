import SwiftUI

/// The Test Center tab: runs the end-to-end self test and shows the result of every step.
struct DiagnosticsTabView: View {
    @ObservedObject var state: AppState

    private var passedCount: Int {
        state.diagnosticTests.filter {
            if case .passed = $0.status { return true }
            return false
        }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            encryptionSummary
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(state.diagnosticTests) { test in
                        TestRow(test: test)
                    }
                }
            }
        }
        .padding(16)
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("End-to-End Test Center")
                    .font(.title2.weight(.bold))
                Text("One click tests Bluetooth, AES-256-GCM encryption, permissions, Notification Center, SMS, Universal Clipboard, 64 KB file integrity (SHA-256) and the HFP profile on both devices at once.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if state.isRunningDiagnostics {
                Button("Stop") {
                    state.stopDiagnostics()
                }
                .tint(.red)
            } else {
                Button {
                    state.runAllDiagnostics()
                } label: {
                    Label("Run All Tests", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!state.connectionState.isConnected)
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Whether the session is encrypted, the code to compare with the phone, and the number of passed tests.
    private var encryptionSummary: some View {
        HStack(spacing: 12) {
            Image(systemName: state.e2eeEstablished ? "lock.shield.fill" : "lock.open.fill")
                .foregroundColor(state.e2eeEstablished ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.e2eeEstablished
                     ? L("End-to-End Encryption Active (P-256 ECDH + HKDF-SHA256 + AES-256-GCM)")
                     : L("Waiting for the encrypted session — connect to your phone first"))
                    .font(.subheadline.bold())
                Text(state.e2eeEstablished
                     ? L("Verification fingerprint: %@ — must match the code shown on the phone. Plain-text packets are rejected.", state.e2eeSafetyCode)
                     : L("Every connection creates fresh ephemeral keys (forward secrecy) with counter-based replay protection."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Text(L("%ld/%ld passed", passedCount, state.diagnosticTests.count))
                .font(.headline)
                .foregroundColor(passedCount == state.diagnosticTests.count ? .green : .secondary)
        }
        .padding(12)
        .background((state.e2eeEstablished ? Color.green : Color.orange).opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// One step of the self test: its status, what it checks, the result and how long it took.
private struct TestRow: View {
    let test: DiagnosticTestItem

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(test.title).font(.subheadline.bold())
                Text(test.subtitle).font(.caption2).foregroundColor(.secondary)
                Text(test.status.label)
                    .font(.caption)
                    .foregroundColor(statusColor)
            }
            Spacer()
            if let milliseconds = test.durationMs {
                Text(L("%ld ms", milliseconds))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch test.status {
        case .idle:
            Image(systemName: "circle").foregroundColor(.secondary)
        case .running:
            ProgressView().controlSize(.small)
        case .passed:
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .warning:
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundColor(.red)
        }
    }

    private var statusColor: Color {
        switch test.status {
        case .idle: return .secondary
        case .running: return .accentColor
        case .passed: return .green
        case .warning: return .orange
        case .failed: return .red
        }
    }
}
