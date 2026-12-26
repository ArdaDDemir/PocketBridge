package com.ardademir.pocketbridge;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import com.ardademir.pocketbridge.features.OutgoingSms;

/**
 * Receives the radio's verdict for one part of an SMS that was sent from the Mac. The pending
 * intent is created in {@link OutgoingSms}; the system fills in the result code.
 */
public class SmsSentReceiver extends BroadcastReceiver {
    public static final String ACTION_SENT = "com.ardademir.pocketbridge.SMS_SENT";
    public static final String EXTRA_REQUEST_ID = "requestId";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !ACTION_SENT.equals(intent.getAction())) return;
        String requestId = intent.getStringExtra(EXTRA_REQUEST_ID);
        if (requestId == null || requestId.isEmpty()) return;
        BluetoothBridgeService.onSmsPartResult(requestId, getResultCode());
    }
}
