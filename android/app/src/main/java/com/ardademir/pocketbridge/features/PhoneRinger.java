package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.Ringtone;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.link.MacConnection;

import org.json.JSONException;
import org.json.JSONObject;

/** "Find my phone": plays the alarm sound until the Mac or a tap on the phone stops it. */
public final class PhoneRinger {
    private final Context context;
    private final MacConnection connection;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    /** Main thread only. */
    private Ringtone ringtone;
    private volatile boolean isRinging = false;

    public PhoneRinger(Context context, MacConnection connection) {
        this.context = context;
        this.connection = connection;
    }

    public boolean isRinging() {
        return isRinging;
    }

    public void start() {
        mainHandler.post(() -> {
            silence(); // the Mac may ask twice
            isRinging = play();
            if (isRinging) BridgeLog.add("Find phone: ringing!");
            reportState();
        });
    }

    public void stop() {
        mainHandler.post(() -> {
            silence();
            if (isRinging) BridgeLog.add("Find phone: stopped.");
            isRinging = false;
            reportState();
        });
    }

    /** Both devices show a button to stop the ringing. It may have been stopped on the other one, or never begun. */
    private void reportState() {
        BridgeStatus.notifyUi();
        try {
            JSONObject status = new JSONObject();
            status.put("type", "status");
            status.put("ringing", isRinging);
            connection.send(status);
        } catch (JSONException ignored) {
        }
    }

    private boolean play() {
        try {
            Uri sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
            if (sound == null) sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE);
            ringtone = RingtoneManager.getRingtone(context, sound);
            if (ringtone == null) return false;
            ringtone.setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build());
            ringtone.setLooping(true);
            ringtone.play();
            return true;
        } catch (Exception e) {
            BridgeLog.add("Ring error: " + e.getMessage());
            return false;
        }
    }

    private void silence() {
        if (ringtone == null) return;
        try {
            ringtone.stop();
        } catch (Exception ignored) {
        }
        ringtone = null;
    }
}
