extension SampleTexts {
    static let turkish = SampleTexts(
        phoneName: "Galaxy S25 FE",
        contacts: [
            Contact(name: "Ayşe Yılmaz", number: "+90 532 000 00 12"),
            Contact(name: "Mehmet Aydın", number: "+90 533 000 00 34"),
            Contact(name: "Zeynep Kaya", number: "+90 542 000 00 56"),
            Contact(name: "Emre Şahin", number: "+90 505 000 00 78"),
            Contact(name: "Elif Çelik", number: "+90 506 000 00 23"),
            Contact(name: "Burak Aydın", number: "+90 507 000 00 45"),
            Contact(name: "Merve Öztürk", number: "+90 535 000 00 67"),
            Contact(name: "Can Aksoy", number: "+90 536 000 00 89"),
            Contact(name: "Selin Yıldız", number: "+90 537 000 00 91"),
            Contact(name: "Onur Polat", number: "+90 538 000 00 26"),
            Contact(name: "Deniz Koç", number: "+90 539 000 00 48"),
            Contact(name: "Gizem Erdoğan", number: "+90 540 000 00 71")
        ],
        conversation: [
            "Bu akşam 20:30'da buluşalım mı? Kadıköy'de yeni bir kafe açıldı, gerçekten çok güzel.",
            "Olur, hangi kafe?",
            "Moda Caddesi'ndeki Ritual.",
            "Harika, ben 20:15'te orada olurum.",
            "Adresi de gönderebilir misin?",
            "Hemen gönderiyorum."
        ],
        bankMessage: CompanyMessage(
            sender: "GARANTIBBVA",
            body: "3D Secure doğrulama kodunuz 739105. Bu kodu kimseyle paylaşmayın."),
        billMessage: CompanyMessage(
            sender: "TTBITIRIM",
            body: "1.450,00 TL tutarındaki faturanız kesildi. Son ödeme tarihi 26 Aralık 2026."),
        friendMessage: "Sunumun son halini paylaştım, bir bakabilir misin? "
            + "Notlarımı yarınki toplantıdan önce gönderirim.",
        notifications: NotificationTexts(
            chat: "Yemek için 8 kişilik yer ayırttım 👌",
            newFollower: "mehmet.aydin seni takip etmeye başladı.",
            newFollowerCaption: "Yeni takipçi",
            newFollowerButton: "Profili görüntüle",
            mailTitle: "Fatura hazır",
            mail: "Aralık faturanız hazır: 1.450,00 TL. Ayrıntılar için dokunun.",
            bill: "1.450,00 TL tutarındaki faturanız kesildi.",
            messagesApp: App(packageName: "com.samsung.android.app.messages", name: "Mesajlar"),
            music: "Çalıyor: Duman — Helal Olsun"),
        unknownNumber: "+90 212 000 00 00",
        landlineNumber: "+90 312 000 00 00",
        yesterdaysCaller: 6,
        song: Song(title: "Helal Olsun", artist: "Duman"))
}
