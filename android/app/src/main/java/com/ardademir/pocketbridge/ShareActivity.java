package com.ardademir.pocketbridge;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.BridgeLog;

import org.json.JSONObject;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * PocketBridge in the share menu of the phone. A photo or file goes to the Downloads folder of the Mac, a
 * link opens in the Mac's browser, and any other text goes to the Mac's clipboard. It has no screen of
 * its own, only a short message.
 */
public class ShareActivity extends Activity {
    private static final Pattern LINK = Pattern.compile("(https?://[^\\s]+)", Pattern.CASE_INSENSITIVE);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        share(getIntent());
        finish();
    }

    private void share(Intent intent) {
        if (intent == null || !Intent.ACTION_SEND.equals(intent.getAction())) return;
        if (!BluetoothBridgeService.isClientConnected()) {
            tell(R.string.svc_not_connected);
            return;
        }
        Uri file = intent.getParcelableExtra(Intent.EXTRA_STREAM);
        if (file != null) {
            BluetoothBridgeService.sendFileUriGlobal(this, file);
            tell(R.string.svc_share_file_sending);
            return;
        }
        // Not getStringExtra: that gives null for text with styles, such as bold words.
        CharSequence shared = intent.getCharSequenceExtra(Intent.EXTRA_TEXT);
        String text = shared == null ? "" : shared.toString().trim();
        if (text.isEmpty()) return;
        try {
            Matcher link = LINK.matcher(text);
            if (link.find()) {
                sendLink(withoutPunctuation(link.group(1)), intent.getStringExtra(Intent.EXTRA_SUBJECT));
            } else {
                BluetoothBridgeService.sendSharedText(text);
                tell(R.string.svc_share_copied);
            }
        } catch (Exception ignored) {
        }
    }

    /** Punctuation after a link belongs to the sentence; a closing bracket only if the link has no opening one. */
    private static String withoutPunctuation(String link) {
        String punctuation = link.contains("(") ? ".,;:!?\"'" : ".,;:!?\"')";
        int end = link.length();
        while (end > 0 && punctuation.indexOf(link.charAt(end - 1)) >= 0) end--;
        return link.substring(0, end);
    }

    /** @param title null if the sharing app gave none; the field is left out then */
    private void sendLink(String url, String title) throws Exception {
        JSONObject message = new JSONObject();
        message.put("type", "handoff_open");
        message.put("url", url);
        message.put("title", title);
        BluetoothBridgeService.sendGlobal(message);
        BridgeLog.add("Link sent to the Mac: " + url);
        tell(R.string.svc_share_link_opening);
    }

    private void tell(int text) {
        Toast.makeText(this, getString(text), Toast.LENGTH_SHORT).show();
    }
}
