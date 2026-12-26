extension SampleTexts {
    static let english = SampleTexts(
        phoneName: "Pixel 10 Pro",
        contacts: [
            Contact(name: "Maya Chen", number: "+1 415 555 0132"),
            Contact(name: "Daniel Reed", number: "+1 628 555 0175"),
            Contact(name: "Sofia Alvarez", number: "+1 212 555 0198"),
            Contact(name: "Liam O'Connor", number: "+1 312 555 0143"),
            Contact(name: "Emily Park", number: "+1 206 555 0117"),
            Contact(name: "Noah Williams", number: "+1 503 555 0164"),
            Contact(name: "Ava Patel", number: "+1 408 555 0189"),
            Contact(name: "Ethan Brooks", number: "+1 646 555 0126"),
            Contact(name: "Olivia Martin", number: "+1 786 555 0151"),
            Contact(name: "Lucas Kim", number: "+1 858 555 0173"),
            Contact(name: "Mia Johnson", number: "+1 303 555 0138"),
            Contact(name: "Ben Carter", number: "+1 512 555 0167")
        ],
        conversation: [
            "Shall we meet at 7:30 tonight? A new café just opened on Valencia St., it's really nice.",
            "Sure, which café?",
            "Ritual, on the corner of 22nd.",
            "Perfect. I'll be there at 7:15.",
            "Can you send me the address?",
            "Sending it now."
        ],
        bankMessage: CompanyMessage(
            sender: "Chase",
            body: "Your one-time passcode is 739105. Never share it with anyone."),
        billMessage: CompanyMessage(
            sender: "Verizon Wireless",
            body: "Your bill of $84.60 is ready. Due date is 26 December 2026."),
        friendMessage: "I've shared the final version of the deck, can you take a look? "
            + "I'll send my notes before tomorrow's meeting.",
        notifications: NotificationTexts(
            chat: "I booked dinner for 8 👌",
            newFollower: "daniel.reed started following you.",
            newFollowerCaption: "New follower",
            newFollowerButton: "View profile",
            mailTitle: "Bill ready",
            mail: "Your December bill is ready: $84.60. Tap for details.",
            bill: "Your bill of $84.60 is ready.",
            messagesApp: App(packageName: "com.google.android.apps.messaging", name: "Messages"),
            music: "Playing: Bon Iver — Holocene"),
        unknownNumber: "+1 415 555 0100",
        landlineNumber: "+1 212 555 0100",
        yesterdaysCaller: 4,
        song: Song(title: "Holocene", artist: "Bon Iver"))
}
