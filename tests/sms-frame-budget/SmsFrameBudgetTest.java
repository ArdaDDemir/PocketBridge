package com.ardademir.pocketbridge.features;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * Checks {@link SmsFrameBudget}: a list of messages that is too large for one encrypted frame first loses the
 * photo previews of its oldest messages, then the oldest messages themselves.
 *
 * <p>Runs on a plain JVM and needs a real org.json jar, because the classes in android.jar are only stubs.
 */
public final class SmsFrameBudgetTest {
    private static int checks = 0;
    private static int failures = 0;

    private SmsFrameBudgetTest() {}

    public static void main(String[] args) throws JSONException {
        dropsTheOldestPreviewsFirst();
        dropsTheOldestMessagesNext();
        leavesASmallListAlone();
        System.out.println(failures == 0
            ? "all " + checks + " checks passed"
            : failures + " of " + checks + " checks failed");
        if (failures > 0) System.exit(1);
    }

    /** 60 SMS and 15 newer MMS with previews of 96 KB: without some of the previews, all messages fit. */
    private static void dropsTheOldestPreviewsFirst() throws JSONException {
        JSONArray messages = new JSONArray();
        for (int i = 0; i < 60; i++) messages.put(sms(100_000L - i, "SMS " + i));
        // At the end although they are newer: the phone reads SMS and MMS one after the other.
        String preview = "A".repeat(96 * 1024);
        for (int i = 0; i < 15; i++) messages.put(mms(i, 200_000L - i, preview));
        checkRange("photos: size of the input", sizeOf(messages), SmsFrameBudget.MAX_LIST_BYTES + 1, Integer.MAX_VALUE);

        JSONArray list = SmsFrameBudget.fit(messages);
        checkFitsAndIsSorted("photos", list);
        check("photos: number of messages", list.length(), 60 + 15);
        check("photos: first message", idAt(list, 0), "mms-0");

        int photos = 0;
        int withPreview = 0;
        int markedAsOmitted = 0;
        for (int i = 0; i < list.length(); i++) {
            JSONObject message = list.getJSONObject(i);
            if (!message.getString("id").startsWith("mms-")) continue;
            photos++;
            if (message.has("imageBase64")) withPreview++;
            if (message.optBoolean("imageOmitted")) markedAsOmitted++;
            // Six previews of 96 KB fit into the budget of 600 KB: those of the newest messages.
            check("photos: " + message.getString("id") + " has a preview", message.has("imageBase64"), i < 6);
        }
        check("photos: messages with a photo", photos, 15);
        check("photos: previews kept", withPreview, 6);
        check("photos: previews marked as omitted", markedAsOmitted, 9);
    }

    /** 12 MB of text and no previews to drop. */
    private static void dropsTheOldestMessagesNext() throws JSONException {
        String body = "ğ".repeat(2_000); // two bytes each in UTF-8: the budget counts bytes, not characters
        JSONArray messages = new JSONArray();
        for (int i = 0; i < 3_000; i++) messages.put(sms(500_000L - i, body));

        JSONArray list = SmsFrameBudget.fit(messages);
        checkFitsAndIsSorted("texts", list);
        checkRange("texts: number of messages", list.length(), 101, 2_999);
        check("texts: first message", idAt(list, 0), "sms-500000");
        // Without a gap from the newest one on: only the oldest messages are missing.
        check("texts: last message", idAt(list, list.length() - 1), "sms-" + (500_000L - list.length() + 1));
    }

    private static void leavesASmallListAlone() throws JSONException {
        JSONArray messages = new JSONArray();
        for (int i = 0; i < 5; i++) messages.put(sms(10L - i, "kısa"));
        messages.put(mms(1, 5L, "AAAA"));
        messages.put(mms(2, 4L, "BBBB"));
        String before = messages.toString(); // fit() may change the messages themselves

        JSONArray list = SmsFrameBudget.fit(messages);
        checkFitsAndIsSorted("small list", list);
        check("small list: content", list.toString(), before);
    }

    private static JSONObject sms(long timestamp, String body) throws JSONException {
        return new JSONObject().put("id", "sms-" + timestamp).put("body", body).put("timestamp", timestamp);
    }

    private static JSONObject mms(int number, long timestamp, String preview) throws JSONException {
        return new JSONObject().put("id", "mms-" + number).put("body", "foto").put("timestamp", timestamp)
            .put("imageBase64", preview);
    }

    private static String idAt(JSONArray list, int index) throws JSONException {
        return list.getJSONObject(index).getString("id");
    }

    private static int sizeOf(JSONArray list) {
        return list.toString().getBytes(StandardCharsets.UTF_8).length;
    }

    private static void checkFitsAndIsSorted(String test, JSONArray list) throws JSONException {
        checkRange(test + ": size", sizeOf(list), 0, SmsFrameBudget.MAX_LIST_BYTES);
        List<String> outOfOrder = new ArrayList<>();
        for (int i = 1; i < list.length(); i++) {
            long previous = list.getJSONObject(i - 1).getLong("timestamp");
            if (list.getJSONObject(i).getLong("timestamp") > previous) outOfOrder.add(idAt(list, i));
        }
        check(test + ": messages that are newer than the one before them", outOfOrder, List.of());
    }

    private static void check(String what, Object actual, Object expected) {
        report(what, actual, expected.toString(), actual.equals(expected));
    }

    private static void checkRange(String what, int actual, int lowest, int highest) {
        report(what, actual, "between " + lowest + " and " + highest, actual >= lowest && actual <= highest);
    }

    /** Goes on after a difference, so that one run shows everything that is broken. */
    private static void report(String what, Object actual, String expected, boolean passed) {
        checks++;
        if (passed) {
            System.out.println("ok      " + what);
        } else {
            failures++;
            System.out.println("FAILED  " + what + "\n        expected: " + expected + "\n        got:      " + actual);
        }
    }
}
