import Foundation

extension String {
    /// Whether this can be dialed or written to: digits, perhaps with separators. Banks and other services send
    /// their messages under a name ("MYBANK") instead.
    var isPhoneNumber: Bool {
        contains(where: \.isNumber) && !contains(where: \.isLetter)
    }

    /// The same for all spellings of a number, such as "+49 171 3920012" and "0171 392 00 12". Used to find
    /// the contact and the conversation a number belongs to, not to dial it.
    var normalizedAddress: String {
        guard isPhoneNumber else { return lowercased() }
        var digits = Substring(filter(\.isNumber))
        if hasPrefix("+") { digits = digits.dropFirst(Self.countryCodeLength(of: digits)) }
        // The last nine digits are enough to tell people apart. What comes before them can be the zero of a
        // number without country code, or a country code without its plus sign.
        return String(digits.drop { $0 == "0" }.suffix(9))
    }

    /// "1" for the USA, "90" for Turkey, "352" for Luxembourg: no country code is the beginning of another
    /// one, so the first digits of a number tell how long it is.
    private static func countryCodeLength(of digits: Substring) -> Int {
        if digits.hasPrefix("1") || digits.hasPrefix("7") { return 1 }
        return countryCodesWithTwoDigits.contains(String(digits.prefix(2))) ? 2 : 3
    }

    private static let countryCodesWithTwoDigits: Set = [
        "20", "27", "30", "31", "32", "33", "34", "36", "39", "40", "41", "43", "44", "45", "46", "47", "48", "49",
        "51", "52", "53", "54", "55", "56", "57", "58", "60", "61", "62", "63", "64", "65", "66",
        "81", "82", "84", "86", "90", "91", "92", "93", "94", "95", "98"
    ]
}
