package com.ardademir.pocketbridge;

import android.app.Notification;
import android.app.Service;
import android.bluetooth.BluetoothAdapter;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.net.Uri;
import android.os.Build;
import android.os.IBinder;

import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeNotifications;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.common.BridgeStatus.LinkState;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.features.CallControl;
import com.ardademir.pocketbridge.features.ClipboardSync;
import com.ardademir.pocketbridge.features.FileTransfers;
import com.ardademir.pocketbridge.features.MacLaunches;
import com.ardademir.pocketbridge.features.MediaControl;
import com.ardademir.pocketbridge.features.MediaMonitor;
import com.ardademir.pocketbridge.features.MirrorControl;
import com.ardademir.pocketbridge.features.PhoneDataResponder;
import com.ardademir.pocketbridge.features.PhoneRinger;
import com.ardademir.pocketbridge.features.PhoneStatusReporter;
import com.ardademir.pocketbridge.features.SelfTestResponder;
import com.ardademir.pocketbridge.features.SmsSender;
import com.ardademir.pocketbridge.link.IncomingMessageRouter;
import com.ardademir.pocketbridge.link.MacConnection;
import com.ardademir.pocketbridge.link.PairedMac;

import org.json.JSONObject;

import java.io.File;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;

/**
 * The foreground service that keeps the link to the Mac alive while no screen of the app is open.
 *
 * It only creates and connects the parts that do the work: {@link MacConnection} receives a message,
 * {@link IncomingMessageRouter} passes it to the part responsible. Screens, tiles and receivers use
 * the static methods; without a running service these do nothing, or say so in the log.
 */
public class BluetoothBridgeService extends Service {
    /** Start command: send the file named in the data of the intent. */
    private static final String ACTION_SEND_FILE = "com.ardademir.pocketbridge.SEND_FILE";

    private static volatile BluetoothBridgeService activeInstance;

    /** Encrypts and writes everything that goes to the Mac, in order. */
    private final ExecutorService writeExecutor = Executors.newSingleThreadExecutor();
    /** One thread per transfer: files, photos and app updates. */
    public final ExecutorService fileExecutor = Executors.newCachedThreadPool();
    /** Only watches for timeouts. */
    private final ScheduledExecutorService watchdogExecutor = Executors.newSingleThreadScheduledExecutor();
    /**
     * Heavy requests (contacts, SMS list, sending SMS) run here so that the reader thread keeps
     * handling pings, replies and other messages without waiting.
     */
    private final ExecutorService ioExecutor = Executors.newSingleThreadExecutor();

    // The parts only store what they are given here: a Service has no Context before onCreate().
    private final BridgeNotifications notifications = new BridgeNotifications(this);
    private final MediaMonitor mediaMonitor = new MediaMonitor(this);
    public final MacConnection connection = new MacConnection(this, writeExecutor, watchdogExecutor);
    public final PhoneRinger phoneRinger = new PhoneRinger(this, connection);
    private final PhoneStatusReporter phoneStatus = new PhoneStatusReporter(this, connection, phoneRinger);
    public final FileTransfers files = new FileTransfers(this, connection, fileExecutor);
    public final ClipboardSync clipboard = new ClipboardSync(this, connection, files, fileExecutor);
    public final PhoneDataResponder phoneData =
        new PhoneDataResponder(this, connection, files, ioExecutor, fileExecutor);
    public final SmsSender smsSender = new SmsSender(this, connection, ioExecutor, watchdogExecutor);
    public final MacLaunches launches = new MacLaunches(this);
    public final MirrorControl mirrorControl = new MirrorControl(launches);
    public final MediaControl mediaControl = new MediaControl(this);
    public final CallControl callControl = new CallControl(this, launches);
    public final SelfTestResponder selfTest =
        new SelfTestResponder(this, connection, clipboard, phoneStatus, fileExecutor);
    private final IncomingMessageRouter router = new IncomingMessageRouter(this);

