package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityEvent;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.ClipboardTrampolineActivity;
import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.BridgeLog;

import java.text.Normalizer;
import java.util.List;
import java.util.Locale;
import java.util.regex.Pattern;

/**
 * The live clipboard: what the user copies in any app goes to the Mac.
 *
 * Android 10+ blocks background clipboard reads and tells a background app nothing about a copy. So this
 * class looks for the signs of one in the accessibility events, a pressed button for example, and then
 * briefly opens {@link ClipboardTrampolineActivity}, an invisible activity that can read the clipboard.
 * Everything runs on the main thread.
 */
public final class LiveClipboard {
    /** The app needs a moment to fill the clipboard after its button was pressed. */
    private static final long READ_DELAY_MS = 350L;
    /** One copy causes several events. */
    private static final long MIN_INTERVAL_MS = 900L;
    /**
     * A password copy is followed by a toast and the Android 13+ clipboard overlay, which look
     * like ordinary copies; nothing may be read from the clipboard for this long afterwards.
     */
    private static final long PASSWORD_PAUSE_MS = 2_000L;
    /**
     * The same for toasts alone, which can come seconds late: Android shows them one after the other, and
     * since Android 12 it shows one of its own whenever PocketBridge has read the clipboard, for example
     * the user name that was copied before the password.
     */
    private static final long PASSWORD_TOAST_PAUSE_MS = 10_000L;
    private static final long PASSWORD_LOG_INTERVAL_MS = 60_000L;
    /** A copy button has a short text; a longer one is content that only mentions the word. */
    private static final int MAX_BUTTON_TEXT_LENGTH = 40;
    /** What apps call a password. "pin" has to be a word of its own: it is also a part of "shopping". */
    private static final Pattern PASSWORD_WORDS =
        Pattern.compile("sifre|parola|password|passcode|passphrase|passwort|kennwort|\\bpin\\b");

    /** The accessibility service. While it runs, Android lets the app open a screen from the background. */
    private final Context service;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable readClipboard = this::openTrampoline;
    private long lastReadMs = 0L;
    private long lastPasswordMs = 0L;
    private long lastPasswordLogMs = 0L;

    public LiveClipboard(Context service) {
        this.service = service;
    }

    public void stop() {
        handler.removeCallbacks(readClipboard);
    }

    public void onEvent(AccessibilityEvent event) {
        // First of all: what the user does in other apps is not looked at while nothing would be sent.
        if (event == null || !AppSettings.isLiveClipboardOn(service)
            || !BluetoothBridgeService.isClientConnected()) return;
        if (!looksLikeCopy(event)) return;
        long now = SystemClock.elapsedRealtime();
        if (looksLikePasswordCopy(event)) {
            // A password must not get to the Mac this way. The Quick Settings tile is the explicit way
            // when the user really wants it.
            lastPasswordMs = now;
            handler.removeCallbacks(readClipboard);
            logPasswordCopy(now);
            return;
        }
        boolean isToast = event.getEventType() == AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED;
        if (now - lastPasswordMs < (isToast ? PASSWORD_TOAST_PAUSE_MS : PASSWORD_PAUSE_MS)) return;
        if (now - lastReadMs < MIN_INTERVAL_MS) return;
        lastReadMs = now;
        handler.removeCallbacks(readClipboard);
        handler.postDelayed(readClipboard, READ_DELAY_MS);
    }

    private void logPasswordCopy(long now) {
        if (now - lastPasswordLogMs <= PASSWORD_LOG_INTERVAL_MS) return;
        lastPasswordLogMs = now;
        BridgeLog.add("Password copied; the live clipboard does not send passwords to the Mac automatically. "
            + "To send it yourself, use the 'Send clipboard to Mac' Quick Settings tile.");
    }

    private void openTrampoline() {
        if (!BluetoothBridgeService.isClientConnected()) return;
        try {
            service.startActivity(new Intent(service, ClipboardTrampolineActivity.class)
                .putExtra(ClipboardTrampolineActivity.EXTRA_AUTO, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                    | Intent.FLAG_ACTIVITY_NO_ANIMATION
                    | Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                    | Intent.FLAG_ACTIVITY_NO_HISTORY));
        } catch (Exception e) {
            BridgeLog.add("Could not read the live clipboard: " + e.getMessage());
        }
    }

    // The signs of a copy, in the languages Turkish, English and German. The words are spelled the way
    // plainTextOf() returns them.

    private boolean looksLikeCopy(AccessibilityEvent event) {
        String packageName = textOrEmpty(event.getPackageName());
        if (packageName.equals(service.getPackageName())) return false;
        String className = textOrEmpty(event.getClassName()).toLowerCase(Locale.ROOT);

        // Only a tap and a toast are read. Android also reports every notification and every window.
        switch (event.getEventType()) {
            case AccessibilityEvent.TYPE_VIEW_CLICKED:
                return isCopyButton(plainTextOf(event));
            case AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED:
                // The toast that tells the user about the copy.
                return className.contains("toast")
                    && containsAny(plainTextOf(event), "kopyalandi", "panoya", "copied", "kopiert", "zwischenablage");
            case AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED:
                // Android 13+ system clipboard overlay.
                return packageName.equals("com.android.systemui") && className.contains("clipboard");
            default:
                return false;
        }
    }

    /** "Copy" or "Copy link" on a button or in the menu of a selected text. */
    private static boolean isCopyButton(String text) {
        if (!containsAny(text, "kopyala", "copy", "kopier")) return false;
        // A row that shows a password and says "tap to copy" can be long.
        if (mentionsPassword(text)) return true;
        return text.length() <= MAX_BUTTON_TEXT_LENGTH
            && !text.contains("kopyalama"); // the noun "copying", as in a title
    }

    /** A button or a row that copies a password, or the toast that announces it. */
    private static boolean looksLikePasswordCopy(AccessibilityEvent event) {
        int type = event.getEventType();
        if (type != AccessibilityEvent.TYPE_VIEW_CLICKED
            && type != AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) return false;
        return mentionsPassword(plainTextOf(event));
    }

    private static boolean mentionsPassword(String text) {
        return PASSWORD_WORDS.matcher(text).find();
    }

    /**
     * The text and the description of an event, in lower case, without accents and with "i" for the Turkish
     * "ı": "Şifre", "ŞİFRE" and "SIFRE" are all "sifre". Lower case alone would not do, because "I" and "İ"
     * become other letters in Turkish than in the other languages.
     */
    private static String plainTextOf(AccessibilityEvent event) {
        StringBuilder text = new StringBuilder();
        List<CharSequence> parts = event.getText();
        if (parts != null) {
            for (CharSequence part : parts) {
                if (part != null) text.append(part).append(' ');
            }
        }
        if (event.getContentDescription() != null) text.append(event.getContentDescription());
        String withoutAccents = Normalizer.normalize(text, Normalizer.Form.NFD).replaceAll("\\p{M}", "");
        return withoutAccents.toLowerCase(Locale.ROOT).replace('ı', 'i').trim();
    }

    private static boolean containsAny(String text, String... words) {
        for (String word : words) {
            if (text.contains(word)) return true;
        }
        return false;
    }

    private static String textOrEmpty(CharSequence text) {
        return text == null ? "" : text.toString();
    }
}
