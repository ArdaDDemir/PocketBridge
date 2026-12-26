import Foundation

// What the banner in the main window and the floating card both say about a call.

extension CallInfo {

    var isRinging: Bool { state == "ringing" }

    var statusTitle: String {
        isRinging ? L("Incoming Call") : L("Active Call")
    }

    /// The number, to show next to the name. nil when the caller has no name: then `displayName` is
    /// already the number.
    var numberBesideName: String? {
        number.isEmpty || number == displayName ? nil : number
    }
}
