package com.ardademir.pocketbridge.ui;

import android.content.ComponentName;
import android.os.Build;

import com.ardademir.pocketbridge.R;

import java.util.Locale;

/**
 * Phone makers whose systems stop background apps on their own, on top of Android's battery optimization,
 * and the settings screens where the user can exempt an app.
 *
 * There is no public API for these screens. Their names differ between system versions, so every brand
 * lists several; the first one that opens is used.
 */
enum PhoneBrand {
    XIAOMI(R.string.bg_xiaomi_title, R.string.bg_xiaomi_summary,
        new String[] {"xiaomi", "redmi", "poco"},
        screen("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
        screen("com.miui.securitycenter", "com.miui.powercenter.PowerSettings")),
    HUAWEI(R.string.bg_huawei_title, R.string.bg_huawei_summary,
        new String[] {"huawei", "honor"},
        screen("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.provider.StartupAppProvider"),
        screen("com.huawei.systemmanager", "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"),
        screen("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
        screen("com.huawei.systemmanager", "com.huawei.systemmanager.power.ui.HwPowerManagerActivity")),
    OPPO(R.string.bg_oppo_title, R.string.bg_oppo_summary,
        new String[] {"oppo", "realme", "plus"}, // "plus" is for OnePlus
        screen("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
        screen("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
        screen("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"),
        screen("com.oneplus.security", "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity")),
    VIVO(R.string.bg_vivo_title, R.string.bg_vivo_summary,
        new String[] {"vivo", "iqoo"},
        screen("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
        screen("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
        screen("com.vivo.abe", "com.vivo.applicationbehengine.ui.ExcessivePowerManagerActivity")),
    SAMSUNG(R.string.bg_samsung_title, R.string.bg_samsung_summary,
        new String[] {"samsung"},
        screen("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity"),
        screen("com.samsung.android.lool", "com.samsung.android.sm.battery.ui.BatteryActivity"),
        screen("com.android.settings", "com.android.settings.Settings$BatteryActivity"));

    /** What the maker calls the setting, and what to change there. */
    final int titleRes;
    final int summaryRes;
    /** The best screen first. */
    final ComponentName[] settingsScreens;
    /** Parts of the manufacturer or brand name, in lower case. */
    private final String[] names;

    PhoneBrand(int titleRes, int summaryRes, String[] names, ComponentName... settingsScreens) {
        this.titleRes = titleRes;
        this.summaryRes = summaryRes;
        this.names = names;
        this.settingsScreens = settingsScreens;
    }

    /** The brand of this phone, or null when its maker adds nothing to Android's own limits. */
    static PhoneBrand current() {
        // Locale.ROOT, because the Turkish lower case of "XIAOMI" has a dotless i in it.
        String makerAndBrand = (Build.MANUFACTURER + " " + Build.BRAND).toLowerCase(Locale.ROOT);
        for (PhoneBrand brand : values()) {
            for (String name : brand.names) {
                if (makerAndBrand.contains(name)) return brand;
            }
        }
        return null;
    }

    private static ComponentName screen(String packageName, String activityName) {
        return new ComponentName(packageName, activityName);
    }
}
