import SwiftUI

/// Centered line above the first message of a day, with the name of that day.
struct DaySeparator: View {
    let date: Date

    var body: some View {
        Text(date.dayHeading)
            .font(.caption.weight(.medium))
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
    }
}
