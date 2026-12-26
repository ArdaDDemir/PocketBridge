package com.ardademir.pocketbridge;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import com.ardademir.pocketbridge.features.AppUpdater;

/** Receives PackageInstaller session results for self-updates. */
public class UpdateStatusReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent != null && AppUpdater.ACTION_STATUS.equals(intent.getAction())) {
            AppUpdater.onInstallStatus(context, intent);
        }
    }
}
