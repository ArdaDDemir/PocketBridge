package com.ardademir.pocketbridge.link;

import android.bluetooth.BluetoothDevice;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeStatus;

import java.util.Locale;

/**
 * Which Mac may connect. The phone serves exactly one Bluetooth address: that of the Mac that
 * connected while the user had the pairing window open. The identity key of that Mac is pinned
 * separately, in {@link IdentityStore}.
 */
public final class PairedMac {
    private static final String PREFS_NAME = "pocketbridge_security";
    private static final String KEY_ADDRESS = "allowed_mac_address";
    private static final String KEY_NAME = "allowed_mac_name";

    private static volatile long pairingWindowEndsMs = 0L;

    private PairedMac() {}

    // The pairing window

    public static void openPairingWindow(int seconds) {
        long durationMs = seconds * 1000L;
        pairingWindowEndsMs = System.currentTimeMillis() + durationMs;
        BridgeLog.add("Pairing window for a new Mac opened (" + seconds + " s). Now click Connect on the Mac.");
        BridgeStatus.notifyUi();
        // Once more after the window has run out, so that the screen leaves its pairing state.
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            if (!isPairingWindowOpen()) {
                BridgeStatus.notifyUi();
            }
        }, durationMs + 250L);
    }

    public static boolean isPairingWindowOpen() {
        return System.currentTimeMillis() < pairingWindowEndsMs;
    }

    /** Milliseconds left in the pairing window, or 0 when it is closed (drives the countdown in the UI). */
    public static long pairingWindowRemainingMs() {
        return Math.max(0L, pairingWindowEndsMs - System.currentTimeMillis());
    }

    // The allowed Mac

    /**
     * Whether a device that has just connected may talk to the phone. While the pairing window is
     * open it becomes the allowed Mac, and the window closes.
     */
    static boolean authorize(Context context, BluetoothDevice device) {
        if (device == null) return false;
        String rawAddress = device.getAddress();
        if (rawAddress == null || rawAddress.isEmpty()) return false;
        String address = rawAddress.toUpperCase(Locale.US);
        String name = nameOf(device);

        if (isPairingWindowOpen()) {
            preferences(context).edit()
                .putString(KEY_ADDRESS, address)
                .putString(KEY_NAME, name)
                .apply();
            pairingWindowEndsMs = 0L;
            BridgeLog.add("Lock: only this Mac is allowed -> " + name + " (" + address + ")");
            BridgeStatus.notifyUi();
            return true;
        }

        if (address.equalsIgnoreCase(preferences(context).getString(KEY_ADDRESS, null))) {
            return true;
        }
        BridgeLog.add("UNAUTHORIZED CONNECTION REJECTED: " + name + " (" + address
            + "). To allow it, tap 'Pair New Mac'.");
        return false;
    }

    /** The Bluetooth name of a Mac, or just "Mac" when it is unknown or may not be read. */
    static String nameOf(BluetoothDevice device) {
        try {
            String name = device != null ? device.getName() : null;
            return name != null && !name.isEmpty() ? name : "Mac";
        } catch (SecurityException e) {
            return "Mac";
        }
    }

    public static boolean isRegistered(Context context) {
        String address = preferences(context).getString(KEY_ADDRESS, null);
        return address != null && !address.isEmpty();
    }

    /** "Name (address)" for the screen, or a hint that no Mac is paired yet. */
    public static String displayText(Context context) {
        String address = preferences(context).getString(KEY_ADDRESS, null);
        String name = preferences(context).getString(KEY_NAME, null);
        if (address == null || address.isEmpty()) {
            return context.getString(R.string.bridge_allowed_mac_none);
        }
        return name != null && !name.isEmpty() ? name + " (" + address + ")" : address;
    }

    /** Removes the allowed address and the pinned identity; the next Mac needs a pairing window. */
    public static void forget(Context context) {
        preferences(context).edit().remove(KEY_ADDRESS).remove(KEY_NAME).apply();
        pairingWindowEndsMs = 0L;
        try {
            new IdentityStore(context).clearPinnedPeer();
        } catch (Exception ignored) {
        }
        BridgeLog.add("Saved Mac address and TOFU identity pin cleared.");
    }

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }
}
