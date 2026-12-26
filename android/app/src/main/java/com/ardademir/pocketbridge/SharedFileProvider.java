package com.ardademir.pocketbridge;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;
import java.util.List;
import java.util.Locale;

/**
 * Read-only access to two kinds of app-cache files, only through one-off URI grants
 * (not exported):
 *  - update.apk  — the verified update, for Android's package installer;
 *  - clip/NAME   — an image copied on the Mac, so other apps can paste it from the clipboard.
 */
public class SharedFileProvider extends ContentProvider {
    public static final String AUTHORITY = "com.ardademir.pocketbridge.files";
    public static final String MIME_APK = "application/vnd.android.package-archive";
    private static final String APK_NAME = "update.apk";
    private static final String CLIP_DIRECTORY = "clip";

    public static Uri apkUri() {
        return Uri.parse("content://" + AUTHORITY + "/" + APK_NAME);
    }

    public static File apkFile(Context context) {
        return new File(context.getCacheDir(), APK_NAME);
    }

    public static Uri clipUri(String fileName) {
        return Uri.parse("content://" + AUTHORITY + "/" + CLIP_DIRECTORY + "/" + fileName);
    }

    /** Directory for clipboard images received from the Mac. */
    public static File clipDirectory(Context context) {
        File directory = new File(context.getCacheDir(), CLIP_DIRECTORY);
        if (!directory.isDirectory()) directory.mkdirs();
        return directory;
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    /** Only these two forms are served; the pattern for names leaves no way out of the clip directory. */
    private File resolve(Uri uri) throws FileNotFoundException {
        List<String> path = uri.getPathSegments();
        if (path.size() == 1 && APK_NAME.equals(path.get(0))) {
            return apkFile(getContext());
        }
        if (path.size() == 2 && CLIP_DIRECTORY.equals(path.get(0))
                && path.get(1).matches("[A-Za-z0-9._-]{1,80}") && !path.get(1).startsWith(".")) {
            return new File(clipDirectory(getContext()), path.get(1));
        }
        throw new FileNotFoundException("not served");
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException("read-only");
        return ParcelFileDescriptor.open(resolve(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public String getType(Uri uri) {
        String name = uri.getLastPathSegment() != null ? uri.getLastPathSegment().toLowerCase(Locale.ROOT) : "";
        if (name.endsWith(".apk")) return MIME_APK;
        if (name.endsWith(".png")) return "image/png";
        if (name.endsWith(".jpg") || name.endsWith(".jpeg")) return "image/jpeg";
        if (name.endsWith(".gif")) return "image/gif";
        if (name.endsWith(".webp")) return "image/webp";
        return "application/octet-stream";
    }

    /** Pasting apps ask for the display name and size. */
    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] arguments, String order) {
        File file;
        try {
            file = resolve(uri);
        } catch (FileNotFoundException e) {
            return null;
        }
        String[] columns = projection != null ? projection
            : new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };
        Object[] row = new Object[columns.length];
        for (int i = 0; i < columns.length; i++) {
            if (OpenableColumns.DISPLAY_NAME.equals(columns[i])) row[i] = file.getName();
            else if (OpenableColumns.SIZE.equals(columns[i])) row[i] = file.length();
        }
        MatrixCursor result = new MatrixCursor(columns, 1);
        result.addRow(row);
        return result;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] arguments) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] arguments) {
        return 0;
    }
}
