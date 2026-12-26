package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.widget.LinearLayout;

import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.SystemSettings;

/**
 * Whether the phone lets the bridge run with the screen off: Android's battery optimization, and the
 * settings some phone makers add to it. What a tap does is in {@link BackgroundProtection}.
 */
public final class BackgroundSection {
    private final Context context;
    private final ViewKit kit;
    private final ListRow batteryRow;

    public BackgroundSection(Context context, ViewKit kit) {
        this.context = context;
        this.kit = kit;
        batteryRow = kit.rowWithEndText(R.string.bg_battery_row, R.string.bg_battery_on, this::onBatteryRowTapped);
    }

    public void addTo(LinearLayout content) {
        PhoneBrand brand = PhoneBrand.current();
        content.addView(kit.sectionHeader(R.string.bg_section));
        content.addView(brand == null ? kit.card(batteryRow) : kit.card(batteryRow, buildBrandRow(brand)));
        content.addView(kit.footnote(R.string.bg_footnote));
    }

    private ListRow buildBrandRow(PhoneBrand brand) {
        ListRow row = kit.rowWithEndText(brand.titleRes, brand.summaryRes,
            () -> BackgroundProtection.openBrandSettings(context, brand));
        row.endText.setText(R.string.bg_open);
        return row;
    }

    private void onBatteryRowTapped() {
        if (BackgroundProtection.isIgnoringBatteryOptimizations(context)) {
            SystemSettings.openPageOfThisApp(context);
        } else {
            BackgroundProtection.requestIgnoreBattery(context);
        }
    }

    /** The user changes this outside the app, so it is read again whenever the screen comes back. */
    public void refresh() {
        boolean isExempt = BackgroundProtection.isIgnoringBatteryOptimizations(context);
        batteryRow.summary.setText(isExempt ? R.string.bg_battery_off : R.string.bg_battery_on);
        batteryRow.endText.setText(isExempt ? R.string.bg_state_off : R.string.bg_state_on);
        batteryRow.endText.setTextColor(isExempt ? kit.theme.accent : ScreenTheme.ORANGE);
    }
}
