import SwiftUI

/// All contacts of the phone, grouped by first letter, with a search field: the left column of the Calls
/// tab in its "Contacts" mode.
struct ContactDirectoryList: View {
    @ObservedObject var state: AppState
    @Binding var query: String
    let selectedName: String?
    let onSelect: (String) -> Void

    /// The contacts below one letter of the list.
    private struct LetterGroup: Identifiable {
        let letter: String
        let contacts: [ContactItem]

        var id: String { letter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
            if state.contacts.isEmpty {
                emptyState
            } else {
                if state.contactsPermissionMissing { PermissionNote(text: permissionHint) }
                contactList
            }
        }
        .background(Color.secondary.opacity(0.04))
    }

    private var permissionHint: String {
        L("On the phone, PocketBridge → Permissions → App permissions (Contacts) must be on.")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Contacts")
                .font(.title2.weight(.bold))
            Spacer()
            Text(L("%ld contacts", Set(state.contacts.map(\.name)).count))
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                state.requestContactsRefresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .named(L("Refresh contacts from phone"))
            .disabled(!state.connectionState.isConnected)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
            TextField("Name or number", text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .named(L("Clear"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.secondary.opacity(0.12)))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var emptyState: some View {
        Spacer()
        VStack(spacing: 8) {
            Image(systemName: "person.2.slash").font(.largeTitle).foregroundColor(.secondary)
            Text("Contacts not loaded yet").font(.headline)
            Text(permissionHint)
                .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        Spacer()
    }

    // MARK: List

    private var contactList: some View {
        let groups = letterGroups
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.contacts, id: \.name) { contact in
                            Button {
                                onSelect(contact.name)
                            } label: {
                                ContactRow(contact: contact, isSelected: selectedName == contact.name)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        letterHeader(group.letter)
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .overlay {
            if groups.isEmpty { ContentUnavailableView.search(text: query) }
        }
    }

    private func letterHeader(_ letter: String) -> some View {
        Text(letter)
            .font(.caption.weight(.bold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial)
    }

    /// The contacts that match the search, in alphabetical order. A contact with several matching numbers
    /// appears once, with the first of them. Names that do not begin with a letter come last, under "#".
    private var letterGroups: [LetterGroup] {
        // The language of the user decides: in Turkish, "i" belongs under İ, and Ş is a letter of its own.
        let locale = Locale.current
        var seenNames = Set<String>()
        let matches = state.searchContacts(query, limit: 5000).filter { seenNames.insert($0.name).inserted }
        let byLetter = Dictionary(grouping: matches) { contact -> String in
            guard let first = contact.name.first, first.isLetter else { return "#" }
            return String(first).uppercased(with: locale)
        }
        let letters = byLetter.keys.sorted { a, b in
            if a == "#" { return false }
            if b == "#" { return true }
            return a.compare(b, locale: locale) == .orderedAscending
        }
        return letters.map { letter in
            LetterGroup(letter: letter, contacts: byLetter[letter, default: []].sorted {
                $0.name.compare($1.name, locale: locale) == .orderedAscending
            })
        }
    }
}

/// One contact in the list: avatar, name and number.
private struct ContactRow: View {
    let contact: ContactItem
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            ContactAvatar(name: contact.name, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(contact.number).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(highlightColor))
        .padding(.horizontal, 8)
        .onHover { isHovering = $0 }
    }

    private var highlightColor: Color {
        if isSelected { return Color.accentColor.opacity(0.22) }
        return isHovering ? Color.secondary.opacity(0.10) : .clear
    }
}
