package com.ardademir.pocketbridge.features;

import android.content.Context;
import android.net.Uri;
import android.util.Base64;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.link.MacConnection;
import com.ardademir.pocketbridge.link.Protocol;
import com.ardademir.pocketbridge.link.WifiNetwork;
import com.ardademir.pocketbridge.link.WifiTransfer;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.TimeUnit;

/**
 * Files between phone and Mac, in both directions. Large files go over Wi-Fi ({@link WifiTransfer}):
 * the Mac opens a server and offers it, the phone connects. Small files, and those the Mac makes no
 * offer for, go in pieces over the encrypted Bluetooth link.
 *
 * Threads: each transfer runs on its own thread of the file executor. Only the files that arrive
 * over Bluetooth are put together on the reader thread.
 */
public final class FileTransfers {
    /** Why a file is sent, which decides what the receiver does with it. */
    static final String PURPOSE_FILE = "file";
    static final String PURPOSE_CLIPBOARD = "clipboard";
    static final String PURPOSE_PHOTO = "photo";

    private static final int MAX_BLUETOOTH_FILE_BYTES = 25 * 1024 * 1024;
    private static final int READ_BUFFER_BYTES = 16_384;
    private static final long WIFI_OFFER_WAIT_MS = 5_000L;

    private final BluetoothBridgeService service;
    private final MacConnection connection;
    private final ExecutorService fileExecutor;
    /** Where a transfer waits for the Wi-Fi offer from the Mac, by transfer id. */
    private final Map<String, CompletableFuture<JSONObject>> awaitedOffers = new ConcurrentHashMap<>();
    /**
     * One lock for each purpose, held while a file with that purpose goes over Bluetooth. They go one after the other,
     * because Bluetooth is slow and each file is in memory while it is sent. But a copied image, or a photo that the
     * Mac waits for, must not stand behind a long file.
     */
    private final Map<String, Object> bluetoothTurns = new ConcurrentHashMap<>();
    /** Files arriving over Bluetooth, by transfer id. Reader thread only. */
    private final Map<String, IncomingFile> incomingFiles = new HashMap<>();

    /** A file that is still arriving over Bluetooth. */
    private static final class IncomingFile {
        final String name;
        final String mimeType;
        final String purpose;
        /** 0 if the Mac did not know it. A file that grows while it is sent can be longer. */
        final int announcedSize;
        final ByteArrayOutputStream content = new ByteArrayOutputStream();

        IncomingFile(JSONObject start) {
            name = start.optString("fileName", "file.bin");
            mimeType = start.optString("mimeType", "application/octet-stream");
            purpose = start.optString("purpose", PURPOSE_FILE);
            announcedSize = start.optInt("totalSize", 0);
        }
    }

    public FileTransfers(BluetoothBridgeService service, MacConnection connection, ExecutorService fileExecutor) {
        this.service = service;
        this.connection = connection;
        this.fileExecutor = fileExecutor;
    }

    // Phone to Mac

    public void sendFile(Context context, Uri uri) {
        fileExecutor.execute(() -> send(OutgoingFile.file(context, uri)));
    }

    public void sendCameraPhoto(Context context, Uri uri) {
        fileExecutor.execute(() -> send(OutgoingFile.cameraPhoto(context, uri)));
    }

    void sendGalleryPhoto(Uri uri, String requestId) {
        fileExecutor.execute(() -> send(OutgoingFile.galleryPhoto(service, uri, requestId)));
    }

    /** Returns when the transfer is over, so that the caller can delete the image. File executor. */
    void sendClipboardImage(File image, String name, String mimeType) {
        send(OutgoingFile.clipboardImage(image, name, mimeType));
    }

    /** Returns when the transfer is over; a large file takes minutes over Bluetooth. */
    private void send(OutgoingFile file) {
        boolean isSent = file.shouldTryWifi() && sendOverWifi(file);
        if (!isSent) isSent = sendOverBluetooth(file);
        if (!isSent && file.isExpectedByMac) cancel(file);
    }

    /** @return false when the file has to go over Bluetooth */
    private boolean sendOverWifi(OutgoingFile file) {
        // Opened first, so that the Mac does not wait for a file that cannot be read.
        try (InputStream in = service.getContentResolver().openInputStream(file.uri)) {
            if (in == null) throw new IllegalStateException("Could not open the file");
            JSONObject offer = requestWifiOffer(file);
            if (offer == null) {
                BridgeLog.add("No Wi-Fi offer received; falling back to Bluetooth...");
                return false;
            }
            String host = offer.optString("host", "");
            int port = offer.optInt("port", 0);
            BridgeLog.add("Sending over Wi-Fi: " + file.name + " (" + host + ":" + port + ")");
            WifiTransfer.uploadStream(in, WifiNetwork.newSocket(service, host), host, port,
                offer.optString("keyBase64", ""));
            BridgeLog.add("Sent over Wi-Fi: " + file.name);
            return true;
        } catch (Exception e) {
            BridgeLog.add("Wi-Fi upload failed (" + e.getMessage() + "); trying Bluetooth...");
            return false;
        }
    }

