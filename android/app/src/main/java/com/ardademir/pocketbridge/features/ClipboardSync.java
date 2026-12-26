package com.ardademir.pocketbridge.features;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.PersistableBundle;
import android.widget.Toast;

import com.ardademir.pocketbridge.ClipboardTrampolineActivity;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.SharedFileProvider;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.link.E2EECrypto;
import com.ardademir.pocketbridge.link.MacConnection;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;

/**
 * The shared clipboard: a text or image copied on one device can be pasted on the other.
 *
 * Android also reports the changes PocketBridge makes itself, and more than one part of the app can
 * notice the same copy. The echo guard therefore remembers what crossed last, so that nothing goes
 * back to the Mac it came from and nothing is sent twice.
 *
 * A large image from the Mac takes longer than what is copied after it. What was copied last wins,
 * not what arrives last.
 *
 * Threads: the phone clipboard is written on the main thread, images are read on the file executor.
 * The echo guard and the images on their way are only touched while holding the lock of this object.
 */
public final class ClipboardSync {
    static final int MAX_IMAGE_BYTES = 20 * 1024 * 1024;
    private static final int MAX_TEXT_LENGTH = 65_536;
    private static final int BUFFER_BYTES = 65_536;

    /** Where something that crossed was copied. */
    private enum Sender { PHONE, MAC }

    private final Context context;
    private final MacConnection connection;
    private final FileTransfers files;
    private final ExecutorService fileExecutor;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final ClipboardManager.OnPrimaryClipChangedListener phoneListener = this::onPhoneClipboardChanged;
    /** Null before {@link #start}, or if this phone has no clipboard service. Main thread only. */
    private ClipboardManager clipboard;

    // The echo guard, see above. Only one of the two is set, because a new text replaces an image on the
    // clipboard and the other way round.
    private String lastText;
    /** SHA-256 of the image. */
    private String lastImageHash;
    private Sender lastSender;

    /** Transfer ids of the images that are on their way from the Mac, and of those that got lost. */
    private final Set<String> announcedImages = new HashSet<>();
    /** The one of them that will go on the clipboard; null if something newer has crossed since it was announced. */
    private String awaitedImage;

    public ClipboardSync(Context context, MacConnection connection, FileTransfers files, ExecutorService fileExecutor) {
        this.context = context;
        this.connection = connection;
        this.files = files;
        this.fileExecutor = fileExecutor;
    }

    public void start() {
        clipboard = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
        if (clipboard != null) clipboard.addPrimaryClipChangedListener(phoneListener);
    }

    public void stop() {
        if (clipboard == null) return;
        try {
            clipboard.removePrimaryClipChangedListener(phoneListener);
        } catch (Exception ignored) {
        }
    }

    // Phone to Mac

    /**
     * Android only lets the app in the foreground read the clipboard. Copies made in other apps come
     * through {@link ClipboardTrampolineActivity}.
     */
    private void onPhoneClipboardChanged() {
        if (!connection.isConnected() || !clipboard.hasPrimaryClip()) return;
        ClipData clip = clipboard.getPrimaryClip();
        if (clip == null || clip.getItemCount() == 0) return;
        if (isSensitive(clip)) return; // a copied password never leaves the phone on its own
        if (isImage(clip)) {
            sendImage(clip, "Clipboard", true);
            return;
        }
        String text = textOf(context, clip);
        if (text != null) sendText(text, "Clipboard", true, false);
    }

    /** Whether a copied text is longer than what {@link #sendText} sends; the log then says so. */
    public static boolean isTooLong(String text) {
        if (text.length() <= MAX_TEXT_LENGTH) return false;
        BridgeLog.add("The copied text has more than " + MAX_TEXT_LENGTH + " characters; not sent.");
        return true;
    }

