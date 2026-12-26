import SwiftUI

/// Strip at the top of the main window while the phone rings or a call is active.
struct IncomingCallBanner: View {
    let call: CallInfo
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "phone.arrow.down.left.fill")
                .foregroundColor(.green)
            caller
            Spacer()
            buttons
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.12))
    }

    private var caller: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(call.statusTitle)
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 6) {
                Text(call.displayName)
                    .font(.headline)
                if let number = call.numberBesideName {
                    Text(number)
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if call.isRinging {
            Button("Answer") {
                state.sendCallAction("answer")
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            Button("Reject") {
                state.sendCallAction("reject")
            }
            .buttonStyle(.bordered)
            .tint(.red)
        } else {
            Button("End") {
                state.sendCallAction("reject")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
    }
}
