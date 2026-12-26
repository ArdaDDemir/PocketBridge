package com.ardademir.pocketbridge.features;

import android.app.Notification;
import android.content.Context;
import android.os.Bundle;

import com.ardademir.pocketbridge.R;

import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/** Decides which notifications of the phone are worth showing on the Mac. */
public final class NotificationFilter {
    private static final String SYSTEM_UI = "com.android.systemui";
    /** Extra of Android's own notice about apps that run in the background: their package names. */
    private static final String EXTRA_FOREGROUND_APPS = "android.foregroundApps";
    private static final int UNWANTED_FLAGS = Notification.FLAG_ONGOING_EVENT
        | Notification.FLAG_GROUP_SUMMARY
        | Notification.FLAG_FOREGROUND_SERVICE;

    private static final List<String> SYSTEM_APP_PREFIXES = Arrays.asList(
        "com.android.", "com.google.android.permissioncontroller",
        "com.samsung.android.", "com.sec.android.",                 // Samsung
        "com.miui.", "com.xiaomi.",                                 // Xiaomi / Redmi / POCO
        "com.huawei.", "com.hihonor.",                              // Huawei / Honor
        "com.coloros.", "com.oppo.", "com.realme.", "com.oneplus.", // OPPO / realme / OnePlus
        "com.vivo.", "com.iqoo.",                                   // vivo / iQOO
        "com.transsion.");                                          // Tecno / Infinix / itel

    private NotificationFilter() {}

    /** @param packageName the app that posted the notification */
    public static boolean isWorthSending(Context context, String packageName, Notification notification) {
        if ((notification.flags & UNWANTED_FLAGS) != 0) return false;
        if (Notification.CATEGORY_SERVICE.equals(notification.category)) return false;
        String title = text(notification, Notification.EXTRA_TITLE);
        String text = text(notification, Notification.EXTRA_TEXT);
        String longText = text(notification, Notification.EXTRA_BIG_TEXT);
        if (title.isEmpty() && text.isEmpty() && longText.isEmpty()) return false;
        if (isSystemApp(packageName)
            && isAboutThisApp(context, notification, title + " " + text + " " + longText)) return false;
        return !isOverflowNotice(packageName, title + " " + (longText.isEmpty() ? text : longText));
    }

    /**
     * Android and the skins of the phone makers (One UI, MIUI/HyperOS, EMUI/MagicOS, ColorOS, Funtouch ...)
     * post their own notices about running apps ("PocketBridge is running in the background", battery and
     * device care warnings, ...). Forwarding those to the Mac just echoes our own service back, so
     * notifications of these apps are dropped when they are about this app.
     */
    private static boolean isSystemApp(String packageName) {
        if (packageName.equals("android")) return true;
        for (String prefix : SYSTEM_APP_PREFIXES) {
            if (packageName.startsWith(prefix)) return true;
        }
        return false;
    }

    private static boolean isAboutThisApp(Context context, Notification notification, String shownText) {
        Bundle extras = notification.extras;
        String[] runningApps = extras != null ? extras.getStringArray(EXTRA_FOREGROUND_APPS) : null;
        if (runningApps != null && Arrays.asList(runningApps).contains(context.getPackageName())) return true;
        return shownText.contains(context.getString(R.string.app_name));
    }

    /** SystemUI's "+N more notifications" placeholder (localized): not a real notification. */
    private static boolean isOverflowNotice(String packageName, String text) {
        return SYSTEM_UI.equals(packageName) && text.toLowerCase(Locale.ROOT)
            .matches(".*\\d+\\s*(bildirim daha|more notification|weitere benachrichtigung).*");
    }

    /** @return the text under this key of the extras, without spaces around it; empty if there is none */
    public static String text(Notification notification, String key) {
        CharSequence text = notification.extras != null ? notification.extras.getCharSequence(key) : null;
        return text == null ? "" : text.toString().trim();
    }
}
