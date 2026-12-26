package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.provider.Telephony;
import android.util.Base64;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.Permissions;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Map;

/**
 * Reads the latest SMS and MMS for the message list on the Mac. That takes many queries, so it runs on
 * a background thread. Sending is the work of {@link SmsSender}.
 */
final class SmsHelper {
    private static final int MAX_MMS = 15;
    private static final int MAX_PREVIEW_SIDE = 420;
    private static final int MAX_PREVIEW_BYTES = 96 * 1024;
    /** Address types of the MMS standard. */
    private static final int MMS_FROM = 137;
    private static final int MMS_TO = 151;

    private final Context context;
    private final long newerThanMs;
    private final JSONArray messages = new JSONArray();
    /** Every name is only looked up once. The value is null for a number without a contact. */
    private final Map<String, String> namesByAddress = new HashMap<>();

    private SmsHelper(Context context, long newerThanMs) {
        this.context = context;
        this.newerThanMs = newerThanMs;
    }

    /**
     * @param limit       the most SMS to read; up to 15 MMS come on top
     * @param newerThanMs only messages after this time, so that the Mac can fetch what is new after a
     *                    reconnect instead of the whole list; 0 for the latest messages
     * @return newest first: [{id, address, contactName, body, timestamp, incoming, imageBase64}]; empty
     *         without the permission to read messages
     */
    static JSONArray readRecentMessages(Context context, int limit, long newerThanMs) {
        if (!Permissions.has(context, Manifest.permission.READ_SMS)) return new JSONArray();
        SmsHelper reader = new SmsHelper(context, newerThanMs);
        reader.readSms(limit);
        reader.readMms();
        return SmsFrameBudget.fit(reader.messages);
    }

    private void readSms(int limit) {
        String[] columns = {
            Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE
        };
        try (Cursor sms = queryNewestFirst(Telephony.Sms.CONTENT_URI, columns, Telephony.Sms.DATE, newerThanMs)) {
            while (sms != null && sms.moveToNext() && messages.length() < limit) {
                String id = sms.getString(0);
                String address = sms.getString(1);
                String body = sms.getString(2);
                long timestampMs = sms.getLong(3);
                messages.put(message(
                    id != null ? id : String.valueOf(timestampMs),
                    address != null ? address : "",
                    body != null ? body : "",
                    timestampMs,
                    sms.getInt(4) == Telephony.Sms.MESSAGE_TYPE_INBOX));
            }
        } catch (Exception ignored) {
        }
    }

    private void readMms() {
        String[] columns = { Telephony.Mms._ID, Telephony.Mms.DATE, Telephony.Mms.MESSAGE_BOX };
        // Unlike SMS, MMS are dated in seconds.
        try (Cursor mms = queryNewestFirst(
                Telephony.Mms.CONTENT_URI, columns, Telephony.Mms.DATE, newerThanMs / 1000L)) {
            int count = 0;
            while (mms != null && mms.moveToNext() && count < MAX_MMS) {
                boolean isIncoming = mms.getInt(2) == Telephony.Mms.MESSAGE_BOX_INBOX;
                if (addMms(mms.getString(0), mms.getLong(1) * 1000L, isIncoming)) count++;
            }
        } catch (Exception ignored) {
        }
    }

    /**
     * Finds received and sent messages only. Drafts and messages that could not be sent are in the same tables, but
     * Android shows them only to the default messages app.
     *
     * @param newerThan the time limit in the unit of {@code dateColumn}
     */
    private Cursor queryNewestFirst(Uri table, String[] columns, String dateColumn, long newerThan) {
        String selection = newerThanMs > 0 ? dateColumn + " > ?" : null;
        String[] arguments = newerThanMs > 0 ? new String[] { String.valueOf(newerThan) } : null;
        return context.getContentResolver().query(table, columns, selection, arguments, dateColumn + " DESC");
    }

    private JSONObject message(String id, String address, String body, long timestampMs, boolean isIncoming)
            throws JSONException {
        JSONObject message = new JSONObject();
        message.put("id", id);
        message.put("address", address);
        String contactName = nameOf(address);
        if (contactName != null) message.put("contactName", contactName);
        message.put("body", body);
        message.put("timestamp", timestampMs);
        message.put("incoming", isIncoming);
        return message;
    }

