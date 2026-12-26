package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.widget.LinearLayout;
import android.widget.Switch;
import android.widget.TextView;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.R;

/** The large switch that turns the bridge on and off. A tap anywhere on the bar flips it. */
public final class MainSwitchBar {
    private final ViewKit kit;
    private final LinearLayout bar;
    private final TextView label;
    private final Switch switchView;
    /** True while the app moves the switch itself, which must not start or stop the bridge. */
    private boolean isMovedByApp;

    public MainSwitchBar(Context context, ViewKit kit, Runnable startBridge, Runnable stopBridge) {
        this.kit = kit;
        label = kit.text(17, kit.theme.text, kit.theme.bold);
        switchView = new Switch(context);
        switchView.setOnCheckedChangeListener((view, isOn) -> {
            if (isMovedByApp || isOn == BluetoothBridgeService.isServiceRunning()) return;
            if (isOn) {
                startBridge.run();
            } else {
                stopBridge.run();
            }
        });

        bar = kit.line();
        bar.setPadding(kit.dp(24), 0, kit.dp(18), 0);
        bar.setMinimumHeight(kit.dp(64));
        bar.setClipToOutline(true);
        bar.addView(label, kit.remainingWidth());
        bar.addView(switchView);
        bar.setOnClickListener(view -> switchView.toggle());
        showBar(false);
    }

    public void addTo(LinearLayout content) {
        content.addView(bar, kit.fullWidth(12));
    }

    /** Shows whether the bridge is running. */
    public void show(boolean isRunning) {
        moveSwitch(isRunning);
        showBar(isRunning);
    }

    /** Moves the switch back after the user turned it on and the bridge could not start. */
    public void switchBackOff() {
        moveSwitch(false);
    }

    private void moveSwitch(boolean isOn) {
        isMovedByApp = true;
        switchView.setChecked(isOn);
        isMovedByApp = false;
    }

    private void showBar(boolean isOn) {
        bar.setBackground(kit.tappableShape(isOn ? kit.theme.accentTint : kit.theme.card, 32));
        label.setText(isOn ? R.string.main_bridge_on : R.string.main_bridge_off);
        switchView.setContentDescription(label.getText());
    }
}
