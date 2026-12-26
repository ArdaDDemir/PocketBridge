package com.ardademir.pocketbridge;

import android.Manifest;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.telephony.TelephonyManager;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.features.ContactHelper;

import org.json.JSONObject;

/**
 * Tells the Mac when the phone rings, when a call is answered and when it ends. The system leaves the
 * number out if the app may not read the call log.
 */
public class CallStateReceiver extends BroadcastReceiver {
    @SuppressWarnings("deprecation")
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !TelephonyManager.ACTION_PHONE_STATE_CHANGED.equals(intent.getAction())) return;
        String systemState = intent.getStringExtra(TelephonyManager.EXTRA_STATE);
        if (systemState == null) return;
        // An app that may read the call log gets every change twice, in any order: with and without the number.
        boolean isDuplicate = !intent.hasExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
            && Permissions.has(context, Manifest.permission.READ_CALL_LOG);
        if (isDuplicate) return;
        String state = wireNameOf(systemState);
        String number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER);
        if (number == null) number = "";
        String contactName = number.isEmpty() ? null : ContactHelper.lookupName(context, number);
        try {
            JSONObject message = new JSONObject();
            message.put("type", "call_state");
            message.put("state", state);
            message.put("number", number);
            if (contactName != null) message.put("contactName", contactName);
            BluetoothBridgeService.sendGlobal(message);
            BridgeLog.add("Call state -> " + state + (number.isEmpty() ? "" : " (" + number + ")"));
        } catch (Exception ignored) {
        }
    }

    private static String wireNameOf(String systemState) {
        if (TelephonyManager.EXTRA_STATE_RINGING.equals(systemState)) return "ringing";
        if (TelephonyManager.EXTRA_STATE_OFFHOOK.equals(systemState)) return "offhook";
        return "idle";
    }
}
