package com.ardademir.pocketbridge.features;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.util.UUID;

/** A file on its way to the Mac: where to read it and what the Mac is told about it. */
final class OutgoingFile {
    private static final int WIFI_THRESHOLD_BYTES = 512 * 1024;
    private static final String NO_REQUEST = "";

    final String transferId = UUID.randomUUID().toString();
    final Uri uri;
    final String name;
    private final String mimeType;
    /** Negative when the app that provides the file does not say. */
    private final long size;
    final String purpose;
    /** The request of the Mac that this file answers, or {@link #NO_REQUEST}. */
    private final String requestId;
    private final boolean isCameraPhoto;
    /** Whether the Mac waits for this file: it asked for it, or was told about it. Only for the sending thread. */
    boolean isExpectedByMac;

    private OutgoingFile(Uri uri, String name, String mimeType, long size, String purpose, String requestId,
                         boolean isCameraPhoto) {
        this.uri = uri;
        this.name = name;
        this.mimeType = mimeType;
        this.size = size;
        this.purpose = purpose;
        this.requestId = requestId;
        this.isCameraPhoto = isCameraPhoto;
        this.isExpectedByMac = !requestId.isEmpty();
    }

    /** A file the user picked in the app or shared from another one. */
    static OutgoingFile file(Context context, Uri uri) {
        return fromProvider(context, uri, "file.bin", "application/octet-stream",
            FileTransfers.PURPOSE_FILE, NO_REQUEST, false);
    }

    /** A photo the Mac asked the user to take. */
    static OutgoingFile cameraPhoto(Context context, Uri uri) {
        return fromProvider(context, uri, "Photo-" + System.currentTimeMillis() + ".jpg", "image/jpeg",
            FileTransfers.PURPOSE_FILE, NO_REQUEST, true);
    }

    /** A photo picked in the photo panel of the Mac. */
    static OutgoingFile galleryPhoto(Context context, Uri uri, String requestId) {
        return fromProvider(context, uri, "file.bin", "application/octet-stream",
            FileTransfers.PURPOSE_PHOTO, requestId, false);
    }

    /** An image copied on the phone. */
    static OutgoingFile clipboardImage(File image, String name, String mimeType) {
        return new OutgoingFile(Uri.fromFile(image), name, mimeType, image.length(),
            FileTransfers.PURPOSE_CLIPBOARD, NO_REQUEST, false);
    }

    /** Asks the app that provides the file for its name, type and size; blocks while it answers. */
    private static OutgoingFile fromProvider(Context context, Uri uri, String defaultName, String defaultMimeType,
                                             String purpose, String requestId, boolean isCameraPhoto) {
        ContentResolver resolver = context.getContentResolver();
        String name = defaultName;
        long size = -1;
        String mimeType = resolver.getType(uri);
        if (mimeType == null) mimeType = defaultMimeType;
        if ("file".equals(uri.getScheme()) && uri.getPath() != null) {
            size = new File(uri.getPath()).length();
        }
        String[] columns = { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };
        try (Cursor cursor = resolver.query(uri, columns, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                String displayName = cursor.getString(0);
                if (displayName != null && !displayName.isEmpty()) name = displayName;
                if (!cursor.isNull(1)) size = cursor.getLong(1);
            }
        } catch (Exception ignored) {
        }
        return new OutgoingFile(uri, name, mimeType, size, purpose, requestId, isCameraPhoto);
    }

    /** Bluetooth is slow: anything large, or of unknown size, is worth the wait for a Wi-Fi offer. */
    boolean shouldTryWifi() {
        return size >= WIFI_THRESHOLD_BYTES || size < 0;
    }

    /** Asks the Mac to open a Wi-Fi connection for this file. */
    JSONObject wifiRequest() throws JSONException {
        return describe("wifi_upload_request", Math.max(0, size));
    }

    /** Announces the file before its content follows over Bluetooth. */
    JSONObject bluetoothStart(int actualSize) throws JSONException {
        return describe("file_start", actualSize);
    }

    /** @param isComplete false if the file could not be sent; the Mac then drops what it has of it */
    JSONObject bluetoothEnd(boolean isComplete) throws JSONException {
        JSONObject message = new JSONObject();
        message.put("type", "file_end");
        message.put("transferId", transferId);
        message.put("ok", isComplete);
        return message;
    }

    private JSONObject describe(String type, long totalSize) throws JSONException {
        JSONObject message = new JSONObject();
        message.put("type", type);
        message.put("transferId", transferId);
        message.put("fileName", name);
        message.put("mimeType", mimeType);
        message.put("totalSize", totalSize);
        message.put("isCameraPhoto", isCameraPhoto);
        message.put("purpose", purpose);
        if (!requestId.isEmpty()) message.put("requestId", requestId);
        return message;
    }
}
