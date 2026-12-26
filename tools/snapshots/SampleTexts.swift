/// Everything in the sample data that depends on the language, so that an English picture shows no Turkish
/// bank and a German one no Turkish names. There is one file per language. All people and messages are made up.
///
/// What the languages share, such as times and icons, is in `AppState+SampleData.swift`.
struct SampleTexts {
    let phoneName: String
    /// The conversation is with the first contact; the second is the friend who wrote yesterday.
    let contacts: [Contact]
    /// Oldest first. The contact writes the first message, then both take turns.
    let conversation: [String]
    let bankMessage: CompanyMessage
    let billMessage: CompanyMessage
    let friendMessage: String
    let notifications: NotificationTexts
    /// In the call log, but in no contact.
    let unknownNumber: String
    let landlineNumber: String
    /// Position in `contacts` of the person whose call is in the log of yesterday.
    let yesterdaysCaller: Int
    let song: Song

    struct Contact {
        let name: String
        let number: String
    }

    struct CompanyMessage {
        let sender: String
        let body: String
    }

    /// The texts of the five notifications. The chat message comes from the third contact, `bill` from the
    /// sender of `billMessage`.
    struct NotificationTexts {
        let chat: String
        let newFollower: String
        let newFollowerCaption: String
        let newFollowerButton: String
        let mailTitle: String
        let mail: String
        let bill: String
        let messagesApp: App
        let music: String
    }

    struct App {
        let packageName: String
        let name: String
    }

    struct Song {
        let title: String
        let artist: String
    }

    /// - Parameter code: "en", "de" or "tr"; any other language gets the English texts.
    static func inLanguage(_ code: String) -> SampleTexts {
        switch code {
        case "de": return .german
        case "tr": return .turkish
        default: return .english
        }
    }
}
