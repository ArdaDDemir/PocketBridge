package com.ardademir.pocketbridge;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.features.ClipboardSync;

/**
 * Invisible activity that reads the clipboard and sends it to the Mac, then closes at once.
 * Android 10+ only lets the focused app read the clipboard, so a background service cannot.
 *
 * - Quick Settings tile, button in the app: started normally, shows a toast with the result.
 * - Live clipboard (EXTRA_AUTO): started by the accessibility service right after a copy,
 *   silent and without animation.
 */
public class ClipboardTrampolineActivity extends Activity {
    public static final String EXTRA_AUTO = "auto";

    private boolean isAutomatic = false;
    private boolean hasRun = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        isAutomatic = getIntent() != null && getIntent().getBooleanExtra(EXTRA_AUTO, false);
        if (isAutomatic) disableTransition();
    }

    /** The first moment at which Android lets the app read the clipboard. */
    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus || hasRun) return;
        hasRun = true;
        sendClipboard();
        finish();
        if (isAutomatic) disableTransition();
    }

    private void sendClipboard() {
        if (!BluetoothBridgeService.isClientConnected()) {
            tell(R.string.svc_not_connected);
            return;
        }
        ClipData clip = readClip();
        String source = isAutomatic ? "Live clipboard" : "Clipboard";
        boolean isSensitive = ClipboardSync.isSensitive(clip);
        if (isAutomatic && isSensitive) {
            // A password copied in a password manager never travels to the Mac on its own. When the user
            // asks for it, it does; the Mac then marks it concealed.
            BridgeLog.add("The clipboard holds sensitive content (a password); "
                + "the live clipboard did not send it to the Mac automatically.");
            return;
        }
        if (ClipboardSync.isImage(clip)) {
            boolean isSending = BluetoothBridgeService.sendClipboardImage(clip, source, isAutomatic);
            tell(isSending ? R.string.svc_clip_image_sending : R.string.svc_clip_image_from_mac);
            return;
        }
        String text = ClipboardSync.textOf(this, clip);
        if (text == null) {
            tell(R.string.svc_clip_no_text);
            return;
        }
        if (ClipboardSync.isTooLong(text)) {
            tell(R.string.svc_clip_text_too_long);
            return;
        }
        boolean wasSent = BluetoothBridgeService.sendClipboardText(text, source, isAutomatic, isSensitive);
        tell(wasSent ? R.string.svc_clip_text_sent : R.string.svc_not_connected);
    }

    private ClipData readClip() {
        ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        return clipboard != null && clipboard.hasPrimaryClip() ? clipboard.getPrimaryClip() : null;
    }

    /** Shows the result, but only to a user who asked for it and waits. */
    private void tell(int text) {
        if (!isAutomatic) Toast.makeText(this, getString(text), Toast.LENGTH_SHORT).show();
    }

    @SuppressWarnings("deprecation")
    private void disableTransition() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_OPEN, 0, 0);
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0);
        } else {
            overridePendingTransition(0, 0);
        }
    }
}
