package com.ardademir.pocketbridge.features;

import android.Manifest;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.util.Base64;

import com.ardademir.pocketbridge.PhoneNotificationListener;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.RemoteInputAccessibilityService;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.link.E2EECrypto;
import com.ardademir.pocketbridge.link.MacConnection;
import com.ardademir.pocketbridge.link.WifiNetwork;
import com.ardademir.pocketbridge.link.WifiTransfer;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.concurrent.ExecutorService;

/**
 * The phone's half of the test center on the Mac: runs one test per request and answers with
 * "selftest_res". The Mac shows "detail" and "error" as they are, so both are localized.
 *
 * Runs on the reader thread. The two tests that need another thread answer from there.
 */
public final class SelfTestResponder {
    private final Context context;
    private final MacConnection connection;
    private final ClipboardSync clipboard;
    private final PhoneStatusReporter phoneStatus;
    private final ExecutorService fileExecutor;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    public SelfTestResponder(Context context, MacConnection connection, ClipboardSync clipboard,
                      PhoneStatusReporter phoneStatus, ExecutorService fileExecutor) {
        this.context = context;
        this.connection = connection;
        this.clipboard = clipboard;
        this.phoneStatus = phoneStatus;
        this.fileExecutor = fileExecutor;
    }

    public void run(JSONObject request) {
        String testName = request.optString("testName", "");
        BridgeLog.add("[Test] Running: " + testName);
        try {
            JSONObject answer = new JSONObject();
            answer.put("type", "selftest_res");
            answer.put("testId", request.optString("testId", ""));
            answer.put("testName", testName);
            switch (testName) {
                case "e2ee_verify": testEncryption(answer); break;
                case "echo": testEcho(request, answer); break;
                case "permissions": testPermissions(answer); break;
                case "notification_probe": testNotificationAccess(answer); break;
                case "sms_probe": testSms(answer); break;
                case "contacts_probe": testContacts(answer); break;
                case "file_hash": testFileHash(request, answer); break;
                case "capabilities": testCapabilities(answer); break;
                case "mirror_probe": testMirroring(answer); break;
                // These two send the answer themselves, from another thread.
                case "clipboard_probe": testClipboard(request, answer); return;
                case "wifi_probe": testWifi(request, answer); return;
                default:
                    answer.put("ok", false);
                    answer.put("error", context.getString(R.string.bridge_selftest_err_unknown, testName));
                    break;
            }
            connection.send(answer);
        } catch (Exception e) {
            BridgeLog.add("[Test] Error (" + testName + "): " + e.getMessage());
        }
    }

    /** The user compares the code on both screens. */
    private void testEncryption(JSONObject answer) throws JSONException {
        answer.put("ok", connection.isConnected());
        answer.put("safetyCode", BridgeStatus.safetyCode());
    }

    private void testEcho(JSONObject request, JSONObject answer) throws JSONException {
        answer.put("ok", true);
        answer.put("text", request.optString("text", ""));
    }

