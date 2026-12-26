import SwiftUI

/// Opens a link on the phone, and sends the Mac clipboard or a file to it.
struct LinksAndClipboardCard: View {
    @ObservedObject var state: AppState

    var body: some View {
        OverviewCard(title: L("Links & Clipboard"), icon: "arrow.triangle.2.circlepath") {
            OpenLinkField(state: state, buttonTitle: L("Open"))
            HStack {
                Button {
                    state.sendMacClipboardToPhone()
                } label: {
                    Label("Send Mac Clipboard", systemImage: "doc.on.clipboard")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .disabled(!state.connectionState.isConnected)
                Spacer()
                Button {
                    state.pickAndSendFile()
                } label: {
                    Label("Send File", systemImage: "paperplane.fill")
                }
                .disabled(!state.connectionState.isConnected)
            }
        }
    }
}
