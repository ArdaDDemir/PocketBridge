package com.ardademir.pocketbridge.features;

import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * Makes a message list small enough for one encrypted frame. Free of Android classes, so that a plain
 * JVM test can compile this very file.
 */
final class SmsFrameBudget {
    /**
     * Inner size limit of one list answer. It travels inside a single encrypted envelope: base64 of
     * the ciphertext plus JSON overhead, which must stay under Protocol.MAX_FRAME_SIZE (1 MiB).
     * Without it a mailbox with a handful of photo messages made the answer oversize, the phone
     * dropped it, and the Mac showed an empty SMS list.
     */
    static final int MAX_LIST_BYTES = 600 * 1024;

    private SmsFrameBudget() {}

    /** Newest first and within the limit: MMS previews go first, then the oldest messages. */
    static JSONArray fit(JSONArray items) {
        List<JSONObject> messages = newestFirst(items);
        int[] sizes = new int[messages.size()];
        int total = 2; // the brackets of the array
        for (int i = 0; i < sizes.length; i++) {
            sizes[i] = serializedSize(messages.get(i));
            total += sizes[i] + 1; // and one comma each
        }
        // The previews of the least recent messages are the cheapest to drop.
        for (int i = sizes.length - 1; i >= 0 && total > MAX_LIST_BYTES; i--) {
            JSONObject message = messages.get(i);
            if (!message.has("imageBase64")) continue;
            omitPreview(message);
            total -= sizes[i];
            sizes[i] = serializedSize(message);
            total += sizes[i];
        }
        while (total > MAX_LIST_BYTES && !messages.isEmpty()) {
            int oldest = messages.size() - 1;
            total -= sizes[oldest] + 1;
            messages.remove(oldest);
        }
        JSONArray fitting = new JSONArray();
        for (JSONObject message : messages) fitting.put(message);
        return fitting;
    }

    /**
     * Sorts the list as a whole: SMS and MMS arrive as two separately sorted lists, and the end of
     * that concatenation is not the oldest message.
     */
    private static List<JSONObject> newestFirst(JSONArray items) {
        List<JSONObject> messages = new ArrayList<>(items.length());
        for (int i = 0; i < items.length(); i++) {
            JSONObject item = items.optJSONObject(i);
            if (item != null) messages.add(item);
        }
        messages.sort((a, b) -> Long.compare(b.optLong("timestamp", 0L), a.optLong("timestamp", 0L)));
        return messages;
    }

    private static void omitPreview(JSONObject message) {
        message.remove("imageBase64");
        try {
            message.put("imageOmitted", true);
        } catch (Exception ignored) {
        }
    }

    /** The bytes a message adds to the list: org.json escapes "/" as "\/", so it is measured, not guessed. */
    private static int serializedSize(JSONObject message) {
        return message.toString().getBytes(StandardCharsets.UTF_8).length;
    }
}
