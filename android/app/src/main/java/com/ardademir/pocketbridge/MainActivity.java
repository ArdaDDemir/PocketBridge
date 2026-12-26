package com.ardademir.pocketbridge;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Insets;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import com.ardademir.pocketbridge.common.AppSettings;
import com.ardademir.pocketbridge.common.BridgeState;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.features.AppUpdater;
import com.ardademir.pocketbridge.ui.ActionsSection;
import com.ardademir.pocketbridge.ui.BackgroundSection;
import com.ardademir.pocketbridge.ui.CollapsingHeader;
import com.ardademir.pocketbridge.ui.EventLogSection;
import com.ardademir.pocketbridge.ui.MainSwitchBar;
import com.ardademir.pocketbridge.ui.PairingSection;
import com.ardademir.pocketbridge.ui.PermissionsSection;
import com.ardademir.pocketbridge.ui.ScreenTheme;
import com.ardademir.pocketbridge.ui.StartupSection;
import com.ardademir.pocketbridge.ui.StatusCard;
import com.ardademir.pocketbridge.ui.ViewKit;

import java.util.ArrayList;
import java.util.List;

/**
 * The main screen: a title that shrinks into a small bar while scrolling, the status of the bridge, its main
 * switch, and a card for each topic below. It is built in code; the project has no XML layouts.
 *
 * Every part of the screen is a class of its own that makes its views and keeps them up to date. This class
 * puts the parts together, hands each new {@link BridgeState} on to them, and does what takes an activity:
 * starting the bridge, asking for permissions and picking a file. All of it runs on the main thread.
 */
public class MainActivity extends Activity implements BridgeState.Listener {
    private static final int REQUEST_PERMISSIONS = 4001;
    private static final int REQUEST_PICK_FILE = 4002;

    // The parts of the screen from top to bottom
    private CollapsingHeader header;
    private StatusCard statusCard;
    private MainSwitchBar mainSwitch;
    private StartupSection startupSection;
    private BackgroundSection backgroundSection;
    private PairingSection pairingSection;
    private ActionsSection actionsSection;
    private PermissionsSection permissionsSection;
    private EventLogSection eventLogSection;

    /** The bridge was turned on, but the Bluetooth permission was missing: start it once the user has given it. */
    private boolean isStartPending;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        BridgeStatus.refreshIdleText(this); // idle status texts follow the app language

