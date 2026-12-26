package com.ardademir.pocketbridge;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.media.projection.MediaProjectionManager;
import android.os.Bundle;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.BridgeLog;

/**
 * Invisible screen that appears when the Mac asks for screen mirroring. It shows the system's screen
 * capture dialog, which Android demands for every session, and then starts {@link ScreenCaptureService}.
 */
public class ScreenMirrorActivity extends Activity {
    private static final int REQUEST_PROJECTION = 5201;
    private static final String EXTRA_HOST = "host";
    private static final String EXTRA_PORT = "port";
    private static final String EXTRA_KEY = "keyBase64";

    private String host;
    private int port;
    private String keyBase64;

    /** Where the Mac waits for the video, and the one-time key for it. */
    public static Intent intentFor(Context context, String host, int port, String keyBase64) {
        // CLEAR_TOP: a question that is still open belongs to an earlier request and goes away.
        return new Intent(context, ScreenMirrorActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra(EXTRA_HOST, host)
            .putExtra(EXTRA_PORT, port)
            .putExtra(EXTRA_KEY, keyBase64);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // The screen did open, so the fallback notification is not needed.
        BluetoothBridgeService.onMacLaunchOpened(getIntent());
        host = getIntent().getStringExtra(EXTRA_HOST);
        port = getIntent().getIntExtra(EXTRA_PORT, 0);
        keyBase64 = getIntent().getStringExtra(EXTRA_KEY);

        if (host == null || port <= 0 || keyBase64 == null) {
            finish();
            return;
        }
        // The phone was turned while Android's question was open; the answer comes to this new instance.
        if (savedInstanceState != null) return;
        MediaProjectionManager manager =
            (MediaProjectionManager) getSystemService(Context.MEDIA_PROJECTION_SERVICE);
        if (manager == null) {
            finish();
            return;
        }
        startActivityForResult(manager.createScreenCaptureIntent(), REQUEST_PROJECTION);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_PROJECTION && resultCode == RESULT_OK && data != null) {
            startForegroundService(ScreenCaptureService.intentFor(this, resultCode, data, host, port, keyBase64));
            BridgeLog.add("Screen mirroring allowed; starting the H.264 stream.");
        } else {
            BridgeLog.add("Screen mirroring permission denied.");
            Toast.makeText(this, getString(R.string.svc_screen_share_cancelled), Toast.LENGTH_SHORT).show();
        }
        finish();
    }
}
