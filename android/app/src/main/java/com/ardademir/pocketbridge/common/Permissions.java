package com.ardademir.pocketbridge.common;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.provider.Settings;

/** Runtime permissions and special access rights the bridge depends on. */
public final class Permissions {
    private Permissions() {}

    public static boolean has(Context context, String permission) {
        return context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    /**
     * Whether the bridge may be started as a foreground service right now. Callers must check this
     * BEFORE startForegroundService(): without the runtime Bluetooth permission (Android 12+) the
     * service could not enter the foreground, and the system would crash the app for that.
     */
    public static boolean canStartBridge(Context context) {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.S
            || has(context, Manifest.permission.BLUETOOTH_CONNECT);
    }

    /** Notification access is not a runtime permission; the user turns it on in the system settings. */
    public static boolean isNotificationListenerEnabled(Context context) {
        String enabled = Settings.Secure.getString(context.getContentResolver(), "enabled_notification_listeners");
        return enabled != null && enabled.contains(context.getPackageName());
    }
}
