import Foundation

/// Finds one-time codes (two-factor login, banks) in text messages and notifications, in Turkish,
/// English and German.
///
/// The code is copied to the clipboard without asking, so a wrong match would silently replace what the
/// user has there. That is why the rules are narrow on purpose:
/// - The code must be in the same sentence as a strong keyword (kod, code, otp, doğrulama, verification,
///   şifre, passcode, …) and at most 40 characters away from it. Weak hints are not enough, such as
///   "onay" (approval), "giriş" (login) or the "pin" in "pending".
/// - Numbers that belong to an amount (TL, ₺, %), an account, an order, an invoice, a phone number, a voucher or
///   another kind of code (zip code, error code) are left out.
enum OtpExtractor {
    /// Words that mean "code". The Turkish ones may have endings, except "şifresiz" (without a
    /// password). Most German compounds end in "code": Bestätigungscode, Sicherheitscode, Login-Code.
    private static let strongKeyword =
        "(?:kod[a-zçğıöşü]{0,7}"
        + "|do[gğ]rulama[a-zçğıöşü]{0,8}"
        + "|(?![şs]ifresiz\\b)[şs]ifre[a-zçğıöşü]{0,8}"
        + "|parola[a-zçğıöşü]{0,8}"
        + "|[a-zäöüß]{0,18}codes?"
        + "|passcodes?|[a-zäöüß]{0,12}passw[a-zäöü]{0,5}"
        + "|otp|pin"
        + "|(?<![a-z])(?:m-?tan|tan)(?![a-z])"
        + "|verif[a-z]{0,8})"

    /// What may stand between keyword and code: no line break, no end of a sentence, and no number with
    /// three or more digits, which could be an amount or an account. Shorter ones may ("2FA", "3D",
    /// "6-digit", "5 dk").
    private static let gap = "(?:(?![0-9]{3})[^\\n\\r.!?;…]){0,40}?"

    /// Four to eight digits, or twice three (123-456, 123 456), that are not part of a decimal amount or
    /// a longer number. One or two digits after it are a number of their own ("3D Secure", "24 saat").
    private static let number =
        "(?<![0-9][ .,\\-])(?<!\\d)\\b([0-9]{4,8}|[0-9]{3}[ -][0-9]{3})\\b"
        + "(?![0-9])(?![ ,.\\-][0-9]{3})(?![.,][0-9])"

    /// Codes that are no secret: "zip code", "posta kodu", "Fehlercode". Not "e-posta kodu", a code by e-mail.
    private static let otherCode =
        "(?:(?:zip|postal|area|country|error|status|exit|source|class|product|qr|bar"
        + "|fehler|post|länder|artikel)[ \\-]?codes?"
        + "|(?<!-)(?:posta|hata|alan|ülke|ürün|şube|müşteri) kod[a-zçğıöşü]{0,7}"
        + "|codes? (?:review|signing|coverage))"

    private static let patterns: [NSRegularExpression] = {
        let raw = [
            // Google: "G-731904 is your Google verification code"
            "(?<![a-zçğıöşü0-9])g-([0-9]{6})(?![ .,\\-]?[0-9])",
            // Keyword first: "kodunuz: 482910", "Your code is 914-205", "doğrulama kodu 551 233"
            "\\b" + strongKeyword + "\\b" + gap + number,
            // Number first: "482910 doğrulama kodunuz", "123456 is your verification code"
            number + gap + "\\b" + strongKeyword + "\\b",
            // The number in a line of its own, right after the keyword: "Your code is:", "482910"
            "\\b" + strongKeyword + "\\b[^0-9\\n\\r.!?;…]{0,12}\\s*[\\n\\r]\\s*" + number + "\\s*(?:[\\n\\r]|$)"
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    /// What follows right after the number says that it is no code: a unit ("1500 TL", "1500 lines"), or what one
    /// does with a phone number ("2222'yi arayın").
    private static let otherMeaningAfter: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^(?:\\s{0,2}(?:tl|₺|\\$|€|£|usd|eur|euro|lira|kuruş|kurus|%|puan|gb|mb|satır|lines?|zeilen"
            + "|no['’]lu|nolu|numara[a-zçğıöşü]*|" + otherCode + ")(?![a-zçğıöşü])"
            + "|['’]?[a-zçğıöşü]{0,3} aray)"
    )

    /// What stands right before the number says that it is something else: a currency sign, "#4821", "call 4440555",
    /// or a word for an account, an order, a voucher, …
    private static let otherMeaningBefore: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:[₺$€£]\\s{0,2}|#|\\b(?:call|dial|rufen sie) |\\b(?:no|numaras[ıi]|numaran[ıi]z|numara"
            + "|hesap[a-zçğıöşü]{0,6}|fatura|tutar|bakiye"
            + "|borç|borc|referans|takip|sipariş|siparis|iban|kimlik|tarih|fis|fiş|makbuz|dekont"
            + "|kupon|indirim|promosyon|promo|kampanya"
            // German: Kundennummer, Rechnungsbetrag, Gutscheincode, Rabattcode, …
            + "|[a-zäöüß]{0,14}nummern?|postleitzahl|plz|rechnung[a-zäöü]{0,8}|betrag|konto[a-zäöü]{0,6}"
            // Not "Überweisung" or "Transaktion": in a message with a TAN they say what the code is for.
            + "|bestell(?:ung|t)|auftrag[a-zäöü]{0,6}|sendung[a-zäöü]{0,6}"
            + "|guthaben|gutschein[a-zäöü]{0,6}|rabatt[a-zäöü]{0,5}"
            + "|order|tracking|invoice|bill|amount|balance|payment|paid|card|receipt|reference|points"
            + "|coupon|discount|voucher|" + otherCode + ")\\b[^0-9\\n]{0,14}\\s*)$"
    )

    /// The digits of the first code in `text` without separators, or nil when there is none.
    static func extract(from text: String) -> String? {
        // Lowercase "İ" is an "i" with a combining dot (U+0307). Without the dot, one spelling of each
        // keyword is enough: "ŞİFRENİZ" → "şifreniz", "VERIFICATION" → "verification".
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\u{0307}", with: "")
        guard normalized.count >= 6 else { return nil }
        let full = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)

        for regex in patterns {
            for match in regex.matches(in: normalized, range: full) {
                guard match.numberOfRanges >= 2,
                      let numberRange = Range(match.range(at: 1), in: normalized) else { continue }
                let digits = normalized[numberRange].filter { $0.isNumber }
                guard (4...8).contains(digits.count) else { continue }
                // Four digits that read like a year (2026) are most likely part of a date.
                if digits.count == 4, let year = Int(digits), (2020...2035).contains(year) { continue }
                if hasOtherMeaning(numberRange, in: normalized) { continue }
                return digits
            }
        }
        return nil
    }

    private static func hasOtherMeaning(_ numberRange: Range<String.Index>, in text: String) -> Bool {
        let before = String(text[..<numberRange.lowerBound])
        let after = String(text[numberRange.upperBound...])
        return hasMatch(otherMeaningAfter, in: after) || hasMatch(otherMeaningBefore, in: before)
    }

    private static func hasMatch(_ regex: NSRegularExpression?, in text: String) -> Bool {
        regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
