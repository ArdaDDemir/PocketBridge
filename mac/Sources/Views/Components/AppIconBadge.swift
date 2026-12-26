import AppKit
import SwiftUI

/// Icon of the phone app a notification came from, or the app's first letter when the phone sent no icon.
struct AppIconBadge: View {
    let data: Data?
    let fallbackName: String
    let size: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
    }

    var body: some View {
        if let data = data, let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(shape)
        } else {
            ZStack {
                shape
                    .fill(Color.accentColor.opacity(0.18))
                    .frame(width: size, height: size)
                Text(String(fallbackName.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundColor(.accentColor)
            }
        }
    }
}
