package com.ardademir.pocketbridge;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.graphics.Path;
import android.util.DisplayMetrics;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.features.LiveClipboard;
import com.ardademir.pocketbridge.features.MirrorControl;
import com.ardademir.pocketbridge.features.RemoteKeyboard;

/**
 * Optional accessibility service that the user turns on in the system settings. With it the Mac can
 * control the mirrored phone: tap, swipe, type ({@link RemoteKeyboard}) and use the navigation keys.
 * It also makes the live clipboard possible ({@link LiveClipboard}).
 *
 * The input comes from {@link MirrorControl} on the reader thread, only during a mirroring session.
 */
public class RemoteInputAccessibilityService extends AccessibilityService {
    private static final long TAP_DURATION_MS = 50L;
    private static final long SWIPE_DURATION_MS = 220L;

    private static volatile RemoteInputAccessibilityService instance;

    public final RemoteKeyboard keyboard = new RemoteKeyboard(this);
    private final LiveClipboard liveClipboard = new LiveClipboard(this);

    /** Null while the user has the service turned off. */
    public static RemoteInputAccessibilityService getInstance() {
        return instance;
    }

    public static boolean isEnabled() {
        return instance != null;
    }

    @Override
    protected void onServiceConnected() {
        super.onServiceConnected();
        instance = this;
        BridgeLog.add("Remote touch service (accessibility) enabled.");
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        liveClipboard.onEvent(event);
    }

    @Override
    public void onInterrupt() {
    }

    @Override
    public void onDestroy() {
        liveClipboard.stop();
        if (instance == this) instance = null;
        super.onDestroy();
    }

    // Remote input. Positions are fractions of the width and the height of the screen.

    public void tap(double x, double y) {
        Path point = new Path();
        point.moveTo(pixelX(x), pixelY(y));
        touch(point, TAP_DURATION_MS);
    }

    public void swipe(double fromX, double fromY, double toX, double toY) {
        Path line = new Path();
        line.moveTo(pixelX(fromX), pixelY(fromY));
        line.lineTo(pixelX(toX), pixelY(toY));
        touch(line, SWIPE_DURATION_MS);
    }

    private float pixelX(double fraction) {
        return pixelOnScreen(fraction, wholeScreen().widthPixels);
    }

    private float pixelY(double fraction) {
        return pixelOnScreen(fraction, wholeScreen().heightPixels);
    }

    /** As in the video. Before Android 15 the resources leave out the navigation bar and the cutout. */
    @SuppressWarnings("deprecation")
    private DisplayMetrics wholeScreen() {
        DisplayMetrics screen = new DisplayMetrics();
        getSystemService(WindowManager.class).getDefaultDisplay().getRealMetrics(screen);
        return screen;
    }

    /**
     * A position beyond the edge counts as the edge. For a negative one Android would throw an exception, which
     * ends the connection to the Mac; a tap after the last pixel would not reach any app.
     */
    private static float pixelOnScreen(double fraction, int pixels) {
        return (float) Math.max(0.0, Math.min(pixels - 1, fraction * pixels));
    }

    private void touch(Path path, long durationMs) {
        GestureDescription gesture = new GestureDescription.Builder()
            .addStroke(new GestureDescription.StrokeDescription(path, 0, durationMs))
            .build();
        dispatchGesture(gesture, null, null);
    }

    public void navigate(String action) {
        switch (action) {
            case "back": performGlobalAction(GLOBAL_ACTION_BACK); break;
            case "home": performGlobalAction(GLOBAL_ACTION_HOME); break;
            case "recents": performGlobalAction(GLOBAL_ACTION_RECENTS); break;
            case "notifications": performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS); break;
            default: break;
        }
    }
}
