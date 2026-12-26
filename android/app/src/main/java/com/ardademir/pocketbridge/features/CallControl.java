package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;
import android.telecom.TelecomManager;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;

/** Answers, ends and starts phone calls for the Mac. */
public final class CallControl {
    private final Context context;
    private final MacLaunches launches;

    public CallControl(Context context, MacLaunches launches) {
        this.context = context;
        this.launches = launches;
    }

    /** @param number only used by "dial" */
    public void handle(String action, String number) {
        TelecomManager telecom = (TelecomManager) context.getSystemService(Context.TELECOM_SERVICE);
        if (telecom == null) return;
        try {
            switch (action) {
                case "answer": answer(telecom); break;
                case "reject": end(telecom); break;
                case "dial": dial(number.trim()); break;
                default: break;
            }
        } catch (Exception e) {
            BridgeLog.add("Call command error: " + e.getMessage());
        }
    }

    @SuppressWarnings("deprecation")
    private void answer(TelecomManager telecom) {
        if (!isAllowed(Manifest.permission.ANSWER_PHONE_CALLS)) return;
        telecom.acceptRingingCall();
        BridgeLog.add("Incoming call answered.");
    }

    @SuppressWarnings("deprecation")
    private void end(TelecomManager telecom) {
        if (!isAllowed(Manifest.permission.ANSWER_PHONE_CALLS)) return;
        telecom.endCall();
        BridgeLog.add("Call rejected / ended.");
    }

    /**
     * The phone is most likely in a pocket with this app in the background, hence through
     * {@link MacLaunches}: Android may only allow the call after a notification tap.
     */
    private void dial(String number) {
        if (number.isEmpty() || !isAllowed(Manifest.permission.CALL_PHONE)) return;
        launches.dial(number);
    }

    private boolean isAllowed(String permission) {
        if (Permissions.has(context, permission)) return true;
        BridgeLog.add("Permission missing: " + permission);
        return false;
    }
}
