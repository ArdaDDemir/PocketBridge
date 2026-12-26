import AppKit
import SwiftUI

/// One contact with all its numbers. Each number can be copied, taken over into the keypad or dialed.
struct ContactDetailCard: View {
    @ObservedObject var state: AppState
    let name: String
    let numbers: [String]
    let onEditNumber: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ContactAvatar(name: name, size: 96)
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                    .padding(.top, 30)
                Text(name)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                numberList
                if let first = numbers.first {
                    dialButton(number: first)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private var numberList: some View {
        VStack(spacing: 0) {
            ForEach(Array(numbers.enumerated()), id: \.element) { index, number in
                numberRow(number, position: index + 1)
                if index < numbers.count - 1 { Divider().padding(.leading, 16) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.secondary.opacity(0.08)))
        .frame(maxWidth: 440)
    }

    private func numberRow(_ number: String, position: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(numbers.count > 1 ? L("Phone %ld", position) : L("Phone"))
                    .font(.caption).foregroundColor(.secondary)
                Text(number).font(.system(.body, design: .rounded).weight(.medium))
                    .textSelection(.enabled)
            }
            Spacer()
            CircleActionButton(systemImage: "doc.on.doc", tint: .secondary, name: L("Copy number")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(number, forType: .string)
            }
            CircleActionButton(systemImage: "circle.grid.3x3.fill", tint: .blue, name: L("Edit in keypad")) {
                onEditNumber(number)
            }
            CircleActionButton(systemImage: "phone.fill", tint: .green, name: L("Dial on Phone")) {
                state.sendCallAction("dial", number: number)
            }
            .disabled(!state.connectionState.isConnected)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func dialButton(number: String) -> some View {
        Button {
            state.sendCallAction("dial", number: number)
        } label: {
            Label("Dial", systemImage: "phone.fill")
                .font(.headline)
                .frame(width: 200, height: 34)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
        .controlSize(.large)
        .disabled(!state.connectionState.isConnected)
    }
}
