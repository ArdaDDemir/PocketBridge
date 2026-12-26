package com.ardademir.pocketbridge.link;

import org.json.JSONObject;

import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.UUID;

/**
 * The frames of the Bluetooth connection: a big-endian u32 length, then one JSON object in UTF-8. The constants
 * have to match ProtocolConstants.swift on the Mac; docs/PROTOCOL.md describes the messages.
 */
public final class Protocol {
    static final String SERVICE_NAME = "PocketBridge";
    static final UUID SERVICE_UUID = UUID.fromString("a0a8e3e5-97e3-4ef7-b94e-2d44b8e2c6a0");
    public static final int PROTOCOL_VERSION = 4;
    static final int MAX_FRAME_SIZE = 1048576;
    public static final int FILE_CHUNK_BYTES = 32768;

    private Protocol() {}

    static void writeFrame(OutputStream out, JSONObject message) throws IOException {
        byte[] payload = message.toString().getBytes(StandardCharsets.UTF_8);
        if (payload.length > MAX_FRAME_SIZE) {
            throw new IOException("Frame exceeds max size: " + payload.length);
        }
        byte[] frame = ByteBuffer.allocate(4 + payload.length).putInt(payload.length).put(payload).array();
        synchronized (out) {
            out.write(frame);
            out.flush();
        }
    }

    static JSONObject readFrame(InputStream in) throws Exception {
        int length = ByteBuffer.wrap(readExactly(in, 4)).getInt();
        if (length <= 0 || length > MAX_FRAME_SIZE) {
            throw new IOException("Invalid frame length: " + length);
        }
        return new JSONObject(new String(readExactly(in, length), StandardCharsets.UTF_8));
    }

    private static byte[] readExactly(InputStream in, int count) throws IOException {
        byte[] bytes = new byte[count];
        int offset = 0;
        while (offset < count) {
            int read = in.read(bytes, offset, count - offset);
            if (read < 0) throw new EOFException("Stream closed");
            offset += read;
        }
        return bytes;
    }
}
