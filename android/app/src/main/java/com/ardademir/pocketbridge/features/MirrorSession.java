package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.MediaCodec;
import android.media.projection.MediaProjection;
import android.net.wifi.WifiManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Size;
import android.view.Display;
import android.view.Surface;
import android.view.WindowManager;

import com.ardademir.pocketbridge.common.BridgeLog;

import java.io.IOException;
import java.nio.ByteBuffer;

/**
 * One mirroring session, from the consent of the user to the end: Android's screen capture feeds a video
 * encoder ({@link MirrorEncoder}), and every frame goes out encrypted over the local Wi-Fi network
 * ({@link MirrorStream}).
 *
 * All of this happens on a thread of its own, "PocketBridge-Mirror". Only this thread frees what the session
 * holds, so nothing vanishes while it is in use; everybody else just asks for the end, see {@link #stop}.
 * The callbacks of the system run on the main thread.
 *
 * Self-healing:
 *  - Rotation / resolution change: only the encoder is rebuilt; the VirtualDisplay is resized and
 *    re-pointed at the new encoder surface (Android 14+ allows one VirtualDisplay per projection).
 *  - Wi-Fi drop: the projection stays alive and the connection is retried for up to 30 s.
 *  - Mac decoder hiccup: the Mac can request a keyframe over Bluetooth.
 *
 * The projection must never outlive a working stream: while it is active Android / One UI hide
 * notification content on the phone (screen-share protection). So the session gives up after a
 * few connections in a row that fail before any video got through.
 */
public final class MirrorSession {
    /** Connections in a row that ended before any frame was sent, after which mirroring stops. */
    private static final int MAX_FAILED_CONNECTIONS = 3;
    private static final long FRAME_TIMEOUT_US = 20_000L;
    /** How long the thread may take to finish what it is doing and to tell the Mac about the end. */
    private static final long END_TIMEOUT_MS = 1_000L;
    private static final long PREVIOUS_SESSION_TIMEOUT_MS = 3_000L;

    private final Context context;
    private final MediaProjection projection;
    private final MirrorStream stream;
    private final Runnable onEnded;
    private final DisplayManager displayManager;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final Thread thread;

    /** False as soon as the session is to end, whoever wants that. */
    private volatile boolean isWanted = true;
    private volatile boolean sizeMayHaveChanged = false;
    private volatile MediaCodec currentEncoder;
    private Size videoSize;
    private VirtualDisplay virtualDisplay;
    private int lastRotation = -1;
    private WifiManager.WifiLock wifiLock;

    private final MediaProjection.Callback projectionCallback = new MediaProjection.Callback() {
        @Override
        public void onStop() {
            if (!isWanted) return; // the answer to our own stop()
            BridgeLog.add("Screen sharing stopped from the phone.");
            stop();
        }

        @Override
        public void onCapturedContentResize(int width, int height) {
            // Android 14+ also calls this once right after the VirtualDisplay is created and after
            // every resize(); rebuilding on each call loops forever. The stream thread checks
            // whether the video size really changed (see sendFrames()).
            sizeMayHaveChanged = true;
        }
    };

