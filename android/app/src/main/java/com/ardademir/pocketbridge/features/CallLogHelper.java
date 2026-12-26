package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;
import android.database.Cursor;
import android.provider.CallLog.Calls;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;

import org.json.JSONArray;
import org.json.JSONObject;

/** Reads the call log for the list of recent calls on the Mac. */
final class CallLogHelper {
    private CallLogHelper() {}

    static boolean hasPermission(Context context) {
        return Permissions.has(context, Manifest.permission.READ_CALL_LOG);
    }

    /**
     * @param newerThanMs only calls after this time; 0 for the latest {@code limit} calls
     * @return newest first: [{id, number, name, type, ts, duration}]
     */
    static JSONArray readRecent(Context context, int limit, long newerThanMs) {
        JSONArray recent = new JSONArray();
        if (!hasPermission(context)) return recent;
        String[] columns = {
            Calls._ID, Calls.NUMBER, Calls.CACHED_NAME, Calls.TYPE, Calls.DATE, Calls.DURATION
        };
        String selection = newerThanMs > 0 ? Calls.DATE + " > ?" : null;
        String[] arguments = newerThanMs > 0 ? new String[] { String.valueOf(newerThanMs) } : null;
        try (Cursor calls = context.getContentResolver().query(
                Calls.CONTENT_URI, columns, selection, arguments, Calls.DATE + " DESC")) {
            while (calls != null && calls.moveToNext() && recent.length() < limit) {
                JSONObject call = new JSONObject();
                call.put("id", String.valueOf(calls.getLong(0)));
                call.put("number", calls.isNull(1) ? "" : calls.getString(1));
                String name = calls.isNull(2) ? "" : calls.getString(2);
                if (!name.isEmpty()) call.put("name", name);
                call.put("type", typeName(calls.getInt(3)));
                call.put("ts", calls.getLong(4));
                call.put("duration", calls.getLong(5));
                recent.put(call);
            }
        } catch (Exception e) {
            BridgeLog.add("Could not read the call log: " + e.getMessage());
        }
        return recent;
    }

    private static String typeName(int type) {
        switch (type) {
            case Calls.INCOMING_TYPE: return "incoming";
            case Calls.OUTGOING_TYPE: return "outgoing";
            case Calls.MISSED_TYPE: return "missed";
            case Calls.REJECTED_TYPE: return "rejected";
            case Calls.BLOCKED_TYPE: return "blocked";
            case Calls.VOICEMAIL_TYPE: return "voicemail";
            default: return "incoming";
        }
    }
}
