# Security

PocketBridge moves private data: messages, one-time codes, contacts, photos. Reports about weaknesses are
very welcome.

## Report a vulnerability

Please do not open a public issue. Use **Security → Report a vulnerability** on
[the repository page](https://github.com/ArdaDDemir/PocketBridge/security/advisories/new). The report is
visible only to the maintainer and to you.

Helpful details: what an attacker needs (nearby, on the same Wi-Fi, a paired device), what they gain, the
steps or code to reproduce it, and the versions of both apps. Please leave out real messages, phone
numbers and codes.

This is a small project without a bug bounty. You will be credited in the release notes if you like.

## Supported versions

Only the latest release gets fixes. The Mac app and the phone app are released together.

## What PocketBridge protects

| | How |
| --- | --- |
| Data in transit | Every message is encrypted with AES-256-GCM. Each connection uses fresh keys (P-256 ECDH, HKDF-SHA256), so old recordings stay unreadable |
| Large transfers over Wi-Fi | AES-256-GCM with a random key for each transfer, sent over the encrypted Bluetooth channel |
| Who may connect | The phone accepts one Mac. Both devices sign every handshake with a permanent identity key and refuse a partner whose identity has changed |
| Data at rest on the Mac | Messages, contacts and the call log are cached encrypted; the key is in the macOS Keychain |
| App updates for the phone | The hash is checked after the transfer, and Android only installs an APK signed with the same key |
| Passwords | Clipboard content that a password manager marks as confidential is not sent automatically |

There is no server, no account, no analytics, and no third-party code in either app. The phone app
declares internet access only because Android requires it for connections in the local network.

The details are in the [protocol description](docs/PROTOCOL.md).

## What it does not protect

- **A paired Mac is trusted.** It can read text messages and notifications, including one-time codes, the
  contacts, the call log, the photos and what you copy. It can send messages, start calls, and control the
  phone while its screen is mirrored. Whoever can use your Mac account can do the same.
- **The accessibility service is optional and powerful.** Android would let it read everything on the screen.
  PocketBridge only looks at the text of what you tap and at short messages such as “Copied”, to notice that you
  copied something, and at the text field you type into from the Mac. It stores none of this. While **Live
  clipboard** is off, it does not look at what you tap.
- **The very first connection.** The six-digit code reveals mix-ups, but it is not a full proof against an
  attacker who is already between the two devices at that moment and has broken the Bluetooth pairing. Pair
  in a place you trust. [More on this](docs/PROTOCOL.md#known-limits-of-the-design)
- **Notification Center.** Notifications, text messages and codes from the phone also appear there. macOS keeps
  them until they are cleared, outside the encrypted cache.
- **Files you receive.** They are ordinary files in the Downloads folder, not encrypted by PocketBridge. This
  includes every photo of the phone that you open in the preview.
- **The event log.** It is kept in memory only, but it can show names, phone numbers, file names and web
  addresses. Read it before you share it.
- **The Mac app is not notarized by Apple yet.** Compare the SHA-256 checksum of your download with the
  one in the release.
