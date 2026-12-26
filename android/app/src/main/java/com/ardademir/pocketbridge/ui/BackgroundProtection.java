package com.ardademir.pocketbridge.ui;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.PowerManager;
import android.provider.Settings;

import com.ardademir.pocketbridge.common.SystemSettings;

/**
 * Keeps the bridge alive on phones whose system stops background apps.
 *
 * Two layers, both started by the user on the main screen:
 *  1. Battery optimization exemption (every Android): a system dialog that asks the user to let
 *     PocketBridge run unrestricted.
 *  2. The settings of the phone's maker, see {@link PhoneBrand}. They are opened best-effort; when none of
 *     the known screens opens, the app's own settings page does.
 */
final class BackgroundProtection {
    private BackgroundProtection() {}

    static boolean isIgnoringBatteryOptimizations(Context context) {
        PowerManager power = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        return power != null && power.isIgnoringBatteryOptimizations(context.getPackageName());
    }

    /** System dialog: "Let app always run in the background?" */
    static void requestIgnoreBattery(Context context) {
        if (SystemSettings.tryForThisApp(context, Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)) return;
        // Where the system has no such dialog, the list of all apps does the same.
        SystemSettings.open(context, Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS);
    }

    /**
     * Opens the first of the maker's screens that this phone has, else the app's settings page. It simply
     * tries them: Android does not tell an app which screens other apps have.
     */
    static void openBrandSettings(Context context, PhoneBrand brand) {
        for (ComponentName screen : brand.settingsScreens) {
            if (SystemSettings.tryIntent(context, new Intent().setComponent(screen))) return;
        }
        SystemSettings.openPageOfThisApp(context);
    }
}
