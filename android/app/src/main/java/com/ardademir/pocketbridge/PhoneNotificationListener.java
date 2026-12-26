package com.ardademir.pocketbridge;

import android.app.ActivityOptions;
import android.app.Notification;
import android.app.RemoteInput;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Bundle;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import android.util.Base64;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.features.NotificationControl;
import com.ardademir.pocketbridge.features.NotificationFilter;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.util.Collection;
import java.util.Collections;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Sends the notifications of the phone to the Mac and carries out what the Mac does with them: reply,
 * press a button, dismiss ({@link NotificationControl}). Android runs this service while the user grants
 * notification access.
 *
 * Android calls it on the main thread, the bridge on the reader thread, so the shared collections are
 * concurrent.
 */
public class PhoneNotificationListener extends NotificationListenerService {
    private static final int MAX_BUTTONS = 5;
    private static final int ICON_SIDE = 64;
    private static final int MAX_ICON_BYTES = 24_576;

    private static volatile PhoneNotificationListener instance;

    /** What can still be done with a notification, by its key. */
    private static final Map<String, Notification.Action> replyActions = new ConcurrentHashMap<>();
    private static final Map<String, Notification.Action[]> buttonActions = new ConcurrentHashMap<>();

    /** Icons in base64 by package name; empty for an app without a usable icon. */
    private static final Map<String, String> iconCache = new ConcurrentHashMap<>();
    /** The Mac keeps the icons, so each app's icon is sent once per session. */
    private static final Set<String> iconsSentThisSession = Collections.newSetFromMap(new ConcurrentHashMap<>());
    private static final Set<String> blockedPackages = Collections.newSetFromMap(new ConcurrentHashMap<>());

    public static void resetSessionIconCache() {
        iconsSentThisSession.clear();
    }

    public static void setBlockedPackages(Collection<String> packageNames) {
        blockedPackages.clear();
        blockedPackages.addAll(packageNames);
    }

    /** Null while there is no notification access. */
    public static PhoneNotificationListener getInstance() {
        return instance;
    }

    @Override
    public void onListenerConnected() {
        super.onListenerConnected();
        instance = this;
        BridgeLog.add("Notification listener connected.");
        BluetoothBridgeService.onNotificationListenerConnected();
        rememberActiveActions();
        sendActiveKeys();
    }

    @Override
    public void onListenerDisconnected() {
        super.onListenerDisconnected();
        if (instance == this) {
            instance = null;
        }
        replyActions.clear();
        buttonActions.clear();
        BridgeLog.add("Notification listener unbound; requesting a reconnect.");
        // The system unbinds listeners after crashes or app updates; without this the bridge stays
        // deaf until the user toggles notification access or reboots. Ignored if access is off.
        requestRebind(new ComponentName(this, PhoneNotificationListener.class));
    }

    /** The Mac still shows notifications from before a restart of this app; reply and buttons go on working. */
    private void rememberActiveActions() {
        try {
            for (StatusBarNotification active : getActiveNotifications()) {
                Notification notification = active.getNotification();
                rememberButtons(active.getKey(), notification, rememberReplyAction(active.getKey(), notification));
            }
        } catch (Exception e) {
            BridgeLog.add("Could not read the notifications: " + e.getMessage());
        }
    }

    // Phone to Mac

    @Override
    public void onNotificationPosted(StatusBarNotification posted) {
        if (posted == null) return;
        String packageName = posted.getPackageName();
        if (packageName == null || packageName.equals(getPackageName())
            || blockedPackages.contains(packageName)) return;
        Notification notification = posted.getNotification();
        if (notification == null || !NotificationFilter.isWorthSending(this, packageName, notification)) return;

        String key = posted.getKey();
        Notification.Action replyAction = rememberReplyAction(key, notification);
        JSONArray buttons = rememberButtons(key, notification, replyAction);
        try {
            BluetoothBridgeService.sendGlobal(describe(posted, replyAction != null, buttons));
        } catch (Exception ignored) {
        }
    }

