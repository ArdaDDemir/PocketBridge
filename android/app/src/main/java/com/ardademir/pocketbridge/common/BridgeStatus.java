package com.ardademir.pocketbridge.common;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.R;

/**
 * The status of the bridge and the one screen that listens to it. Static, because the screen can be
 * open without a running service and the service can run without a screen. Any thread may call it;
 * the listener is always called on the main thread.
 */
public final class BridgeStatus {
    /**
     * The few states the ongoing notification tells apart. Set together with the status text, never
     * derived from it: the text is localized.
     */
    public enum LinkState { WAITING, CONNECTED, BLUETOOTH_OFF, PERMISSION_REQUIRED }

    private static volatile BridgeState.Listener listener;
    private static volatile String text = "Service off";
    /** The text while the service is not running; see {@link #refreshIdleText}. */
    private static volatile int idleTextRes = R.string.bridge_status_service_off;
    private static volatile String safetyCode = "";

    private BridgeStatus() {}

    static String text() {
        return text;
    }

    public static String safetyCode() {
        return safetyCode;
    }

    public static void setSafetyCode(String code) {
        safetyCode = code;
    }

    public static void setListener(BridgeState.Listener newListener) {
        listener = newListener;
        notifyUi();
    }

    public static void set(String newText, LinkState state) {
        text = newText;
        BluetoothBridgeService.updateNotification(state);
        notifyUi();
    }

    public static void setServiceStopped(Context service) {
        idleTextRes = R.string.bridge_status_service_stopped;
        text = service.getString(idleTextRes);
        safetyCode = "";
    }

    /**
     * Called when the screen opens. The idle text can still be the English one above, or in another
     * language (the app language was changed).
     */
    public static void refreshIdleText(Context screen) {
        if (BluetoothBridgeService.isServiceRunning()) return;
        text = screen.getString(idleTextRes);
        notifyUi();
    }

    /** Hands the current state to the screen, if one is open. */
    public static void notifyUi() {
        BridgeState.Listener current = listener;
        if (current == null) return;
        BridgeState state = BridgeState.capture();
        new Handler(Looper.getMainLooper()).post(() -> current.onStateUpdated(state));
    }
}
