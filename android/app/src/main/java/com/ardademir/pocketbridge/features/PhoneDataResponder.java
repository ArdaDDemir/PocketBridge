package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.link.MacConnection;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.concurrent.ExecutorService;

/**
 * Answers the Mac when it asks for data kept on the phone: contacts, messages, calls and photos.
 *
 * The requests arrive on the reader thread. Reading takes time, so it happens on the io executor,
 * and for photos on the file executor.
 */
public final class PhoneDataResponder {
    private final Context context;
    private final MacConnection connection;
    private final FileTransfers files;
    private final ExecutorService ioExecutor;
    private final ExecutorService fileExecutor;

    public PhoneDataResponder(Context context, MacConnection connection, FileTransfers files,
                       ExecutorService ioExecutor, ExecutorService fileExecutor) {
        this.context = context;
        this.connection = connection;
        this.files = files;
        this.ioExecutor = ioExecutor;
        this.fileExecutor = fileExecutor;
    }

    public void sendContacts(JSONObject request) {
        int limit = limitOf(request, 50, 2500, 1500);
        String hashOnMac = request.optString("sha256", "");
        ioExecutor.execute(() -> {
            try {
                JSONObject response = new JSONObject();
                response.put("type", "contacts_response");
                if (Permissions.has(context, Manifest.permission.READ_CONTACTS)) {
                    addContacts(response, limit, hashOnMac);
                } else {
                    response.put("error", "permission");
                    BridgeLog.add("Contacts permission is off: cannot send contacts to the Mac "
                        + "(Permissions → App permissions).");
                }
                connection.send(response);
            } catch (Exception ignored) {
            }
        });
    }

    private void addContacts(JSONObject response, int limit, String hashOnMac) throws Exception {
        JSONArray contacts = ContactHelper.readAllContacts(context, limit);
        String hash = ContactHelper.hashOf(contacts);
        response.put("sha256", hash);
        if (hash.equals(hashOnMac)) {
            response.put("ok", true); // the copy on the Mac is current: the hash is answer enough
            BridgeLog.add("Contacts unchanged; the Mac cache is in use (" + contacts.length() + " contacts).");
        } else {
            response.put("contacts", contacts);
            BridgeLog.add("Sending " + contacts.length() + " contacts to the Mac.");
        }
    }

    public void sendMessages(JSONObject request) {
        int limit = limitOf(request, 10, 200, 80);
        long newerThanMs = timeOf(request);
        ioExecutor.execute(() -> {
            try {
                JSONObject response = new JSONObject();
                response.put("type", "sms_list_response");
                if (Permissions.has(context, Manifest.permission.READ_SMS)) {
                    addMessages(response, limit, newerThanMs);
                } else {
                    response.put("error", "permission");
                    BridgeLog.add("SMS permission is off: cannot send messages to the Mac "
                        + "(Permissions → App permissions).");
                }
                connection.send(response);
            } catch (Exception ignored) {
            }
        });
    }

    private void addMessages(JSONObject response, int limit, long newerThanMs) throws JSONException {
        JSONArray messages = SmsHelper.readRecentMessages(context, limit, newerThanMs);
        int omittedPreviews = 0;
        for (int i = 0; i < messages.length(); i++) {
            JSONObject message = messages.optJSONObject(i);
            if (message != null && message.optBoolean("imageOmitted", false)) omittedPreviews++;
        }
        response.put("messages", messages);
        response.put("ts", newerThanMs); // above 0, the Mac adds to its list instead of replacing it
        if (omittedPreviews > 0) response.put("omittedPreviews", omittedPreviews);
        BridgeLog.add("Sending " + messages.length() + (newerThanMs > 0 ? " new" : "") + " SMS/MMS to the Mac."
            + (omittedPreviews > 0
                ? " (" + omittedPreviews + " MMS previews skipped because of the frame limit)" : ""));
    }

    public void sendCallLog(JSONObject request) {
        int limit = limitOf(request, 10, 300, 100);
        long newerThanMs = timeOf(request);
        ioExecutor.execute(() -> {
            try {
                JSONObject response = new JSONObject();
                response.put("type", "call_log_response");
                if (CallLogHelper.hasPermission(context)) {
                    response.put("calls", CallLogHelper.readRecent(context, limit, newerThanMs));
                    response.put("ts", newerThanMs); // as for messages
                } else {
                    response.put("error", "permission");
                }
                connection.send(response);
            } catch (Exception ignored) {
            }
        });
    }

    /** One page of small previews; the Mac asks for a photo it wants in full with {@link #sendPhoto}. */
    public void sendPhotoList(JSONObject request) {
        int limit = limitOf(request, 6, 36, 24);
        long olderThanMs = timeOf(request);
        fileExecutor.execute(() -> {
            try {
                JSONObject response = new JSONObject();
                response.put("type", "photos_list_response");
                if (PhotoHelper.hasPermission(context)) {
                    response.put("photos", PhotoHelper.listRecent(context, limit, olderThanMs));
                    response.put("ts", olderThanMs); // above 0, it is a further page
                } else {
                    response.put("error", "permission");
                    BridgeLog.add("Photos: the photos permission is not granted on the phone "
                        + "(PocketBridge → Permissions).");
                }
                connection.send(response);
            } catch (Exception ignored) {
            }
        });
    }

    /** The photo may be gone by now, or the permission to read it. The Mac then learns that it will not come. */
    public void sendPhoto(JSONObject request) {
        String photoId = request.optString("requestId", "");
        long id;
        try {
            id = Long.parseLong(photoId);
        } catch (NumberFormatException e) {
            return;
        }
        files.sendGalleryPhoto(PhotoHelper.uriFor(id), photoId);
    }

    private static int limitOf(JSONObject request, int min, int max, int defaultLimit) {
        return Math.min(max, Math.max(min, request.optInt("limit", defaultLimit)));
    }

    /** The time up to which, or from which on, the Mac already has the data; 0 if it has none. */
    private static long timeOf(JSONObject request) {
        return Math.max(0L, request.optLong("ts", 0L));
    }
}
