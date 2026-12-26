package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.ContentUris;
import android.content.Context;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Build;
import android.provider.MediaStore.Images.Media;
import android.util.Base64;
import android.util.Size;

import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.Permissions;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;

/**
 * Recent photos for the Mac's photo panel: one page of metadata plus a small JPEG thumbnail per
 * photo (about 8 KB). Full-size photos are only sent when the Mac asks for one.
 */
public final class PhotoHelper {
    private static final int THUMBNAIL_SIDE = 160;
    /** One page must fit a 1 MB Bluetooth frame after base64 + encryption overhead. */
    private static final int MAX_THUMBNAIL_BYTES_PER_PAGE = 420 * 1024;
    /**
     * So many photos fit into the frame next to the thumbnails, even with the longest possible names. If more
     * than these were added in the same second, the rest is left out.
     */
    private static final int MAX_PHOTOS_PER_PAGE = 800;

    private PhotoHelper() {}

    /** Full or partial ("selected photos", Android 14+) access. */
    public static boolean hasPermission(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return Permissions.has(context, Manifest.permission.READ_EXTERNAL_STORAGE);
        }
        if (Permissions.has(context, Manifest.permission.READ_MEDIA_IMAGES)) return true;
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
            && Permissions.has(context, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED);
    }

    static Uri uriFor(long id) {
        return ContentUris.withAppendedId(Media.EXTERNAL_CONTENT_URI, id);
    }

    /**
     * One page of photos. The Mac asks for the next one with the time of the last photo, and Android only
     * knows the second in which a photo was added. So a page never ends between two photos of the same
     * second, or the rest of them would be on no page at all.
     *
     * @param limit       where the page ends, or a little later, see above
     * @param olderThanMs the time of the oldest photo on the previous page; 0 for the newest photos
     * @return newest first: [{id, name, ts, size, w, h, mime, thumbBase64}]; without thumbBase64 if there is
     *         no picture to be had, or no room left for one
     */
    static JSONArray listRecent(Context context, int limit, long olderThanMs) {
        JSONArray page = new JSONArray();
        if (!hasPermission(context)) return page;
        String[] columns = {
            Media._ID, Media.DISPLAY_NAME, Media.DATE_ADDED, Media.SIZE, Media.WIDTH, Media.HEIGHT, Media.MIME_TYPE
        };
        // DATE_ADDED is in seconds; it is always set (DATE_TAKEN can be null).
        String selection = olderThanMs > 0 ? Media.DATE_ADDED + " < ?" : null;
        String[] arguments = olderThanMs > 0 ? new String[] { String.valueOf(olderThanMs / 1000) } : null;
        try (Cursor photos = context.getContentResolver().query(
                Media.EXTERNAL_CONTENT_URI, columns, selection, arguments, Media.DATE_ADDED + " DESC")) {
            int thumbnailBytes = 0;
            long previousSecond = 0;
            while (photos != null && photos.moveToNext() && page.length() < MAX_PHOTOS_PER_PAGE) {
                long second = photos.getLong(2);
                boolean hasRoomForThumbnail = thumbnailBytes < MAX_THUMBNAIL_BYTES_PER_PAGE;
                boolean isFull = page.length() >= limit || !hasRoomForThumbnail;
                if (isFull && second != previousSecond) break;
                previousSecond = second;

                JSONObject photo = describe(photos);
                String thumbnail = hasRoomForThumbnail ? thumbnail(context, uriFor(photos.getLong(0))) : null;
                if (thumbnail != null) {
                    photo.put("thumbBase64", thumbnail);
                    thumbnailBytes += thumbnail.length();
                }
                page.put(photo);
            }
        } catch (Exception e) {
            BridgeLog.add("Could not read photos: " + e.getMessage());
        }
        return page;
    }

    private static JSONObject describe(Cursor photos) throws Exception {
        long id = photos.getLong(0);
        JSONObject photo = new JSONObject();
        photo.put("id", String.valueOf(id));
        photo.put("name", photos.isNull(1) ? "IMG_" + id + ".jpg" : photos.getString(1));
        photo.put("ts", photos.getLong(2) * 1000L);
        photo.put("size", photos.getLong(3));
        photo.put("w", photos.getInt(4));
        photo.put("h", photos.getInt(5));
        photo.put("mime", photos.isNull(6) ? "image/jpeg" : photos.getString(6));
        return photo;
    }

    /** @return a JPEG in base64, or null if there is no picture to be had */
    private static String thumbnail(Context context, Uri photo) {
        try {
            Bitmap bitmap = context.getContentResolver()
                .loadThumbnail(photo, new Size(THUMBNAIL_SIDE, THUMBNAIL_SIDE), null);
            ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
            bitmap.compress(Bitmap.CompressFormat.JPEG, 65, jpeg);
            bitmap.recycle();
            return Base64.encodeToString(jpeg.toByteArray(), Base64.NO_WRAP);
        } catch (Exception e) {
            return null;
        }
    }
}
