package com.ardademir.pocketbridge.features;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;

import java.io.Closeable;
import java.io.IOException;
import java.io.OutputStream;

/**
 * A file from the Mac while it is written to Download/PocketBridge. The gallery and other apps only see it once it
 * is published, so nobody opens half a file. Closing deletes a file that was not published. If the app dies before
 * that, Android deletes the file by itself, after about a week.
 */
final class PendingDownload implements Closeable {
    /** Where the content goes. */
    final OutputStream out;
    private final ContentResolver resolver;
    private final Uri uri;
    private boolean isPublished = false;

    PendingDownload(Context context, String name, String mimeType) throws IOException {
        resolver = context.getContentResolver();
        ContentValues values = new ContentValues();
        values.put(MediaStore.Downloads.DISPLAY_NAME, name);
        values.put(MediaStore.Downloads.MIME_TYPE, mimeType);
        values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/PocketBridge");
        values.put(MediaStore.Downloads.IS_PENDING, 1);
        // Android takes a name as free until there is a file. Without the lock, two files of the same name that arrive
        // together would be written into one.
        synchronized (PendingDownload.class) {
            uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (uri == null) throw new IOException("Could not create a MediaStore.Downloads URI");
            out = resolver.openOutputStream(uri);
        }
        if (out == null) throw new IOException("Could not open the target file");
    }

    /** Shows the file to other apps. It has to be complete. */
    void publish() throws IOException {
        out.close();
        ContentValues values = new ContentValues();
        values.put(MediaStore.Downloads.IS_PENDING, 0);
        if (resolver.update(uri, values, null, null) == 0) throw new IOException("Could not publish the file");
        isPublished = true;
    }

    @Override
    public void close() {
        if (isPublished) return;
        try {
            resolver.delete(uri, null, null);
            out.close();
        } catch (Exception ignored) {
            // The error that led here is the one to report.
        }
    }
}
