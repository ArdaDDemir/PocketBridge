import Foundation

// The phone's contacts: taking them in, and searching them (AppState+Contacts.swift).

func testContacts() {
    /// Checks for each text in the search field that it finds this contact and no other.
    func checkSearch(_ state: AppState, _ searches: [(text: String, name: String)]) {
        for search in searches {
            check("found with \"\(search.text)\"", state.searchContacts(search.text).map(\.name),
                  expected: [search.name])
        }
    }

    test("without the permission to read contacts, the Mac says so and keeps those it has") { state in
        let phone = try connectPhone(to: state)
        let answer: [String: Any?] = ["type": "contacts_response", "sha256": "0123",
                                      "contacts": [["name": "Jürgen Weiß", "number": "+49 151 00000001"]]]
        phone.send(answer)
        phone.send(["type": "contacts_response", "error": "permission"])
        check("the permission is shown as missing", state.contactsPermissionMissing, expected: true)
        check("the contacts", state.contacts.map(\.name), expected: ["Jürgen Weiß"])
        phone.send(answer)
        check("the permission is shown as missing afterwards", state.contactsPermissionMissing, expected: false)
    }

    test("a contact is found in spite of case and accents") { state in
        state.contacts = [
            ContactItem(name: "Jürgen Weiß", number: "+49 151 00000001"),
            ContactItem(name: "Çağla Öz", number: "+90 555 000 00 01"),
            ContactItem(name: "Renée Dubois", number: "+33 6 00 00 00 01")
        ]
        checkSearch(state, [
            ("jürgen", "Jürgen Weiß"), ("JURGEN", "Jürgen Weiß"), ("weiß", "Jürgen Weiß"),
            ("cagla", "Çağla Öz"), ("ÇAĞLA", "Çağla Öz"), ("oz", "Çağla Öz"),
            ("renee", "Renée Dubois"), ("née d", "Renée Dubois")
        ])
    }

    test("a contact is found in spite of the Turkish i and ı") { state in
        state.contacts = [
            ContactItem(name: "Işık Kaya", number: "+90 555 000 00 01"),
            ContactItem(name: "İnci Su", number: "+90 555 000 00 02"),
            ContactItem(name: "Ivan Petrov", number: "+90 555 000 00 03")
        ]
        checkSearch(state, [
            ("ışık", "Işık Kaya"), ("IŞIK", "Işık Kaya"), ("isik", "Işık Kaya"), ("ISIK", "Işık Kaya"),
            ("inci", "İnci Su"), ("İNCİ", "İnci Su"), ("INCI", "İnci Su"),
            ("ivan", "Ivan Petrov"), ("IVAN", "Ivan Petrov"), ("ıvan", "Ivan Petrov")
        ])
    }

    test("a contact is found by its number, however it is written") { state in
        state.contacts = [
            ContactItem(name: "With country code", number: "+90 555 000 00 01"),
            ContactItem(name: "With a zero", number: "0555 000 00 02"),
            ContactItem(name: "With neither", number: "555 000 00 03"),
            ContactItem(name: "With other signs", number: "(0555) 000-00-04")
        ]
        for (index, contact) in state.contacts.enumerated() {
            let lastDigit = index + 1
            checkSearch(state, ["+90 555 000 00 0", "90555000000", "0555 000 00 0", "555-000-00-0", "000 00 0"].map {
                ("\($0)\(lastDigit)", contact.name)
            })
        }
    }

    test("a contact from another country is found by its number as people there write it") { state in
        state.contacts = [ContactItem(name: "Jürgen Weiß", number: "+49 151 00000001")]
        checkSearch(state, [("0151 00000001", "Jürgen Weiß"), ("0151/0000 0001", "Jürgen Weiß")])
    }

    test("a contact saved without a country code is found by the number with one, in any country") { state in
        state.contacts = [
            ContactItem(name: "Jürgen Weiß", number: "0151 00000001"),
            ContactItem(name: "Maya Chen", number: "(415) 555-0132"),
            ContactItem(name: "Jón Þór", number: "555 0132")
        ]
        checkSearch(state, [
            ("+49 151 00000001", "Jürgen Weiß"), ("0049 151 00000001", "Jürgen Weiß"),
            ("+1 415 555 0132", "Maya Chen"), ("14155550132", "Maya Chen"),
            ("+354 555 0132", "Jón Þór")
        ])
    }
}
