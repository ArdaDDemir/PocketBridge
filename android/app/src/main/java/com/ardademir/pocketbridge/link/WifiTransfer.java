package com.ardademir.pocketbridge.link;

import android.util.Base64;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.concurrent.Callable;

import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Files over the local Wi-Fi network. The Mac opens a TCP server for a single transfer and sends its
 * address and a one-time 256-bit key through the encrypted Bluetooth session; the phone connects.
 *
 * Stream format, the same as in WifiTransfer.swift on the Mac: frames of [u32 length][ciphertext and
 * 16-byte tag] with up to 64 KB of the file in each, then a length of 0 as the end marker.
 * AES-256-GCM; the nonce is "WFT\0" plus the number of the frame, counted from 1. Only one frame is
 * in memory at a time, so a file may be of any size.
 *
 * All methods block. {@link WifiNetwork} has the socket for them. The JVM tests compile this file with nothing
 * but E2EECrypto and IdentityStore, so it cannot use other classes of the app.
 */
public final class WifiTransfer {
    private static final int CHUNK_BYTES = 65_536;
    private static final int MIN_FRAME_BYTES = 16;
    private static final int MAX_FRAME_BYTES = CHUNK_BYTES + 64;
    private static final int CONNECT_TIMEOUT_MS = 5_000;
    private static final int READ_TIMEOUT_MS = 30_000;
    private static final byte[] NONCE_PREFIX = { 'W', 'F', 'T', 0x00 };

    private WifiTransfer() {}

    /**
     * Fetches a file from the Mac.
     *
     * @param socket   a new one; it is closed at the end
     * @param target   opens the destination; only called once the Mac has answered
     * @param maxBytes larger files are refused with an exception
     * @return the size of the file
     */
    public static long download(Socket socket, String host, int port, SecretKeySpec key,
                                Callable<OutputStream> target, long maxBytes) throws Exception {
        try (socket) {
            connect(socket, host, port);
            DataInputStream in = new DataInputStream(socket.getInputStream());
            long total = 0;
            try (OutputStream out = target.call()) {
                if (out == null) throw new IllegalStateException("Could not open the target file");
                byte[] chunk;
                for (long number = 1; (chunk = readChunk(in, key, number)) != null; number++) {
                    total += chunk.length;
                    if (total > maxBytes) throw new SecurityException("File size limit exceeded");
                    out.write(chunk);
                }
                out.flush();
            }
            return total;
        }
    }

    /** Fetches a file only to check the connection. @return its SHA-256 */
    public static String downloadAndHash(Socket socket, String host, int port, String keyBase64) throws Exception {
        SecretKeySpec key = decodeKey(keyBase64);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        try (socket) {
            connect(socket, host, port);
            DataInputStream in = new DataInputStream(socket.getInputStream());
            byte[] chunk;
            for (long number = 1; (chunk = readChunk(in, key, number)) != null; number++) digest.update(chunk);
        }
        return E2EECrypto.toHex(digest.digest());
    }

    /** Sends a file to the Mac. @return its SHA-256 */
    public static String uploadStream(InputStream input, Socket socket, String host, int port, String keyBase64)
            throws Exception {
        SecretKeySpec key = decodeKey(keyBase64);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        try (socket) {
            connect(socket, host, port);
            DataOutputStream out = new DataOutputStream(socket.getOutputStream());
            byte[] buffer = new byte[CHUNK_BYTES];
            int read;
            for (long number = 1; (read = input.read(buffer)) > 0; number++) {
                digest.update(buffer, 0, read);
                byte[] frame = cipher(Cipher.ENCRYPT_MODE, key, number).doFinal(buffer, 0, read);
                out.writeInt(frame.length);
                out.write(frame);
            }
            out.writeInt(0); // end marker
            out.flush();
        }
        return E2EECrypto.toHex(digest.digest());
    }

    private static void connect(Socket socket, String host, int port) throws IOException {
        socket.connect(new InetSocketAddress(host, port), CONNECT_TIMEOUT_MS);
        socket.setSoTimeout(READ_TIMEOUT_MS);
    }

    /** @return the next piece of the file, or null at the end marker */
    private static byte[] readChunk(DataInputStream in, SecretKeySpec key, long number) throws Exception {
        int frameBytes;
        try {
            frameBytes = in.readInt();
        } catch (EOFException e) {
            throw new EOFException("Connection closed before the EOF marker");
        }
        if (frameBytes == 0) return null;
        if (frameBytes < MIN_FRAME_BYTES || frameBytes > MAX_FRAME_BYTES) {
            throw new SecurityException("Invalid Wi-Fi frame size: " + frameBytes);
        }
        byte[] frame = new byte[frameBytes];
        in.readFully(frame);
        return cipher(Cipher.DECRYPT_MODE, key, number).doFinal(frame);
    }

    public static SecretKeySpec decodeKey(String keyBase64) {
        return new SecretKeySpec(Base64.decode(keyBase64, Base64.DEFAULT), "AES");
    }

    private static Cipher cipher(int mode, SecretKeySpec key, long number) throws GeneralSecurityException {
        byte[] nonce = ByteBuffer.allocate(12).put(NONCE_PREFIX).putLong(number).array();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        return cipher;
    }
}