    private void testPermissions(JSONObject answer) throws JSONException {
        JSONObject permissions = new JSONObject();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            permissions.put("Bluetooth", has(Manifest.permission.BLUETOOTH_CONNECT));
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions.put(context.getString(R.string.bridge_perm_foreground_notif),
                has(Manifest.permission.POST_NOTIFICATIONS));
        }
        permissions.put(context.getString(R.string.bridge_perm_notif_access),
            Permissions.isNotificationListenerEnabled(context));
        permissions.put(context.getString(R.string.bridge_perm_sms_read), has(Manifest.permission.READ_SMS));
        permissions.put(context.getString(R.string.bridge_perm_sms_send), has(Manifest.permission.SEND_SMS));
        permissions.put(context.getString(R.string.bridge_perm_contacts), has(Manifest.permission.READ_CONTACTS));
        permissions.put(context.getString(R.string.bridge_perm_call_control),
            has(Manifest.permission.READ_PHONE_STATE) && has(Manifest.permission.ANSWER_PHONE_CALLS));
        answer.put("ok", true);
        answer.put("permissions", permissions);
    }

    private void testNotificationAccess(JSONObject answer) throws JSONException {
        boolean isListening = PhoneNotificationListener.getInstance() != null;
        answer.put("ok", true);
        answer.put("detail", context.getString(
            isListening ? R.string.bridge_selftest_notif_ok : R.string.bridge_selftest_notif_off));
    }

    /** Reads a few messages. Sending is not tried; only its permission is checked. */
    private void testSms(JSONObject answer) throws JSONException {
        if (!has(Manifest.permission.READ_SMS)) {
            answer.put("ok", false);
            answer.put("error", context.getString(R.string.bridge_selftest_err_readsms));
            return;
        }
        boolean canSend = has(Manifest.permission.SEND_SMS);
        int messageCount = SmsHelper.readRecentMessages(context, 10, 0).length();
        answer.put("ok", canSend);
        answer.put("detail", context.getString(R.string.bridge_selftest_sms_detail, messageCount,
            context.getString(canSend ? R.string.bridge_selftest_on : R.string.bridge_selftest_off)));
        if (!canSend) {
            answer.put("error", context.getString(R.string.bridge_selftest_sms_error, messageCount));
        }
    }

    private void testContacts(JSONObject answer) throws JSONException {
        if (!has(Manifest.permission.READ_CONTACTS)) {
            answer.put("ok", false);
            answer.put("error", context.getString(R.string.bridge_selftest_err_contacts));
            return;
        }
        JSONArray contacts = ContactHelper.readAllContacts(context, 100);
        answer.put("ok", true);
        answer.put("detail", context.getString(R.string.bridge_selftest_contacts_detail, contacts.length()));
    }

    /** The Mac compares the SHA-256 with its own, to see that file content arrives undamaged. */
    private void testFileHash(JSONObject request, JSONObject answer) throws Exception {
        byte[] content = Base64.decode(request.optString("dataBase64", ""), Base64.DEFAULT);
        String sha256 = E2EECrypto.sha256Hex(content);
        answer.put("ok", content.length > 0);
        answer.put("sha256", sha256);
        answer.put("detail", context.getString(R.string.bridge_selftest_bytes_detail, content.length));
    }

    /** Whether the phone has what the Mac can ask for: a browser, a camera, media keys, calls. */
    private void testCapabilities(JSONObject answer) throws JSONException {
        boolean hasAudio = context.getSystemService(Context.AUDIO_SERVICE) != null;
        boolean hasTelecom = context.getSystemService(Context.TELECOM_SERVICE) != null;
        boolean hasBrowser = canOpen(new Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))
            .addCategory(Intent.CATEGORY_BROWSABLE)); // must match the <queries> entry of the manifest
        boolean hasCamera = canOpen(new Intent(MediaStore.ACTION_IMAGE_CAPTURE));
        answer.put("ok", hasAudio && hasTelecom && hasBrowser);
        answer.put("detail", context.getString(R.string.bridge_selftest_caps_detail,
            okOrMissing(hasBrowser), okOrMissing(hasCamera), okOrMissing(hasAudio), okOrMissing(hasTelecom),
            phoneStatus.batteryText()));
    }

    private boolean canOpen(Intent intent) {
        return intent.resolveActivity(context.getPackageManager()) != null;
    }

    private String okOrMissing(boolean isPresent) {
        return context.getString(isPresent ? R.string.bridge_selftest_ok : R.string.bridge_selftest_missing);
    }

    /** The user allows the picture anew each time, so only the remote touch can be checked beforehand. */
    private void testMirroring(JSONObject answer) throws JSONException {
        boolean canTouch = RemoteInputAccessibilityService.isEnabled();
        answer.put("ok", canTouch);
        answer.put("detail", context.getString(
            canTouch ? R.string.bridge_selftest_mirror_ok : R.string.bridge_selftest_mirror_viewonly));
    }

    private void testClipboard(JSONObject request, JSONObject answer) {
        String text = request.optString("text", "");
        mainHandler.post(() -> {
            try {
                if (clipboard.writeTestText(text)) {
                    answer.put("ok", true);
                    answer.put("detail", context.getString(R.string.bridge_selftest_clip_detail, text));
                } else {
                    answer.put("ok", false);
                    answer.put("error", context.getString(R.string.bridge_selftest_err_clipboard));
                }
                connection.send(answer);
            } catch (Exception e) {
                sendFailure(answer, e.getMessage());
            }
        });
    }

    /** Downloads a test file from the Mac and answers with the SHA-256 of what arrived. */
    private void testWifi(JSONObject request, JSONObject answer) {
        String host = request.optString("host", "");
        int port = request.optInt("port", 0);
        String keyBase64 = request.optString("keyBase64", "");
        fileExecutor.execute(() -> {
            try {
                String sha256 = WifiTransfer.downloadAndHash(
                    WifiNetwork.newSocket(context, host), host, port, keyBase64);
                answer.put("ok", true);
                answer.put("sha256", sha256);
                connection.send(answer);
            } catch (Exception e) {
                sendFailure(answer, context.getString(R.string.bridge_selftest_err_wifi, e.getMessage()));
            }
        });
    }

    private void sendFailure(JSONObject answer, String error) {
        try {
            answer.put("ok", false);
            answer.put("error", error);
            connection.send(answer);
        } catch (Exception ignored) {
        }
    }

    private boolean has(String permission) {
        return Permissions.has(context, permission);
    }
}
