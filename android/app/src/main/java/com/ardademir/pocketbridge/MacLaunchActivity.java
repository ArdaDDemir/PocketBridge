package com.ardademir.pocketbridge;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;

/**
 * Invisible trampoline for things the Mac asks the phone to open in another app (a link, a call).
 * It is a screen of ours, so Android lets it start the foreign activity; the bridge service in
 * the background would be refused silently. Started directly or from the fallback notification.
 */
public class MacLaunchActivity extends Activity {
    private static final String EXTRA_ACTION = "targetAction";
    private static final String EXTRA_URI = "targetUri";

    /** The launch intent itself: it is started directly or packaged into a notification. */
    public static Intent intentFor(Context context, String action, Uri uri) {
        return new Intent(context, MacLaunchActivity.class)
            .putExtra(EXTRA_ACTION, action)
            .putExtra(EXTRA_URI, uri.toString())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                | Intent.FLAG_ACTIVITY_NO_ANIMATION
                | Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                | Intent.FLAG_ACTIVITY_NO_HISTORY);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        BluetoothBridgeService.onMacLaunchOpened(getIntent());

        String action = getIntent().getStringExtra(EXTRA_ACTION);
        String uri = getIntent().getStringExtra(EXTRA_URI);
        if (action != null && uri != null) open(action, Uri.parse(uri));
        finish();
    }

    private void open(String action, Uri uri) {
        String scheme = uri.getScheme() == null ? "" : uri.getScheme();
        boolean isCall = Intent.ACTION_CALL.equals(action) && "tel".equals(scheme);
        boolean isLink = Intent.ACTION_VIEW.equals(action) && ("http".equals(scheme) || "https".equals(scheme));
        if (!isCall && !isLink) {
            BridgeLog.add("Mac request refused: unsupported action.");
            return;
        }
        if (isCall && !Permissions.has(this, Manifest.permission.CALL_PHONE)) {
            BridgeLog.add("Could not start the call: CALL_PHONE permission missing.");
            return;
        }
        try {
            startActivity(new Intent(action, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            BridgeLog.add(isCall ? "Call started: " + uri.getSchemeSpecificPart() : "Link opened: " + uri);
        } catch (Exception e) {
            BridgeLog.add((isCall ? "Could not start the call: " : "Could not open the link: ") + e.getMessage());
            Toast.makeText(this, getString(isCall ? R.string.svc_call_failed : R.string.svc_link_failed),
                Toast.LENGTH_SHORT).show();
        }
    }
}
