package com.ardademir.pocketbridge.features;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.os.Build;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.MainActivity;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.SharedFileProvider;
import com.ardademir.pocketbridge.UpdateStatusReceiver;
import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.link.E2EECrypto;
import com.ardademir.pocketbridge.link.WifiNetwork;
import com.ardademir.pocketbridge.link.WifiTransfer;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.DigestOutputStream;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Self-update pushed from the Mac: the Mac app bundles the latest APK and, when the phone's
 * version is older, offers it over the encrypted Wi-Fi transfer channel.
 *
 * Safety: the download key comes through the E2EE Bluetooth session, the SHA-256 announced over
 * that session must match, and Android itself refuses an update signed with a different key.
 *
 * From Android 12 on, an app may update itself without a confirmation dialog. Older versions ask every
 * time, and so do phones that do not let an app replace itself.
 */
public final class AppUpdater {
    public static final String ACTION_STATUS = "com.ardademir.pocketbridge.UPDATE_STATUS";
    private static final String CHANNEL_ID = "pocketbridge_update";
    private static final int READY_NOTIFICATION_ID = 1003;
    /** An id of its own: this one goes away when the user grants the permission, "update ready" must not. */
    private static final int PERMISSION_NOTIFICATION_ID = 1005;
    private static final int BUFFER_BYTES = 65_536;

    /** From the download until the installer has answered. */
    private static final AtomicBoolean isInProgress = new AtomicBoolean(false);
    /**
     * The dialog in which Android asks the user about the update, until the installer reports an answer, or null.
     * There may never be an answer: Android says nothing when the user leaves the dialog with the Home button.
     * Only used while holding the lock of this class.
     */
    private static Intent openQuestion;

    private AppUpdater() {}

    static long currentVersionCode(Context context) {
        try {
            return context.getPackageManager().getPackageInfo(context.getPackageName(), 0).getLongVersionCode();
        } catch (Exception e) {
            return 0;
        }
    }

    public static boolean canInstall(Context context) {
        return context.getPackageManager().canRequestPackageInstalls();
    }

    /** Called when the main screen comes up: the user may just have granted the permission in the settings. */
    public static void removePermissionNotificationIfGranted(Context context) {
        if (canInstall(context)) cancelNotification(context, PERMISSION_NOTIFICATION_ID);
    }

    /** Runs on a background thread. Reports progress/result to the Mac via app_update_result. */
    public static void handleOffer(Context context, JSONObject offer) {
        if (askAgainIfUnanswered(context) || isInProgress.get()) return;
        long offered = offer.optLong("appVersion", 0);
        long current = currentVersionCode(context);
        if (offered <= current) {
            report(false, "up_to_date", "Version on the phone is already up to date (" + current + ")");
            return;
        }
        if (!canInstall(context)) {
            report(false, "install_permission", "The phone needs the 'Install unknown apps' permission for "
                + "PocketBridge (PocketBridge → Permissions).");
            notifyUser(context, PERMISSION_NOTIFICATION_ID, context.getString(R.string.svc_update_perm_title),
                context.getString(R.string.svc_update_perm_text), new Intent(context, MainActivity.class));
            return;
        }
        cancelNotification(context, PERMISSION_NOTIFICATION_ID);
        if (WifiNetwork.current(context) == null) {
            report(false, "no_wifi", "The phone is not on Wi-Fi; the update will be sent automatically once "
                + "it connects to Wi-Fi.");
            return;
        }
        // Two offers can get here at the same time, and both would write to the same file.
        if (isInProgress.compareAndSet(false, true)) downloadAndInstall(context, offer, offered);
    }

