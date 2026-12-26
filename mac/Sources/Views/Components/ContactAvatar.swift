import SwiftUI

/// Round avatar with a contact's initials. The color is derived from the name, so a contact looks the
/// same in every list.
struct ContactAvatar: View {
    let name: String
    let size: CGFloat

    private static let palette: [Color] = [
        Color(red: 0.25, green: 0.52, blue: 0.96), Color(red: 0.55, green: 0.36, blue: 0.93),
        Color(red: 0.93, green: 0.40, blue: 0.47), Color(red: 0.98, green: 0.58, blue: 0.22),
        Color(red: 0.20, green: 0.70, blue: 0.48), Color(red: 0.12, green: 0.66, blue: 0.78),
        Color(red: 0.84, green: 0.38, blue: 0.75), Color(red: 0.45, green: 0.52, blue: 0.62)
    ]

    var body: some View {
        let letters = initials
        Group {
            if letters.isEmpty {
                // A number that is not in the contacts: a phone symbol instead of initials.
                Image(systemName: "phone.fill")
                    .font(.system(size: size * 0.4, weight: .semibold))
            } else {
                Text(letters)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            }
        }
        .foregroundColor(.white)
        .frame(width: size, height: size)
        .background(Circle().fill(LinearGradient(colors: [color.opacity(0.85), color],
                                                 startPoint: .top, endPoint: .bottom)))
        .accessibilityHidden(true) // the name always stands next to it
    }

    /// Uses its own hash because `hashValue` is different every time the app starts.
    private var color: Color {
        let hash = name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }
        return Self.palette[abs(hash) % Self.palette.count]
    }

    /// First letters of the first two words that begin with a letter; empty for a bare number.
    private var initials: String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter == true }
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0) }
        return letters.joined().uppercased(with: .current) // in Turkish, i becomes İ
    }
}
