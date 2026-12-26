extension SampleTexts {
    static let german = SampleTexts(
        phoneName: "Pixel 10 Pro",
        contacts: [
            Contact(name: "Lena Hoffmann", number: "+49 171 3920012"),
            Contact(name: "Jonas Weber", number: "+49 176 04069034"),
            Contact(name: "Anna Schmidt", number: "+49 152 28817386"),
            Contact(name: "Felix Müller", number: "+49 171 3920045"),
            Contact(name: "Marie Schneider", number: "+49 172 9925904"),
            Contact(name: "Tim Krause", number: "+49 176 04069056"),
            Contact(name: "Laura Becker", number: "+49 174 9091317"),
            Contact(name: "David Fischer", number: "+49 171 3920078"),
            Contact(name: "Sarah Wagner", number: "+49 176 04069067"),
            Contact(name: "Max Richter", number: "+49 172 9968532"),
            Contact(name: "Julia Meyer", number: "+49 152 28895456"),
            Contact(name: "Paul Schulz", number: "+49 174 9464308")
        ],
        conversation: [
            "Treffen wir uns heute um 19:30? In der Schanze ist ein neues Café eröffnet worden, "
                + "es ist wirklich schön.",
            "Gerne, welches Café?",
            "Das Ritual, Ecke Schanzenstraße.",
            "Perfekt, ich bin um 19:15 da.",
            "Kannst du mir noch die Adresse schicken?",
            "Mache ich gleich."
        ],
        bankMessage: CompanyMessage(
            sender: "Sparkasse",
            body: "Ihre TAN lautet 739105. Teilen Sie diesen Code niemandem mit."),
        billMessage: CompanyMessage(
            sender: "Telekom",
            body: "Ihre Rechnung über 84,60 € ist fertig. Fällig am 26. Dezember 2026."),
        friendMessage: "Ich habe die finale Version der Präsentation geteilt, kannst du mal drüberschauen? "
            + "Meine Notizen schicke ich vor dem Meeting morgen.",
        notifications: NotificationTexts(
            chat: "Ich habe für 8 Uhr zum Abendessen reserviert 👌",
            newFollower: "jonas.weber folgt dir jetzt.",
            newFollowerCaption: "Neuer Follower",
            newFollowerButton: "Profil ansehen",
            mailTitle: "Rechnung bereit",
            mail: "Ihre Dezember-Rechnung ist bereit: 84,60 €. Für Details tippen.",
            bill: "Ihre Rechnung über 84,60 € ist fertig.",
            messagesApp: App(packageName: "com.google.android.apps.messaging", name: "Nachrichten"),
            music: "Wiedergabe: Kraftwerk — Sonntag"),
        unknownNumber: "+1 415 555 0100",
        landlineNumber: "+49 30 23125042",
        yesterdaysCaller: 4,
        song: Song(title: "Sonntag", artist: "Kraftwerk"))
}
