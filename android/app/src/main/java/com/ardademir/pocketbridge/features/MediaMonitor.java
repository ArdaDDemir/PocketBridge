package com.ardademir.pocketbridge.features;

import android.content.ComponentName;
import android.content.Context;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.PhoneNotificationListener;

import org.json.JSONObject;

import java.util.List;

/**
 * Tells the Mac what is playing on the phone: title, artist, the app, and whether it is paused. Android
 * tells this only to an app with notification access. Everything runs on the main thread.
 */
public final class MediaMonitor {
    private final Context context;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private MediaSessionManager manager;
    private MediaController activeController;
    /** What the Mac knows. Players report many changes that make no difference to it. */
    private String lastSentState = "";

    private final MediaController.Callback controllerCallback = new MediaController.Callback() {
        @Override
        public void onMetadataChanged(MediaMetadata metadata) {
            sendIfChanged();
        }

        @Override
        public void onPlaybackStateChanged(PlaybackState state) {
            sendIfChanged();
        }
    };

    private final MediaSessionManager.OnActiveSessionsChangedListener sessionsListener = controllers -> {
        follow(controllers);
        sendIfChanged();
    };

    public MediaMonitor(Context context) {
        this.context = context;
    }

    /** Does nothing without notification access; called again when {@link PhoneNotificationListener} gets it. */
    public void start() {
        mainHandler.post(() -> {
            try {
                manager = (MediaSessionManager) context.getSystemService(Context.MEDIA_SESSION_SERVICE);
                if (manager == null) return;
                ComponentName listener = new ComponentName(context, PhoneNotificationListener.class);
                List<MediaController> controllers = manager.getActiveSessions(listener);
                // When the user takes the access away, Android stops calling the listener but still counts it as
                // added, and would ignore it here. So it is removed first.
                manager.removeOnActiveSessionsChangedListener(sessionsListener);
                manager.addOnActiveSessionsChangedListener(sessionsListener, listener, mainHandler);
                follow(controllers);
                sendIfChanged();
            } catch (Exception ignored) {
                // A SecurityException means that the user has not granted notification access.
            }
        });
    }

    public void stop() {
        mainHandler.post(() -> {
            try {
                if (activeController != null) {
                    activeController.unregisterCallback(controllerCallback);
                    activeController = null;
                }
                if (manager != null) {
                    manager.removeOnActiveSessionsChangedListener(sessionsListener);
                }
            } catch (Exception ignored) {
            }
        });
    }

    /** For a new session: the Mac knows nothing yet. */
    public void pushCurrentNow() {
        mainHandler.post(() -> {
            lastSentState = "";
            sendIfChanged();
        });
    }

    /** Listens to the app that is playing, or else to the first one: the system lists the most important first. */
    private void follow(List<MediaController> controllers) {
        if (activeController != null) {
            try { activeController.unregisterCallback(controllerCallback); } catch (Exception ignored) {}
            activeController = null;
        }
        if (controllers == null || controllers.isEmpty()) return;
        activeController = controllers.get(0);
        for (MediaController controller : controllers) {
            if (isPlaying(controller)) {
                activeController = controller;
                break;
            }
        }
        try {
            activeController.registerCallback(controllerCallback, mainHandler);
        } catch (Exception ignored) {
        }
    }

    private void sendIfChanged() {
        String title = "";
        String artist = "";
        String packageName = "";
        boolean isPlaying = false;
        if (activeController != null) {
            MediaMetadata metadata = activeController.getMetadata();
            if (metadata != null) {
                title = trimmed(metadata.getString(MediaMetadata.METADATA_KEY_TITLE));
                String trackArtist = metadata.getString(MediaMetadata.METADATA_KEY_ARTIST);
                artist = trimmed(trackArtist == null || trackArtist.isEmpty()
                    ? metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST) : trackArtist);
            }
            isPlaying = isPlaying(activeController);
            packageName = trimmed(activeController.getPackageName());
        }

        String state = title + "|" + artist + "|" + isPlaying + "|" + packageName;
        if (state.equals(lastSentState)) return;
        lastSentState = state;
        try {
            JSONObject message = new JSONObject();
            message.put("type", "media_state");
            message.put("title", title);
            message.put("artist", artist);
            message.put("packageName", packageName);
            message.put("playing", isPlaying);
            BluetoothBridgeService.sendGlobal(message);
        } catch (Exception ignored) {
        }
    }

    private static boolean isPlaying(MediaController controller) {
        PlaybackState state = controller.getPlaybackState();
        return state != null && state.getState() == PlaybackState.STATE_PLAYING;
    }

    private static String trimmed(String text) {
        return text == null ? "" : text.trim();
    }
}
