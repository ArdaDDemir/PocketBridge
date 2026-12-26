import SwiftUI

/// Banner with the last one-time code that was found in a notification or text message.
struct OtpBannerCard: View {
    let otp: DetectedOtp
    let onCopy: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill")
                .font(.title3)
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("2FA verification code (%@)", otp.source))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(otp.code)
                    .font(.system(.title3, design: .monospaced).bold())
            }
            Spacer()
            Button("Copy", action: onCopy)
                .buttonStyle(.borderedProminent)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .named(L("Close"))
        }
        .padding(12)
        .background(Color.orange.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
