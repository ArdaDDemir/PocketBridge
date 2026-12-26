package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import android.util.Base64;

import com.ardademir.pocketbridge.link.WifiNetwork;

import java.io.BufferedOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;
import java.util.function.BooleanSupplier;

import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * The encrypted video stream to the Mac (ScreenMirrorReceiver.swift) over the local Wi-Fi network. One
 * object serves one mirroring session and survives lost connections: {@link #connect} opens the next one.
 *
 * Format, for every connection: the 12-byte header "MIR2" and the number of the next frame as a u64,
 * then frames of [u32 length][ciphertext and 16-byte tag]; a length of 0 ends the stream. AES-256-GCM;
 * the nonce is "MIR\0" plus the number of the frame. The numbers go on after a reconnect, so a nonce is
 * never used twice with the key of the session.
 *
 * Used by the thread that streams; only {@link #close} may be called from any thread.
 */
public final class MirrorStream {
    /** How long a lost connection is retried. */
    static final long RECONNECT_WINDOW_MS = 30_000L;

    private static final byte[] HEADER_MAGIC = { 'M', 'I', 'R', '2' };
    private static final byte[] NONCE_PREFIX = { 'M', 'I', 'R', 0x00 };
    private static final int CONNECT_TIMEOUT_MS = 4_000;
    /** After this time without an answer the Mac counts as gone. */
    private static final int SILENCE_TIMEOUT_MS = 15_000;
    /** Linux: seconds without data after which the connection is probed. Android has no name for it. */
    private static final int TCP_KEEPIDLE = 4;
    private static final long FIRST_RETRY_DELAY_MS = 500L;
    private static final long MAX_RETRY_DELAY_MS = 4_000L;
    private static final int SOCKET_BUFFER_BYTES = 128 * 1024;
    private static final int OUTPUT_BUFFER_BYTES = 256 * 1024;
    private static final int IPTOS_LOWDELAY = 0x10;

    private final Context context;
    private final String host;
    private final int port;
    private final SecretKeySpec key;
    private final Cipher cipher;

    private volatile Socket socket;
    private OutputStream out;
    private long lastFrameNumber = 0;
    private long framesOnThisConnection = 0;

    public MirrorStream(Context context, String host, int port, String keyBase64) throws GeneralSecurityException {
        this.context = context;
        this.host = host;
        this.port = port;
        this.key = new SecretKeySpec(Base64.decode(keyBase64, Base64.DEFAULT), "AES");
        this.cipher = Cipher.getInstance("AES/GCM/NoPadding");
    }

    /**
     * Connects to the Mac and keeps trying for {@link #RECONNECT_WINDOW_MS}, as long as {@code isWanted}.
     *
     * @return false if there is no connection in the end
     */
    boolean connect(BooleanSupplier isWanted) throws IOException {
        Socket connected = connectWithRetry(isWanted);
        if (connected == null) return false;
        framesOnThisConnection = 0;
        out = new BufferedOutputStream(connected.getOutputStream(), OUTPUT_BUFFER_BYTES);
        return true;
    }

    private Socket connectWithRetry(BooleanSupplier isWanted) {
        long deadline = SystemClock.elapsedRealtime() + RECONNECT_WINDOW_MS;
        long retryDelayMs = FIRST_RETRY_DELAY_MS;
        while (isWanted.getAsBoolean() && SystemClock.elapsedRealtime() < deadline) {
            try {
                return openSocket();
            } catch (Exception e) {
                close();
                try { Thread.sleep(retryDelayMs); } catch (InterruptedException interrupted) { return null; }
                retryDelayMs = Math.min(retryDelayMs * 2, MAX_RETRY_DELAY_MS);
            }
        }
        return null;
    }

    private Socket openSocket() throws IOException {
        Socket candidate = WifiNetwork.newSocket(context, host);
        socket = candidate; // before it is connected, so that close() can also end the attempt
        candidate.setTcpNoDelay(true);
        // Small send buffer: frames must not pile up in the kernel when Wi-Fi slows down.
        candidate.setSendBufferSize(SOCKET_BUFFER_BYTES);
        candidate.setTrafficClass(IPTOS_LOWDELAY);
        candidate.connect(new InetSocketAddress(host, port), CONNECT_TIMEOUT_MS);
        limitSilence(candidate);
        return candidate;
    }

    /**
     * A Mac that goes to sleep does not close the connection. Without a limit a write to it would block for
     * about 15 minutes, and with a still screen, when nothing is written, nobody would ever notice.
     */
    private static void limitSilence(Socket connected) throws IOException {
        connected.setKeepAlive(true);
        try (ParcelFileDescriptor descriptor = ParcelFileDescriptor.fromSocket(connected)) {
            Os.setsockoptInt(descriptor.getFileDescriptor(), OsConstants.IPPROTO_TCP, TCP_KEEPIDLE,
                SILENCE_TIMEOUT_MS / 1000);
            Os.setsockoptInt(descriptor.getFileDescriptor(), OsConstants.IPPROTO_TCP, OsConstants.TCP_USER_TIMEOUT,
                SILENCE_TIMEOUT_MS);
        } catch (ErrnoException e) {
            throw new IOException(e);
        }
    }

    /** The first thing on every connection. The Mac refuses a frame number it has seen before. */
    void sendHeader() throws IOException {
        out.write(ByteBuffer.allocate(12).put(HEADER_MAGIC).putLong(lastFrameNumber + 1).array());
        out.flush();
    }

    void sendFrame(byte[] frame) throws IOException, GeneralSecurityException {
        lastFrameNumber++;
        byte[] nonce = ByteBuffer.allocate(12).put(NONCE_PREFIX).putLong(lastFrameNumber).array();
        cipher.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(128, nonce));
        byte[] sealed = cipher.doFinal(frame);
        out.write(ByteBuffer.allocate(4).putInt(sealed.length).array());
        out.write(sealed);
        out.flush(); // one TCP send per frame
        framesOnThisConnection++;
    }

    /**
     * Tells the Mac that mirroring is over, so that it does not wait for a reconnect, and closes the
     * connection. Without a connection there is nobody to tell.
     */
    void end() {
        if (socket == null) return;
        try {
            out.write(new byte[4]);
            out.flush();
        } catch (Exception ignored) {
        }
        close();
    }

    long framesOnThisConnection() {
        return framesOnThisConnection;
    }

    /** Closes the current connection, if there is one. */
    void close() {
        Socket current = socket;
        socket = null;
        if (current != null) {
            try { current.close(); } catch (Exception ignored) {}
        }
    }
}
