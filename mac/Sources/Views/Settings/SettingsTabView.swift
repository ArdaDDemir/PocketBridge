import SwiftUI

/// The Security tab: the version of the phone app, start-up and convenience options, the state of the
/// encryption with the identities of both devices, and the synced contacts.
struct SettingsTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Security & Connection")
                    .font(.title2.weight(.bold))
                PhoneAppUpdateCard(state: state)
                    .frame(maxWidth: .infinity, alignment: .leading)
                startupGroup
                encryptionGroup
                contactsGroup
            }
            .padding(18)
        }
    }

    /// Checkboxes on purpose. Switches were tried and could not be verified: in the off-screen snapshot
    /// tool every switch after the first row froze on its way to the "on" position.
    private var startupGroup: some View {
        settingsGroup(L("Startup & Conveniences")) {
            Toggle("Start PocketBridge automatically at login", isOn: Binding(
                get: { state.launchAtLogin },
                set: { state.setLaunchAtLogin($0) }
            ))
            Toggle("Universal Clipboard (automatic Mac → phone sync)", isOn: $state.autoClipboardSync)
            Toggle("Copy SMS and notification 2FA (OTP) codes to the Mac clipboard automatically",
                   isOn: $state.autoCopyOtp)
            Toggle("Do Not Disturb (mute Mac notifications)", isOn: $state.dndEnabled)
        }
    }

    /// TOFU, "trust on first use": the identity the phone shows on the first connection is pinned, and
    /// a phone with another identity is refused until the pin is reset here.
    private var encryptionGroup: some View {
        settingsGroup(L("End-to-End Encryption & Persistent Device Identity (TOFU)")) {
            HStack {
                Text("Session encryption:").foregroundColor(.secondary)
                Text(state.e2eeEstablished
                     ? L("Active (P-256 ECDH + HKDF-SHA256 + AES-256-GCM)")
                     : L("Not connected"))
                    .font(.subheadline.bold())
                    .foregroundColor(state.e2eeEstablished ? .green : .secondary)
            }
            if !state.e2eeSafetyCode.isEmpty {
                HStack {
                    Text("6-digit verification code:").foregroundColor(.secondary)
                    Text(state.e2eeSafetyCode)
                        .font(.system(.subheadline, design: .monospaced).bold())
                }
            }
            identityRow(L("Mac permanent identity (SHA-256):"), shortened(state.localIdentityFingerprint))
            identityRow(L("Pinned phone identity:"),
                        state.pinnedPhoneFingerprint.isEmpty
                            ? L("Not pinned yet")
                            : shortened(state.pinnedPhoneFingerprint))
            Button("Reset Pinned Phone Identity (to Pair a New Phone)") {
                state.resetPeerIdentityPin()
            }
            .tint(.orange)
        }
    }

    private var contactsGroup: some View {
        settingsGroup(L("Contacts")) {
            HStack(spacing: 12) {
                Text(L("Synced contacts: %ld", Set(state.contacts.map(\.name)).count)) // each number has its own entry
                    .font(.subheadline)
                Spacer()
                Button("Refresh Contacts") {
                    state.requestContactsRefresh()
                }
                .disabled(!state.connectionState.isConnected)
            }
        }
    }

    // MARK: Building blocks

    /// A titled card as wide as the tab. It sets the font for its content because the default size is
    /// larger than what the rest of the window uses.
    private func settingsGroup<Content: View>(_ title: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .font(.callout)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func identityRow(_ title: String, _ identity: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Text(identity)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        }
    }

    /// A SHA-256 fingerprint has 64 characters; the beginning is enough to recognize it.
    private func shortened(_ fingerprint: String) -> String {
        String(fingerprint.prefix(24)) + "…"
    }
}