    /**
     * Asks the Mac to open a Wi-Fi connection for this file. Its answer comes through {@link #receiveOffer}.
     *
     * @return null if the Mac did not answer in time
     */
    private JSONObject requestWifiOffer(OutgoingFile file) {
        CompletableFuture<JSONObject> offer = new CompletableFuture<>();
        awaitedOffers.put(file.transferId, offer);
        try {
            connection.sendAndWait(file.wifiRequest());
            file.isExpectedByMac = true;
            BridgeLog.add("Wi-Fi upload request sent: " + file.name);
            return offer.get(WIFI_OFFER_WAIT_MS, TimeUnit.MILLISECONDS);
        } catch (Exception e) {
            return null;
        } finally {
            awaitedOffers.remove(file.transferId);
        }
    }

    /** @return false when the Mac did not get the file; the event log says why */
    private boolean sendOverBluetooth(OutgoingFile file) {
        // Opened before it waits for its turn, because the app that shared the file may delete it soon.
        try (InputStream in = service.getContentResolver().openInputStream(file.uri)) {
            if (in == null) {
                BridgeLog.add("Could not read the file: " + file.name);
                return false;
            }
            synchronized (bluetoothTurns.computeIfAbsent(file.purpose, purpose -> new Object())) {
                return sendNow(file, in);
            }
        } catch (Exception e) {
            BridgeLog.add("File send error: " + e.getMessage());
            return false;
        }
    }

    /**
     * It is the turn of this file. It may have waited for minutes, so the connection can be gone.
     *
     * @return false when the Mac did not get the file
     */
    private boolean sendNow(OutgoingFile file, InputStream in) throws Exception {
        if (!connection.isConnected()) {
            BridgeLog.add("File not sent, there is no connection to the Mac: " + file.name);
            return false;
        }
        byte[] content = readForBluetooth(in);
        if (content == null) {
            BridgeLog.add("Over the 25 MB Bluetooth limit (Wi-Fi required): " + file.name);
            return false;
        }
        connection.sendAndWait(file.bluetoothStart(content.length));
        BridgeLog.add("Sending encrypted file over Bluetooth: " + file.name + " (" + content.length + " B)");
        sendChunks(file.transferId, content);
        connection.sendAndWait(file.bluetoothEnd(true));
        BridgeLog.add("File sent over Bluetooth: " + file.name);
        return true;
    }

    /**
     * Tells the Mac that a file it waits for will not come. It only believes "file_end" for a file that has
     * started, so a start goes first; if there was one already, the Mac ignores the second. The start names
     * no size, because the Mac also ignores a file that is announced as too large for Bluetooth.
     */
    private void cancel(OutgoingFile file) {
        try {
            connection.send(file.bluetoothStart(0));
            connection.send(file.bluetoothEnd(false));
        } catch (Exception ignored) {
        }
    }

    /** @return the whole file, or null if it is too large for Bluetooth */
    private static byte[] readForBluetooth(InputStream in) throws Exception {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        byte[] buffer = new byte[READ_BUFFER_BYTES];
        int read;
        while ((read = in.read(buffer)) > 0) {
            content.write(buffer, 0, read);
            if (content.size() > MAX_BLUETOOTH_FILE_BYTES) return null;
        }
        return content.toByteArray();
    }

    private void sendChunks(String transferId, byte[] content) throws Exception {
        int index = 0;
        for (int offset = 0; offset < content.length; offset += Protocol.FILE_CHUNK_BYTES) {
            int length = Math.min(Protocol.FILE_CHUNK_BYTES, content.length - offset);
            JSONObject chunk = new JSONObject();
            chunk.put("type", "file_chunk");
            chunk.put("transferId", transferId);
            chunk.put("index", index++);
            chunk.put("dataBase64", Base64.encodeToString(content, offset, length, Base64.NO_WRAP));
            connection.sendAndWait(chunk);
        }
    }

    // Wi-Fi offers from the Mac, in both directions

    /** The Mac opened a server, either with a file for the phone or for a file the phone wants to send. */
    public void receiveOffer(JSONObject offer) {
        switch (offer.optString("direction", "")) {
            case "download":
                String host = offer.optString("host", "");
                int port = offer.optInt("port", 0);
                String keyBase64 = offer.optString("keyBase64", "");
                String mimeType = offer.optString("mimeType", "application/octet-stream");
                if (PURPOSE_CLIPBOARD.equals(offer.optString("purpose", PURPOSE_FILE))) {
                    String transferId = offer.optString("transferId", "");
                    service.onClipboardImageAnnounced(transferId);
                    fileExecutor.execute(() -> downloadClipboardImage(transferId, host, port, keyBase64, mimeType));
                } else {
                    String name = offer.optString("fileName", "file.bin");
                    fileExecutor.execute(() -> downloadFile(host, port, keyBase64, name, mimeType));
                }
                break;
            case "upload":
                CompletableFuture<JSONObject> awaited = awaitedOffers.get(offer.optString("transferId", ""));
                if (awaited != null) awaited.complete(offer); // otherwise too late, the file goes over Bluetooth
                break;
            default:
                break;
        }
    }

