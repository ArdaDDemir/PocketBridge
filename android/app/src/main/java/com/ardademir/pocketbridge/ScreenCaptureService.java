package com.ardademir.pocketbridge;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.IBinder;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.features.MirrorSession;
import com.ardademir.pocketbridge.features.MirrorStream;

import java.security.GeneralSecurityException;

/**
 * The foreground service that Android demands of an app that records the screen. Each time the user allows
 * it, a {@link MirrorSession} starts; the service stops when the latest one has ended.
 *
 * Android calls the service on the main thread. The static methods may be called from any thread; they do
 * nothing while the service is not running.
 */
public class ScreenCaptureService extends Service {
    private static final String CHANNEL_ID = "pocketbridge_mirror";
    private static final int NOTIFICATION_ID = 1002;

    private static final String EXTRA_RESULT_CODE = "resultCode";
    private static final String EXTRA_PERMISSION = "data";
    private static final String EXTRA_HOST = "host";
    private static final String EXTRA_PORT = "port";
    private static final String EXTRA_KEY = "keyBase64";

    /** The latest session, which may have ended already; null while the service is not running. */
    private static volatile MirrorSession session;

    /**
     * Starts a session, or replaces the running one. {@code resultCode} and {@code permission} are the
     * answer of the system's screen capture dialog.
     */
    static Intent intentFor(Context context, int resultCode, Intent permission,
                            String host, int port, String keyBase64) {
        return new Intent(context, ScreenCaptureService.class)
            .putExtra(EXTRA_RESULT_CODE, resultCode)
            .putExtra(EXTRA_PERMISSION, permission)
            .putExtra(EXTRA_HOST, host)
            .putExtra(EXTRA_PORT, port)
            .putExtra(EXTRA_KEY, keyBase64);
    }

    public static void stopMirroring() {
        MirrorSession current = session;
        if (current != null) current.stop();
    }

    public static boolean isMirroring() {
        MirrorSession current = session;
        return current != null && current.isWanted();
    }

    /** The Mac asks for a fresh keyframe after a decoder error. */
    public static void requestKeyFrame() {
        MirrorSession current = session;
        if (current != null) current.requestKeyFrame();
    }

    // Life cycle (main thread)

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        // Before anything that can stop the service: the system crashes an app whose foreground
        // service stops without having entered the foreground.
        enterForeground();
        try {
            if (intent == null || !startSession(intent, startId)) stopSelf();
        } catch (Exception e) {
            BridgeLog.add("Screen stream ended: " + e.getMessage());
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    /** @return false if something is missing in the request, or Android does not hand out the screen */
    private boolean startSession(Intent request, int startId) throws GeneralSecurityException {
        int resultCode = request.getIntExtra(EXTRA_RESULT_CODE, -1);
        Intent permission = request.getParcelableExtra(EXTRA_PERMISSION);
        String host = request.getStringExtra(EXTRA_HOST);
        int port = request.getIntExtra(EXTRA_PORT, 0);
        String keyBase64 = request.getStringExtra(EXTRA_KEY);
        if (permission == null || host == null || port <= 0 || keyBase64 == null) return false;

        MirrorSession previous = session;
        if (previous != null) previous.stop();
        MirrorStream stream = new MirrorStream(this, host, port, keyBase64);
        MediaProjectionManager projectionManager =
            (MediaProjectionManager) getSystemService(Context.MEDIA_PROJECTION_SERVICE);
        MediaProjection projection = projectionManager.getMediaProjection(resultCode, permission);
        if (projection == null) {
            BridgeLog.add("Screen: could not get MediaProjection.");
            return false;
        }
        // Stopping with the id of the start does nothing when a newer session has been requested.
        session = new MirrorSession(this, projection, stream, previous, () -> stopSelfResult(startId));
        session.start();
        return true;
    }

    @Override
    public void onDestroy() {
        stopMirroring();
        session = null;
        RemoteInputAccessibilityService remoteInput = RemoteInputAccessibilityService.getInstance();
        if (remoteInput != null) remoteInput.keyboard.forgetPassword();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    private void enterForeground() {
        NotificationChannel channel = new NotificationChannel(
            CHANNEL_ID, getString(R.string.svc_mirror_notif_title), NotificationManager.IMPORTANCE_LOW);
        NotificationManager manager = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager != null) manager.createNotificationChannel(channel);

        Notification notification = new Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(getString(R.string.svc_mirror_notif_title))
            .setContentText(getString(R.string.svc_mirror_notif_text))
            .setSmallIcon(R.drawable.ic_stat_pocketbridge)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build();
        startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
    }
}
