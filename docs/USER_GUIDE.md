# User guide

How to install PocketBridge, connect your phone, and use every feature.

- [What you need](#what-you-need)
- [Install the Mac app](#install-the-mac-app)
- [Install the phone app](#install-the-phone-app)
- [Connect the two](#connect-the-two)
- [Everyday use](#everyday-use)
- [Updates](#updates)
- [If something does not work](#if-something-does-not-work)
- [Change devices or uninstall](#change-devices-or-uninstall)

## What you need

- A Mac with macOS 14 or later, Apple silicon or Intel.
- A phone with Android 10 or later. Any brand should work. PocketBridge has been tested on a Samsung
  Galaxy S25 FE and on the Android 16 emulator.
- Bluetooth on both. For large files, screen mirroring and app updates, both devices must also be on
  the same Wi-Fi network. The internet is never used.

## Install the Mac app

1. Download `PocketBridge-<version>-macOS.dmg` from the
   [latest release](https://github.com/ArdaDDemir/PocketBridge/releases/latest).
2. Open it and drag **PocketBridge** to **Applications**.
3. Start PocketBridge from Applications. macOS says that it cannot verify the app, because it is not
   notarized by Apple yet. Click **Done**.
4. Open **System Settings → Privacy & Security**, scroll down to the security section and click **Open
   Anyway**. On macOS 14 you can instead right-click the app and choose **Open**.
5. Allow **Bluetooth** and **Notifications** when macOS asks.

PocketBridge opens its window and adds an icon to the menu bar.

## Install the phone app

1. Download `PocketBridge-<version>-android.apk` from the same release page on your phone and tap it.
   Android asks once whether your browser may install apps. Allow it.
2. Open PocketBridge and turn on **Bluetooth bridge**. Android now asks for the app permissions. On
   Android 10 and 11 it does not; tap **App permissions** there. You can decline everything except
   Bluetooth; the feature behind it then stays off.
3. Under **Permissions**, turn on **Notification access**. Android does not ask for it by itself, and
   without it no notification reaches the Mac. The table shows what the other permissions are for.
4. Under **Background**, turn off battery optimization for PocketBridge. Otherwise many phones stop the
   app when the screen is off. On some brands the app shows one more switch and how to find it.
5. Optional: under **Startup**, turn on **Start on boot**.

| Permission | What it is for |
| --- | --- |
| Bluetooth (nearby devices) | Talking to the Mac. PocketBridge cannot work without it |
| Notifications | The quiet notification of the connection, and those you tap when the Mac wants to open a link, a call, the camera or screen mirroring |
| SMS | Reading and sending text messages from the Mac |
| Contacts | Names instead of numbers, and your contacts on the Mac |
| Calls | Call banner, answering, dialing, recent calls |
| Photos | Browsing the phone's photos on the Mac |
| Notification access | Showing the phone's notifications, and what is playing, on the Mac |
| Accessibility service (optional) | Sending what you copy to the Mac (Live clipboard), and controlling the phone while its screen is mirrored |
| App update permission (optional) | Installing updates that the Mac sends |

**If a Samsung phone blocks the app:** on newer Galaxy phones, **Auto Blocker** is on from the start and
refuses every app that does not come from the Play Store or the Galaxy Store. Make sure that the file comes
from the release page above. Then turn it off under **Settings → Security and privacy → Auto Blocker**,
install PocketBridge, and turn it on again. While it is on, it can also refuse the updates that the Mac sends.

**If Google Play Protect blocks the app:** in most countries it stops every app from outside the Play Store
that can read text messages or notifications, or that has an accessibility service. PocketBridge has all
three; the table says what for. Make sure that the file comes from the release page above. Then open the
Play Store, tap your profile picture and **Play Protect → Settings**, and turn off **Scan apps with Play
Protect**. Install PocketBridge, and turn the scan on again.

**If a switch is greyed out, or Android denies the app access to SMS:** Android 13 and later lock some
permissions for apps from outside the Play Store. Try to turn the permission on once, because the menu entry
you need appears only after that. Then tap **Restricted settings** in PocketBridge, choose **⋮ → Allow
restricted settings**, and try again.

## Connect the two

You do this once.

1. **Pair them in macOS.** Open the Bluetooth settings on the phone so that it is visible. On the Mac,
   open **System Settings → Bluetooth**, find the phone under *Nearby Devices* and click **Connect**.
   Confirm the number on both screens. macOS may show the phone as *Not Connected* afterwards; that is
   fine.
2. **Open the pairing window.** In PocketBridge on the phone, tap **Pair New Mac**. You have 60 seconds.
3. **Connect.** In the PocketBridge window on the Mac, choose the phone at the top and click
   **Connect**. If it is missing, click the refresh button next to the list.
4. **Compare the code.** Both apps show the same six digits. If they differ, somebody may sit between the
   two devices, and both have already remembered the wrong partner. Click **Disconnect** and then **Reset
   Pinned Phone Identity** on the **Security** page, tap **Reset lock** on the phone, and start again in a
   place you trust.

From now on the phone accepts only this Mac, and the Mac reconnects by itself whenever the phone is in
range.

## Everyday use

The window has a page for everything. The menu bar icon opens a small panel with the connection, the
phone's battery, four quick actions and the latest notifications.

### Notifications

New notifications on the phone appear in the Mac's Notification Center and on the **Notifications** page.
What arrives while the Mac is not connected, and permanent entries such as a running download, stay on the
phone only.

- Reply to messages directly, or use the buttons the app offers on the phone.
- Dismissing a notification on one device removes it on both.
- **Filter** mutes single apps, and has a **Do Not Disturb** switch for all of them.

### Text messages

**Messages** shows your SMS conversations. Pick one, or click the button at the top to write to a
contact or a number. The phone sends the message, and the Mac shows whether the network accepted it.
Messages written on the Mac also appear in the phone's own messages app.

The Mac starts with the latest 80 messages on the phone and adds those that come later. After a longer time
without a connection it gets the latest 80 of them. RCS chats (*chat* in Google Messages) are not SMS, and
most of them do not appear here. You can still answer them through their notifications.

### Verification codes

When a text message contains a one-time code, PocketBridge copies it to the Mac's clipboard, so you can
paste it right away. It understands messages in English, German and Turkish. You can turn this off under
**Security**.

Codes in the notifications of other apps work up to Android 14. Android 15 and later hide them from
PocketBridge, and Android 17 holds back some text messages with codes for three hours.

### Calls

A card shows who is calling, with buttons to answer or decline. On the **Calls** page you find recent
calls, your contacts and a keypad; dialing starts the call on the phone.

You talk on the phone, not on the Mac. *Calls from the Mac* at the bottom of the page sends the sound to
the Mac over the Bluetooth hands-free profile. It is experimental and does not work with every phone.

### Clipboard

- **Mac to phone:** automatic, for text and images. The **Universal Clipboard** button in the menu bar
  panel turns it off.
- **Phone to Mac:** as soon as the **Accessibility service** of PocketBridge is on, texts and images you copy
  go to the Mac. Android does not let background apps read the clipboard in another way. If you use the
  service only for screen mirroring, turn **Live clipboard** off in the phone app. Without the service, use
  **Send clipboard now** or add the **Send clipboard to Mac** tile to the Quick Settings.

What an app marks as confidential is not sent automatically, in either direction. Many password managers mark
the passwords you copy, but not every app does. If you are not sure about an app, turn the automatic way off
before you copy a password there: **Universal Clipboard** on the Mac, **Live clipboard** on the phone.

Texts over 65,536 characters are not sent automatically either. PocketBridge notices a copy on the phone by
the words *Copy* and *Copied* in English, German and Turkish. On a phone in another language it needs
Android's own clipboard preview (Android 13 and later).

### Files and links

- **Mac to phone:** drop files on the **Files & Links** page, or use **Send File** in the menu bar panel.
  They arrive in `Download/PocketBridge`.
- **Phone to Mac:** in any app, choose **Share → Send to Mac (PocketBridge)**, one file at a time. Files
  arrive in `Downloads/PocketBridge`. A shared text goes to the clipboard. If it contains a web address, only
  that is sent, and it opens in the Mac's browser.
- **Links to the phone:** enter one on the **Files & Links** page and click **Open on Phone**.

Files up to 25 MB also work without Wi-Fi. Larger ones need both devices on the same network.

### Photos and camera

**Photos** shows the latest pictures on the phone. Click one to see it in full size, or drag it into any app.
Either way PocketBridge saves it in `Downloads/PocketBridge` on the Mac, where it stays until you delete it.

**Take Photo** on the **Overview** page opens the phone's camera. The picture is saved in the same folder and
put on the Mac's clipboard. It also stays on the phone, in `Pictures/PocketBridge`.

### Screen mirroring

1. Connect both devices to the same Wi-Fi network.
2. Open **Screen Mirroring** and click **Start Mirroring**.
3. Allow the recording on the phone. Choose the entire screen if Android asks.

Click to tap, drag to swipe, and type with the Mac's keyboard. This needs the accessibility service;
without it you can watch but not control the phone. The phone only accepts input while its screen is
being mirrored.

Since Android 15, mirroring ends when the phone locks. If you only want to watch, choose a longer screen
timeout first. Apps that forbid recording, such as many banking apps, stay black. Android 15 and later also
hide passwords and the contents of notifications while the screen is shared.

### Media, battery, lost phone

**Overview** shows what is playing, with controls for playback and volume. **Ring Phone** makes the
phone ring until you stop it on either device.

### Settings

You find them on the **Security** page: start at login, clipboard sync, automatic code copying, Do Not
Disturb, the connection's security details, and the phone app's version.

## Updates

- **Mac:** quit PocketBridge with **Quit** in the menu bar panel; closing the window is not enough. Then
  replace the app in Applications with the one from the new release. macOS may ask about it once more, as
  after the first installation.
- **Phone:** the Mac app contains the matching phone app and installs it over Wi-Fi when the phone
  connects. The phone needs the **App update permission** for this. Android may ask you to confirm the
  update; Android 10 and 11 always do.

## If something does not work

If the two do not connect, look at the table. If they are connected but something does not work, start with
the **Test Center** on the Mac: it checks the permissions and most features step by step, and says what is
missing.

| Problem | What to do |
| --- | --- |
| The phone is not in the list on the Mac | Pair it in **System Settings → Bluetooth** first, then click refresh |
| *PocketBridge service is not running on the phone* | Open the phone app and turn on **Bluetooth bridge**, then click **Connect** again. If that does not help, turn Bluetooth off and on again on the phone |
| *The phone does not know this Mac* | Tap **Pair New Mac** on the phone and click **Connect** within 60 seconds |
| *The saved Mac identity on the phone is different* | The Mac app's data was reset, or this is another Mac. If that is what you expect, tap **Pair New Mac** and connect again |
| A security warning about a changed phone identity | Expected after you reinstalled the phone app. Then click **Reset Pinned Phone Identity** on the **Security** page and compare the code again. Otherwise do not connect |
| The connection drops when the phone's screen is off | Turn off battery optimization and follow the steps for your brand under **Background** |
| *Bluetooth permission off* on the Mac | Click **Reset Permission and Ask Again** |
| Notifications do not appear | Phone: check **Notification access**. Mac: check **Do Not Disturb**, the **Filter**, and System Settings → Notifications |
| Mirroring or a large file does not start | Put both devices on the same Wi-Fi. Guest networks often block devices from talking to each other. If the Mac's firewall is on, allow incoming connections for PocketBridge in **System Settings → Network → Firewall → Options** |
| The picture of the phone stays black, or mirroring ends by itself | See [Screen mirroring](#screen-mirroring): some apps forbid recording, and a locked phone ends it |
| A link, call or camera request does nothing on the phone | Android blocks apps in the background from opening screens. Tap the notification that PocketBridge shows instead |

Still stuck? [Open an issue](https://github.com/ArdaDDemir/PocketBridge/issues/new/choose) and attach the
event log. On the Mac, click **Copy All** on the **Log** page. On the phone, touch and hold the lines under
**Event log** to copy them. The log can contain names, phone numbers, titles of notifications, file names and
complete web addresses, so read it through and remove what is private.

## Change devices or uninstall

- **Another Mac:** click **Disconnect** on the old Mac, because the phone talks to one Mac at a time. Then tap
  **Pair New Mac** on the phone and connect from the new Mac. The old one is no longer accepted.
- **Another phone:** click **Reset Pinned Phone Identity** on the **Security** page, then connect the new
  phone as described above. The Mac then removes the messages, calls and contacts of the old one.
- **Forget the Mac:** tap **Reset lock** on the phone.
- **Uninstall:** delete the app on the phone. On the Mac, quit PocketBridge, move it to the Trash, and
  delete `~/Library/Application Support/PocketBridge`, which holds the encrypted caches and the Mac's
  identity key. The key of the caches is the item *PocketBridge cache key* in the Keychain Access app, and
  `defaults delete com.ardademir.pocketbridge` in Terminal removes the settings.
