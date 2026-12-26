import SwiftUI

/// Round button with an SF Symbol. The tint `.secondary` makes it a quiet gray button for minor actions.
struct CircleActionButton: View {
    let systemImage: String
    let tint: Color
    let name: String
    var size: CGFloat = 32
    let action: () -> Void

    private var isQuiet: Bool { tint == .secondary }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundColor(isQuiet ? .primary : .white)
                .frame(width: size, height: size)
                .background(Circle().fill(isQuiet ? Color.secondary.opacity(0.18) : tint))
        }
        .buttonStyle(.plain)
        .named(name)
    }
}