    private static void downloadAndInstall(Context context, JSONObject offer, long version) {
        File apk = SharedFileProvider.apkFile(context);
        try {
            BridgeLog.add("Downloading update (version " + version + ")...");
            download(context, apk, offer);
            BridgeLog.add("Update verified; installing...");
            if (AppSettings.isSelfUpdateBlocked(context)) {
                // This device refuses PackageInstaller self-updates: go straight to the system UI.
                isInProgress.set(false);
                openSystemInstaller(context);
                return;
            }
            install(context, apk);
            report(true, "installing", "Installing update (version " + version + ")", "appVersion", version);
        } catch (Exception e) {
            isInProgress.set(false);
            apk.delete();
            BridgeLog.add("Update failed: " + e.getMessage());
            report(false, "failed", "Update failed: " + e.getMessage(), "message", String.valueOf(e.getMessage()));
        }
    }

    /** @throws SecurityException if the file is not the one the Mac announced */
    private static void download(Context context, File apk, JSONObject offer) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        String host = offer.optString("host");
        WifiTransfer.download(WifiNetwork.newSocket(context, host), host, offer.optInt("port"),
            WifiTransfer.decodeKey(offer.optString("keyBase64")),
            () -> new DigestOutputStream(new FileOutputStream(apk), digest), Long.MAX_VALUE);
        String announced = offer.optString("sha256", "");
        if (announced.isEmpty() || !announced.equalsIgnoreCase(E2EECrypto.toHex(digest.digest()))) {
            throw new SecurityException("SHA-256 mismatch; update rejected");
        }
    }

    private static void install(Context context, File apk) throws Exception {
        PackageInstaller installer = context.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams params =
            new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setAppPackageName(context.getPackageName());
        params.setSize(apk.length());
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
        }
        int sessionId = installer.createSession(params);
        try (PackageInstaller.Session session = installer.openSession(sessionId)) {
            try (InputStream in = new FileInputStream(apk);
                 OutputStream out = session.openWrite("base.apk", 0, apk.length())) {
                byte[] buffer = new byte[BUFFER_BYTES];
                int read;
                while ((read = in.read(buffer)) > 0) out.write(buffer, 0, read);
                session.fsync(out);
            }
            Intent status = new Intent(context, UpdateStatusReceiver.class).setAction(ACTION_STATUS);
            // Mutable from Android 12 on: the installer adds the result to the intent.
            int flags = PendingIntent.FLAG_UPDATE_CURRENT
                | (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0);
            session.commit(PendingIntent.getBroadcast(context, sessionId, status, flags).getIntentSender());
        }
    }

    /** The answer of the package installer, through {@link UpdateStatusReceiver}. */
    public static synchronized void onInstallStatus(Context context, Intent intent) {
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            openQuestion = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            askForConfirmation(context, openQuestion);
            return;
        }
        boolean wasUserAsked = openQuestion != null;
        openQuestion = null;
        cancelNotification(context, READY_NOTIFICATION_ID); // its dialog is over
        isInProgress.set(false);
        String message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
        if (status == PackageInstaller.STATUS_SUCCESS) {
            // Usually not reached: the process is replaced. MY_PACKAGE_REPLACED restarts the bridge.
            SharedFileProvider.apkFile(context).delete();
            BridgeLog.add("Update installed.");
        } else if (wasUserAsked && status == PackageInstaller.STATUS_FAILURE_ABORTED && !blocksSelfUpdate(message)) {
            // Without a question it is no answer of the user: a scan of Android that stops the update looks the same.
            onInstallNotConfirmed(context);
        } else {
            onInstallFailed(context, message);
        }
    }

    /**
     * Opens the dialog once more if the user has not answered it. The installer already has the update, so there is
     * nothing to download.
     *
     * @return false if there is no open question
     */
    private static synchronized boolean askAgainIfUnanswered(Context context) {
        if (openQuestion == null) return false;
        BridgeLog.add("The update still waits for the confirmation on the phone; asking again.");
        askForConfirmation(context, openQuestion);
        return true;
    }

    /** Android may refuse to open the dialog from the background: the notification opens it with a tap. */
    private static void askForConfirmation(Context context, Intent dialog) {
        if (dialog != null) {
            dialog.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try {
                context.startActivity(dialog);
            } catch (Exception ignored) {
            }
            notifyUser(context, READY_NOTIFICATION_ID, context.getString(R.string.svc_update_ready_title),
                context.getString(R.string.svc_update_ready_tap), dialog);
        }
        report(true, "needs_confirmation", "Waiting for the 'Update' confirmation on the phone");
    }

    /** The user has said no, so Android's own installer must not ask right away. The next offer may ask again. */
    private static void onInstallNotConfirmed(Context context) {
        SharedFileProvider.apkFile(context).delete();
        BridgeLog.add("The update was not confirmed on the phone.");
        report(false, "failed", "The update was not confirmed on the phone", "message",
            context.getString(R.string.svc_update_not_confirmed));
    }

    /**
     * Typical when the app was first sideloaded: "Self update is blocked by unknown source package".
     * Android's own installer then gets the same verified APK (one tap), from now on right away.
     */
    private static void onInstallFailed(Context context, String message) {
        BridgeLog.add("Silent update install failed: " + message);
        if (blocksSelfUpdate(message)) AppSettings.setSelfUpdateBlocked(context);
        File apk = SharedFileProvider.apkFile(context);
        if (apk.isFile() && apk.length() > 0) {
            openSystemInstaller(context);
        } else {
            report(false, "failed", "Install failed: " + message, "message", String.valueOf(message));
        }
    }

    private static boolean blocksSelfUpdate(String message) {
        return message != null && message.toLowerCase(Locale.US).contains("self update");
    }

    /** Opens Android's package installer on the verified update. */
    private static void openSystemInstaller(Context context) {
        Intent installer = new Intent(Intent.ACTION_VIEW)
            .setDataAndType(SharedFileProvider.apkUri(), SharedFileProvider.MIME_APK)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            context.startActivity(installer);
        } catch (Exception e) {
            BridgeLog.add("Could not open the Android installer: " + e.getMessage());
        }
        notifyUser(context, READY_NOTIFICATION_ID, context.getString(R.string.svc_update_ready_title),
            context.getString(R.string.svc_update_ready_update), installer);
        report(true, "needs_confirmation", "The Android installer opened on the phone: tap 'Update'.");
    }

    /** Called after the app was replaced: the downloaded APK is no longer needed. */
    public static void cleanupAfterUpdate(Context context) {
        SharedFileProvider.apkFile(context).delete();
        cancelNotification(context, READY_NOTIFICATION_ID);
        cancelNotification(context, PERMISSION_NOTIFICATION_ID);
    }

    private static void report(boolean isOk, String code, String detail) {
        report(isOk, code, detail, null, null);
    }

    /**
     * The Mac builds its banner text from {@code error}, {@code appVersion} and {@code message} in the
     * Mac's own language; {@code detail} (English) is for its event log, and for a code that the Mac does not know.
     */
    private static void report(boolean isOk, String code, String detail, String extraKey, Object extraValue) {
        try {
            JSONObject result = new JSONObject();
            result.put("type", "app_update_result");
            result.put("ok", isOk);
            result.put("error", code);
            result.put("detail", detail);
            if (extraKey != null) result.put(extraKey, extraValue);
            BluetoothBridgeService.sendGlobal(result);
        } catch (Exception ignored) {
        }
    }

    private static void cancelNotification(Context context, int id) {
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager != null) manager.cancel(id);
    }

    private static void notifyUser(Context context, int id, String title, String text, Intent tapIntent) {
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return;
        manager.createNotificationChannel(new NotificationChannel(
            CHANNEL_ID, context.getString(R.string.svc_update_channel), NotificationManager.IMPORTANCE_HIGH));
        PendingIntent onTap = PendingIntent.getActivity(context, 0, tapIntent,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        manager.notify(id, new Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_pocketbridge)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(onTap)
            .build());
    }
}
