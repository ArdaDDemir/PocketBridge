package com.ardademir.pocketbridge;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.features.AppUpdater;

/**
 * Starts the bridge service:
 *  - after a reboot, if the user turned on the automatic start;
 *  - after a self-update (MY_PACKAGE_REPLACED), if the bridge was running before, so the Mac
 *    reconnects on its own. Both broadcasts are allowed to start a foreground service.
 */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        boolean shouldStart;
        if (Intent.ACTION_BOOT_COMPLETED.equals(action)) {
            shouldStart = AppSettings.startsWithPhone(context);
        } else if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            AppUpdater.cleanupAfterUpdate(context);
            shouldStart = AppSettings.isBridgeOn(context);
        } else {
            return;
        }
        if (!shouldStart) return;
        // Never start the foreground service without the permission it needs: a service started with
        // startForegroundService() that cannot reach startForeground() crashes the app.
        if (!Permissions.canStartBridge(context)) {
            BridgeLog.add("Boot: bridge not started (Bluetooth permission missing).");
            return;
        }
        try {
            context.startForegroundService(new Intent(context, BluetoothBridgeService.class));
        } catch (Exception ignored) {
            // Android may forbid it in the background; the user can still start the bridge in the app.
        }
    }
}
