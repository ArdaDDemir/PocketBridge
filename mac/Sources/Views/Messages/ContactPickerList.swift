import SwiftUI

/// Suggestions below a recipient field: the contacts that match what was typed so far. A click picks
/// one; without a match the list takes no space at all.
struct ContactPickerList: View {
    let contacts: [ContactItem]
    let onPick: (ContactItem) -> Void

    var body: some View {
        if !contacts.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(contacts) { contact in
                        Button {
                            onPick(contact)
                        } label: {
                            row(contact)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 150)
        }
    }

    private func row(_ contact: ContactItem) -> some View {
        HStack {
            Text(contact.name).font(.subheadline.bold())
            Spacer()
            Text(contact.number)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
