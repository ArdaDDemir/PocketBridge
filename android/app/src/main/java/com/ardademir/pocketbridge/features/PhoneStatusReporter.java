package com.ardademir.pocketbridge.features;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.link.MacConnection;
import com.ardademir.pocketbridge.link.Protocol;
import com.ardademir.pocketbridge.link.WifiNetwork;

import org.json.JSONObject;

/**
 * Tells the Mac about the phone itself: its name and version at the start of a session, then its
 * battery and Wi-Fi whenever they change.
 *
 * Changes are noticed on the main thread. The messages at the start of a session are sent from the
 * reader thread, hence the volatile fields.
 */
public final class PhoneStatusReporter {
    /** Gives DHCP and the routes a moment before the Mac tries to reach the phone. */
    private static final long WIFI_AVAILABLE_DELAY_MS = 3_000L;
    private static final long WIFI_LOST_DELAY_MS = 500L;

    private final Context context;
    private final MacConnection connection;
    private final PhoneRinger phoneRinger;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private ConnectivityManager.NetworkCallback wifiCallback;

    private volatile boolean isOnWifi = false;
    /** Negative until Android has reported the battery for the first time. */
    private volatile int batteryPercent = -1;
    private volatile boolean isCharging = false;

    private final BroadcastReceiver batteryReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context receiverContext, Intent intent) {
            onBatteryChanged(intent);
        }
    };

    public PhoneStatusReporter(Context context, MacConnection connection, PhoneRinger phoneRinger) {
        this.context = context;
        this.connection = connection;
        this.phoneRinger = phoneRinger;
    }

    public void start() {
        registerWifiCallback();
        IntentFilter batteryChanges = new IntentFilter(Intent.ACTION_BATTERY_CHANGED);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(batteryReceiver, batteryChanges, Context.RECEIVER_NOT_EXPORTED);
        } else {
            context.registerReceiver(batteryReceiver, batteryChanges);
        }
    }

    public void stop() {
        try {
            context.unregisterReceiver(batteryReceiver);
        } catch (Exception ignored) {
        }
        unregisterWifiCallback();
    }

    // Start of a session

    public void sendHello() {
        try {
            JSONObject hello = new JSONObject();
            hello.put("type", "hello");
            hello.put("deviceName", Build.MANUFACTURER + " " + Build.MODEL);
            hello.put("platform", "android");
            hello.put("protocolVersion", Protocol.PROTOCOL_VERSION);
            hello.put("appVersion", AppUpdater.currentVersionCode(context));
            isOnWifi = WifiNetwork.current(context) != null;
            hello.put("onWifi", isOnWifi);
            if (batteryPercent >= 0) {
                hello.put("battery", batteryPercent);
                hello.put("charging", isCharging);
            }
            hello.put("ringing", phoneRinger.isRinging());
            connection.send(hello);
        } catch (Exception ignored) {
        }
    }

    // Battery

    private void sendBattery() {
        try {
            JSONObject status = new JSONObject();
            status.put("type", "status");
            status.put("battery", batteryPercent);
            status.put("charging", isCharging);
            connection.send(status);
        } catch (Exception ignored) {
        }
    }

    private void onBatteryChanged(Intent intent) {
        int level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
        int scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
        int status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1);
        if (level < 0 || scale <= 0) return;
        int newPercent = Math.round((level * 100f) / scale);
        boolean isNowCharging = status == BatteryManager.BATTERY_STATUS_CHARGING
            || status == BatteryManager.BATTERY_STATUS_FULL;
        // Android also reports changes of temperature and voltage, which the Mac does not show.
        if (newPercent == batteryPercent && isNowCharging == isCharging) return;
        batteryPercent = newPercent;
        isCharging = isNowCharging;
        sendBattery();
    }

    /** For the self test: "80%", or "?" if unknown. */
    String batteryText() {
        return batteryPercent >= 0 ? batteryPercent + "%" : "?";
    }

    // Wi-Fi

    private void registerWifiCallback() {
        try {
            ConnectivityManager manager = connectivityManager();
            if (manager == null) return;
            NetworkRequest wifi = new NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .build();
            wifiCallback = new ConnectivityManager.NetworkCallback() {
                @Override
                public void onAvailable(Network network) {
                    mainHandler.postDelayed(() -> onWifiMaybeChanged(), WIFI_AVAILABLE_DELAY_MS);
                }

                @Override
                public void onLost(Network network) {
                    mainHandler.postDelayed(() -> onWifiMaybeChanged(), WIFI_LOST_DELAY_MS);
                }
            };
            manager.registerNetworkCallback(wifi, wifiCallback, mainHandler);
        } catch (Exception e) {
            wifiCallback = null;
        }
    }

    private void unregisterWifiCallback() {
        if (wifiCallback == null) return;
        try {
            ConnectivityManager manager = connectivityManager();
            if (manager != null) manager.unregisterNetworkCallback(wifiCallback);
        } catch (Exception ignored) {
        }
        wifiCallback = null;
    }

    /** Lets the Mac send a pending app update as soon as the phone is on Wi-Fi. */
    private void onWifiMaybeChanged() {
        boolean isNowOnWifi = WifiNetwork.current(context) != null;
        if (isNowOnWifi == isOnWifi) return;
        isOnWifi = isNowOnWifi;
        try {
            JSONObject status = new JSONObject();
            status.put("type", "status");
            status.put("onWifi", isNowOnWifi);
            connection.send(status);
        } catch (Exception ignored) {
        }
    }

    private ConnectivityManager connectivityManager() {
        return (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
    }
}
