package com.ardademir.pocketbridge.features;

import android.os.SystemClock;

import com.ardademir.pocketbridge.RemoteInputAccessibilityService;
import com.ardademir.pocketbridge.ScreenCaptureService;
import com.ardademir.pocketbridge.common.BridgeLog;

import org.json.JSONObject;

/** Screen mirroring as the Mac controls it: start, stop and the remote touch and keyboard input. */
public final class MirrorControl {
    private static final long REFUSAL_LOG_INTERVAL_MS = 10_000L;

    private final MacLaunches launches;
    /** Reader thread only. */
    private long lastRefusalLogMs = 0L;

    public MirrorControl(MacLaunches launches) {
        this.launches = launches;
    }

    /** The user has to allow mirroring on the phone; the stream starts from there. */
    public void start(JSONObject message) {
        String host = message.optString("host", "");
        int port = message.optInt("port", 0);
        String keyBase64 = message.optString("keyBase64", "");
        if (host.isEmpty() || port <= 0 || keyBase64.isEmpty()) return;
        launches.openMirroring(host, port, keyBase64);
    }

    public void stop() {
        ScreenCaptureService.stopMirroring();
        BridgeLog.add("Screen mirroring stopped by the Mac.");
    }

    /**
     * Remote touch belongs to a live mirror session: with no session running, the paired Mac has no
     * way to drive the screen whatever the state of the accessibility service.
     */
    public void applyInput(JSONObject message) {
        if (!ScreenCaptureService.isMirroring()) {
            logRefusal();
            return;
        }
        RemoteInputAccessibilityService accessibility = RemoteInputAccessibilityService.getInstance();
        if (accessibility == null) return;
        switch (message.optString("inputKind", "")) {
            case "tap":
                accessibility.tap(message.optDouble("x1", 0.5), message.optDouble("y1", 0.5));
                break;
            case "swipe":
                accessibility.swipe(
                    message.optDouble("x1", 0.5), message.optDouble("y1", 0.5),
                    message.optDouble("x2", 0.5), message.optDouble("y2", 0.5));
                break;
            case "nav": accessibility.navigate(message.optString("action", "")); break;
            case "text": accessibility.keyboard.type(message.optString("text", "")); break;
            case "key": accessibility.keyboard.press(message.optString("action", "")); break;
            default: break;
        }
    }

    /** A swipe is many messages: the log is not flooded with one line for each. */
    private void logRefusal() {
        long now = SystemClock.elapsedRealtime();
        if (now - lastRefusalLogMs <= REFUSAL_LOG_INTERVAL_MS) return;
        lastRefusalLogMs = now;
        BridgeLog.add("Remote touch rejected: no mirroring session is active.");
    }
}
