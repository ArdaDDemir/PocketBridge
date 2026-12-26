package com.ardademir.pocketbridge;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.provider.Telephony;
import android.telephony.SmsMessage;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.features.ContactHelper;

import org.json.JSONObject;

/** Forwards every incoming SMS to the Mac, so that it is in the conversation at once. */
public class SmsReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Telephony.Sms.Intents.SMS_RECEIVED_ACTION.equals(intent.getAction())) return;
        SmsMessage[] parts = Telephony.Sms.Intents.getMessagesFromIntent(intent);
        if (parts == null || parts.length == 0) return;

        // A long SMS arrives in several parts; the first one decides about sender and time.
        String address = null;
        long timestampMs = System.currentTimeMillis();
        StringBuilder body = new StringBuilder();
        for (SmsMessage part : parts) {
            if (part == null) continue;
            if (address == null) {
                address = part.getDisplayOriginatingAddress();
                timestampMs = part.getTimestampMillis();
            }
            if (part.getMessageBody() != null) body.append(part.getMessageBody());
        }
        boolean hasSender = address != null && !address.trim().isEmpty();
        String contactName = ContactHelper.lookupName(context, address);
        try {
            JSONObject message = new JSONObject();
            message.put("type", "sms_received");
            // Without this field, the Mac writes "Unknown" in its own language.
            if (hasSender) message.put("address", address);
            if (contactName != null) message.put("contactName", contactName);
            message.put("body", body.toString());
            message.put("timestamp", timestampMs);
            // The notification of the messages app will follow on its own way, so the Mac shows none for this one.
            if (PhoneNotificationListener.getInstance() != null) message.put("announced", true);
            BluetoothBridgeService.sendGlobal(message);
            String sender = contactName != null ? contactName : address;
            BridgeLog.add("Incoming SMS forwarded to the Mac (" + (hasSender ? sender : "unknown sender") + ")");
        } catch (Exception ignored) {
        }
    }
}
