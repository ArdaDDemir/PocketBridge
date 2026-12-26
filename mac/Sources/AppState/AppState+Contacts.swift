import Foundation

// The phone's address book: looking names up, searching, and the encrypted copy kept on disk.

extension AppState {

    // MARK: Lookup

    /// Name for a number, if it is in the contacts.
    func contactName(for address: String) -> String? {
        contactNames[address.normalizedAddress]
    }

    func indexContactNames() {
        contactNames = Dictionary(contacts.map { ($0.number.normalizedAddress, $0.name) },
                                  uniquingKeysWith: { first, _ in first })
    }

    /// Names are compared without case and accents, and without the difference between the Turkish i and ı:
    /// "isik" and "IŞIK" both find "Işık", and "jurgen" finds "Jürgen".
    private static func searchKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{131}", with: "i") // the ı
    }

    /// Filters contacts by name or by number, whatever its spelling: "0171 39" finds "+49 171 3920012". A number with
    /// a country code finds a contact saved without one as soon as it is complete.
    func searchContacts(_ query: String, limit: Int = 12) -> [ContactItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Array(contacts.prefix(limit)) }
        let nameKey = Self.searchKey(trimmed)
        let digits = trimmed.filter(\.isNumber).drop { $0 == "0" }
        let address = trimmed.normalizedAddress
        return contacts.filter { contact in
            if Self.searchKey(contact.name).contains(nameKey) { return true }
            guard !digits.isEmpty else { return false }
            return contact.number.filter(\.isNumber).contains(digits) || contact.number.normalizedAddress == address
        }.prefix(limit).map { $0 }
    }

    /// The refresh buttons in the contact list and in Settings: the request leaves out the hash of the
    /// cached list, so the phone always sends its contacts.
    func requestContactsRefresh() {
        bluetooth.send(.contactsRequest(limit: 1500))
    }

    /// The full list; or just "unchanged" when its hash matches the one we have; or the news that the phone app may
    /// not read the contacts.
    func receiveContacts(_ msg: WireMessage) {
        contactsPermissionMissing = msg.error == "permission"
        if contactsPermissionMissing {
            appendLog("[Contacts] The phone app may not read the contacts; keeping the \(contacts.count) stored ones.")
        } else if let list = msg.contacts {
            replaceContacts(with: list, hash: msg.sha256)
            appendLog("[Contacts] \(list.count) contacts synced.")
        } else if msg.ok == true {
            appendLog("[Contacts] No change; using \(contacts.count) cached contacts.")
        }
    }

    /// - Parameter hash: the hash of the list as the phone has computed it.
    func replaceContacts(with list: [ContactItem], hash: String?) {
        contacts = list
        contactsHash = hash
        saveCache(ContactsCache(hash: hash, contacts: list), as: "contacts")
    }

    // MARK: Encrypted cache

    private struct ContactsCache: Codable {
        let hash: String?
        let contacts: [ContactItem]
    }

    func loadContactsCache() {
        guard let cache = EncryptedCache.load(ContactsCache.self, from: "contacts") else { return }
        contacts = cache.contacts
        contactsHash = cache.hash
    }
}
