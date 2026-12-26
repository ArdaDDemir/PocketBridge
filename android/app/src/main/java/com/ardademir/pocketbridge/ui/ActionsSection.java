package com.ardademir.pocketbridge.ui;

import android.app.Activity;
import android.content.Intent;
import android.provider.Settings;
import android.widget.CompoundButton;
import android.widget.LinearLayout;
import android.widget.Toast;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.ClipboardTrampolineActivity;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.RemoteInputAccessibilityService;
import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.SystemSettings;

/**
 * What the user can send to the Mac from here: the clipboard, now or whenever something is copied, and a
 * file. It also starts the system test, which checks the connection from both ends.
 */
public final class ActionsSection {
    private final Activity activity;
    private final ViewKit kit;
    private final Runnable pickFile;
    private final Runnable refreshPermissions;
    private final ListRow liveClipboardRow;

    /**
     * @param pickFile           lets the user choose a file and sends it
     * @param refreshPermissions updates all rows that depend on permissions, those of this section included
     */
    public ActionsSection(Activity activity, ViewKit kit, Runnable pickFile, Runnable refreshPermissions) {
        this.activity = activity;
        this.kit = kit;
        this.pickFile = pickFile;
        this.refreshPermissions = refreshPermissions;
        liveClipboardRow = kit.rowWithSwitch(R.string.main_live_clipboard, R.string.main_live_clipboard_summary,
            AppSettings.isLiveClipboardOn(activity), this::onLiveClipboardSwitched);
    }

    public void addTo(LinearLayout content) {
        content.addView(kit.sectionHeader(R.string.main_section_send));
        content.addView(kit.card(
            liveClipboardRow,
            kit.rowWithChevron(R.string.main_send_clipboard_now, R.string.main_send_clipboard_now_summary,
                this::sendClipboard),
            kit.rowWithChevron(R.string.main_send_file, R.string.main_send_file_summary, pickFile),
            kit.rowWithChevron(R.string.main_self_test, R.string.main_self_test_summary, this::startSystemTest)));
        content.addView(kit.footnote(R.string.main_share_tip));
    }

    /** Live clipboard needs the accessibility service; the row says so while that is off. */
    public void refresh() {
        boolean isBlocked = AppSettings.isLiveClipboardOn(activity) && !RemoteInputAccessibilityService.isEnabled();
        liveClipboardRow.summary.setText(isBlocked
            ? R.string.main_live_clip_enable_hint : R.string.main_live_clipboard_summary);
        liveClipboardRow.summary.setTextColor(isBlocked ? ScreenTheme.RED : kit.theme.secondaryText);
    }

    private void onLiveClipboardSwitched(CompoundButton view, boolean isOn) {
        AppSettings.setLiveClipboardOn(activity, isOn);
        if (isOn && !RemoteInputAccessibilityService.isEnabled()) {
            Toast.makeText(activity, R.string.main_live_clip_toast, Toast.LENGTH_LONG).show();
            SystemSettings.open(activity, Settings.ACTION_ACCESSIBILITY_SETTINGS);
        }
        refreshPermissions.run();
    }

    /** The same as a tap on the Quick Settings tile. */
    private void sendClipboard() {
        activity.startActivity(new Intent(activity, ClipboardTrampolineActivity.class));
    }

    private void startSystemTest() {
        if (!BluetoothBridgeService.isClientConnected()) {
            Toast.makeText(activity, R.string.main_test_not_connected, Toast.LENGTH_SHORT).show();
            return;
        }
        BluetoothBridgeService.triggerSelfTestOnMac();
        Toast.makeText(activity, R.string.main_test_started, Toast.LENGTH_SHORT).show();
    }
}