    private final BroadcastReceiver bluetoothStateReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (!BluetoothAdapter.ACTION_STATE_CHANGED.equals(intent.getAction())) return;
            connection.onBluetoothStateChanged(
                intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR));
        }
    };

    // Entry points for the rest of the app. Any thread.

    public static boolean isServiceRunning() {
        BluetoothBridgeService service = activeInstance;
        return service != null && service.connection.isRunning();
    }

    /** Only true with an established encrypted session. */
    public static boolean isClientConnected() {
        BluetoothBridgeService service = activeInstance;
        return service != null && service.connection.isConnected();
    }

    public static boolean isFindingPhone() {
        BluetoothBridgeService service = activeInstance;
        return service != null && service.phoneRinger.isRinging();
    }

    public static void stopFindPhoneGlobal() {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.phoneRinger.stop();
    }

    /** Sends a message to the Mac; without a connection it is dropped. */
    public static void sendGlobal(JSONObject message) {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.connection.send(message);
    }

    /**
     * Sends a file the user picked or shared. The permission to read it belongs to the screen that received it
     * and ends with that screen, but a large file is read later than that. So the service gets the file as a
     * start command, which hands the permission on.
     *
     * @return false without a connection
     */
    static boolean sendFileUriGlobal(Context context, Uri uri) {
        BluetoothBridgeService service = serviceForSendingFiles();
        if (service == null) return false;
        try {
            context.startService(new Intent(context, BluetoothBridgeService.class)
                .setAction(ACTION_SEND_FILE)
                .setData(uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (SecurityException e) {
            // There is no permission to hand on. If the file cannot be read at all, the event log will say so.
            service.files.sendFile(context.getApplicationContext(), uri);
        }
        return true;
    }

    /** Sends a photo the Mac asked the user to take. */
    static void sendCameraPhoto(Context context, Uri uri) {
        BluetoothBridgeService service = serviceForSendingFiles();
        if (service != null) service.files.sendCameraPhoto(context.getApplicationContext(), uri);
    }

    private static BluetoothBridgeService serviceForSendingFiles() {
        BluetoothBridgeService service = activeInstance;
        if (service != null && service.connection.isConnected()) return service;
        BridgeLog.add("Could not send the file: no encrypted Mac connection.");
        return null;
    }

    /** @return false when it was not sent, see {@link ClipboardSync#sendText} */
    static boolean sendClipboardText(String text, String source, boolean isAutomatic, boolean isSensitive) {
        BluetoothBridgeService service = activeInstance;
        return service != null && service.clipboard.sendText(text, source, isAutomatic, isSensitive);
    }

    /** Puts a text the user shared on the clipboard of the Mac. */
    static void sendSharedText(String text) {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.clipboard.sendSharedText(text);
    }

    /** @return false when it was not sent, see {@link ClipboardSync#sendImage} */
    static boolean sendClipboardImage(ClipData clip, String source, boolean isAutomatic) {
        BluetoothBridgeService service = activeInstance;
        return service != null && service.clipboard.sendImage(clip, source, isAutomatic);
    }

    public static void triggerSelfTestOnMac() {
        try {
            JSONObject trigger = new JSONObject();
            trigger.put("type", "selftest_trigger");
            sendGlobal(trigger);
            BridgeLog.add("End-to-end test triggered on the Mac.");
        } catch (Exception ignored) {
        }
    }

    /** Forgets the paired Mac and ends what still runs with it: the connection and mirroring. */
    public static void forgetPairedMac(Context context) {
        PairedMac.forget(context);
        ScreenCaptureService.stopMirroring();
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.connection.closeClient();
        BridgeStatus.notifyUi();
    }

    /** Called by {@link BridgeStatus}: shows a new state in the ongoing notification. */
    public static void updateNotification(LinkState state) {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.notifications.updateOngoing(state, service.connection.isRunning());
    }

    /** Called by the screens that {@link MacLaunches} opens, as soon as they are there. */
    static void onMacLaunchOpened(Intent intent) {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.launches.onScreenOpened(intent);
    }

    /** Called by {@link PhoneNotificationListener}: the user may have granted notification access just now. */
    static void onNotificationListenerConnected() {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.mediaMonitor.start();
    }

    /** Called by {@link SmsSentReceiver} for every part the radio finished sending or gave up on. */
    static void onSmsPartResult(String requestId, int resultCode) {
        BluetoothBridgeService service = activeInstance;
        if (service != null) service.smsSender.onPartResult(requestId, resultCode);
    }

    // Android service

    @Override
    public void onCreate() {
        super.onCreate();
        activeInstance = this;
        notifications.createChannels();
        connection.loadIdentity();
        mediaMonitor.start();
        clipboard.start();
        phoneStatus.start();
        IntentFilter bluetoothChanges = new IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(bluetoothStateReceiver, bluetoothChanges, Context.RECEIVER_EXPORTED);
        } else {
            registerReceiver(bluetoothStateReceiver, bluetoothChanges);
        }
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && ACTION_SEND_FILE.equals(intent.getAction()) && connection.isRunning()) {
            files.sendFile(getApplicationContext(), intent.getData());
            return START_STICKY;
        }
        // Contract of startForegroundService(): the service MUST call startForeground() before it
        // stops, even when it is about to stop at once. Ending without it makes the system crash
        // the app ("Context.startForegroundService() did not then call Service.startForeground()").
        // So the permission check comes AFTER startForeground(), and callers that lack the
        // permission never start the service at all (see Permissions.canStartBridge()).
        try {
            enterForeground();
        } catch (SecurityException e) {
            // Android 14+: the connectedDevice type needs BLUETOOTH_CONNECT granted.
            BridgeLog.add("Could not start the foreground service (permission missing): " + e.getMessage());
            BridgeStatus.set(getString(R.string.bridge_status_fg_permission_error), LinkState.PERMISSION_REQUIRED);
            stopSelf();
            return START_NOT_STICKY;
        }

        if (!Permissions.canStartBridge(this)) {
            BridgeLog.add("BLUETOOTH_CONNECT permission missing; the service could not start.");
            BridgeStatus.set(getString(R.string.bridge_status_bt_permission_missing), LinkState.PERMISSION_REQUIRED);
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
            return START_NOT_STICKY;
        }

        AppSettings.setBridgeOn(this, true);
        connection.start();
        return START_STICKY;
    }

    private void enterForeground() {
        Notification notification = notifications.buildOngoing(LinkState.WAITING);
        startForeground(BridgeNotifications.ID_ONGOING, notification,
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
    }

    @Override
    public void onDestroy() {
        connection.stop(); // first, so that closing the sockets below does not make it listen again
        phoneRinger.stop();
        ScreenCaptureService.stopMirroring();
        mediaMonitor.stop();
        connection.closeClient();
        connection.closeServer();
        clipboard.stop();
        phoneStatus.stop();
        try {
            unregisterReceiver(bluetoothStateReceiver);
        } catch (Exception ignored) {
        }
        writeExecutor.shutdownNow();
        fileExecutor.shutdownNow();
        watchdogExecutor.shutdownNow();
        ioExecutor.shutdownNow();
        if (activeInstance == this) activeInstance = null;
        BridgeStatus.setServiceStopped(this);
        BridgeLog.add("Bluetooth bridge service stopped.");
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    // Called by the parts

    /** Reader thread: the encrypted session stands and nothing has been sent over it yet. */
    public void onSessionEstablished() {
        phoneStatus.sendHello();
        mediaMonitor.pushCurrentNow();
        getMainExecutor().execute(PhoneNotificationListener::sendActiveKeys);
    }

    /** Reader thread. An exception thrown here ends the connection. */
    public void onMessage(JSONObject message) {
        router.handle(message);
    }

    /** Reader thread: the session is over, whatever the reason, and its connection is closed. */
    public void onSessionEnded() {
        files.forgetIncomingFiles();
        clipboard.onSessionEnded();
    }

    /** Any thread: the socket to the Mac was closed. */
    public void onClientClosed() {
        launches.cancelPending();
    }

    /** Reader thread: an image that was copied on the Mac is on its way. */
    public void onClipboardImageAnnounced(String transferId) {
        clipboard.expectImage(transferId);
    }

    /** File executor. */
    public void onClipboardImageReceived(String transferId, File image) throws Exception {
        clipboard.receiveImage(transferId, image);
    }
}
