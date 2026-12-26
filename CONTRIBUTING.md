# Contributing

Bug reports, tests on other phones, translations and code are all welcome.

- **Bugs and ideas:** [open an issue](https://github.com/ArdaDDemir/PocketBridge/issues/new/choose).
- **Security problems:** please report them privately, see [SECURITY.md](SECURITY.md).
- **Larger changes:** open an issue first, so that we agree on the direction before you invest time.

A few things are fixed on purpose: no server, no account, no analytics, and no third-party libraries in the
apps.

## Set up

| Tool | For |
| --- | --- |
| Xcode 26 or later, or its Command Line Tools (`xcode-select --install`) | The Mac app, and Python 3 for the scripts |
| `brew install librsvg` | Drawing the app icon |
| Android Studio, or a JDK (17 or later) with the Android SDK (platform 35, build tools 36.0.0) | The phone app |
| `python3 -m pip install pillow` | Only for new screenshots on the website |

The scripts look for the Android SDK in `~/Library/Android/sdk` and use the JDK inside Android Studio. Set
`ANDROID_HOME` and `JAVA_HOME` if yours are somewhere else.

## Build and run

```sh
sh android/build_apk.sh   # build/android/PocketBridge.apk
sh mac/build_mac.sh       # build/mac/PocketBridge.app
```

Build the phone app first, because the Mac app contains it and offers it to the phone as an update.
`PB_ARCHS=arm64 sh mac/build_mac.sh` builds only for Apple silicon, which takes half the time.

**Signing the phone app.** Without the release key, the script signs with a debug key that it creates in
`build/android/`. Android replaces an installed app only if the signature is the same. So uninstall the
official app before you install your own build, and the other way round.

**Signing the Mac app.** The script creates a self-signed certificate named *PocketBridge Local Signing* in
your login keychain, once. With it, macOS keeps the app's permissions from one build to the next. The first
time the script signs with it, macOS asks for the password of your Mac, so that `codesign` may use the key.
Click **Always Allow**; with *Allow*, macOS asks again at the next build. To remove the certificate:

```sh
security delete-identity -c "PocketBridge Local Signing"
```

If your keychain holds a *Developer ID Application* certificate, the script uses that one and has the app
notarized. This needs a `notarytool` profile named `PocketBridgeNotary`; without it, the script only signs.

## Check your change

None of this needs a phone, Bluetooth or a signing key.

```sh
sh tests/run.sh               # tests of the Mac app, of the encryption in Swift and Java, and more
sh tools/check_mac.sh         # does the Mac app compile?
sh tools/check_android.sh     # does the phone app compile?
python3 tools/l10n.py check   # are all texts there in three languages?
```

If you change a script, also run `shellcheck -x` with its name (`brew install shellcheck`).

To learn what the Mac app promises, read the tests in [`tests/app-state`](tests/app-state). Each one is a
sentence such as "an incomplete file is not saved", and a stand-in phone sends and receives the real messages.
If you change what the app does with the phone, add a test there. These tests run in a sandbox with a home
folder of their own, so they cannot touch your own PocketBridge, its files or your keychain.

One of the tests needs the `org.json` library, which Android has built in, as a jar file. It is skipped
without it: `JSON_JAR=/path/to/json.jar sh tests/run.sh`.

`sh tools/mac_snapshots.sh` draws every page of the Mac app with sample data, in all languages, light and
dark. Use it to see what a change to the interface does. The pictures of the website and of the README are
made from these and from screenshots of the phone app: `tools/phone_shots.sh`, `tools/site_shots.py` and
`tools/readme_images.py`.

Then try it on real devices. The **Test Center** in the Mac app walks through most features.

## Where things are

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the two apps are built and where to find what.
[docs/PROTOCOL.md](docs/PROTOCOL.md) describes everything that travels between them.

## Writing code

- Comments and documentation are in English. Explain why something is the way it is; the code shows what it
  does.
- One view or class per file, and functions that fit on a screen.
- If you change a message between the apps, change both sides and `docs/PROTOCOL.md`. The two apps are not
  always updated at the same time, so each side must cope with a partner that does not know the change yet.
- Event logs are written in English and are not translated. Only error texts that come from the operating
  system or from the other device may be in the user's language. Do not log more private data than needed.

## Interface texts

Every text exists in English, German and Turkish. If you do not speak one of them, say so in the pull request.
German texts address the reader informally (*du*), Turkish texts formally (*siz*).

| | In the code | Translations |
| --- | --- | --- |
| Mac | The English text itself is the key: `Text("Send File")`, `L("%ld contacts", count)` | `mac/Strings/parts/*.json` |
| Phone | A named key: `getString(R.string.main_reset_lock)` | `android/strings/parts/*.json` |
| Website | A named key: `edition.content["faq"]` | `site/content/*.json`, one file for each language |

Texts quote the names of buttons, also of those on the other device. If you change such a name, search for the
old one in `mac/Strings`, `android/strings`, `site/content` and `docs/USER_GUIDE.md`. In German, the Mac app
calls the phone *Telefon*, the phone app and the website *Smartphone*.

`python3 site/build.py` builds the website into `site/public/`. The top of that script says where to change
what, and how to add a language.

## Pull requests

Keep a pull request to one topic, and describe how you tested it. Use made-up names and numbers in
screenshots. Your contribution is published under the [MIT license](LICENSE).

## Releases

For maintainers:

1. Raise `VERSION` and describe the changes in `CHANGELOG.md`.
2. Build both apps, always with the same two keys, and keep a backup of both.
   - The phone app is signed with the release key in `android/signing/`, which `android/create_release_key.sh`
     creates once. Without this key, installed phone apps can never be updated again.
   - The Mac app is signed with the certificate *PocketBridge Local Signing* in the login keychain, or with
     your Developer ID. After an update with another certificate, every Mac asks again for Bluetooth and for
     the key of the encrypted caches.
3. `sh tools/release.sh` puts the DMG, the APK and their checksums into `build/release/`.
4. Publish these files as a GitHub release with the tag `v<version>`.
5. `python3 site/build.py` builds the website and takes the version and file sizes from `build/release/`.
