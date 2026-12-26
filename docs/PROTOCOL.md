# PocketBridge protocol

This document describes everything the Mac app and the phone app say to each other: how the
connection is opened, how it is encrypted, and which messages travel over it. It describes protocol
version 4, used by PocketBridge 1.0.0.

- [Overview](#overview)
- [Connection](#connection)
- [Frames](#frames)
- [Handshake](#handshake)
- [Encrypted session](#encrypted-session)
- [Messages](#messages)
- [Files](#files)
- [Wi-Fi streams](#wi-fi-streams)
- [Screen mirroring stream](#screen-mirroring-stream)
- [Phone app update](#phone-app-update)
- [Limits and timeouts](#limits-and-timeouts)
- [Known limits of the design](#known-limits-of-the-design)
- [Changing the protocol](#changing-the-protocol)

## Overview

```mermaid
flowchart LR
    subgraph Phone
        A[Foreground service<br/>RFCOMM server]
    end
    subgraph Mac
        B[Menu bar app<br/>RFCOMM client]
        C[Short-lived TCP server<br/>one per transfer]
    end
    B -- "Bluetooth: every message, encrypted JSON" --> A
    A -- "local Wi-Fi: large files, screen video, app update" --> C
```

There are two channels:

| Channel | Carries | Protected by |
| --- | --- | --- |
| Bluetooth Classic (RFCOMM) | All messages, and small files | Device identities, a fresh key pair for every connection, AES-256-GCM |
| Local Wi-Fi (TCP) | Files of 512 KB and more, the screen video, phone app updates | AES-256-GCM with a random key that is used once and sent over the encrypted Bluetooth channel |

Bluetooth is always there and is enough for almost everything. Only files over 25 MB, the screen video and
app updates need Wi-Fi; without it, smaller files go over Bluetooth. No server on the internet is involved in
either channel.

## Connection

The phone is the server. It registers an RFCOMM service with these values and waits:

| | |
| --- | --- |
| Service name | `PocketBridge` |
| Service UUID | `a0a8e3e5-97e3-4ef7-b94e-2d44b8e2c6a0` |

The Mac looks the service up over SDP on the paired phone and connects to the channel it finds. While the
phone is connected, macOS may answer with an old list in which the service is missing. The Mac then closes
the Bluetooth connection and asks again: once per click on *Connect*, otherwise every 5 minutes at most.

The phone serves one Mac. When a connection arrives, it compares the Bluetooth address with the one
it has stored:

- **Pairing window open.** After the user taps *Pair New Mac*, the next Mac that connects within
  60 seconds becomes the allowed one. The window closes with that connection.
- **Known address.** The connection goes on to the handshake.
- **Any other address.** The phone answers with a plain `error` frame (`not_authorized`) and closes
  the connection.

## Frames

Everything on the Bluetooth channel is a sequence of frames:

```text
+--------------------------+-----------------------------+
| length (4 bytes, big     | payload: one JSON object,   |
| endian, 1 to 1,048,576)  | UTF-8, `length` bytes long  |
+--------------------------+-----------------------------+
```

Every JSON object has a `type`. A frame with an invalid length is not skipped: the phone closes the
connection, the Mac drops what it has buffered.

Code: [`Protocol.java`](../android/app/src/main/java/com/ardademir/pocketbridge/link/Protocol.java),
[`FrameCodec.swift`](../mac/Sources/Link/FrameCodec.swift).

## Handshake

```mermaid
sequenceDiagram
    participant Mac
    participant Phone
    Mac->>Phone: key_exchange (ephemeral key, nonce, identity, signature)
    Note over Phone: Check the signature,<br/>compare the identity with the pinned one
    Phone->>Mac: key_exchange (ephemeral key, nonce, identity, signature)
    Note over Mac: Same checks
    Note over Mac,Phone: Both derive the session keys and the safety code
    Mac->>Phone: enc { hello }
    Phone->>Mac: enc { hello }
```

Only two frame types are accepted in plain text, and only at this stage: `key_exchange`, and `error`
from the phone.

`key_exchange` has these fields. All binary values are Base64.

| Field | Content |
| --- | --- |
| `pubKey` | Ephemeral P-256 public key for this connection, X9.63 uncompressed (65 bytes) |
| `nonce` | 16 random bytes |
| `idPubKey` | Long-term identity of the device, P-256 public key (65 bytes) |
| `idSig` | ECDSA with SHA-256 over the transcript below, as `R‖S` (64 bytes) |
| `protocolVersion` | `4` |

```text
transcript = "PocketBridge-ID-v4" ‖ pubKey (65 bytes) ‖ nonce (16 bytes)
```

### Identities

Each device creates its identity key once and signs every handshake with it.

- **Mac:** `~/Library/Application Support/PocketBridge/device_identity_p256.key`, readable only by
  the user (mode `0600`).
- **Phone:** in the Android Keystore, so the key cannot be exported from the phone.

The first time two devices connect, each stores the SHA-256 fingerprint of the other's identity
(*trust on first use*). From then on a different identity ends the connection:

- The phone answers `identity_changed`. Opening the pairing window on the phone accepts the new Mac.
- The Mac shows a security warning and stops reconnecting. *Reset Pinned Phone Identity* on the Mac
  forgets the pinned phone.

### Session keys

```text
shared = ECDH(own ephemeral private key, other side's pubKey)
salt   = SHA-256(Mac nonce ‖ phone nonce)
Mac → phone key = HKDF-SHA256(shared, salt, info = "PocketBridge-M2A-v1", 32 bytes)
phone → Mac key = HKDF-SHA256(shared, salt, info = "PocketBridge-A2M-v1", 32 bytes)
```

The ephemeral keys live only as long as the connection, so recorded traffic cannot be decrypted
later, not even with the identity keys.

### Safety code

Both apps show a six-digit code. Equal codes mean that both sides see the same keys.

```text
digest = SHA-256(Mac pubKey ‖ phone pubKey ‖ Mac nonce ‖ phone nonce)
code   = (first 4 bytes of digest, big endian) mod 1,000,000, shown as "123 456"
```

See [Known limits of the design](#known-limits-of-the-design) for what the code does and does not
prove.

### Rejections

If the phone refuses, it sends one plain `error` frame before it closes the connection:

| `error` | Meaning |
| --- | --- |
| `not_authorized` | This Mac is not the allowed one |
| `identity_changed` | The Mac's identity differs from the pinned one |
| `bad_handshake` | The first frame was not a valid `key_exchange` |
| `handshake_timeout` | The handshake took longer than 15 seconds |

`detail` carries a readable explanation, in English or in the phone's language. The Mac shows its own
text for each code and adds `detail` only to `bad_handshake`.

## Encrypted session

After the handshake every message travels inside an `enc` frame:

| Field | Content |
| --- | --- |
| `seq` | Counter, starts at 1 and grows by one with every message; separate for each direction |
| `ct` | AES-256-GCM ciphertext followed by the 16-byte tag, Base64 |

```text
nonce (12 bytes) = prefix (4 bytes) ‖ seq (8 bytes, big endian)
prefix           = "M2A\0" from the Mac, "A2M\0" from the phone
```

The plaintext is the JSON of one message from the next section.

- A plain frame inside a session is ignored and logged.
- A `seq` that is not higher than the last one is rejected, which stops replayed frames.
- If a frame cannot be decrypted, both sides close the connection. The Mac then reconnects with new
  keys.

Code: [`E2EECrypto.swift`](../mac/Sources/Link/E2EECrypto.swift),
[`E2EECrypto.java`](../android/app/src/main/java/com/ardademir/pocketbridge/link/E2EECrypto.java). The
interop test in [`tests/interop`](../tests/interop) runs both against each other.

### Keep-alive and reconnecting

The Mac sends `ping` every 150 seconds; the interval is long so that both radios can sleep. If nothing
arrives from the phone for 15 seconds after that, the Mac closes the connection. Any message counts, not
only `pong`, which may have to wait behind the pieces of a file. The phone closes a connection that has
been silent for 400 seconds. After a lost connection the Mac tries again after 4, 10, 25 and then every
60 seconds, or as soon as macOS reports that the phone has connected.

## Messages

Unknown fields are ignored, and unknown types are logged. The fields of a message are optional, so an app
must cope without them. In the entries of a list, every field is required except `contactName`, `imageBase64`,
`imageOmitted`, the `name` of a call, `mime` and `thumbBase64`. If one is missing, or a field has another type
than expected, the Mac cannot read the whole message.

- Every `id`, `requestId`, `transferId` and `testId` is a string, even if it holds a number.
- `ts` and `timestamp` are milliseconds since 1970, `size` and `totalSize` bytes, `w` and `h` pixels, and
  `battery` is a percentage: all of them whole numbers.
- `appVersion` is a whole number, too: Android's version code, not the name of the version.

### Session

| Type | Direction | Fields |
| --- | --- | --- |
| `hello` | both | `deviceName`, `platform` (`macos` or `android`), `protocolVersion`. From the phone also `appVersion`, `onWifi`, `battery`, `charging`, `ringing` |
| `status` | phone → Mac | What changed: `battery` and `charging`, or `onWifi`, or `ringing` (see `find_phone`) |
| `ping`, `pong` | Mac → phone, and back | `ts`, echoed in the reply. The time between the two is the delay the Mac shows |

### Notifications

| Type | Direction | Fields |
| --- | --- | --- |
| `notification_posted` | phone → Mac | `key`, `packageName`, `appName`, `title`, `text`, `subText`, `timestamp`, `canReply`, `alertOnce: true` if an update of this notification should not alert again, `actions` (`index`, `title`), `iconBase64` (PNG, once per app and session) |
| `notification_removed` | phone → Mac | `key` |
| `notifications_active` | phone → Mac | `keys` of all notifications that exist, at the start of a session. The Mac removes the others: they were read or dismissed in the meantime. Not sent without notification access |
| `notification_reply` | Mac → phone | `key`, `text` |
| `notification_reply_failed` | phone → Mac | `key` and `text` of a reply that could not be sent, because the notification is gone or no longer takes one |
| `notification_action` | Mac → phone | `key`, `index` of the button in `actions` |
| `notification_dismiss` | Mac → phone | `key` |
| `notif_filter_sync` | Mac → phone | `blockedPackages`: apps whose notifications the phone keeps to itself |

### Messages and contacts

| Type | Direction | Fields |
| --- | --- | --- |
| `sms_list_request` | Mac → phone | `limit` (10 to 200, default 80), `ts`: only messages newer than this |
| `sms_list_response` | phone → Mac | `messages` (`id`, `address`, `contactName`, `body`, `timestamp`, `incoming`, `imageBase64`, `imageOmitted`), `ts` from the request, `omittedPreviews`; or `error: "permission"` |
| `sms_received` | phone → Mac | `address` (left out if the message has no sender), `contactName`, `body`, `timestamp`, `announced: true` if the phone app also sees notifications: the one of the phone's messages app then comes as `notification_posted`, and the Mac shows none of its own |
| `sms_send` | Mac → phone | `requestId`, `address`, `body` |
| `sms_send_result` | phone → Mac | `requestId`, `state`, `ok`, `error` |
| `contacts_request` | Mac → phone | `limit` (50 to 2500, default 1500), `sha256` of the list the Mac has cached, exactly as the phone has sent it |
| `contacts_response` | phone → Mac | `sha256`, and either `ok: true` (the cached list is current) or `contacts` (`name`, `number`); or only `error: "permission"` |

`ts` in the list responses tells the Mac what it received: `0` is a full list that replaces the
cached one, anything else is an addition to merge.

`sms_send_result` arrives twice for a successful message. `state` is `queued` once the message has
been handed to the radio, then `sent` or `failed` when the network has answered for every part, or
`unknown` if there was no answer within two minutes.

### Calls

| Type | Direction | Fields |
| --- | --- | --- |
| `call_state` | phone → Mac | `state` (`ringing`, `offhook`, `idle`), `number`, `contactName` |
| `call_action` | Mac → phone | `action` (`answer`, `reject`, `dial`), `number` for `dial` |
| `call_log_request` | Mac → phone | `limit` (10 to 300, default 100), `ts`: only calls newer than this |
| `call_log_response` | phone → Mac | `calls` (`id`, `number`, `name`, `type`, `ts`, `duration` in seconds) and `ts` from the request, or `error: "permission"` |

`type` of a call is one of `incoming`, `outgoing`, `missed`, `rejected`, `blocked`, `voicemail`. `ts` is the
time it began, but the phone lists it when it ends. So a long call can come after one that is newer, and the
Mac asks again for the day before the newest call it has.

### Clipboard, links, media, find my phone

| Type | Direction | Fields |
| --- | --- | --- |
| `clipboard_set` | both | `text`, `sensitive: true` if the sender's system marked it as confidential |
| `handoff_open` | both | `url` (`http` or `https`), `title` |
| `media_state` | phone → Mac | `title`, `artist`, `packageName`, `playing` |
| `media_control` | Mac → phone | `action` (`play_pause`, `next`, `previous`, `volume_up`, `volume_down`) |
| `find_phone` | Mac → phone | `action` (`start`, `stop`). The phone answers with a `status` that says if it is `ringing`, and sends one, too, when the user stops the sound on the phone |

Neither side sends on its own what it recognizes as a password:

- The Mac skips clipboard content marked `org.nspasteboard.ConcealedType` or
  `org.nspasteboard.AutoGeneratedType`. Password managers use these marks, but not every app does.
- The phone's live clipboard skips content marked `EXTRA_IS_SENSITIVE` and does not react to a *Copy
  password* button, which it recognizes by its label in English, German and Turkish. The user can
  still send such content with the Quick Settings tile. It then travels with `sensitive: true`, and
  the Mac marks it as concealed on its own clipboard.

Images on the clipboard travel as files with `purpose: "clipboard"`, up to 20 MB. An image can take
longer than what is copied after it, so the receiver ignores an image that is no longer the newest:

- on the phone, if a text has crossed, or another image was announced, since the `wifi_file_offer` or
  `file_start` of this one;
- on the Mac, if its clipboard has changed, or another image was announced, since the
  `wifi_upload_request` or `file_start` of this one.

An image that is announced a second time, because Wi-Fi did not work, keeps its place.

### Photos and camera

| Type | Direction | Fields |
| --- | --- | --- |
| `photos_list_request` | Mac → phone | `limit` (6 to 36, default 24) for the length of a page, `ts`: only photos older than this, for the next page |
| `photos_list_response` | phone → Mac | `photos` (`id`, `name`, `ts`, `size`, `w`, `h`, `mime`, `thumbBase64`) and `ts` from the request, or `error: "permission"` |
| `photo_fetch_request` | Mac → phone | `requestId`: the photo's `id`. The phone answers with a file of `purpose: "photo"` and the same `requestId` |
| `camera_capture_request` | Mac → phone | None. The phone opens its camera and sends the picture as a file with `isCameraPhoto: true` |

The Mac asks for the next page with the `ts` of the last photo it has. `ts` is the second in which a
photo was added to the phone, so a page never ends between two photos of the same second: it goes on
beyond `limit` until that second is complete. When the thumbnails of a page have reached their limit,
the remaining photos of the second come without `thumbBase64`.

### File transfer

| Type | Direction | Fields |
| --- | --- | --- |
| `wifi_file_offer` | Mac → phone | `transferId`, `direction` (`download` to the phone, `upload` to the Mac), `host`, `port`, `keyBase64`, `fileName`, `mimeType`, `totalSize`, `purpose` |
| `wifi_upload_request` | phone → Mac | `transferId`, `fileName`, `mimeType`, `totalSize` (0 if unknown), `isCameraPhoto`, `purpose`, `requestId` |
| `file_start` | both | `transferId`, `fileName`, `mimeType`, `totalSize`, `isCameraPhoto`, `purpose`. From the phone also `requestId` |
| `file_chunk` | both | `transferId`, `index`, `dataBase64` (32 KB of the file) |
| `file_end` | both | `transferId`, `ok` |

`purpose` is `file` (default), `clipboard` or `photo`. [Files](#files) describes the flow.

### Screen mirroring

| Type | Direction | Fields |
| --- | --- | --- |
| `mirror_start_request` | Mac → phone | `host`, `port`, `keyBase64` of the Mac's video server |
| `mirror_stop` | Mac → phone | None |
| `mirror_keyframe` | Mac → phone | None. Asks for a full picture so that the decoder can recover |
| `mirror_input` | Mac → phone | `inputKind` and its values, see below |

| `inputKind` | Values |
| --- | --- |
| `tap` | `x1`, `y1` |
| `swipe` | `x1`, `y1`, `x2`, `y2` |
| `nav` | `action`: `back`, `home`, `recents`, `notifications` |
| `text` | `text` |
| `key` | `action`: `enter`, `backspace` |

Coordinates run from 0 to 1 across the screen, so they do not depend on its resolution. The phone
ignores `mirror_input` while no mirroring session is running, whatever permissions the app has.

### Update

| Type | Direction | Fields |
| --- | --- | --- |
| `app_update_offer` | Mac → phone | `host`, `port`, `keyBase64`, `sha256`, `totalSize`, `appVersion` |
| `app_update_result` | phone → Mac | `ok`, `error` (a code, also on success), `detail`, `appVersion` with `installing`, `message` with `failed` |

Codes: `up_to_date`, `install_permission`, `no_wifi`, `installing`, `needs_confirmation`, `failed`.
The Mac builds its text from the code, in its own language. `detail` is an English fallback.

Android may ask the user before it installs the update. The phone then sends `needs_confirmation`, and
`failed` if the user says no. While the user has not answered, the phone does not download another offer:
it asks again and sends `needs_confirmation` once more.

On phones that do not let an app replace itself, the app opens Android's own installer instead. It never learns
the answer there, so it sends no `failed`, and it downloads the next offer again.

### Test Center

| Type | Direction | Fields |
| --- | --- | --- |
| `selftest_req` | Mac → phone | `testId`, `testName`, and what the test needs: `text`, `dataBase64`, or `host`, `port`, `keyBase64` |
| `selftest_res` | phone → Mac | `testId`, `testName`, `ok`, `detail` or `error`, and the measured values: `text`, `sha256`, `safetyCode`, `permissions` |
| `selftest_trigger` | phone → Mac | None. The user started the test on the phone |

| `testName` | What the test needs | What it measures |
| --- | --- | --- |
| `e2ee_verify` | | `safetyCode` |
| `echo` | `text` | `text`, the same one |
| `permissions` | | `permissions`: name of the permission → `true` or `false` |
| `clipboard_probe` | `text`, which goes to the phone's clipboard | |
| `file_hash` | `dataBase64` | `sha256` of the bytes |
| `wifi_probe` | `host`, `port`, `keyBase64` of a [Wi-Fi stream](#wi-fi-streams) | `sha256` of what arrived |
| `notification_probe`, `sms_probe`, `contacts_probe`, `capabilities`, `mirror_probe` | | |

### Languages on the wire

Texts that the phone produces and the Mac shows, such as SMS errors and test results, are in the
phone's language. The event logs of both apps are in English, except for error texts that come from the
operating system or from the other device.

## Files

**Mac to phone.** From 512 KB the Mac opens a [Wi-Fi stream](#wi-fi-streams) and sends
`wifi_file_offer` with `direction: "download"`. If the phone does not connect within 20 seconds, or
the file is smaller, or the Mac is not on a network, the file goes over Bluetooth as `file_start`,
`file_chunk`…, `file_end`. When the user sends many files, the Mac offers four at a time and the next
one when one of them is done.

**Phone to Mac.** From 512 KB, or if the size is unknown, the phone asks with `wifi_upload_request`.
The Mac opens a stream and answers with `wifi_file_offer` and `direction: "upload"`. If no offer
arrives within 5 seconds, or the stream fails, the phone sends the file over Bluetooth. If that is not
possible either, because the file is too large or a photo no longer exists, it sends `file_start` with
a `totalSize` of 0 and `file_end` with `ok: false`, so that the Mac does not go on waiting.

The Bluetooth path is limited to 25 MB per file. The receiver counts the bytes and drops a transfer
that exceeds the limit. It also drops a file that is shorter than the announced `totalSize`, or that
ends with `ok: false` because the sender could not go on.

Files with the `purpose` `file` go over Bluetooth one after the other, in both directions, so `file_start`
can follow minutes after the attempt over Wi-Fi. Copied images and photos do not wait for them. The
chunks of several files can therefore be mixed.

## Wi-Fi streams

The Mac is always the TCP server, whichever way the file travels. For every transfer it

1. creates a random 256-bit key,
2. listens on a free port of its local IPv4 address only, not on all interfaces,
3. sends address, port and key through the encrypted Bluetooth session,
4. accepts one connection, and closes the port when the transfer is over.

The stream is a sequence of encrypted chunks and an end marker:

```text
length (4 bytes, big endian) ‖ ciphertext ‖ tag (16 bytes)     repeated, up to 64 KB of data each
0 (4 bytes)                                                    end of the file

nonce (12 bytes) = "WFT\0" ‖ chunk number (8 bytes, big endian, starts at 1)
```

Code: [`WifiTransfer.swift`](../mac/Sources/Link/WifiTransfer.swift),
[`WifiTransfer.java`](../android/app/src/main/java/com/ardademir/pocketbridge/link/WifiTransfer.java).

## Screen mirroring stream

The Mac opens a TCP server in the same way and sends `mirror_start_request`. The phone asks its user
for permission to capture the screen, connects, and sends H.264 video (Annex B):

```text
"MIR2" ‖ number of the first frame (8 bytes, big endian)       once per connection
length (4 bytes, big endian) ‖ ciphertext ‖ tag (16 bytes)     repeated, one encoder output each
0 (4 bytes)                                                    end of mirroring

nonce (12 bytes) = "MIR\0" ‖ frame number (8 bytes, big endian)
```

If the connection drops, the phone reconnects for up to 30 seconds and continues with the next frame
number. The Mac refuses a connection whose first number is not higher than the last one it saw, so no
nonce is ever accepted twice. When the phone is rotated, the encoder restarts with the new size in the
same stream.

Phone apps from before `MIR2` send no header. The Mac still plays such a stream, but only on the
first connection.

## Phone app update

The Mac app contains the phone app's APK. When a connected phone reports an older `appVersion`, the
Mac offers the update over a Wi-Fi stream. The phone checks the SHA-256 from the offer before it hands
the APK to the Android installer, and Android itself only accepts an APK that is signed with the same
key as the installed app.

## Limits and timeouts

| What | Value | Side |
| --- | --- | --- |
| One frame | 1 MiB | both |
| SMS list | 600 KB of JSON: first the previews of the oldest picture messages are left out (`imageOmitted`), then the oldest messages | phone |
| Photo list | 420 KB of thumbnails and 800 photos per page | phone |
| File over Bluetooth | 25 MB | both |
| Clipboard text | 65,536 characters, or 250,000 with the button of the Mac app; a longer text is not sent. A text shared on the phone only has to fit into a frame | both |
| Clipboard image | 20 MB | both |
| Pairing window | 60 s | phone |
| Service lookup (SDP) | 8 s, then the cached record is tried | Mac |
| Handshake | 15 s | both |
| `ping` interval, waiting for an answer | 150 s, 15 s | Mac |
| Silent connection | 400 s | phone |
| Waiting for a Wi-Fi offer | 5 s | phone |
| Waiting for the phone on a Wi-Fi stream | 20 s (sending), 25 s (receiving), 32 s (mirroring) | Mac |
| Connecting to a Wi-Fi stream | 5 s (files), 4 s for each attempt (mirroring) | phone |
| Silence during a Wi-Fi transfer | 60 s, 30 s | Mac, phone |
| First frame of a mirroring connection | 10 s | Mac |
| Silence of the Mac during mirroring, then trying to reconnect | 15 s, 30 s | phone |
| Network answer for an SMS | 120 s | phone |

A frame carries Base64 inside encrypted JSON, so about 750 KB of the 1 MiB are left for a message.
That is why the lists have limits of their own.

## Known limits of the design

- **The safety code is not a full proof on its own.** Neither side commits to its key before it sees
  the other one. Somebody who is already in the middle of the *very first* connection could therefore
  search for keys that produce the same six digits on both screens. That person would first have to
  break the Bluetooth pairing below it, because the phone only accepts paired, encrypted Bluetooth
  connections. Pair the devices in a place you trust. Once the identities are pinned, an attacker in
  the middle is detected without comparing anything.
- **Somebody in the same network can disturb a Wi-Fi stream.** They cannot read or change anything,
  because the key travels over Bluetooth. But the first device that connects is taken for the phone, and the
  end marker is not authenticated. So they could cut a file short, end mirroring, or take the place of the
  phone; the Mac then reports a file as sent that the phone never got. App updates are not affected, their
  hash is checked.
- **Traffic patterns are visible.** Encryption hides the content, not the fact that the two devices
  talk, nor when or how much.

## Changing the protocol

Both apps live in this repository and the Mac app updates the phone app, but there is always a time
when a new app talks to an old one. So:

- Add optional fields and new types. Do not rename existing ones or change their meaning.
- Keep [`WireMessage.swift`](../mac/Sources/Link/WireMessage.swift) and the handlers on the phone in
  step with this document.
- Run `sh tests/run.sh`. It checks both encryption implementations against each other, and what the Mac
  app does with the messages of a phone. For something new, add a test in
  [`tests/app-state`](../tests/app-state).
- `protocolVersion` is sent but not compared yet. A change that old apps cannot understand has to
  raise the number and make both sides check it.
