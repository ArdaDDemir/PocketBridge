import SwiftUI

/// What a tab shows while it has no content: a large symbol, a title and one or two sentences of
/// explanation, centered in the free space.
struct EmptyStateView: View {
    let icon: String
    let title: String
    let detail: String
    let maxTextWidth: CGFloat

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary)
            Text(title).font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: maxTextWidth)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
