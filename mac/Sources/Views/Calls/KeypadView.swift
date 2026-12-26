import SwiftUI

/// Keypad that dials on the phone. It suggests a contact whose name or number matches what was typed.
///
/// A low window and the banners above it leave little height. The keys share what there is, and when even the
/// smallest ones do not fit, they scroll below the number.
struct KeypadView: View {
    @ObservedObject var state: AppState
    @Binding var number: String

    private static let rows: [[(digit: String, letters: String)]] = [
        [("1", ""), ("2", "ABC"), ("3", "DEF")],
        [("4", "GHI"), ("5", "JKL"), ("6", "MNO")],
        [("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ")],
        [("*", ""), ("0", "+"), ("#", "")]
    ]

    var body: some View {
        VStack(spacing: 8) {
            numberField
            contactSuggestion
            ViewThatFits(in: .vertical) {
                keys
                ScrollView { keys.frame(maxWidth: .infinity) }
            }
        }
        .padding(.vertical, 8)
    }

    private var numberField: some View {
        HStack {
            TextField("Number", text: $number)
                .font(.system(size: 28, weight: .medium, design: .rounded))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
            if !number.isEmpty {
                Button { number.removeLast() } label: {
                    Image(systemName: "delete.left").font(.title3)
                }
                .buttonStyle(.borderless)
                .named(L("Delete"))
            }
        }
        .frame(width: 280)
    }

    @ViewBuilder
    private var contactSuggestion: some View {
        if let match = state.searchContacts(number, limit: 1).first, !number.isEmpty {
            Button {
                number = match.number
            } label: {
                HStack(spacing: 8) {
                    ContactAvatar(name: match.name, size: 22)
                    Text(match.name).font(.callout.weight(.medium))
                    Text(match.number).font(.caption).foregroundColor(.secondary)
                }
            }
            .buttonStyle(.plain)
        } else {
            Text(" ").frame(height: 22) // as high as a suggestion, so that the keys do not move while typing
        }
    }

    private var keys: some View {
        VStack(spacing: 10) {
            ForEach(Self.rows.indices, id: \.self) { row in
                HStack(spacing: 18) {
                    ForEach(Self.rows[row], id: \.digit) { key in
                        KeypadKey(digit: key.digit, letters: key.letters) { number.append(key.digit) }
                    }
                }
            }
            dialButton
        }
    }

    private var dialButton: some View {
        Button {
            state.sendCallAction("dial", number: number)
        } label: {
            Image(systemName: "phone.fill")
                .resizable()
                .scaledToFit()
                .scaleEffect(0.4)
                .foregroundColor(.white)
                .onRoundKey(Color.green)
        }
        .buttonStyle(.plain)
        .disabled(!canDial)
        .opacity(canDial ? 1 : 0.4)
        .named(L("Dial on Phone"))
    }

    /// A name in the number field finds a contact, but the phone would dial its letters as digits.
    private var canDial: Bool {
        state.connectionState.isConnected && number.isPhoneNumber
    }
}

/// One key with its digit and, if it is large enough, the letters below it.
private struct KeypadKey: View {
    let digit: String
    let letters: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) {
                    digitText
                    Text(letters.isEmpty ? " " : letters)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
                digitText
            }
            .onRoundKey(Color.secondary.opacity(isHovering ? 0.22 : 0.13))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var digitText: some View {
        Text(digit)
            .font(.system(size: 26, weight: .regular, design: .rounded))
            .minimumScaleFactor(0.5)
    }
}

private extension View {
    /// Puts the label of a key on a circle that is as large as its share of the height allows. A click beside a small
    /// circle counts too. The ideal height is the smallest one because `ViewThatFits` goes by it: the keys only scroll
    /// when they cannot shrink any further.
    func onRoundKey(_ color: Color) -> some View {
        frame(width: 66)
            .frame(minHeight: 26, idealHeight: 26, maxHeight: 66)
            .background(Circle().fill(color))
            .contentShape(Rectangle())
    }
}
