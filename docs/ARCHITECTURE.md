# Architecture

PocketBridge is two apps that talk directly to each other: a Mac app written in Swift and a phone app written
in Java. There is no server in between, and neither app uses a library. This document shows how the two apps
are built and where to find what. [PROTOCOL.md](PROTOCOL.md) describes what travels between them.

- [The two ends](#the-two-ends)
- [How a message travels](#how-a-message-travels)
- [The Mac app](#the-mac-app)
- [The phone app](#the-phone-app)
- [Threads](#threads)
- [What is stored where](#what-is-stored-where)
- [Texts in three languages](#texts-in-three-languages)
- [Builds and tests](#builds-and-tests)
- [Easy to break](#easy-to-break)

## The two ends

```mermaid
flowchart LR
    subgraph Phone
        UI1[Main screen] --- Service[BluetoothBridgeService<br/>and one class per feature]
        Service --- Link1[MacConnection]
    end
    subgraph Mac
        Link2[BluetoothLink] --- State[AppState<br/>one file per feature]
        State --- UI2[Window, menu bar,<br/>notifications]
    end
    Link1 <-- "Bluetooth: every message" --> Link2
    Service <-- "Wi-Fi: large files, screen, updates" --> State
```

| | Phone | Mac |
| --- | --- | --- |
| Runs as | A foreground service, so that Android keeps it alive | A menu bar app with a window |
| Bluetooth | Waits for the Mac | Connects, and connects again after a loss |
| Wi-Fi | Connects to the Mac | Opens a server for each transfer |
| Its part | Reports what happens, answers questions, carries out commands | Keeps the state, shows it, is where the user works |

The phone knows nothing about how the Mac shows things. Requests for lists, photos, files, text messages,
replies, ringing, mirroring, updates and tests have an answer or a timeout, so the Mac can tell the user when
something fails. Short commands have none: press a button of a notification, answer or dial, open a link or
the camera, control the music. If the phone cannot carry one out, only its own event log says so.

## How a message travels

This is what happens when a text message arrives on the phone:

1. Android calls `SmsReceiver`. It makes an `sms_received` message and gives it to `BluetoothBridgeService`.
2. `MacConnection` encrypts the message and writes it to the Bluetooth socket as one frame.
3. On the Mac, `BluetoothLink` puts the received bytes together into a frame again (`FrameCodec`) and decrypts
   it (`E2EESession`).
4. `AppState+IncomingMessages.swift` looks at the type and calls the method for it, `receiveSms` in
   `AppState+Messages.swift`.
5. That method changes the state. The views that show it update by themselves, `OtpExtractor` looks for a
   one-time code, and `NotificationBridge` shows a notification.

An answer goes back the same way: a view calls `AppState.sendSms`, `BluetoothLink` encrypts the message, and
on the phone `IncomingMessageRouter` gives it to `SmsSender`.

So there are two good places to start reading. `AppState+IncomingMessages.swift` and
`IncomingMessageRouter.java` each list every message their side understands, one line per message.

**To add a message,** describe it in [PROTOCOL.md](PROTOCOL.md), add its fields to `WireMessage`, and add a
line to the list of the side that receives it. If the Mac sends it, give it a function in
`WireMessage+Factories.swift`. If the phone sends it, a class in `features` does that with `connection.send`,
and `BluetoothBridgeService` creates that class.

If the message tells a state, as `media_state` does, the phone also has to send it in `onSessionEstablished`,
because the Mac starts every session without it, and the Mac has to clear it in `forgetPhoneStatus`. Follow
`MediaMonitor`, `receiveMediaState` and `MediaCard` as an example.

**To show one more value of the phone,** such as the name of its Wi-Fi, no new message is needed. `hello`
brings every value at the start of a session, and `status` only what has changed. So `PhoneStatusReporter`
sends it in both, and the Mac reads it in `receiveHello` and `receiveStatus`, keeps it in `AppState.swift` and
clears it in `forgetPhoneStatus`. The field also belongs into `WireMessage` and into the rows of `hello` and
`status` in [PROTOCOL.md](PROTOCOL.md).

**To add a setting that the phone has to respect,** follow the notification filter
(`syncNotificationFilterToPhone`). The Mac stores the setting. It sends it when it changes, and again after
every connection, because the phone keeps it only in memory.

New texts go into the JSON files described [below](#texts-in-three-languages), and new values also into
`tools/snapshots/AppState+SampleData.swift`, or the pictures of the interface do not show them.

## The Mac app

| Folder in [`mac/Sources`](../mac/Sources) | Content |
| --- | --- |
| `App` | Start, menu bar icon, windows, translation function `L()` |
| `AppState` | The state of the app and everything the user can do with it |
| `Link` | Bluetooth connection, handshake, encryption, messages, Wi-Fi transfers |
| `Models` | The values the state consists of: a message, a call, a photo |
| `Services` | Parts with a job of their own: Notification Center, screen mirroring, one-time codes, encrypted cache, Test Center |
| `Views` | The interface in SwiftUI, one folder per page, plus `MainWindow`, `MenuBar` and the shared `Components`. `Settings` is the Security page, and `Diagnostics` holds the Test Center and the Log |

**`AppState` is the center.** There is one instance, and nearly all state lives there. Views read it and call
its methods; they hold nothing but what concerns only them, such as the text in a search field. The class is
large, so each feature has its own file: `AppState+Messages.swift`, `AppState+Files.swift` and so on. The
stored properties are all in `AppState.swift`, because Swift does not allow them in extensions. The exception
is screen mirroring: `ScreenMirrorReceiver` has a state of its own, which `MirrorTabView` observes directly.

**The other parts do not know `AppState`.** `BluetoothLink`, `NotificationBridge`, `ScreenMirrorReceiver` and
`HandsFreeController` report through closures, which `AppState.swift` connects in one place. The exception is
`SelfTestRunner`, which operates the whole app.

**Every message is a `WireMessage`,** one struct with optional fields. The functions in
`WireMessage+Factories.swift` create the messages the Mac sends, so nobody has to know which fields belong to
which type.

## The phone app

| Package below [`com.ardademir.pocketbridge`](../android/app/src/main/java/com/ardademir/pocketbridge) | Content |
| --- | --- |
| the package itself | Everything Android starts: the activities, services, receivers and the provider in the manifest |
| `link` | Connection, handshake, encryption, the paired Mac, distribution of messages, Wi-Fi transfers |
| `features` | One class per feature: `SmsSender`, `ClipboardSync`, `FileTransfers`, `PhoneRinger` and so on |
| `common` | What the rest of the app shares: status, event log, notifications, permissions, translated texts |
| `ui` | The parts of the main screen |

**`BluetoothBridgeService` is the center.** It creates the parts, connects them and has the entry points for
the rest of the app. It does no work itself.

**The app takes a detour to open other screens.** Android does not let an app in the background open a screen.
When the Mac asks for a link, a call, the camera or mirroring, `MacLaunches` tries to open it, and offers a
notification to tap if nothing appears.

**The clipboard needs one, too.** Only the app in the foreground may read it. With the accessibility service
on, `LiveClipboard` notices a copy, and `ClipboardTrampolineActivity` comes to the front for a moment, without
showing anything, and reads the clipboard.

**The main screen is built in code.** `ViewKit` makes the cards and rows, `ScreenTheme` has colors and fonts,
and each section of the screen is a class.

## Threads

| Mac | What runs there |
| --- | --- |
| Main thread | The interface, `AppState`, all of `BluetoothLink` including the encryption |
| Background queues | The Wi-Fi servers, reading the files that are sent, loading a photo in full size, the screen video, writing the cache of messages and calls |

Encryption on the main thread is a choice, not an oversight: a message takes about half a millisecond, and
Bluetooth delivers only a few per second. `tests/bench` measures it.

| Phone | What runs there |
| --- | --- |
| Main thread | Screens, receivers, clipboard, opening other screens |
| Reader thread | Waits for the Mac, does the handshake, reads and distributes messages |
| Write executor | Encrypts and sends, one message after the other |
| I/O executor | Slow answers: contacts, messages, call log, sending SMS |
| File executor | One thread per transfer |
| Watchdog executor | Timeouts |
| Mirroring thread | Captures, encodes and sends the screen, one thread per session |

Nothing on the reader thread may wait, because the connection stands still meanwhile. Anything slow goes to
one of the executors.

**Bluetooth is slow, so files make room for everything else.** On both sides, a file hands over its next piece
only when the one before has left. Otherwise a whole file would queue up within seconds, and everything else
would wait behind it for minutes, the answers to pings included.

## What is stored where

| Mac | Where |
| --- | --- |
| Messages, contacts, call log | `~/Library/Application Support/PocketBridge/*.enc`, encrypted. The key is in the login keychain |
| Identity key of the Mac | `device_identity_p256.key` in the same folder, readable only by the user |
| Address and identity of the phone, settings | User defaults |
| Received files, photos opened in the preview | `Downloads/PocketBridge` |
| What appears as a macOS notification: messages, codes, notifications | Notification Center. macOS keeps it until it is cleared |

| Phone | Where |
| --- | --- |
| Identity key of the phone | Android key store |
| Address, name and identity of the Mac, settings | Private preferences |
| Last image copied on the Mac, a downloaded update | Private cache folder |
| Received files | `Download/PocketBridge` |
| Photos taken with *Take Photo* | `Pictures/PocketBridge` |

The event logs of both apps are only in memory. They are in English and are not translated, so that a report
from a user can be read by everyone. Only error texts that come from the operating system or from the other
device may be in the user's language.

## Texts in three languages

All texts are in JSON files, next to their translations: [`mac/Strings/parts`](../mac/Strings/parts) and
[`android/strings/parts`](../android/strings/parts). `tools/l10n.py` generates the resources of both apps from
them during a build. `python3 tools/l10n.py check` finds missing translations, texts nobody uses, and texts in
the code that should be in the files.

On the Mac, the English text is the key: `L("Copy")` finds the entry `"Copy"`. On the phone, each text has a
name: `R.string.main_send_file`.

## Builds and tests

There is no Xcode project and no Gradle. Two scripts call the compilers directly, so a build needs no download
and you can read what it does: [`android/build_apk.sh`](../android/build_apk.sh) and
[`mac/build_mac.sh`](../mac/build_mac.sh).

The Mac app contains the phone app. When a phone reports an older version, the Mac offers it the new one; that
is how the phone app gets its updates without an app store.

| | |
| --- | --- |
| [`tests/run.sh`](../tests/run.sh) | Compiles the real sources of both apps and lets them talk to each other: handshake, encryption, transfers. Also one-time codes and the size limit of message lists. The suite `app-state` tests what the Mac app does with the phone's messages, with a stand-in for the phone |
| [`tools/mac_snapshots.sh`](../tools/mac_snapshots.sh) | Draws every page of the Mac app with sample data |
| Test Center in the Mac app | Tests 14 features with the real phone |

## Easy to break

- **Names in the Android manifest.** Android remembers by class name that the user gave access to
  notifications or turned on the accessibility service. If you rename or move `PhoneNotificationListener`,
  `RemoteInputAccessibilityService` or `ClipboardTileService`, every user loses that setting with the update.
- **English texts on the Mac.** They are the keys of the translations. If you change one, change it in the
  JSON file, too.
- **The size of a frame.** A frame has at most 1 MiB. Lists with pictures can be larger, so `SmsFrameBudget`
  leaves out previews until the message fits.
- **A partner with another version.** The two apps are not always updated at the same time. An unknown message
  is ignored, and a missing field must have a sensible default.
- **Nonces.** Never use a Wi-Fi key for a second stream, and never start the counters again with the same key.
- **The clipboard loop.** What comes from the other device must not be sent back. The phone remembers what
  crossed last (`ClipboardSync`). The Mac marks its own change of the clipboard as seen; `putOnClipboard` does
  that, so everything from the phone has to go through it.
- **Snapshots.** The snapshot tool runs the real views with `AppState(demo: true)`. In this mode nothing may
  read or write the cache, open the keychain or touch Bluetooth.
