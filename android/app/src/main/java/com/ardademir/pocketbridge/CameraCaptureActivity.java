package com.ardademir.pocketbridge;

import android.app.Activity;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.BridgeLog;

/**
 * Invisible screen that appears when the Mac asks for a photo. It opens the camera app and sends the
 * picture to the Mac; the picture also stays in the gallery of the phone.
 */
public class CameraCaptureActivity extends Activity {
    private static final int REQUEST_CAPTURE = 5101;
    private static final String STATE_PHOTO = "photo";

    private Uri photo;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // The screen did open, so the fallback notification is not needed.
        BluetoothBridgeService.onMacLaunchOpened(getIntent());
        if (savedInstanceState != null) {
            // The phone was turned while the camera was open. The camera's answer comes to this new instance.
            photo = savedInstanceState.getParcelable(STATE_PHOTO);
            return;
        }
        try {
            ContentValues entry = new ContentValues();
            entry.put(MediaStore.Images.Media.DISPLAY_NAME, "PocketBridge-" + System.currentTimeMillis() + ".jpg");
            entry.put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg");
            entry.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/PocketBridge");
            photo = getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, entry);

            Intent camera = new Intent(MediaStore.ACTION_IMAGE_CAPTURE);
            if (photo != null) camera.putExtra(MediaStore.EXTRA_OUTPUT, photo);
            startActivityForResult(camera, REQUEST_CAPTURE);
        } catch (Exception e) {
            BridgeLog.add("Could not start the camera: " + e.getMessage());
            Toast.makeText(this, getString(R.string.svc_camera_open_failed), Toast.LENGTH_SHORT).show();
            finish();
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putParcelable(STATE_PHOTO, photo);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_CAPTURE && resultCode == RESULT_OK && photo != null) {
            BridgeLog.add("Photo captured; sending to the Mac...");
            BluetoothBridgeService.sendCameraPhoto(this, photo);
            Toast.makeText(this, getString(R.string.svc_photo_sending), Toast.LENGTH_SHORT).show();
        } else {
            if (photo != null) {
                try { getContentResolver().delete(photo, null, null); } catch (Exception ignored) {}
            }
            BridgeLog.add("Photo capture cancelled.");
        }
        finish();
    }
}
