import SwiftUI

/// Small card for an incoming or active call that floats above all other windows.
///
/// It is visible while another app is in front, and macOS draws system buttons in a pale gray then. That
/// is why answer and reject are plain circles: they keep their color in every situation.
struct FloatingCallCardView: View {
    let call: CallInfo
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            phoneIcon
            caller
                .frame(maxWidth: .infinity, alignment: .leading)
            buttons
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 350)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    private var phoneIcon: some View {
        ZStack {
            Circle()
                .fill(Color.green.opacity(0.22))
                .frame(width: 42, height: 42)
            Image(systemName: "phone.fill")
                .font(.title3)
                .foregroundColor(.green)
        }
    }

    private var caller: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(call.statusTitle)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(call.displayName)
                .font(.headline)
                .lineLimit(1)
            if let number = call.numberBesideName {
                Text(number)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    /// The red button comes last, so that it keeps its place when the call is answered and the green one disappears.
    /// Otherwise a second click on Answer would end the call.
    private var buttons: some View {
        HStack(spacing: 8) {
            if call.isRinging {
                CircleActionButton(systemImage: "phone.fill", tint: .green, name: L("Answer"), size: 38) {
                    state.sendCallAction("answer")
                }
            }
            CircleActionButton(systemImage: "phone.down.fill", tint: .red, name: L("Reject / End"), size: 38) {
                state.sendCallAction("reject")
            }
        }
    }
}
