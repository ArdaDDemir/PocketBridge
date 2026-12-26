import Foundation

// Checks OtpExtractor: which one-time code the Mac finds in a message, and that it leaves all other numbers alone.
// A wrong hit would silently replace what the user has on the clipboard.

/// Message texts with the code each of them contains; nil = there is none.
let cases: [(text: String, code: String?)] = [
    // Turkish and English messages with a code
    ("Garanti BBVA: 3D Secure doğrulama kodunuz 482910. Kimseyle paylaşmayın.", "482910"),
    ("G-731904 is your Google verification code.", "731904"),
    ("Tek kullanımlık giriş şifreniz: 559123", "559123"),
    ("884210 onay kodunuz ile işleme devam edebilirsiniz.", "884210"),
    ("Your login passcode is 914-205", "914205"),
    ("123456 is your Facebook confirmation code", "123456"),
    ("Your Apple Account Code is: 552244. Don't share it with anyone.", "552244"),
    ("WhatsApp: Your WhatsApp code is 123-456", "123456"),
    ("Telegram: Login code: 88421. Do not give this code to anyone.", "88421"),
    ("DOĞRULAMA KODUNUZ: 771 204", "771204"),
    ("İşlem onayı: doğrulama kodu 551 233, 5 dakika geçerli.", "551233"),
    ("Your one-time password is 640271 and expires in 10 minutes.", "640271"),

    // Dates, prices, order and account numbers, phone numbers and vouchers are no codes, even next to one
    ("Akşam 20:30 gibi buluşalım, 2026 planını konuşuruz.", nil),
    ("Faturanız 1450 TL olarak kesilmiştir.", nil),
    ("Selam nasılsın?", nil),
    ("Your pending payment of 150000 TL has been approved", nil),
    ("Shipping update: order 998877 has been dispatched", nil),
    ("Ödemeniz onaylandı. Tutar 150000 TL", nil),
    ("Sipariş numaranız: 123456", nil),
    ("İndirim kodu: 123456 ile %20 indirim", nil),
    ("Hesabınızdan 250000 TL transfer için doğrulama bekliyor", nil),
    ("İşleminiz için doğrulama bekliyor: hesap no 481520", nil),
    ("Telefonunuza 0532 123 45 67 numarasından ulaşacağız. Giriş şifreniz sıfırlandı.", nil),
    ("Toplam tutar 150000 TL, ödeme kodu ile tamamlayın", nil),
    ("Kargonuz 123456 no'lu şubede sizi bekliyor.", nil),
    ("Your order 998877 was paid with your card ending in 4488.", nil),
    ("123456 numaralı siparişiniz için doğrulama kodu gönderilmiştir: 789012", "789012"),
    ("Kod 5 dakika geçerlidir. Lütfen kimseyle paylaşmayın.", nil),

    // Short numbers between the keyword and the code ("2FA", "3D", "6-digit", "5 dk") are skipped
    ("123456 is your 6-digit verification code", "123456"),
    ("Your 2FA code: 559123", "559123"),
    ("482910 3D Secure doğrulama kodunuzdur", "482910"),
    ("Doğrulama kodunuz (5 dk geçerli): 482910", "482910"),
    ("Doğrulama kodunuz 482910 24 saat geçerlidir", "482910"),
    ("Lütfen kodu 1 dakika içinde girin: 551233", "551233"),

    // Turkish decimal amounts: money in the same sentence as a keyword is not a code
    ("Doğrulama: 1500,00 TL işlem için şifreniz 482910", "482910"),
    ("Şifresiz 1500,00 TL harcama onaylandı", nil),
    ("Doğrulama kodu içeren tutar: 1500,00 TL", nil),
    ("Onay kodunuz: $1500", nil),
    ("Hesabınıza 1.250,00 TL yatırıldı. Şifrenizi kimseyle paylaşmayın.", nil),

    // German: compound nouns ("…code"), Passwort, bank TANs, and texts without a code
    ("Ihr Bestätigungscode lautet 482910. Bitte geben Sie ihn nicht weiter.", "482910"),
    ("Dein Sicherheitscode: 731-904", "731904"),
    ("Ihre TAN für die Überweisung: 551233", "551233"),
    ("Einmalpasswort: 904 471", "904471"),
    ("493020 ist Ihr Login-Code", "493020"),
    ("493021 ist Ihr Verifizierungscode", "493021"),
    ("Ihre Kundennummer 482910 wurde aktualisiert", nil),
    ("Gutscheincode 123456 – 20% Rabatt", nil),
    ("Rabattcode 123456", nil),
    ("Ihre Bestellung 998877 wurde versandt", nil),
    ("Rechnungsbetrag: 150000 EUR", nil),
    ("Der Betrag von 482910 EUR wurde Ihrem Konto gutgeschrieben", nil),
    ("Your verification code is 1234567890123", nil),

    // Other kinds of codes, and what else can have a number: a pull request, lines of code, a phone number to call
    ("Zip code 90210: a storm warning is in effect", nil),
    ("Error code 5012: the printer is out of paper", nil),
    ("Posta kodu 34710 için kargo dağıtımı bugün", nil),
    ("34710 posta kodu için teslimat yok", nil),
    ("Hata kodu 1045, lütfen tekrar deneyin", nil),
    ("Fehlercode 4711: Bitte starten Sie das Gerät neu", nil),
    ("Fix code signing in the build script (#4821)", nil),
    ("Your code review for change 88213 was approved", nil),
    ("Kodu 1500 satır oldu", nil),
    ("Kart şifrenizi değiştirmek için 2222'yi arayın", nil),
    ("Call 4440555 to change your PIN", nil),
    ("E-posta kodunuz: 482910", "482910"),

    // The code in a line of its own
    ("Your one-time code is\n482910", "482910"),
    ("Doğrulama kodunuz:\n482910\nKimseyle paylaşmayın", "482910"),
    ("Ihr Code lautet:\n\n482910", "482910"),
    ("Şifrenizi kimseyle paylaşmayın\n4440555", nil),
    ("Zip code\n90210", nil),
    ("Password changed\n2024-11-05", nil)
]

var failures = 0
for (text, expected) in cases {
    let actual = OtpExtractor.extract(from: text)
    if actual != expected {
        failures += 1
        print("FAILED  \(text)\n        expected: \(expected ?? "no code")\n        got:      \(actual ?? "no code")")
    }
}

let withCode = cases.filter { $0.code != nil }.count
print("\(cases.count - failures) of \(cases.count) texts correct "
    + "(\(withCode) with a code, \(cases.count - withCode) without)")
exit(failures == 0 ? 0 : 1)
