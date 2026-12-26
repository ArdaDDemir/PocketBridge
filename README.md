<p align="center">
  <img src="brand/out/icon.svg" width="112" alt="">
</p>

<h1 align="center">PocketBridge</h1>

<p align="center">
  <strong>Your Android phone, at home on your Mac.</strong><br>
  Notifications, messages, calls, clipboard, files and screen mirroring.<br>
  Over Bluetooth and your own Wi-Fi. No cloud, no account.
</p>

<p align="center">
  <a href="https://github.com/ArdaDDemir/PocketBridge/actions/workflows/ci.yml"><img src="https://github.com/ArdaDDemir/PocketBridge/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-lightgrey.svg" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Android-10%2B-lightgrey.svg" alt="Android 10 or later">
</p>

<p align="center">
  <a href="https://github.com/ArdaDDemir/PocketBridge/releases/latest"><strong>Download</strong></a> ·
  <a href="docs/USER_GUIDE.md">User guide</a> ·
  <a href="docs/PROTOCOL.md">Protocol</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-dark.webp">
  <img src="docs/images/hero-light.webp" alt="The PocketBridge window on a Mac, with the phone app in front of it. Both show the same six-digit code">
</picture>

## What it does

- **Notifications.** Read, answer and dismiss your phone's notifications on the Mac.
- **Text messages.** Your SMS conversations on a real keyboard. The phone sends them.
- **Verification codes.** One-time codes from text messages land on the Mac's clipboard, ready to paste.
- **Calls.** See who is calling, answer, decline, or dial from the Mac. You talk on the phone.
- **Clipboard.** Copy on one device, paste on the other. Text and images.
- **Files and links.** Drop files on the *Files & Links* page, or share from any Android app.
- **Screen mirroring.** See the phone's screen live and control it with mouse and keyboard.
- **Photos and camera.** Browse the phone's photos, or take a new one from the Mac.
- **Small things.** Battery level, media control, and a button that makes a lost phone ring.

Both apps speak English, German and Turkish, and follow the light and dark mode of the device.

## Install

You need a Mac with **macOS 14 or later** and a phone with **Android 10 or later**, any brand.

1. Download the DMG and the APK from the
   [latest release](https://github.com/ArdaDDemir/PocketBridge/releases/latest) and install both.
2. Pair the phone with the Mac once in **System Settings → Bluetooth**.
3. Tap **Pair New Mac** on the phone, then click **Connect** on the Mac, and compare the six digits on
   both screens.

macOS asks for one extra confirmation, because the app is not notarized by Apple yet. In most countries,
Google Play Protect blocks apps from outside the Play Store that can read text messages, as this one does.
Newer Samsung phones refuse it until you turn off Auto Blocker. The [user guide](docs/USER_GUIDE.md) shows
what to do in each case, explains every permission, and helps when something does not work.

## Private by design

- **No server.** The two apps talk directly to each other. The internet is never used.
- **Encrypted.** Every message is sealed with AES-256-GCM, and every connection uses fresh keys.
- **Pinned.** The phone accepts one Mac, and each device recognizes the other by a permanent identity key.
- **No third-party code.** Both apps use only what macOS and Android provide.

[SECURITY.md](SECURITY.md) says what this protects and what it does not. The complete wire format is in
[docs/PROTOCOL.md](docs/PROTOCOL.md).

## Good to know

- Files over 25 MB, screen mirroring and phone app updates need both devices on the same Wi-Fi network.
- Playing the sound of a call on the Mac is experimental and depends on the phone.
- PocketBridge has been tested on a Samsung Galaxy S25 FE and the Android 16 emulator. Reports about other
  phones are welcome.
- iPhones are not supported. iOS does not give apps access to these features.

## Build from source

| You need | For |
| --- | --- |
| Xcode 26 or later, or its Command Line Tools | The Mac app and the scripts (they bring Python 3) |
| `brew install librsvg` | Drawing the Mac app's icon |
| Android Studio, or a JDK (17 or later) with the Android SDK (platform 35, build tools 36.0.0) | The phone app |

```sh
sh android/build_apk.sh   # build/android/PocketBridge.apk
sh mac/build_mac.sh       # build/mac/PocketBridge.app, contains the APK for updates
```

Neither app downloads or uses any library. [CONTRIBUTING.md](CONTRIBUTING.md) covers the tests, the signing
keys and how the project is organized.

## Repository

| Folder | Content |
| --- | --- |
| [`mac/`](mac) | The Mac app: Swift, SwiftUI and AppKit |
| [`android/`](android) | The phone app: Java, without Gradle or libraries |
| [`tests/`](tests) | Automated tests: the Mac app with a stand-in phone, both encryption implementations against each other |
| [`tools/`](tools) | Checks, translations, screenshots and release scripts |
| [`docs/`](docs) | [User guide](docs/USER_GUIDE.md), [architecture](docs/ARCHITECTURE.md), [protocol](docs/PROTOCOL.md) |
| [`site/`](site) | The website: static, three languages |
| [`brand/`](brand) | Icon and logo, generated by a script |

## License

[MIT](LICENSE). The website uses the typeface Hanken Grotesk, which has its own
[license](site/src/fonts/OFL-HankenGrotesk.txt) (SIL OFL).

Mac and macOS are trademarks of Apple Inc. Android is a trademark of Google LLC. PocketBridge is not
affiliated with, endorsed by or sponsored by Apple or Google.
