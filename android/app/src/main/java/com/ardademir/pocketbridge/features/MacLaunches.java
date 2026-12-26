package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.CameraCaptureActivity;
import com.ardademir.pocketbridge.MacLaunchActivity;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.ScreenMirrorActivity;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeNotifications;
import com.ardademir.pocketbridge.common.Permissions;

import java.util.ArrayList;
import java.util.List;

/**
 * Opens the screens the Mac asks for: a link, a call, the camera, screen mirroring.
 *
 * Android 10+ ignores such starts while the app is in the background: nothing is thrown and nothing
 * appears. So if the target has not reached the screen shortly after, the same action is offered as
 * a notification; a notification tap is always allowed. The target screens (CameraCaptureActivity,
 * ScreenMirrorActivity and MacLaunchActivity) report back through {@link #onScreenOpened}.
 *
 * The methods may be called from any thread; the state is only touched on the main thread.
 */
public final class MacLaunches {
    private static final int NOTIFICATION_ID = 1004;
    /** Which launch a target screen belongs to. */
    private static final String EXTRA_GENERATION = "pocketbridge.launchGeneration";
    /** Time a Mac-triggered screen gets to appear before Android's background block is assumed. */
    private static final long LAUNCH_ACK_MS = 900L;
    private static final long NOTIFICATION_TTL_MS = 60_000L;

    private final Context context;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    /** Generation of the latest Mac-triggered launch. */
    private int latestGeneration = 0;
    /** Generation of the latest launch that reached the screen, i.e. one of our target activities opened. */
    private int openedGeneration = 0;
    /** Fallbacks still waiting to see whether their screen came up. */
    private final List<Runnable> pendingFallbacks = new ArrayList<>();

    public MacLaunches(Context context) {
        this.context = context;
    }

    /** Opens a web page. Any other kind of address is ignored. */
    public void openLink(String url) {
        if (!url.startsWith("http://") && !url.startsWith("https://")) return;
        launch("Link", MacLaunchActivity.intentFor(context, Intent.ACTION_VIEW, Uri.parse(url)),
            context.getString(R.string.bridge_launch_link_title),
            context.getString(R.string.bridge_launch_link_text, url));
    }

    void dial(String number) {
        launch("Call",
            MacLaunchActivity.intentFor(context, Intent.ACTION_CALL, Uri.parse("tel:" + Uri.encode(number))),
            context.getString(R.string.bridge_launch_call_title),
            context.getString(R.string.bridge_launch_call_text, number));
    }

    public void openCamera() {
        launch("Camera",
            new Intent(context, CameraCaptureActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            context.getString(R.string.bridge_launch_camera_title),
            context.getString(R.string.bridge_launch_camera_text));
    }

    void openMirroring(String host, int port, String keyBase64) {
        launch("Screen mirroring", ScreenMirrorActivity.intentFor(context, host, port, keyBase64),
            context.getString(R.string.bridge_launch_mirror_title),
            context.getString(R.string.bridge_launch_mirror_text));
    }

    /**
     * @param what  what the Mac asks for, for the event log, which is in English
     * @param title of the notification, like {@code text} in the user's language
     */
    private void launch(String what, Intent intent, String title, String text) {
        mainHandler.post(() -> {
            int generation = ++latestGeneration;
            intent.putExtra(EXTRA_GENERATION, generation);
            try {
                context.startActivity(intent);
            } catch (Exception e) {
                BridgeLog.add(what + " from the Mac: could not open the screen (" + e.getMessage() + ").");
            }
            // An anonymous class, not a lambda: the runnable has to take itself off the list.
            Runnable fallback = new Runnable() {
                @Override
                public void run() {
                    pendingFallbacks.remove(this);
                    if (openedGeneration >= generation) return; // it reached the screen
                    if (showNotification(intent, title, text)) {
                        BridgeLog.add(what + " from the Mac: the app was in the background; tap the notification.");
                    } else {
                        BridgeLog.add(what + " from the Mac: the app was in the background and its notifications "
                            + "are off. Open the PocketBridge app and try again.");
                    }
                }
            };
            pendingFallbacks.add(fallback);
            mainHandler.postDelayed(fallback, LAUNCH_ACK_MS);
        });
    }

    /** Posts the fallback notification; false when Android would drop it without a word. */
    private boolean showNotification(Intent intent, String title, String text) {
        NotificationManager manager = notificationManager();
        if (manager == null || !manager.areNotificationsEnabled()) return false;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
            && !Permissions.has(context, Manifest.permission.POST_NOTIFICATIONS)) {
            return false;
        }
        NotificationChannel channel = manager.getNotificationChannel(BridgeNotifications.CHANNEL_REQUESTS);
        if (channel != null && channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return false;
        PendingIntent onTap = PendingIntent.getActivity(context, 0, intent,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification notification = new Notification.Builder(context, BridgeNotifications.CHANNEL_REQUESTS)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(new Notification.BigTextStyle().bigText(text))
            .setSmallIcon(R.drawable.ic_stat_pocketbridge)
            .setCategory(Notification.CATEGORY_RECOMMENDATION)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setTimeoutAfter(NOTIFICATION_TTL_MS)
            .setContentIntent(onTap)
            .build();
        try {
            manager.notify(NOTIFICATION_ID, notification);
            return true;
        } catch (SecurityException e) {
            return false;
        }
    }

    /**
     * A screen the Mac asked for is on screen now, so its notification fallback is not needed.
     *
     * @param intent what the screen was started with. A stale notification belongs to an earlier
     *               launch and must not count for the current one; a screen the bridge did not start
     *               carries no generation and always counts.
     */
    public void onScreenOpened(Intent intent) {
        int generation = intent != null ? intent.getIntExtra(EXTRA_GENERATION, -1) : -1;
        mainHandler.post(() -> {
            if (generation < 0 || generation == latestGeneration) {
                openedGeneration = latestGeneration;
                cancelNotification();
            }
        });
    }

    /** No Mac session is left: a tap on a pending request would start a screen with nothing to talk to. */
    public void cancelPending() {
        mainHandler.post(() -> {
            for (Runnable fallback : pendingFallbacks) mainHandler.removeCallbacks(fallback);
            pendingFallbacks.clear();
            cancelNotification();
        });
    }

    private void cancelNotification() {
        NotificationManager manager = notificationManager();
        if (manager != null) manager.cancel(NOTIFICATION_ID);
    }

    private NotificationManager notificationManager() {
        return (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    }
}
