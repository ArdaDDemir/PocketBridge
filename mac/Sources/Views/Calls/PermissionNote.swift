import SwiftUI

/// Stands above a list that is stored on the Mac while a permission is missing on the phone: the entries are still
/// there, but nothing new arrives.
struct PermissionNote: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock.fill").foregroundColor(.orange)
            Text(text).foregroundColor(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.12)))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}
