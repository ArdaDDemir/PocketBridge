package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.media.AudioManager;
import android.os.SystemClock;
import android.view.KeyEvent;

import com.ardademir.pocketbridge.common.BridgeLog;

/** Media keys and volume from the Mac, applied to whatever is playing on the phone. */
public final class MediaControl {
    private final Context context;

    public MediaControl(Context context) {
        this.context = context;
    }

    public void handle(String action) {
        AudioManager audio = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
        if (audio == null) return;
        switch (action) {
            case "play_pause": pressKey(audio, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE); break;
            case "next": pressKey(audio, KeyEvent.KEYCODE_MEDIA_NEXT); break;
            case "previous": pressKey(audio, KeyEvent.KEYCODE_MEDIA_PREVIOUS); break;
            case "volume_up": audio.adjustVolume(AudioManager.ADJUST_RAISE, AudioManager.FLAG_SHOW_UI); break;
            case "volume_down": audio.adjustVolume(AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI); break;
            default:
                BridgeLog.add("Unknown media command: " + action);
                return;
        }
        BridgeLog.add("Media command applied: " + action);
    }

    private static void pressKey(AudioManager audio, int keyCode) {
        long now = SystemClock.uptimeMillis();
        audio.dispatchMediaKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0));
        audio.dispatchMediaKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_UP, keyCode, 0));
    }
}
