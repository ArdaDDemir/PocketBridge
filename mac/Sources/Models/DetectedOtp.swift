import Foundation

/// A one-time code spotted in a notification or text message (see `OtpExtractor`).
struct DetectedOtp: Equatable {
    let code: String
    /// Where the code was found, as shown to the user: the name of the app or of the sender.
    let source: String
    let detectedAt: Date
}
