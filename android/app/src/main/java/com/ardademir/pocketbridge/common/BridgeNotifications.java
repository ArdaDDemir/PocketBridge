package com.ardademir.pocketbridge.common;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import com.ardademir.pocketbridge.MainActivity;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.features.MacLaunches;

/** The notification channels of the bridge and the silent, ongoing notification of its service. */
public final class BridgeNotifications {
    /** v2: silent, minimum-importance channel (importance of an existing channel can't be lowered). */
    private static final String CHANNEL_ONGOING = "pocketbridge_bridge_quiet";
    private static final String CHANNEL_ONGOING_V1 = "pocketbridge_service";
    /** Mac-triggered actions that could not open directly are offered here, see {@link MacLaunches}. */
    public static final String CHANNEL_REQUESTS = "pocketbridge_requests";
    public static final int ID_ONGOING = 1001;

    private final Context context;
    private String lastText;

    public BridgeNotifications(Context context) {
        this.context = context;
    }

    public void createChannels() {
        NotificationManager manager = notificationManager();
        if (manager == null) return;
        try {
            manager.deleteNotificationChannel(CHANNEL_ONGOING_V1);
        } catch (Exception ignored) {
        }
        NotificationChannel ongoing = new NotificationChannel(
            CHANNEL_ONGOING, context.getString(R.string.bridge_channel_foreground_name),
            NotificationManager.IMPORTANCE_MIN);
        ongoing.setDescription(context.getString(R.string.bridge_channel_foreground_desc));
        ongoing.setShowBadge(false);
        ongoing.setSound(null, null);
        ongoing.enableVibration(false);
        ongoing.setLockscreenVisibility(Notification.VISIBILITY_SECRET);
        manager.createNotificationChannel(ongoing);

        // Audible: the user asked for this action on the Mac a moment ago and is waiting for it.
        NotificationChannel requests = new NotificationChannel(
            CHANNEL_REQUESTS, context.getString(R.string.bridge_channel_requests_name),
            NotificationManager.IMPORTANCE_HIGH);
        requests.setDescription(context.getString(R.string.bridge_channel_requests_desc));
        manager.createNotificationChannel(requests);
    }

    public Notification buildOngoing(BridgeStatus.LinkState state) {
        PendingIntent openApp = PendingIntent.getActivity(
            context, 0, new Intent(context, MainActivity.class),
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification.Builder builder = new Notification.Builder(context, CHANNEL_ONGOING)
            .setContentTitle("PocketBridge")
            .setContentText(textFor(state))
            .setSmallIcon(R.drawable.ic_stat_pocketbridge)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setLocalOnly(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_SECRET)
            .setContentIntent(openApp);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_DEFERRED);
        }
        return builder.build();
    }

    /**
     * Shows a new state in the ongoing notification. Some phones draw attention to a notification every time
     * it is posted, and the internal status changes often (handshake, reconnect after the phone wakes, ...).
     * So only the coarse states are shown, and it is posted only when that text changes.
     */
    public void updateOngoing(BridgeStatus.LinkState state, boolean isServiceRunning) {
        String text = textFor(state);
        if (text.equals(lastText)) return;
        lastText = text;
        NotificationManager manager = notificationManager();
        if (manager != null && isServiceRunning) {
            manager.notify(ID_ONGOING, buildOngoing(state));
        }
    }

    private String textFor(BridgeStatus.LinkState state) {
        switch (state) {
            case CONNECTED: return context.getString(R.string.bridge_coarse_connected);
            case BLUETOOTH_OFF: return context.getString(R.string.bridge_coarse_bt_off);
            case PERMISSION_REQUIRED: return context.getString(R.string.bridge_coarse_permission);
            default: return context.getString(R.string.bridge_coarse_waiting);
        }
    }

    private NotificationManager notificationManager() {
        return (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    }
}