    private final DisplayManager.DisplayListener displayListener = new DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int displayId) {}
        @Override public void onDisplayRemoved(int displayId) {}

        @Override
        public void onDisplayChanged(int displayId) {
            if (displayId != Display.DEFAULT_DISPLAY) return;
            int rotation = currentRotation();
            if (rotation != lastRotation) {
                lastRotation = rotation;
                sizeMayHaveChanged = true;
            }
        }
    };

    /**
     * @param previous the session that this one replaces, which has been asked to end; null if there is none
     * @param onEnded  runs on the thread of the session after its end, whatever the reason
     */
    public MirrorSession(Context context, MediaProjection projection, MirrorStream stream, MirrorSession previous,
                  Runnable onEnded) {
        this.context = context;
        this.projection = projection;
        this.stream = stream;
        this.onEnded = onEnded;
        this.displayManager = (DisplayManager) context.getSystemService(Context.DISPLAY_SERVICE);
        this.thread = new Thread(() -> run(previous), "PocketBridge-Mirror");
    }

    /** Main thread. */
    public void start() {
        projection.registerCallback(projectionCallback, mainHandler);
        lastRotation = currentRotation();
        displayManager.registerDisplayListener(displayListener, mainHandler);
        thread.start();
    }

    public boolean isWanted() {
        return isWanted;
    }

    /** Any thread. */
    public void requestKeyFrame() {
        MediaCodec encoder = currentEncoder;
        if (encoder == null) return;
        try {
            Bundle parameters = new Bundle();
            parameters.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0);
            encoder.setParameters(parameters);
        } catch (Exception ignored) {
        }
    }

    /**
     * Asks the session to end. Any thread.
     *
     * The projection ends here and now, even if the thread of the session hangs, because Android hides
     * notifications while it is active. The rest is up to the thread, which first tells the Mac that mirroring
     * is over: otherwise the Mac waits for the phone to come back. That takes a connection, so even one that is
     * still being made gets a moment. Then it is cut, because without Wi-Fi the thread can block for minutes.
     */
    public void stop() {
        if (!isWanted) return;
        isWanted = false;
        try { projection.stop(); } catch (Exception ignored) {}
        thread.interrupt(); // it may be waiting between two attempts to connect
        mainHandler.postDelayed(stream::close, END_TIMEOUT_MS);
    }

    // The thread of the session

    private void run(MirrorSession previous) {
        try {
            // The previous session may still hold a video encoder, and a phone has only a few of them.
            if (previous != null) previous.thread.join(PREVIOUS_SESSION_TIMEOUT_MS);
            acquireLowLatencyWifi();
            streamUntilStopped();
        } catch (Exception e) {
            if (isWanted) {
                BridgeLog.add("Screen stream ended: " + e.getMessage());
            }
        } finally {
            stop(); // for a session that ends on its own; it also limits the time that end() may take
            stream.end();
            release();
            onEnded.run();
        }
    }

    /** One pass for each connection to the Mac. */
    private void streamUntilStopped() throws Exception {
        boolean wasConnected = false;
        int failedConnections = 0;
        while (isWanted) {
            if (!stream.connect(() -> isWanted)) {
                if (isWanted) {
                    BridgeLog.add("Screen: could not reconnect to the Mac within "
                        + (MirrorStream.RECONNECT_WINDOW_MS / 1000) + " s; mirroring stopped.");
                }
                return;
            }
            BridgeLog.add(wasConnected
                ? "Screen mirroring reconnected."
                : "Screen mirroring started (H.264, AES-256-GCM).");
            wasConnected = true;

            useConnection();
            if (stream.framesOnThisConnection() > 0) {
                failedConnections = 0;
            } else if (isWanted && ++failedConnections >= MAX_FAILED_CONNECTIONS) {
                BridgeLog.add("Screen: the Mac does not accept the stream (" + failedConnections
                    + " attempts). Mirroring stopped; make sure the Mac and phone apps are up to date.");
                return;
            }
        }
    }

    /** Sends video until mirroring stops or the connection breaks. */
    private void useConnection() throws Exception {
        try {
            stream.sendHeader();
            while (isWanted) {
                encodeUntilResized();
            }
        } catch (IOException e) {
            if (isWanted) {
                BridgeLog.add("Screen: Wi-Fi connection dropped, reconnecting...");
            }
            releaseEncoder();
            stream.close();
        }
    }

    /** One encoder has one video size: the caller comes back with a new one after a rotation. */
    private void encodeUntilResized() throws Exception {
        sizeMayHaveChanged = false;
        videoSize = MirrorEncoder.videoSize(context);
        MediaCodec encoder = MirrorEncoder.create(videoSize);
        currentEncoder = encoder; // before it starts, so that it is released as well when it cannot
        Surface surface = encoder.createInputSurface();
        encoder.start();
        showScreenOn(surface);

        sendFrames(encoder);

        if (!isWanted) return; // telling the Mac comes first, see run()
        BridgeLog.add("Screen: orientation or size changed, adapting the stream to the new size.");
        if (virtualDisplay != null) virtualDisplay.setSurface(null);
        releaseEncoder();
    }

    private void showScreenOn(Surface surface) {
        int width = videoSize.getWidth();
        int height = videoSize.getHeight();
        int densityDpi = context.getResources().getDisplayMetrics().densityDpi;
        if (virtualDisplay == null) {
            virtualDisplay = projection.createVirtualDisplay(
                "PocketBridgeMirror", width, height, densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null);
        } else {
            virtualDisplay.resize(width, height, densityDpi);
            virtualDisplay.setSurface(surface);
        }
    }

    private void sendFrames(MediaCodec encoder) throws Exception {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        while (isWanted) {
            if (sizeMayHaveChanged) {
                if (!MirrorEncoder.videoSize(context).equals(videoSize)) return;
                sizeMayHaveChanged = false; // callback without a real change: keep this encoder
            }
            int index = encoder.dequeueOutputBuffer(info, FRAME_TIMEOUT_US);
            if (index < 0) continue;
            ByteBuffer buffer = encoder.getOutputBuffer(index);
            if (buffer != null && info.size > 0) {
                buffer.position(info.offset);
                buffer.limit(info.offset + info.size);
                byte[] frame = new byte[info.size];
                buffer.get(frame);
                stream.sendFrame(frame);
            }
            encoder.releaseOutputBuffer(index, false);
        }
    }

    private int currentRotation() {
        try {
            WindowManager windowManager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
            return windowManager != null ? windowManager.getDefaultDisplay().getRotation() : 0;
        } catch (Exception e) {
            return 0;
        }
    }

    /** Wi-Fi power save adds 50–200 ms per packet on many phones; it is off only while mirroring. */
    private void acquireLowLatencyWifi() {
        try {
            WifiManager wifiManager =
                (WifiManager) context.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
            if (wifiManager == null) return;
            wifiLock = wifiManager.createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "PocketBridge:mirror");
            wifiLock.setReferenceCounted(false);
            wifiLock.acquire();
        } catch (Exception ignored) {
            wifiLock = null;
        }
    }

    private void release() {
        if (virtualDisplay != null) {
            try { virtualDisplay.release(); } catch (Exception ignored) {}
        }
        releaseEncoder();
        try { displayManager.unregisterDisplayListener(displayListener); } catch (Exception ignored) {}
        try { projection.unregisterCallback(projectionCallback); } catch (Exception ignored) {}
        releaseWifiLock();
    }

    private void releaseEncoder() {
        MediaCodec encoder = currentEncoder;
        currentEncoder = null;
        if (encoder != null) {
            try { encoder.stop(); } catch (Exception ignored) {}
            try { encoder.release(); } catch (Exception ignored) {}
        }
    }

    private void releaseWifiLock() {
        WifiManager.WifiLock lock = wifiLock;
        wifiLock = null;
        if (lock != null) {
            try { if (lock.isHeld()) lock.release(); } catch (Exception ignored) {}
        }
    }
}