    private void downloadFile(String host, int port, String keyBase64, String name, String mimeType) {
        BridgeLog.add("Downloading over Wi-Fi: " + name + " (" + host + ":" + port + ")");
        try (PendingDownload download = new PendingDownload(service, name, mimeType)) {
            long size = WifiTransfer.download(WifiNetwork.newSocket(service, host), host, port,
                WifiTransfer.decodeKey(keyBase64), () -> download.out, Long.MAX_VALUE);
            download.publish();
            BridgeLog.add("Downloaded over Wi-Fi -> Download/PocketBridge/" + name + " (" + size + " B)");
        } catch (Exception e) {
            BridgeLog.add("Wi-Fi download error: " + e.getMessage());
        }
    }

    private void downloadClipboardImage(String transferId, String host, int port, String keyBase64,
                                        String mimeType) {
        try {
            File image = ClipboardSync.newImageFile(service, mimeType);
            try {
                WifiTransfer.download(WifiNetwork.newSocket(service, host), host, port,
                    WifiTransfer.decodeKey(keyBase64), () -> new FileOutputStream(image),
                    ClipboardSync.MAX_IMAGE_BYTES);
            } catch (Exception e) {
                image.delete(); // a partial image
                throw e;
            }
            service.onClipboardImageReceived(transferId, image);
        } catch (Exception e) {
            BridgeLog.add("Could not fetch the clipboard image: " + e.getMessage());
        }
    }

    // Mac to phone over Bluetooth, all on the reader thread

    public void receiveStart(JSONObject message) {
        String transferId = message.optString("transferId", "");
        if (transferId.isEmpty()) return;
        IncomingFile file = new IncomingFile(message);
        incomingFiles.put(transferId, file);
        if (PURPOSE_CLIPBOARD.equals(file.purpose)) service.onClipboardImageAnnounced(transferId);
        BridgeLog.add("Receiving encrypted file over Bluetooth: " + file.name);
    }

    public void receiveChunk(JSONObject message) {
        String transferId = message.optString("transferId", "");
        String dataBase64 = message.optString("dataBase64", "");
        IncomingFile file = incomingFiles.get(transferId);
        if (file == null || dataBase64.isEmpty()) return;
        byte[] chunk = Base64.decode(dataBase64, Base64.DEFAULT);
        if (file.content.size() + chunk.length > MAX_BLUETOOTH_FILE_BYTES) {
            // Forgotten altogether, so that half a file is not taken for a complete one at the end.
            incomingFiles.remove(transferId);
            BridgeLog.add("Over the Bluetooth file limit (25 MB); receive cancelled: " + file.name);
            return;
        }
        file.content.write(chunk, 0, chunk.length);
    }

    /** The last message of a file. It also comes, with "ok" = false, when the Mac cannot send the rest. */
    public void receiveEnd(JSONObject message) {
        String transferId = message.optString("transferId", "");
        IncomingFile file = incomingFiles.remove(transferId);
        if (file == null) return;
        if (!message.optBoolean("ok", true)) {
            BridgeLog.add("The Mac cancelled the file; not saved: " + file.name);
            return;
        }
        if (file.content.size() < file.announcedSize) {
            BridgeLog.add("File incomplete (" + file.content.size() + " of " + file.announcedSize
                + " B); not saved: " + file.name);
            return;
        }
        if (PURPOSE_CLIPBOARD.equals(file.purpose)) {
            fileExecutor.execute(() -> saveClipboardImage(transferId, file));
        } else {
            saveFile(file);
        }
    }

    /** The connection is gone, and with it the rest of these files. */
    public void forgetIncomingFiles() {
        incomingFiles.clear();
    }

    private void saveClipboardImage(String transferId, IncomingFile file) {
        try {
            File image = ClipboardSync.newImageFile(service, file.mimeType);
            try (OutputStream out = new FileOutputStream(image)) {
                file.content.writeTo(out);
            }
            service.onClipboardImageReceived(transferId, image);
        } catch (Exception e) {
            BridgeLog.add("Could not save the clipboard image: " + e.getMessage());
        }
    }

    private void saveFile(IncomingFile file) {
        try (PendingDownload download = new PendingDownload(service, file.name, file.mimeType)) {
            file.content.writeTo(download.out);
            download.publish();
            BridgeLog.add("File saved -> Download/PocketBridge/" + file.name);
        } catch (Exception e) {
            BridgeLog.add("File save error: " + e.getMessage());
        }
    }
}