    /**
     * Sends a copied text to the Mac.
     *
     * @param source      who noticed the copy, for the log
     * @param isAutomatic the user has not asked for it; the text that crossed last is then not sent again
     * @param isSensitive a password or the like; the Mac then marks its own clipboard entry as
     *                    concealed, so that clipboard managers there do not keep it
     * @return false when it was not sent: no connection, too long, or it has crossed already
     */
    public synchronized boolean sendText(String text, String source, boolean isAutomatic, boolean isSensitive) {
        if (text.isEmpty() || !connection.isConnected()) return false;
        if (isAutomatic && text.equals(lastText)) return false;
        if (isTooLong(text)) return false;
        rememberText(text, Sender.PHONE);
        try {
            JSONObject message = textMessage(text);
            if (isSensitive) message.put("sensitive", true);
            connection.send(message);
            BridgeLog.add(source + ": phone -> Mac (" + text.length() + " chars)"
                + (isSensitive ? " [sensitive]" : ""));
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    /**
     * Sends a text the user shared with the Mac. It goes out even if it was the last one to cross: the user asks
     * for it, and only the Mac knows what is on its clipboard by now.
     */
    public synchronized void sendSharedText(String text) {
        if (!connection.isConnected()) return;
        rememberText(text, Sender.PHONE);
        try {
            connection.send(textMessage(text));
            BridgeLog.add("Shared text sent to the Mac clipboard.");
        } catch (Exception ignored) {
        }
    }

    private static JSONObject textMessage(String text) throws JSONException {
        return new JSONObject().put("type", "clipboard_set").put("text", text);
    }

    private synchronized void rememberText(String text, Sender sender) {
        lastText = text;
        lastImageHash = null;
        lastSender = sender;
        awaitedImage = null;
    }

    /**
     * Sends a copied image to the Mac.
     *
     * @param clip        a clip for which {@link #isImage} is true
     * @param isAutomatic the user has not asked for it; the image that crossed last is then not sent again, and
     *                    only the log says why an image cannot be sent
     * @return false when there is no connection or the image came from the Mac
     */
    public boolean sendImage(ClipData clip, String source, boolean isAutomatic) {
        Uri uri = clip.getItemAt(0).getUri();
        String mimeType = clip.getDescription().getMimeType(0);
        if (!connection.isConnected() || SharedFileProvider.AUTHORITY.equals(uri.getAuthority())) return false;
        fileExecutor.execute(() -> copyAndSendImage(uri, mimeType, source, isAutomatic));
        return true;
    }

    /** Sends a copy: the permission to read the image ends when something else is copied. */
    private void copyAndSendImage(Uri uri, String mimeType, String source, boolean isAutomatic) {
        File copy = null;
        try {
            Context app = context.getApplicationContext();
            String extension = extensionFor(mimeType);
            // A new file each time, because the image copied before may still be on its way to the Mac.
            copy = File.createTempFile("clip-out", extension, app.getCacheDir());
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            long size = 0;
            try (InputStream in = app.getContentResolver().openInputStream(uri);
                 FileOutputStream out = new FileOutputStream(copy)) {
                if (in == null) throw new IOException("no content");
                byte[] buffer = new byte[BUFFER_BYTES];
                int read;
                while ((read = in.read(buffer)) > 0) {
                    size += read;
                    if (size > MAX_IMAGE_BYTES) throw new IOException("larger than 20 MB");
                    digest.update(buffer, 0, read);
                    out.write(buffer, 0, read);
                }
            }
            String hash = E2EECrypto.toHex(digest.digest());
            synchronized (this) {
                // Reading takes a moment. If the connection has ended meanwhile, the image does not count as sent.
                if (!connection.isConnected() || (isAutomatic && hash.equals(lastImageHash))) return;
                rememberImage(hash, Sender.PHONE);
            }
            BridgeLog.add(source + ": image phone -> Mac (" + (size / 1024) + " KB)");
            files.sendClipboardImage(copy, app.getString(R.string.bridge_clip_file_name) + extension, mimeType);
        } catch (Exception e) {
            BridgeLog.add("Could not send the clipboard image: " + e.getMessage());
            if (!isAutomatic) mainHandler.post(() ->
                Toast.makeText(context, R.string.svc_clip_image_not_sent, Toast.LENGTH_LONG).show());
        } finally {
            if (copy != null) copy.delete();
        }
    }

    private synchronized void rememberImage(String hash, Sender sender) {
        lastImageHash = hash;
        lastText = null;
        lastSender = sender;
        awaitedImage = null;
    }

    /**
     * What the phone sent last may have been lost with the connection. It is forgotten, so that it goes out when the
     * user copies it again. What came from the Mac stays remembered, because it must not go back later either.
     */
    public synchronized void onSessionEnded() {
        if (lastSender == Sender.MAC) return;
        lastText = null;
        lastImageHash = null;
    }

    // Mac to phone

    public void receiveText(JSONObject message) {
        String text = message.optString("text", "");
        if (text.isEmpty()) return;
        boolean isSensitive = message.optBoolean("sensitive", false);
        rememberText(text, Sender.MAC);
        mainHandler.post(() -> {
            if (clipboard == null) return;
            ClipData clip = ClipData.newPlainText("Mac", text);
            if (isSensitive) markSensitive(clip.getDescription());
            clipboard.setPrimaryClip(clip);
            BridgeLog.add("Universal Clipboard: Mac -> phone (" + text.length() + " characters"
                + (isSensitive ? ", sensitive content" : "") + ")");
        });
    }

    /** The Mac is going to send an image that was copied just now. Reader thread, like the texts from the Mac. */
    public synchronized void expectImage(String transferId) {
        // An image that does not get through over Wi-Fi is announced again, for Bluetooth. It is no newer then.
        if (announcedImages.add(transferId)) awaitedImage = transferId;
    }

    /** Where {@link FileTransfers} stores an image from the Mac before it calls {@link #receiveImage}. */
    static File newImageFile(Context context, String mimeType) throws IOException {
        return File.createTempFile("mac-", extensionFor(mimeType), SharedFileProvider.clipDirectory(context));
    }

    /**
     * Puts a complete image on the phone clipboard, where apps read it through {@link SharedFileProvider}. If
     * something newer has crossed since it was announced, it is deleted instead. File executor.
     */
    public synchronized void receiveImage(String transferId, File image) throws Exception {
        announcedImages.remove(transferId);
        if (!transferId.equals(awaitedImage)) {
            image.delete();
            BridgeLog.add("Image from the Mac not used; something newer was copied while it was on its way.");
            return;
        }
        rememberImage(hashOf(image), Sender.MAC);
        deleteOtherImages(image);
        Uri uri = SharedFileProvider.clipUri(image.getName());
        mainHandler.post(() -> {
            if (clipboard == null) return;
            clipboard.setPrimaryClip(ClipData.newUri(context.getContentResolver(),
                context.getString(R.string.bridge_clip_image_label), uri));
            BridgeLog.add("Clipboard: image Mac -> phone (" + (image.length() / 1024) + " KB)");
        });
    }

    private static String hashOf(File file) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new FileInputStream(file)) {
            byte[] buffer = new byte[BUFFER_BYTES];
            int read;
            while ((read = in.read(buffer)) > 0) digest.update(buffer, 0, read);
        }
        return E2EECrypto.toHex(digest.digest());
    }