    private JSONObject describe(StatusBarNotification posted, boolean canReply, JSONArray buttons)
            throws JSONException {
        String packageName = posted.getPackageName();
        Notification notification = posted.getNotification();
        String longText = NotificationFilter.text(notification, Notification.EXTRA_BIG_TEXT);

        JSONObject message = new JSONObject();
        message.put("type", "notification_posted");
        message.put("key", posted.getKey());
        message.put("packageName", packageName);
        message.put("appName", appLabel(packageName));
        message.put("title", NotificationFilter.text(notification, Notification.EXTRA_TITLE));
        message.put("text", longText.isEmpty()
            ? NotificationFilter.text(notification, Notification.EXTRA_TEXT) : longText);
        message.put("subText", NotificationFilter.text(notification, Notification.EXTRA_SUB_TEXT));
        message.put("timestamp", posted.getPostTime());
        message.put("canReply", canReply);
        if ((notification.flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0) message.put("alertOnce", true);
        if (buttons.length() > 0) message.put("actions", buttons);
        if (iconsSentThisSession.add(packageName)) {
            String icon = iconBase64(packageName);
            if (!icon.isEmpty()) message.put("iconBase64", icon);
        }
        return message;
    }

    /** @return null if the notification takes no reply */
    private static Notification.Action rememberReplyAction(String key, Notification notification) {
        Notification.Action replyAction = findReplyAction(notification);
        if (replyAction != null) {
            replyActions.put(key, replyAction);
        } else {
            replyActions.remove(key);
        }
        return replyAction;
    }

    private static Notification.Action findReplyAction(Notification notification) {
        if (notification.actions == null) return null;
        for (Notification.Action action : notification.actions) {
            if (action != null && hasTextInput(action) && action.actionIntent != null) return action;
        }
        return null;
    }

    private static boolean hasTextInput(Notification.Action action) {
        RemoteInput[] inputs = action.getRemoteInputs();
        return inputs != null && inputs.length > 0;
    }

    /**
     * Buttons without text input (the reply button is handled separately). The index is the
     * button's position in Notification.actions, so the Mac can press the exact one.
     */
    private static JSONArray rememberButtons(String key, Notification notification, Notification.Action replyAction) {
        JSONArray buttons = new JSONArray();
        Notification.Action[] actions = notification.actions;
        try {
            for (int i = 0; actions != null && i < actions.length && buttons.length() < MAX_BUTTONS; i++) {
                Notification.Action action = actions[i];
                if (action == null || action == replyAction || action.actionIntent == null) continue;
                if (action.title == null || hasTextInput(action)) continue;
                String title = action.title.toString().trim();
                if (title.isEmpty()) continue;
                JSONObject button = new JSONObject();
                button.put("index", i);
                button.put("title", title);
                buttons.put(button);
            }
        } catch (Exception ignored) {
        }
        if (buttons.length() > 0) {
            buttonActions.put(key, actions.clone());
        } else {
            buttonActions.remove(key);
        }
        return buttons;
    }

    @Override
    public void onNotificationRemoved(StatusBarNotification removed) {
        if (removed == null) return;
        String key = removed.getKey();
        replyActions.remove(key);
        buttonActions.remove(key);
        try {
            JSONObject message = new JSONObject();
            message.put("type", "notification_removed");
            message.put("key", key);
            BluetoothBridgeService.sendGlobal(message);
        } catch (Exception ignored) {
        }
    }

    /**
     * Tells the Mac which notifications still exist, so that it removes those that were read or dismissed
     * while it was not connected. Without notification access, the app does not know and says nothing.
     *
     * Main thread only, like the messages about single notifications: a new one is then either in this list
     * or sent after it.
     */
    static void sendActiveKeys() {
        PhoneNotificationListener listener = instance;
        if (listener == null) return;
        try {
            JSONArray keys = new JSONArray();
            for (StatusBarNotification active : listener.getActiveNotifications()) keys.put(active.getKey());
            JSONObject message = new JSONObject();
            message.put("type", "notifications_active");
            message.put("keys", keys);
            BluetoothBridgeService.sendGlobal(message);
        } catch (Exception e) {
            BridgeLog.add("Could not read the notifications that exist: " + e.getMessage());
        }
    }

    // Mac to phone

    public boolean reply(String key, String text) {
        Notification.Action action = replyActions.get(key);
        if (action == null || action.actionIntent == null) return false;
        RemoteInput[] inputs = action.getRemoteInputs();
        if (inputs == null || inputs.length == 0) return false;
        try {
            Bundle results = new Bundle();
            for (RemoteInput input : inputs) {
                results.putCharSequence(input.getResultKey(), text);
            }
            Intent answer = new Intent();
            RemoteInput.addResultsToIntent(inputs, answer, results);
            action.actionIntent.send(this, 0, answer);
            return true;
        } catch (Exception e) {
            BridgeLog.add("Could not send the notification reply: " + e.getMessage());
            return false;
        }
    }

    /** Presses button {@code index} of notification {@code key}, as if tapped on the phone. */
    public boolean performButton(String key, int index) {
        Notification.Action[] actions = buttonActions.get(key);
        if (actions == null || index < 0 || index >= actions.length
            || actions[index] == null || actions[index].actionIntent == null) {
            return false;
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                // Some buttons open an activity. From Android 14 on, that only works if the sender passes on
                // its own right to do so, which this app has while the accessibility service runs.
                ActivityOptions options = ActivityOptions.makeBasic();
                options.setPendingIntentBackgroundActivityStartMode(
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                actions[index].actionIntent.send(this, 0, null, null, null, null, options.toBundle());
            } else {
                actions[index].actionIntent.send();
            }
            return true;
        } catch (Exception e) {
            BridgeLog.add("Could not trigger the notification button: " + e.getMessage());
            return false;
        }
    }

    public void dismiss(String key) {
        replyActions.remove(key);
        buttonActions.remove(key);
        try {
            cancelNotification(key);
        } catch (Exception ignored) {
        }
    }

    // Name and icon of an app

    private String appLabel(String packageName) {
        try {
            PackageManager packages = getPackageManager();
            CharSequence label = packages.getApplicationLabel(packages.getApplicationInfo(packageName, 0));
            return label != null ? label.toString() : packageName;
        } catch (Exception e) {
            return packageName;
        }
    }

    private String iconBase64(String packageName) {
        String cached = iconCache.get(packageName);
        if (cached != null) return cached;
        String icon = "";
        try {
            byte[] png = drawIcon(getPackageManager().getApplicationIcon(packageName));
            if (png.length <= MAX_ICON_BYTES) icon = Base64.encodeToString(png, Base64.NO_WRAP);
        } catch (Exception ignored) {
        }
        iconCache.put(packageName, icon);
        return icon;
    }

    private static byte[] drawIcon(Drawable icon) {
        Bitmap bitmap = Bitmap.createBitmap(ICON_SIDE, ICON_SIDE, Bitmap.Config.ARGB_8888);
        icon.setBounds(0, 0, ICON_SIDE, ICON_SIDE);
        icon.draw(new Canvas(bitmap));
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, png);
        bitmap.recycle();
        return png.toByteArray();
    }
}
