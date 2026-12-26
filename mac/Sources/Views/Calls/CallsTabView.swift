import SwiftUI

/// The Calls tab: recent calls or all contacts on the left, the chosen contact or the keypad on the right.
struct CallsTabView: View {

    /// What the left column lists.
    private enum ListMode: String, CaseIterable, Identifiable {
        case recents, contacts

        var id: String { rawValue }
        var title: String {
            switch self {
            case .recents: return L("Recent Calls")
            case .contacts: return L("Contacts")
            }
        }
    }

    /// What the right column shows.
    private enum DetailMode: String, CaseIterable, Identifiable {
        case contact, keypad

        var id: String { rawValue }
        var title: String {
            switch self {
            case .contact: return L("Contact")
            case .keypad: return L("Keypad")
            }
        }
    }

    @ObservedObject var state: AppState
    @State private var listMode: ListMode = .recents
    @State private var detailMode: DetailMode = .contact
    @State private var selectedName: String?
    // The search text and the number live here, not in the views that edit them, so that they are still
    // there after switching a column to its other mode and back.
    @State private var contactQuery = ""
    @State private var dialNumber = ""

    var body: some View {
        HStack(spacing: 0) {
            listColumn
                .frame(width: 330)
                .onAppear { state.requestCallLog() }

            Divider()

            detailColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Left column

    private var listColumn: some View {
        VStack(spacing: 0) {
            Picker("", selection: $listMode) {
                ForEach(ListMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.top, 14)

            switch listMode {
            case .recents:
                RecentCallsList(state: state) { number in
                    openNumber(number)
                }
            case .contacts:
                ContactDirectoryList(state: state, query: $contactQuery, selectedName: selectedName) { name in
                    openContact(name)
                }
            }
        }
    }

    // MARK: Right column

    private var detailColumn: some View {
        VStack(spacing: 0) {
            Picker("", selection: $detailMode) {
                ForEach(DetailMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            .padding(.top, 18)

            contactOrKeypad
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HandsFreeDisclosure(state: state, dialNumber: shownNumber)
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private var contactOrKeypad: some View {
        switch detailMode {
        case .contact:
            if let name = selectedName {
                ContactDetailCard(state: state, name: name, numbers: numbers(of: name)) { number in
                    openKeypad(with: number)
                }
            } else {
                NoContactSelected(hasContacts: !state.contacts.isEmpty, isConnected: state.connectionState.isConnected)
            }
        case .keypad:
            KeypadView(state: state, number: $dialNumber)
        }
    }

    /// The number that Dial in the hands-free panel calls. It belongs to what the column shows: for a contact it is the
    /// first number, as with the contact's own Dial button.
    private var shownNumber: String {
        switch detailMode {
        case .contact: return selectedName.flatMap { numbers(of: $0).first } ?? ""
        case .keypad: return dialNumber
        }
    }

    /// All numbers of a contact. The same number in two spellings ("+90 532 …" and "+90532…") is listed once.
    private func numbers(of name: String) -> [String] {
        var seenDigits = Set<String>()
        return state.contacts.filter { $0.name == name }.map(\.number).filter { number in
            seenDigits.insert(number.filter { $0.isNumber }).inserted
        }
    }

    // MARK: Choosing what the right column shows

    /// A number from the recent calls: opens its contact, or the keypad when nobody has that number.
    private func openNumber(_ number: String) {
        if let name = state.contactName(for: number), !name.isEmpty {
            openContact(name)
        } else {
            openKeypad(with: number)
        }
    }

    private func openContact(_ name: String) {
        selectedName = name
        detailMode = .contact
    }

    private func openKeypad(with number: String) {
        dialNumber = number
        detailMode = .keypad
    }
}

/// Placeholder in the right column until a contact is chosen.
private struct NoContactSelected: View {
    let hasContacts: Bool
    let isConnected: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: hasContacts ? "person.crop.circle" : "person.2.slash")
                .font(.system(size: 52, weight: .light))
                .foregroundColor(.secondary)
            Text(hasContacts ? L("Choose a contact") : L("Waiting for contacts"))
                .font(.title3.weight(.semibold))
            Text(hint)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
    }

    private var hint: String {
        if hasContacts {
            return L("Choose a contact from the list on the left, or dial a number with the keypad.")
        } else if isConnected {
            return L("On the phone, PocketBridge → Permissions → App permissions (Contacts) must be on.")
        } else {
            return L("Once connected, your contacts are fetched to this Mac, end-to-end encrypted, and stored.")
        }
    }
}
