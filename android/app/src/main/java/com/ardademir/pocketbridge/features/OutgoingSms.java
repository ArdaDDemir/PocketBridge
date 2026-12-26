package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.telephony.SmsManager;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.SmsSentReceiver;
import com.ardademir.pocketbridge.common.Permissions;

import java.util.ArrayList;

/** One SMS from the Mac, divided into parts and ready for the radio, or the reason why it cannot be sent. */
public final class OutgoingSms {
    private final SmsManager manager;
    private final String address;
    private final ArrayList<String> parts;
    private final ArrayList<PendingIntent> sentIntents;
    /** Why it cannot be sent, in the user's language; null when ready. */
    final String error;
    /** The same in English, for the event log. */
    final String errorForLog;

    private OutgoingSms(String error, String errorForLog) {
        this.manager = null;
        this.address = null;
        this.parts = null;
        this.sentIntents = null;
        this.error = error;
        this.errorForLog = errorForLog;
    }

    private OutgoingSms(SmsManager manager, String address, ArrayList<String> parts,
                        ArrayList<PendingIntent> sentIntents) {
        this.manager = manager;
        this.address = address;
        this.parts = parts;
        this.sentIntents = sentIntents;
        this.error = null;
        this.errorForLog = null;
    }

    /** Checks the preconditions and divides the message; nothing goes to the radio yet. */
    static OutgoingSms prepare(Context context, String address, String body, String requestId) {
        if (!Permissions.has(context, Manifest.permission.SEND_SMS)) {
            return new OutgoingSms(context.getString(R.string.sms_err_no_permission), "SEND_SMS permission missing");
        }
        if (address == null || address.trim().isEmpty() || body == null || body.isEmpty()) {
            return new OutgoingSms(context.getString(R.string.sms_err_empty), "no number or no text");
        }
        try {
            SmsManager manager = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
                ? context.getSystemService(SmsManager.class)
                : SmsManager.getDefault();
            if (manager == null) {
                return new OutgoingSms(context.getString(R.string.sms_err_no_manager), "no SmsManager");
            }
            ArrayList<String> parts = manager.divideMessage(body);
            ArrayList<PendingIntent> sentIntents = new ArrayList<>();
            for (int i = 0; i < parts.size(); i++) {
                sentIntents.add(sentIntent(context, requestId, i));
            }
            return new OutgoingSms(manager, address.trim(), parts, sentIntents);
        } catch (Exception e) {
            return new OutgoingSms(reasonOf(e), reasonOf(e));
        }
    }

    /** Broadcast with which the radio reports one part to {@link SmsSentReceiver}. */
    private static PendingIntent sentIntent(Context context, String requestId, int partIndex) {
        Intent intent = new Intent(context, SmsSentReceiver.class)
            .setAction(SmsSentReceiver.ACTION_SENT)
            // Distinct data keeps the pending intents of different messages and parts apart.
            .setData(Uri.parse("pocketbridge://sms-sent/" + requestId + "/" + partIndex))
            .putExtra(SmsSentReceiver.EXTRA_REQUEST_ID, requestId);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            flags |= PendingIntent.FLAG_MUTABLE; // the system fills in the result
        }
        return PendingIntent.getBroadcast(context, 0, intent, flags);
    }

    int partCount() {
        return parts.size();
    }

    /**
     * Submits the parts and asks the radio for a verdict on each. Android itself writes the message to the
     * phone's SMS database, so it also shows in the phone's messages app.
     *
     * @return why it was refused, or null once queued. The caller must be tracking the parts
     *         before calling this: the radio can answer before it returns.
     */
    String submit() {
        try {
            if (parts.size() > 1) {
                manager.sendMultipartTextMessage(address, null, parts, sentIntents, null);
            } else {
                manager.sendTextMessage(address, null, parts.get(0), sentIntents.get(0), null);
            }
            return null;
        } catch (Exception e) {
            return reasonOf(e);
        }
    }

    private static String reasonOf(Exception e) {
        return e.getMessage() != null ? e.getMessage() : e.getClass().getSimpleName();
    }
}
