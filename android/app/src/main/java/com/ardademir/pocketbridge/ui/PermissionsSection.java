package com.ardademir.pocketbridge.ui;

import android.Manifest;
import android.app.Activity;
import android.os.Build;
import android.provider.Settings;
import android.text.TextUtils;
import android.widget.LinearLayout;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.RemoteInputAccessibilityService;
import com.ardademir.pocketbridge.common.Permissions;
import com.ardademir.pocketbridge.common.SystemSettings;
import com.ardademir.pocketbridge.features.AppUpdater;
import com.ardademir.pocketbridge.features.PhotoHelper;

import java.util.ArrayList;
import java.util.List;

/**
 * What the user has allowed the app to do: the runtime permissions, and the special access rights that
 * can only be given in the system settings. A tap on a row leads to the place where it can be changed.
 */
public final class PermissionsSection {
    private final Activity activity;
    private final ViewKit kit;
    private final ListRow runtimeRow;
    private final ListRow notificationAccessRow;
    private final ListRow accessibilityRow;
    private final ListRow updatesRow;

    /** @param requestPermissions asks for all runtime permissions that are still missing */
    public PermissionsSection(Activity activity, ViewKit kit, Runnable requestPermissions) {
        this.activity = activity;
        this.kit = kit;
        runtimeRow = kit.rowWithEndText(R.string.main_perm_runtime, R.string.main_perm_runtime_summary,
            requestPermissions);
        notificationAccessRow = kit.rowWithEndText(
            R.string.main_perm_notifications, R.string.main_perm_notifications_summary,
            () -> SystemSettings.open(activity, Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));
        accessibilityRow = kit.rowWithEndText(
            R.string.main_perm_accessibility, R.string.main_perm_accessibility_summary,
            () -> SystemSettings.open(activity, Settings.ACTION_ACCESSIBILITY_SETTINGS));
        updatesRow = kit.rowWithEndText(R.string.main_perm_updates, R.string.main_perm_updates_summary,
            () -> SystemSettings.openForThisApp(activity, Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES));
    }

    public void addTo(LinearLayout content) {
        content.addView(kit.sectionHeader(R.string.main_section_permissions));
        content.addView(kit.card(
            runtimeRow,
            notificationAccessRow,
            accessibilityRow,
            updatesRow,
            kit.rowWithChevron(R.string.main_perm_restricted, R.string.main_perm_restricted_summary,
                () -> SystemSettings.openPageOfThisApp(activity))));
    }

    /** Most of this changes in the system settings, outside the app, so everything is read again. */
    public void refresh() {
        List<String> missing = namesOfMissingPermissions();
        runtimeRow.summary.setText(missing.isEmpty()
            ? activity.getString(R.string.main_perm_runtime_ok)
            : activity.getString(R.string.main_missing, TextUtils.join(", ", missing)));
        showState(runtimeRow, missing.isEmpty());
        showState(notificationAccessRow, Permissions.isNotificationListenerEnabled(activity));
        showState(accessibilityRow, RemoteInputAccessibilityService.isEnabled());
        showState(updatesRow, AppUpdater.canInstall(activity));
    }

    /** "Off" is normal on first launch and not an error, so it is grey and not red. */
    private void showState(ListRow row, boolean isOn) {
        row.endText.setText(isOn ? R.string.main_state_on : R.string.main_state_off);
        row.endText.setTextColor(isOn ? kit.theme.accent : kit.theme.secondaryText);
    }

    /** Every runtime permission the app can use on this Android version, in the order it asks for them. */
    public static List<String> runtimePermissions() {
        List<String> permissions = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            permissions.add(Manifest.permission.BLUETOOTH_CONNECT);
            permissions.add(Manifest.permission.BLUETOOTH_SCAN);
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions.add(Manifest.permission.POST_NOTIFICATIONS);
        }
        permissions.add(Manifest.permission.READ_SMS);
        permissions.add(Manifest.permission.RECEIVE_SMS);
        permissions.add(Manifest.permission.SEND_SMS);
        permissions.add(Manifest.permission.READ_CONTACTS);
        permissions.add(Manifest.permission.READ_PHONE_STATE);
        permissions.add(Manifest.permission.READ_CALL_LOG);
        permissions.add(Manifest.permission.ANSWER_PHONE_CALLS);
        permissions.add(Manifest.permission.CALL_PHONE);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions.add(Manifest.permission.READ_MEDIA_IMAGES);
        } else {
            permissions.add(Manifest.permission.READ_EXTERNAL_STORAGE);
        }
        return permissions;
    }

    /** The missing runtime permissions as the user knows them: one name for everything about SMS, and so on. */
    private List<String> namesOfMissingPermissions() {
        List<String> names = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !hasAll(Manifest.permission.BLUETOOTH_CONNECT)) {
            names.add(activity.getString(R.string.main_perm_name_bluetooth));
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
            && !hasAll(Manifest.permission.POST_NOTIFICATIONS)) {
            names.add(activity.getString(R.string.main_perm_name_notifications));
        }
        if (!hasAll(Manifest.permission.READ_SMS, Manifest.permission.SEND_SMS, Manifest.permission.RECEIVE_SMS)) {
            names.add(activity.getString(R.string.main_perm_name_sms));
        }
        if (!hasAll(Manifest.permission.READ_CONTACTS)) {
            names.add(activity.getString(R.string.main_perm_name_contacts));
        }
        if (!hasAll(Manifest.permission.READ_PHONE_STATE, Manifest.permission.ANSWER_PHONE_CALLS,
            Manifest.permission.CALL_PHONE, Manifest.permission.READ_CALL_LOG)) {
            names.add(activity.getString(R.string.main_perm_name_calls));
        }
        if (!PhotoHelper.hasPermission(activity)) {
            names.add(activity.getString(R.string.main_perm_name_photos));
        }
        return names;
    }

    private boolean hasAll(String... permissions) {
        for (String permission : permissions) {
            if (!Permissions.has(activity, permission)) return false;
        }
        return true;
    }
}