    private String nameOf(String address) {
        if (namesByAddress.containsKey(address)) return namesByAddress.get(address);
        String name = ContactHelper.lookupName(context, address);
        namesByAddress.put(address, name);
        return name;
    }

    // MMS: the addresses and the parts (texts, pictures) of a message are in tables of their own

    /** @return false for a message without a sender or without anything to show; it is left out */
    private boolean addMms(String id, long timestampMs, boolean isIncoming) throws JSONException {
        String address = addressOfMms(id, isIncoming);
        if (address == null || address.isEmpty()) return false;
        MmsContent content = readMmsContent(id);
        if (content.text.isEmpty() && content.previewBase64 == null) return false;
        String body = content.text.isEmpty()
            ? context.getString(R.string.sms_mms_photo_placeholder)
            : content.text;
        JSONObject message = message("mms-" + id, address, body, timestampMs, isIncoming);
        if (content.previewBase64 != null) message.put("imageBase64", content.previewBase64);
        messages.put(message);
        return true;
    }

    /** The other side of the conversation, or any other address if that one is missing. */
    private String addressOfMms(String mmsId, boolean isIncoming) {
        int wantedType = isIncoming ? MMS_FROM : MMS_TO;
        try (Cursor addresses = context.getContentResolver().query(Uri.parse("content://mms/" + mmsId + "/addr"),
                new String[] { "address", "type" }, null, null, null)) {
            String fallback = null;
            while (addresses != null && addresses.moveToNext()) {
                String address = addresses.getString(0);
                // The placeholder stands for the number of this phone.
                if (address == null || address.isEmpty() || "insert-address-token".equals(address)) continue;
                if (addresses.getInt(1) == wantedType) return address;
                if (fallback == null) fallback = address;
            }
            return fallback;
        } catch (Exception ignored) {
            return null;
        }
    }

    /** What the message list shows of an MMS. */
    private static final class MmsContent {
        /** All text parts, one per line. */
        String text = "";
        /** The first picture that can be read, or null. */
        String previewBase64;
    }

    private MmsContent readMmsContent(String mmsId) {
        MmsContent content = new MmsContent();
        try (Cursor parts = context.getContentResolver().query(Uri.parse("content://mms/part"),
                new String[] { "_id", "ct", "text" }, "mid=?", new String[] { mmsId }, null)) {
            while (parts != null && parts.moveToNext()) {
                String contentType = parts.getString(1);
                String text = parts.getString(2);
                if ("text/plain".equals(contentType) && text != null && !text.isEmpty()) {
                    content.text = content.text.isEmpty() ? text : content.text + "\n" + text;
                } else if (contentType != null && contentType.startsWith("image/") && content.previewBase64 == null) {
                    content.previewBase64 = readPreview(parts.getString(0));
                }
            }
        } catch (Exception ignored) {
        }
        return content;
    }

    /** @return a small JPEG, or null if the picture cannot be read or stays too large */
    private String readPreview(String partId) {
        Uri picture = Uri.parse("content://mms/part/" + partId);
        try (InputStream in = context.getContentResolver().openInputStream(picture)) {
            if (in == null) return null;
            Bitmap original = BitmapFactory.decodeStream(in);
            if (original == null) return null;
            Bitmap preview = shrink(original);
            ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
            preview.compress(Bitmap.CompressFormat.JPEG, 72, jpeg);
            preview.recycle();
            if (jpeg.size() > MAX_PREVIEW_BYTES) return null;
            return Base64.encodeToString(jpeg.toByteArray(), Base64.NO_WRAP);
        } catch (Exception ignored) {
            return null;
        }
    }

    private static Bitmap shrink(Bitmap original) {
        int width = original.getWidth();
        int height = original.getHeight();
        if (width <= MAX_PREVIEW_SIDE && height <= MAX_PREVIEW_SIDE) return original;
        float ratio = Math.min((float) MAX_PREVIEW_SIDE / width, (float) MAX_PREVIEW_SIDE / height);
        Bitmap smaller = Bitmap.createScaledBitmap(original,
            Math.max(1, Math.round(width * ratio)), Math.max(1, Math.round(height * ratio)), true);
        if (smaller != original) original.recycle();
        return smaller;
    }
}
