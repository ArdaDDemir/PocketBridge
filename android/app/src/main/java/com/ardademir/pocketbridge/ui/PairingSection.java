package com.ardademir.pocketbridge.ui;

import android.app.Activity;
import android.app.AlertDialog;
import android.os.Handler;
import android.os.Looper;
import android.widget.LinearLayout;
import android.widget.Toast;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.BridgeState;
import com.ardademir.pocketbridge.link.PairedMac;

/**
 * Which Mac may connect: opens the pairing window and counts it down, shows the registered Mac, and
 * forgets it when the user asks for that.
 */
public final class PairingSection {
    private static final int PAIRING_WINDOW_SECONDS = 60;
    private static final long COUNTDOWN_STEP_MS = 500;

    private final Activity activity;
    private final ViewKit kit;
    private final Runnable startBridge;
    private final ListRow pairRow;
    private final ListRow registeredMacRow;
    private final ListRow resetRow;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean isCountdownScheduled;

    public PairingSection(Activity activity, ViewKit kit, Runnable startBridge) {
        this.activity = activity;
        this.kit = kit;
        this.startBridge = startBridge;

        pairRow = kit.row(R.string.main_pair_new_mac, R.string.main_pair_new_mac_summary);
        pairRow.setOnClick(this::openPairingWindow);

        // Only shows something: no ripple, nothing to tap.
        registeredMacRow = kit.row(R.string.main_registered_mac, PairedMac.displayText(activity));
        registeredMacRow.root.setClickable(false);
        registeredMacRow.root.setBackground(null);

        resetRow = kit.row(R.string.main_reset_lock, R.string.main_reset_lock_summary);
        resetRow.title.setTextColor(ScreenTheme.RED);
        resetRow.setOnClick(this::confirmReset);
    }

    public void addTo(LinearLayout content) {
        content.addView(kit.sectionHeader(R.string.main_section_pairing));
        content.addView(kit.card(pairRow, registeredMacRow, resetRow));
    }

    public void show(BridgeState state) {
        showRegisteredMac();
        if (state.isPairingWindowOpen) {
            pairRow.title.setText(R.string.main_title_pairing);
            pairRow.title.setTextColor(kit.theme.accent);
            showRemainingTime();
            scheduleCountdown();
        } else {
            pairRow.title.setText(R.string.main_pair_new_mac);
            pairRow.title.setTextColor(kit.theme.text);
            pairRow.summary.setText(R.string.main_pair_new_mac_summary);
        }
    }

    public void onResume() {
        showRegisteredMac();
        if (PairedMac.isPairingWindowOpen()) {
            scheduleCountdown();
        }
    }

    /** Nobody sees the countdown now; {@link #onResume} picks it up again. */
    public void onPause() {
        isCountdownScheduled = false;
        handler.removeCallbacksAndMessages(null);
    }

    private void showRegisteredMac() {
        registeredMacRow.summary.setText(PairedMac.displayText(activity));
        // With nothing to forget, the row stays readable but cannot be tapped.
        boolean isRegistered = PairedMac.isRegistered(activity);
        resetRow.root.setEnabled(isRegistered);
        resetRow.root.setAlpha(isRegistered ? 1f : 0.4f);
    }

    private void openPairingWindow() {
        if (!BluetoothBridgeService.isServiceRunning()) {
            startBridge.run();
        }
        PairedMac.openPairingWindow(PAIRING_WINDOW_SECONDS);
        Toast.makeText(activity, R.string.main_pair_toast, Toast.LENGTH_LONG).show();
    }

    /** Asks first: afterwards the Mac has to pair again in a new pairing window. */
    private void confirmReset() {
        new AlertDialog.Builder(activity)
            .setTitle(R.string.main_reset_dialog_title)
            .setMessage(R.string.main_reset_dialog_message)
            .setNegativeButton(R.string.main_cancel, null)
            .setPositiveButton(R.string.main_reset, (dialog, button) -> {
                BluetoothBridgeService.forgetPairedMac(activity);
                Toast.makeText(activity, R.string.main_reset_toast, Toast.LENGTH_SHORT).show();
            })
            .show();
    }

    // Countdown. A BridgeState only says that the window is open, not for how long, so this asks PairedMac.

    private void scheduleCountdown() {
        if (isCountdownScheduled) return;
        isCountdownScheduled = true;
        handler.postDelayed(this::countDown, COUNTDOWN_STEP_MS);
    }

    private void countDown() {
        isCountdownScheduled = false;
        // When the time is up, a new state follows (see PairedMac.openPairingWindow) and show() resets the row.
        if (!PairedMac.isPairingWindowOpen()) return;
        showRemainingTime();
        scheduleCountdown();
    }

    private void showRemainingTime() {
        long seconds = (PairedMac.pairingWindowRemainingMs() + 999) / 1000;
        pairRow.summary.setText(activity.getString(R.string.main_pair_countdown, seconds));
    }
}
