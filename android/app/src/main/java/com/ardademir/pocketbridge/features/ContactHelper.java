package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.ContactsContract.CommonDataKinds.Phone;
import android.provider.ContactsContract.PhoneLookup;

import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.link.E2EECrypto;

import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Set;

/** Names and numbers from the phone's contacts; none without the permission to read them. */
public final class ContactHelper {
    private ContactHelper() {}

    /** @return the name of the contact with this number, or null */
    public static String lookupName(Context context, String phoneNumber) {
        if (phoneNumber == null || phoneNumber.trim().isEmpty()) return null;
        if (!Permissions.has(context, Manifest.permission.READ_CONTACTS)) return null;
        Uri uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phoneNumber));
        try (Cursor matches = context.getContentResolver().query(
                uri, new String[] { PhoneLookup.DISPLAY_NAME }, null, null, null)) {
            if (matches != null && matches.moveToFirst()) return matches.getString(0);
        } catch (Exception ignored) {
        }
        return null;
    }

    /** @return in alphabetical order: [{name, number}], without entries that several accounts share */
    static JSONArray readAllContacts(Context context, int limit) {
        JSONArray contacts = new JSONArray();
        if (!Permissions.has(context, Manifest.permission.READ_CONTACTS)) return contacts;
        Set<String> seen = new HashSet<>();
        try (Cursor numbers = context.getContentResolver().query(Phone.CONTENT_URI,
                new String[] { Phone.DISPLAY_NAME, Phone.NUMBER }, null, null, Phone.DISPLAY_NAME + " ASC")) {
            while (numbers != null && numbers.moveToNext() && contacts.length() < limit) {
                String name = numbers.getString(0);
                String number = numbers.getString(1);
                if (name == null || number == null) continue;
                name = name.trim();
                number = number.trim();
                if (name.isEmpty() || number.isEmpty()) continue;
                boolean isNew = seen.add(name.toLowerCase() + "|" + number.replaceAll("[^0-9+]", ""));
                if (!isNew) continue;
                JSONObject contact = new JSONObject();
                contact.put("name", name);
                contact.put("number", number);
                contacts.put(contact);
            }
        } catch (Exception ignored) {
        }
        return contacts;
    }

    /** SHA-256 hex of the serialized contact list; the Mac caches the list under this hash. */
    static String hashOf(JSONArray contacts) throws Exception {
        return E2EECrypto.sha256Hex(contacts.toString().getBytes(StandardCharsets.UTF_8));
    }
}