        ScreenTheme theme = new ScreenTheme(this);
        ScreenTheme.drawBehindSystemBars(getWindow());
        ViewKit kit = new ViewKit(this, theme);
        createParts(kit);
        setContentView(buildScreen(kit));
        theme.applyToSystemBarIcons(getWindow());
    }

    @Override
    protected void onResume() {
        super.onResume();
        BridgeStatus.setListener(this);
        refreshPermissions();
        backgroundSection.refresh();
        pairingSection.onResume();
        AppUpdater.removePermissionNotificationIfGranted(this);
    }

    @Override
    protected void onPause() {
        super.onPause();
        BridgeStatus.setListener(null);
        pairingSection.onPause();
    }

    @Override
    public void onStateUpdated(BridgeState state) {
        statusCard.show(state);
        header.setSubtitle(statusCard.title());
        mainSwitch.show(state.isServiceRunning);
        pairingSection.show(state);
        eventLogSection.show(state.logLines);
        refreshPermissions();
    }

    // Layout

    private void createParts(ViewKit kit) {
        header = new CollapsingHeader(this, kit);
        statusCard = new StatusCard(this, kit);
        mainSwitch = new MainSwitchBar(this, kit, this::startBridge, this::stopBridge);
        startupSection = new StartupSection(this, kit);
        backgroundSection = new BackgroundSection(this, kit);
        pairingSection = new PairingSection(this, kit, this::startBridge);
        actionsSection = new ActionsSection(this, kit, this::pickFile, this::refreshPermissions);
        permissionsSection = new PermissionsSection(this, kit, this::requestMissingPermissions);
        eventLogSection = new EventLogSection(this, kit);
    }

    private View buildScreen(ViewKit kit) {
        LinearLayout content = kit.column();
        header.addHeaderTo(content);
        statusCard.addTo(content);
        mainSwitch.addTo(content);
        startupSection.addTo(content);
        backgroundSection.addTo(content);
        pairingSection.addTo(content);
        actionsSection.addTo(content);
        permissionsSection.addTo(content);
        eventLogSection.addTo(content);
        content.addView(buildFooter(kit));

        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
        scroll.addView(content);
        scroll.setOnScrollChangeListener((view, x, y, oldX, oldY) -> header.onScrolled(y));

        FrameLayout screen = new FrameLayout(this);
        screen.setBackgroundColor(kit.theme.background);
        screen.addView(scroll, new FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        header.addBarTo(screen);

        // The screen reaches behind the system bars; the content must not.
        int side = kit.dp(12);
        int bottom = kit.dp(24);
        content.setPadding(side, 0, side, bottom);
        screen.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = ScreenTheme.systemBarInsets(insets);
            content.setPadding(side + bars.left, bars.top, side + bars.right, bottom + bars.bottom);
            header.setSystemBars(bars);
            return insets;
        });
        return screen;
    }

    private TextView buildFooter(ViewKit kit) {
        String version = "";
        try {
            version = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (Exception ignored) {
        }
        TextView footer = kit.text(12, kit.theme.secondaryText);
        footer.setText("PocketBridge " + version + " · " + getString(R.string.main_footer));
        footer.setGravity(Gravity.CENTER);
        footer.setPadding(0, kit.dp(24), 0, kit.dp(8));
        return footer;
    }

    // Starting and stopping the bridge

    /** For the main switch, and for the pairing window, which is of no use without the bridge. */
    private void startBridge() {
        if (!Permissions.canStartBridge(this)) {
            Toast.makeText(this, R.string.main_bt_perm_toast, Toast.LENGTH_SHORT).show();
            mainSwitch.switchBackOff();
            isStartPending = true;
            requestMissingPermissions();
            return;
        }
        startForegroundService(new Intent(this, BluetoothBridgeService.class));
    }

    private void stopBridge() {
        // Turned off by the user: it must not come back by itself after an app update (see BootReceiver).
        AppSettings.setBridgeOn(this, false);
        stopService(new Intent(this, BluetoothBridgeService.class));
    }

    // Permissions

    private void requestMissingPermissions() {
        List<String> missing = new ArrayList<>();
        for (String permission : PermissionsSection.runtimePermissions()) {
            if (!Permissions.has(this, permission)) missing.add(permission);
        }
        if (missing.isEmpty()) {
            Toast.makeText(this, R.string.main_perms_already_toast, Toast.LENGTH_SHORT).show();
        } else {
            requestPermissions(missing.toArray(new String[0]), REQUEST_PERMISSIONS);
        }
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        refreshPermissions();
        if (isStartPending && Permissions.canStartBridge(this)) startBridge();
        isStartPending = false;
    }

    private void refreshPermissions() {
        permissionsSection.refresh();
        actionsSection.refresh();
    }

    // Sending a file

    private void pickFile() {
        if (!BluetoothBridgeService.isClientConnected()) {
            Toast.makeText(this, R.string.main_not_connected_toast, Toast.LENGTH_SHORT).show();
            return;
        }
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("*/*");
        startActivityForResult(picker, REQUEST_PICK_FILE);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_PICK_FILE && resultCode == RESULT_OK && data != null && data.getData() != null) {
            boolean isSending = BluetoothBridgeService.sendFileUriGlobal(this, data.getData());
            Toast.makeText(this, isSending ? R.string.main_sending_file : R.string.main_not_connected_toast,
                Toast.LENGTH_SHORT).show();
        }
    }
}
