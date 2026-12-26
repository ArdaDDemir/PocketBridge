package com.ardademir.pocketbridge.common;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.provider.Settings;

/**
 * Opens screens of the system settings. Not every phone has all of them, and starting one that is missing
 * would crash the app; then the settings page of this app opens instead, from where the user gets further.
 */
public final class SystemSettings {
    private SystemSettings() {}

    /** @param action one of the actions in {@link Settings} */
    public static void open(Context context, String action) {
        if (!tryIntent(context, new Intent(action))) openPageOfThisApp(context);
    }

    /** For the actions that show the setting of a single app. */
    public static void openForThisApp(Context context, String action) {
        if (!tryForThisApp(context, action)) openPageOfThisApp(context);
    }

    public static void openPageOfThisApp(Context context) {
        tryForThisApp(context, Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
    }

    public static boolean tryForThisApp(Context context, String action) {
        return tryIntent(context, new Intent(action, Uri.parse("package:" + context.getPackageName())));
    }

    /** @return false when the phone has no such screen or does not let other apps open it */
    public static boolean tryIntent(Context context, Intent intent) {
        try {
            context.startActivity(intent);
            return true;
        } catch (Exception e) {
            return false;
        }
    }
}
