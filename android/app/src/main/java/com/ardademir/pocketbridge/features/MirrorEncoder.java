package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.os.Build;
import android.util.DisplayMetrics;
import android.util.Size;
import android.view.WindowManager;

import java.io.IOException;

/** How the mirrored screen is encoded: the size of the video and the H.264 settings. */
final class MirrorEncoder {
    private static final int MIN_SCREEN_SIDE = 360;
    private static final float MAX_SHORT_SIDE = 720f;
    private static final int BIT_RATE = 6_000_000;
    private static final int FRAME_RATE = 60;
    private static final int KEY_FRAME_INTERVAL_SECONDS = 3;

    private MirrorEncoder() {}

    /** A configured encoder that takes its pictures from a surface. The caller starts and releases it. */
    static MediaCodec create(Size videoSize) throws IOException {
        MediaCodec encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
        try {
            configure(encoder, videoSize);
            return encoder;
        } catch (RuntimeException e) {
            encoder.release(); // the caller does not get it, and a phone has only a few encoders
            throw e;
        }
    }

    private static void configure(MediaCodec encoder, Size videoSize) {
        try {
            encoder.configure(lowLatencyFormat(videoSize), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        } catch (Exception e) {
            // Some encoders refuse the low-latency settings.
            encoder.reset();
            encoder.configure(basicFormat(videoSize), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        }
    }

    /**
     * The size of the screen as it is held now, scaled so that the short side has at most 720 pixels
     * and rounded up to whole macroblocks of 16 pixels.
     */
    static Size videoSize(Context context) {
        DisplayMetrics screen = new DisplayMetrics();
        WindowManager windowManager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
        if (windowManager != null) {
            windowManager.getDefaultDisplay().getRealMetrics(screen);
        } else {
            screen = context.getResources().getDisplayMetrics();
        }
        int width = Math.max(MIN_SCREEN_SIDE, screen.widthPixels);
        int height = Math.max(MIN_SCREEN_SIDE, screen.heightPixels);
        float scale = Math.min(1.0f, MAX_SHORT_SIDE / Math.min(width, height));
        return new Size(toMacroblocks(width * scale), toMacroblocks(height * scale));
    }

    private static int toMacroblocks(float pixels) {
        return ((Math.round(pixels) + 15) / 16) * 16;
    }

    /**
     * No B-frames (they force the decoder to buffer and reorder), realtime priority, constant bit rate
     * and at most 60 frames per second. The virtual display only produces a frame when the screen
     * changes, so an idle screen costs almost nothing.
     */
    private static MediaFormat lowLatencyFormat(Size videoSize) {
        MediaFormat format = basicFormat(videoSize);
        format.setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline);
        format.setInteger(MediaFormat.KEY_LEVEL, MediaCodecInfo.CodecProfileLevel.AVCLevel41);
        format.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0);
        format.setInteger(MediaFormat.KEY_PRIORITY, 0);
        format.setInteger(MediaFormat.KEY_LATENCY, 1);
        format.setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1);
        }
        return format;
    }

    private static MediaFormat basicFormat(Size videoSize) {
        MediaFormat format = MediaFormat.createVideoFormat(
            MediaFormat.MIMETYPE_VIDEO_AVC, videoSize.getWidth(), videoSize.getHeight());
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
        format.setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE);
        format.setInteger(MediaFormat.KEY_FRAME_RATE, FRAME_RATE);
        // TCP loses nothing: a keyframe is only needed at the start and when the Mac asks for one.
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, KEY_FRAME_INTERVAL_SECONDS);
        return format;
    }
}
