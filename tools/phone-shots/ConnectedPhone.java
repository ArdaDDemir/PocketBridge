package com.ardademir.pocketbridge.common;

import android.app.Instrumentation;
import android.content.Intent;
import android.os.Bundle;

import com.ardademir.pocketbridge.MainActivity;
import com.ardademir.pocketbridge.R;

import java.lang.reflect.Field;

/**
 * Opens the main screen as if a Mac were connected, for the pictures of the website and the README: there is no
 * Mac that an emulator could connect to.
 *
 * tools/phone_shots.sh builds a copy of the app with this class in it, starts it with "am instrument" and
 * takes the picture. The real app does not contain it.
 */
public class ConnectedPhone extends Instrumentation {
    private static final String MAC_NAME = "MacBook Air";
    /** The one that the pictures of the Mac app show; see tools/snapshots/AppState+SampleData.swift. */
    private static final String SAFETY_CODE = "482 910";

    @Override
    public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start(); // calls onStart in a thread of its own
    }

    @Override
    public void onStart() {
        Intent mainScreen = new Intent(getTargetContext(), MainActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        MainActivity screen = (MainActivity) startActivitySync(mainScreen);
        waitForIdleSync(); // the screen begins with the real state: wait for it, or it would replace the made-up one
        BridgeState state = connectedState(screen);
        runOnMainSync(() -> screen.onStateUpdated(state));
        // Without finish(), which would close the app before the script has taken the picture.
    }

    private static BridgeState connectedState(MainActivity screen) {
        BridgeState state = BridgeState.capture();
        change(state, "isServiceRunning", true);
        change(state, "isConnected", true);
        change(state, "statusText", screen.getString(R.string.bridge_status_connected, MAC_NAME));
        change(state, "safetyCode", SAFETY_CODE);
        return state;
    }

    /** The app itself can only make a snapshot of the real state, and the fields of a snapshot are final. */
    private static void change(BridgeState state, String fieldName, Object value) {
        try {
            Field field = BridgeState.class.getDeclaredField(fieldName);
            field.setAccessible(true);
            field.set(state, value);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("BridgeState has no field " + fieldName + " any more", e);
        }
    }
}
