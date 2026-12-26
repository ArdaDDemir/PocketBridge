package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.BridgeState;

/**
 * The card at the top of the screen: what the bridge is doing, the verification code of the encrypted
 * connection, and a button that silences the phone while the Mac makes it ring.
 */
public final class StatusCard {
    private final Context context;
    private final ViewKit kit;
    private final ScreenTheme theme;
    private final GradientDrawable dot = new GradientDrawable();
    private final TextView title;
    private final TextView detail;
    private final TextView safetyCode;
    private final LinearLayout safetyBox;
    private final TextView encryption;
    private final TextView stopRingButton;

    public StatusCard(Context context, ViewKit kit) {
        this.context = context;
        this.kit = kit;
        theme = kit.theme;

        dot.setShape(GradientDrawable.OVAL);
        dot.setColor(ScreenTheme.GREY);
        title = kit.text(20, theme.text, theme.bold);
        title.setText(R.string.main_state_off);

        detail = kit.text(14, theme.secondaryText, theme.regular);
        detail.setPadding(kit.dp(24), kit.dp(4), 0, 0);

        safetyCode = kit.text(26, theme.text, Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        safetyCode.setLetterSpacing(0.08f);
        safetyBox = buildSafetyBox();
        safetyBox.setVisibility(View.GONE);

        encryption = kit.text(12, theme.secondaryText, theme.regular);
        encryption.setPadding(0, kit.dp(14), 0, 0);

        stopRingButton = kit.pillButton(R.string.main_stop_ring, ScreenTheme.RED, Color.WHITE);
        stopRingButton.setVisibility(View.GONE);
        stopRingButton.setOnClickListener(view -> BluetoothBridgeService.stopFindPhoneGlobal());
    }

    public void addTo(LinearLayout content) {
        LinearLayout card = kit.card();
        int side = kit.dp(ScreenTheme.CARD_INSET_DP);
        card.setPadding(side, kit.dp(20), side, kit.dp(20));
        card.addView(buildTitleLine());
        card.addView(detail);
        card.addView(safetyBox, kit.fullWidth(16));
        card.addView(encryption);
        card.addView(stopRingButton, kit.fullWidth(16));
        content.addView(card);
    }

    private LinearLayout buildTitleLine() {
        View dotView = new View(context);
        dotView.setBackground(dot);
        LinearLayout.LayoutParams dotSize = new LinearLayout.LayoutParams(kit.dp(12), kit.dp(12));
        dotSize.rightMargin = kit.dp(12);

        LinearLayout line = kit.line();
        line.addView(dotView, dotSize);
        line.addView(title);
        return line;
    }

    private LinearLayout buildSafetyBox() {
        TextView label = kit.text(13, ScreenTheme.GREEN, theme.medium);
        label.setText(R.string.main_safety_code);
        TextView hint = kit.text(12, theme.secondaryText);
        hint.setText(R.string.main_safety_hint);

        LinearLayout box = kit.column();
        box.setPadding(kit.dp(16), kit.dp(12), kit.dp(16), kit.dp(12));
        box.setBackground(kit.rounded(theme.greenTint, 18));
        box.addView(label);
        box.addView(safetyCode);
        box.addView(hint);
        return box;
    }

    public void show(BridgeState state) {
        if (state.isConnected) {
            showTitle(R.string.main_title_connected, ScreenTheme.GREEN);
        } else if (state.isServiceRunning && state.isPairingWindowOpen) {
            showTitle(R.string.main_title_pairing, theme.accent);
        } else if (state.isServiceRunning) {
            showTitle(R.string.main_title_waiting, ScreenTheme.ORANGE);
        } else {
            showTitle(R.string.main_state_off, ScreenTheme.GREY);
        }
        showDetail(state);
        showEncryption(state);
        stopRingButton.setVisibility(state.isFindingPhone ? View.VISIBLE : View.GONE);
    }

    /** The state in a few words, as {@link #show} has set it. */
    public CharSequence title() {
        return title.getText();
    }

    private void showTitle(int textRes, int dotColor) {
        title.setText(textRes);
        dot.setColor(dotColor);
    }

    private void showDetail(BridgeState state) {
        String text = state.statusText.trim();
        detail.setText(text);
        detail.setVisibility(repeatsTitle(state, text) ? View.GONE : View.VISIBLE);
    }

    /** Whether the status text only repeats the title, as "Service off" does below "Off". */
    private boolean repeatsTitle(BridgeState state, String text) {
        if (!state.isServiceRunning) {
            return text.equals(context.getString(R.string.bridge_status_service_off))
                || text.equals(context.getString(R.string.bridge_status_service_stopped));
        }
        return !state.isConnected && text.equals(context.getString(R.string.bridge_status_waiting_mac));
    }

    private void showEncryption(BridgeState state) {
        boolean hasSafetyCode = state.isConnected && !state.safetyCode.isEmpty();
        safetyBox.setVisibility(hasSafetyCode ? View.VISIBLE : View.GONE);
        if (hasSafetyCode) safetyCode.setText(state.safetyCode);

        if (state.isConnected) {
            encryption.setText(R.string.main_e2ee_on);
        } else {
            encryption.setText(state.isServiceRunning ? R.string.main_e2ee_pending : R.string.main_e2ee_off);
        }
    }
}