    /** The one that was on the clipboard before, and those still being written, which came too late. */
    private void deleteOtherImages(File current) {
        File[] images = SharedFileProvider.clipDirectory(context).listFiles();
        if (images == null) return;
        for (File image : images) {
            if (!image.equals(current)) image.delete();
        }
    }

    /**
     * Writes the text of a self test to the clipboard. Main thread.
     *
     * @return false if this phone has no clipboard service
     */
    boolean writeTestText(String text) {
        if (clipboard == null) return false;
        rememberText(text, Sender.MAC);
        clipboard.setPrimaryClip(ClipData.newPlainText("PocketBridge-Test", text));
        return true;
    }

    // What a clip contains

    /** Password managers flag their clips this way; the system keyboard does the same. */
    public static boolean isSensitive(ClipData clip) {
        ClipDescription description = clip != null ? clip.getDescription() : null;
        PersistableBundle extras = description != null ? description.getExtras() : null;
        return extras != null && extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE, false);
    }

    /** With this flag the keyboard and the clipboard history of the phone do not keep the text. */
    private static void markSensitive(ClipDescription description) {
        PersistableBundle extras = new PersistableBundle();
        extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
        description.setExtras(extras);
    }

    public static boolean isImage(ClipData clip) {
        if (clip == null || clip.getItemCount() == 0 || clip.getItemAt(0).getUri() == null) return false;
        ClipDescription description = clip.getDescription();
        if (description == null || description.getMimeTypeCount() == 0) return false;
        String mimeType = description.getMimeType(0);
        return mimeType != null && mimeType.startsWith("image/");
    }

    /** @return null if the clip holds no text, for example because it is a file */
    public static String textOf(Context context, ClipData clip) {
        if (clip == null || clip.getItemCount() == 0) return null;
        ClipData.Item item = clip.getItemAt(0);
        if (item.getText() == null && item.getUri() != null) return null;
        CharSequence text = item.coerceToText(context);
        return text == null || text.length() == 0 ? null : text.toString();
    }

    private static String extensionFor(String mimeType) {
        switch (mimeType) {
            case "image/jpeg": return ".jpg";
            case "image/gif": return ".gif";
            case "image/webp": return ".webp";
            default: return ".png";
        }
    }
}
