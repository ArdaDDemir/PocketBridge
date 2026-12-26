package com.ardademir.pocketbridge.common;

import android.content.Context;
import android.content.SharedPreferences;

import com.ardademir.pocketbridge.BootReceiver;
import com.ardademir.pocketbridge.link.PairedMac;

/** What the app remembers, except for the paired Mac, which {@link PairedMac} takes care of. */
public final class AppSettings {
    private static final String FILE_NAME = "pocketbridge_prefs";
    private static final String KEY_START_WITH_PHONE = "auto_start_on_boot";
    private static final String KEY_BRIDGE_ON = "bridge_enabled";
    private static final String KEY_LIVE_CLIPBOARD_ON = "live_clipboard";
    private static final String KEY_SELF_UPDATE_BLOCKED = "self_update_blocked";

    private AppSettings() {}

    /** Whether the bridge starts together with the phone. */
    public static boolean startsWithPhone(Context context) {
        return get(context, KEY_START_WITH_PHONE, false);
    }

    public static void setStartsWithPhone(Context context, boolean shouldStart) {
        put(context, KEY_START_WITH_PHONE, shouldStart);
    }

    /** Whether the user has the bridge turned on. After an update of the app, {@link BootReceiver} starts it again. */
    public static boolean isBridgeOn(Context context) {
        return get(context, KEY_BRIDGE_ON, false);
    }

    public static void setBridgeOn(Context context, boolean isOn) {
        put(context, KEY_BRIDGE_ON, isOn);
    }

    /** The switch in the app. The live clipboard also needs the accessibility service. */
    public static boolean isLiveClipboardOn(Context context) {
        return get(context, KEY_LIVE_CLIPBOARD_ON, true);
    }

    public static void setLiveClipboardOn(Context context, boolean isOn) {
        put(context, KEY_LIVE_CLIPBOARD_ON, isOn);
    }

    /** Whether this phone has refused to let the app replace itself. */
    public static boolean isSelfUpdateBlocked(Context context) {
        return get(context, KEY_SELF_UPDATE_BLOCKED, false);
    }

    public static void setSelfUpdateBlocked(Context context) {
        put(context, KEY_SELF_UPDATE_BLOCKED, true);
    }

    private static boolean get(Context context, String key, boolean defaultValue) {
        return file(context).getBoolean(key, defaultValue);
    }

    private static void put(Context context, String key, boolean value) {
        file(context).edit().putBoolean(key, value).apply();
    }

    private static SharedPreferences file(Context context) {
        return context.getSharedPreferences(FILE_NAME, Context.MODE_PRIVATE);
    }
}
