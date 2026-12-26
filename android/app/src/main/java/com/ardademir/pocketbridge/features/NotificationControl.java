package com.ardademir.pocketbridge.features;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.PhoneNotificationListener;
import com.ardademir.pocketbridge.common.BridgeLog;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * What the Mac can do with the phone's notifications. All of it goes through
 * {@link PhoneNotificationListener}, which only exists while the user grants notification access.
 */
public final class NotificationControl {
    private NotificationControl() {}

    /** Apps muted on the Mac: their notifications are not sent at all. */
    public static void setBlockedApps(JSONObject message) {
        JSONArray packages = message.optJSONArray("blockedPackages");
        List<String> blocked = new ArrayList<>();
        if (packages != null) {
            for (int i = 0; i < packages.length(); i++) {
                String packageName = packages.optString(i, "");
                if (!packageName.isEmpty()) blocked.add(packageName);
            }
        }
        PhoneNotificationListener.setBlockedPackages(blocked);
        BridgeLog.add("Notification filter updated (" + blocked.size() + " apps muted).");
    }

    public static void reply(JSONObject message) {
        String key = message.optString("key", "");
        String text = message.optString("text", "");
        PhoneNotificationListener listener = PhoneNotificationListener.getInstance();
        if (listener != null && listener.reply(key, text)) {
            BridgeLog.add("Quick reply sent to the notification.");
        } else {
            BridgeLog.add("Could not reply to the notification.");
            reportFailedReply(key, text);
        }
    }

    /** The notification is gone, or its app no longer takes a reply. The Mac gives the text back to the user. */
    private static void reportFailedReply(String key, String text) {
        try {
            JSONObject failure = new JSONObject();
            failure.put("type", "notification_reply_failed");
            failure.put("key", key);
            failure.put("text", text);
            BluetoothBridgeService.sendGlobal(failure);
        } catch (JSONException ignored) {
        }
    }

    public static void pressButton(JSONObject message) {
        PhoneNotificationListener listener = PhoneNotificationListener.getInstance();
        boolean wasPressed = listener != null
            && listener.performButton(message.optString("key", ""), message.optInt("index", -1));
        BridgeLog.add(wasPressed
            ? "Notification button triggered from the Mac."
            : "The notification button is no longer valid.");
    }

    public static void dismiss(JSONObject message) {
        PhoneNotificationListener listener = PhoneNotificationListener.getInstance();
        if (listener != null) listener.dismiss(message.optString("key", ""));
    }
}
