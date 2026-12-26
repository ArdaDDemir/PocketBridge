import SwiftUI

/// Foldable panel at the bottom of the Calls tab for the experimental hands-free link (HFP), which routes
/// the audio of a call through the Mac.
struct HandsFreeDisclosure: View {
    @ObservedObject var state: AppState
    /// What Dial calls over the hands-free link: the number that the column above shows. Empty if it shows none; on
    /// the keypad, it can also be a name, which cannot be dialed.
    let dialNumber: String
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("Status: %@", state.hfpStatusText))
                        .font(.caption)
                        .foregroundColor(statusColor)
                    Spacer()
                    connectButton
                }
                audioButtons
                callButtons
                Text("Connects the phone with the Bluetooth hands-free profile; call audio flows through the Mac's microphone and speakers.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .controlSize(.small)
            .padding(.top, 6)
        } label: {
            Label("Calls from the Mac (HFP, experimental)", systemImage: "waveform.and.mic")
                .font(.callout.weight(.medium))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.07)))
    }

    /// Green while call audio flows through the Mac, blue while the link is only connected.
    private var statusColor: Color {
        if state.hfpSCOOpen { return .green }
        return state.hfpConnected ? .blue : .secondary
    }

    private var connectButton: some View {
        Button(state.hfpConnected ? L("Disconnect HFP") : L("Connect HFP")) {
            if state.hfpConnected { state.disconnectHandsFree() } else { state.connectHandsFree() }
        }
        .disabled(state.selectedAddress.isEmpty)
    }

    // The buttons for the audio and those for the call have a row each: side by side, their titles do not fit.

    private var audioButtons: some View {
        HStack(spacing: 8) {
            Button("Move Audio to Mac") { state.handsFree.openSCOAudio() }
            Button("Move Audio to Phone") { state.handsFree.closeSCOAudio() }
        }
        .disabled(!state.hfpConnected)
    }

    private var callButtons: some View {
        HStack(spacing: 8) {
            Button("Dial") { state.handsFree.dial(dialNumber) }
                .disabled(!dialNumber.isPhoneNumber)
            Button("Answer") { state.handsFree.acceptCall() }
            Button("End") { state.handsFree.endCall() }
        }
        .disabled(!state.hfpConnected)
    }
}
