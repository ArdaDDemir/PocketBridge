package com.ardademir.pocketbridge.features;

import android.app.Activity;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.telephony.SmsManager;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.link.MacConnection;

import org.json.JSONObject;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

/**
 * Sends SMS for the Mac and reports the outcome in two steps: "queued" at once, then the verdict of
 * the radio for all parts: "sent", "failed", or "unknown" when none came in time.
 *
 * Threads: messages are submitted on the io executor; the verdicts are handled on the main thread.
 */
public final class SmsSender {
    /** The radio normally confirms an SMS within seconds; never wait longer than this. */
    private static final long RESULT_TIMEOUT_MS = 120_000L;

    private final Context context;
    private final MacConnection connection;
    private final ExecutorService ioExecutor;
    private final ScheduledExecutorService watchdogExecutor;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    /**
     * SMS awaiting the radio's verdict, by request id. The io thread registers an entry before the
     * parts go out; everything after that, including removal, is on the main thread.
     */
    private final ConcurrentHashMap<String, PendingSms> pendingSms = new ConcurrentHashMap<>();

    /** An SMS whose parts are with the radio. Main thread only, once it is registered. */
    private static final class PendingSms {
        final String address;
        final int partCount;
        int finishedParts = 0;
        /** Why the first part that failed was not sent, in the user's language; null while none has. */
        String error = null;
        /** The same in English, for the event log. */
        String errorForLog = null;

        PendingSms(String address, int partCount) {
            this.address = address;
            this.partCount = partCount;
        }
    }

    public SmsSender(Context context, MacConnection connection, ExecutorService ioExecutor,
              ScheduledExecutorService watchdogExecutor) {
        this.context = context;
        this.connection = connection;
        this.ioExecutor = ioExecutor;
        this.watchdogExecutor = watchdogExecutor;
    }

    public void send(JSONObject request) {
        String requestId = request.optString("requestId", "");
        String address = request.optString("address", "");
        String body = request.optString("body", "");
        ioExecutor.execute(() -> submit(requestId, address, body));
    }

    private void submit(String requestId, String address, String body) {
        OutgoingSms sms = OutgoingSms.prepare(context, address, body, requestId);
        if (sms.error != null) {
            report(requestId, "failed", sms.error);
            BridgeLog.add("Could not send the SMS: " + sms.errorForLog);
            return;
        }
        // With the radio off the radio answers before submit() returns, so the parts are being
        // tracked before any of them goes out.
        PendingSms pending = new PendingSms(address, sms.partCount());
        pendingSms.put(requestId, pending);
        try {
            watchdogExecutor.schedule(() -> onTimeout(requestId), RESULT_TIMEOUT_MS, TimeUnit.MILLISECONDS);
        } catch (RejectedExecutionException ignored) {
            // The service is stopping; the Mac gives up on its own after a while.
        }
        String refusal = sms.submit();
        if (refusal != null) {
            mainHandler.post(() -> onRefused(requestId, pending, refusal));
            return;
        }
        report(requestId, "queued", null);
        BridgeLog.add("SMS handed to the network (" + pending.partCount
            + " parts); waiting for delivery confirmation -> " + address);
    }

    /** The radio finished sending one part or gave up on it. */
    public void onPartResult(String requestId, int resultCode) {
        mainHandler.post(() -> {
            PendingSms pending = pendingSms.get(requestId);
            if (pending == null) return; // unknown, or already settled
            pending.finishedParts++;
            if (resultCode != Activity.RESULT_OK && pending.error == null) {
                pending.error = describeError(resultCode);
                pending.errorForLog = "result code " + resultCode + " of SmsManager";
            }
            if (pending.finishedParts < pending.partCount) return;
            settle(requestId, pending);
        });
    }

    /** The radio refused the message as it was submitted; no verdict for the parts will follow. */
    private void onRefused(String requestId, PendingSms pending, String error) {
        if (pendingSms.get(requestId) != pending) return; // already settled
        pending.error = error;
        pending.errorForLog = error; // comes from the system
        settle(requestId, pending);
    }

    private void settle(String requestId, PendingSms pending) {
        pendingSms.remove(requestId);
        if (pending.error != null) {
            report(requestId, "failed", pending.error);
            BridgeLog.add("Could not send the SMS (" + pending.errorForLog + ") -> " + pending.address);
        } else {
            report(requestId, "sent", null);
            BridgeLog.add("SMS sent (network confirmed) -> " + pending.address);
        }
    }

    private void onTimeout(String requestId) {
        mainHandler.post(() -> {
            PendingSms pending = pendingSms.remove(requestId);
            if (pending == null) return;
            report(requestId, "unknown", context.getString(R.string.bridge_sms_timeout_error));
            BridgeLog.add("SMS delivery confirmation timed out -> " + pending.address);
        });
    }

    /** @param state queued, sent, failed or unknown */
    private void report(String requestId, String state, String error) {
        try {
            JSONObject result = new JSONObject();
            result.put("type", "sms_send_result");
            result.put("requestId", requestId);
            result.put("state", state);
            result.put("ok", "sent".equals(state) || "queued".equals(state));
            if (error != null) result.put("error", error);
            connection.send(result);
        } catch (Exception ignored) {
        }
    }

    /** Radio result codes of {@link SmsManager#sendTextMessage} in words the user can act on. */
    private String describeError(int resultCode) {
        switch (resultCode) {
            case SmsManager.RESULT_ERROR_RADIO_OFF: return context.getString(R.string.sms_err_radio_off);
            case SmsManager.RESULT_ERROR_NO_SERVICE: return context.getString(R.string.sms_err_no_service);
            case SmsManager.RESULT_ERROR_LIMIT_EXCEEDED: return context.getString(R.string.sms_err_limit);
            case SmsManager.RESULT_ERROR_FDN_CHECK_FAILURE: return context.getString(R.string.sms_err_fdn);
            case SmsManager.RESULT_ERROR_SHORT_CODE_NOT_ALLOWED:
            case SmsManager.RESULT_ERROR_SHORT_CODE_NEVER_ALLOWED:
                return context.getString(R.string.sms_err_short_code);
            default: return context.getString(R.string.sms_err_generic, resultCode);
        }
    }
}
