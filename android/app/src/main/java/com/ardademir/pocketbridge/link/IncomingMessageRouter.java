package com.ardademir.pocketbridge.link;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.ScreenCaptureService;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.common.BridgeStatus.LinkState;
import com.ardademir.pocketbridge.features.AppUpdater;
import com.ardademir.pocketbridge.features.NotificationControl;

import org.json.JSONObject;

/**
 * Passes each message from the Mac to the part of the app that handles it: one line per message
 * type. docs/PROTOCOL.md describes the messages.
 *
 * Runs on the reader thread, so whatever takes time moves to another thread. An exception from here
 * ends the connection, see {@link MacConnection}.
 */
public final class IncomingMessageRouter {
    private final BluetoothBridgeService service;

    public IncomingMessageRouter(BluetoothBridgeService service) {
        this.service = service;
    }

    public void handle(JSONObject message) {
        String type = message.optString("type", "");
        switch (type) {
            // The link itself
            case "hello": receiveHello(message); break;
            case "ping": answerPing(message); break;
            case "selftest_req": service.selfTest.run(message); break;
            case "app_update_offer": receiveAppUpdate(message); break;

            // Data kept on the phone
            case "contacts_request": service.phoneData.sendContacts(message); break;
            case "sms_list_request": service.phoneData.sendMessages(message); break;
            case "call_log_request": service.phoneData.sendCallLog(message); break;
            case "photos_list_request": service.phoneData.sendPhotoList(message); break;
            case "photo_fetch_request": service.phoneData.sendPhoto(message); break;

            // Messages, notifications and calls
            case "sms_send": service.smsSender.send(message); break;
            case "notif_filter_sync": NotificationControl.setBlockedApps(message); break;
            case "notification_reply": NotificationControl.reply(message); break;
            case "notification_action": NotificationControl.pressButton(message); break;
            case "notification_dismiss": NotificationControl.dismiss(message); break;
            case "call_action": receiveCallAction(message); break;

            // Clipboard and files
            case "clipboard_set": service.clipboard.receiveText(message); break;
            case "wifi_file_offer": service.files.receiveOffer(message); break;
            case "file_start": service.files.receiveStart(message); break;
            case "file_chunk": service.files.receiveChunk(message); break;
            case "file_end": service.files.receiveEnd(message); break;

            // The phone, operated from the Mac
            case "handoff_open": service.launches.openLink(message.optString("url", "").trim()); break;
            case "camera_capture_request": service.launches.openCamera(); break;
            case "media_control": service.mediaControl.handle(message.optString("action", "")); break;
            case "find_phone": receiveFindPhone(message); break;
            case "mirror_start_request": service.mirrorControl.start(message); break;
            case "mirror_keyframe": ScreenCaptureService.requestKeyFrame(); break;
            case "mirror_input": service.mirrorControl.applyInput(message); break;
            case "mirror_stop": service.mirrorControl.stop(); break;

            default: BridgeLog.add("Unknown command: " + type); break;
        }
    }

    private void receiveHello(JSONObject message) {
        String macName = message.optString("deviceName", "Mac");
        BridgeStatus.set(service.getString(R.string.bridge_status_connected, macName), LinkState.CONNECTED);
        BridgeLog.add("Handshake complete: " + macName);
    }

    private void answerPing(JSONObject message) {
        try {
            JSONObject pong = new JSONObject();
            pong.put("type", "pong");
            pong.put("ts", message.optLong("ts", System.currentTimeMillis()));
            service.connection.send(pong);
        } catch (Exception ignored) {
        }
    }

    private void receiveAppUpdate(JSONObject message) {
        service.fileExecutor.execute(() -> AppUpdater.handleOffer(service, message));
    }

    private void receiveCallAction(JSONObject message) {
        service.callControl.handle(message.optString("action", ""), message.optString("number", ""));
    }

    private void receiveFindPhone(JSONObject message) {
        if ("start".equals(message.optString("action", ""))) {
            service.phoneRinger.start();
        } else {
            service.phoneRinger.stop();
        }
    }
}
