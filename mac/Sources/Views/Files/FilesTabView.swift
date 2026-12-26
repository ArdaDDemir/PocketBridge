import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Files & Links tab: a drop zone and a link field for sending, and the list of transfers in both
/// directions.
struct FilesTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FileDropZone(state: state)
            OpenLinkField(state: state, buttonTitle: L("Open on Phone"))
            transfersHeader
            if state.transfers.isEmpty {
                Text("No file transfers yet. You can also send something here from the phone with Share → Send to Mac (PocketBridge) in any app.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List(state.transfers) { transfer in
                    TransferRow(transfer: transfer)
                }
            }
        }
        .padding(18)
    }

    private var transfersHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Transfers")
                .font(.headline)
            Text("Incoming files are saved to the PocketBridge folder in Downloads.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

/// Sends the files that are dropped on it, or the ones chosen with its button. Accepts nothing while no phone
/// is connected.
private struct FileDropZone: View {
    @ObservedObject var state: AppState
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.up.doc.on.clipboard")
                .font(.system(size: 32))
                .foregroundColor(isTargeted ? .accentColor : .secondary)
            Text("Drop files here")
                .font(.headline)
            Text("Sent encrypted · Saved to the PocketBridge folder in Downloads · Over 25 MB only on the same Wi-Fi network")
                .font(.caption)
                .foregroundColor(.secondary)
            Button("Choose File and Send to Phone") {
                state.pickAndSendFile()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!state.connectionState.isConnected)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(isTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6]))
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDrop(of: state.connectionState.isConnected ? [.fileURL] : [], isTargeted: $isTargeted,
                perform: sendDroppedFiles)
    }

    private func sendDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url = url {
                    // The provider answers on a background queue.
                    DispatchQueue.main.async {
                        state.sendFile(at: url)
                    }
                }
            }
        }
        return true
    }
}

/// One transfer: its direction, the file name, and the progress, the error or the result.
private struct TransferRow: View {
    let transfer: FileTransferRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.incoming ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .foregroundColor(transfer.incoming ? .blue : .green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(transfer.fileName).font(.subheadline.bold())
                progressOrResult
            }
            Spacer()
            if transfer.completed, let url = transfer.localURL {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var progressOrResult: some View {
        if !transfer.completed && transfer.failedReason == nil {
            // Some apps on the phone do not say how large a file is. Without a value the bar just keeps moving.
            ProgressView(value: transfer.totalSize > 0 ? transfer.progress : nil)
                .progressViewStyle(.linear)
        } else if let reason = transfer.failedReason {
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundColor(.red)
        } else {
            Label(resultText, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// For example "2.1 MB · received · Wi-Fi". The size is what was really transferred, not what was announced.
    private var resultText: String {
        [AppState.formatBytes(transfer.transferredBytes),
         transfer.incoming ? L("received") : L("sent"),
         transfer.viaWifi ? L("Wi-Fi") : "Bluetooth"].joined(separator: " · ")
    }
}
