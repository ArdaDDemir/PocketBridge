package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.widget.LinearLayout;

import com.ardademir.pocketbridge.BootReceiver;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.AppSettings;

/** Whether the bridge starts together with the phone; {@link BootReceiver} reads the setting. */
public final class StartupSection {
    private final ViewKit kit;
    private final ListRow autoStartRow;

    public StartupSection(Context context, ViewKit kit) {
        this.kit = kit;
        autoStartRow = kit.rowWithSwitch(R.string.main_autostart, R.string.main_autostart_summary,
            AppSettings.startsWithPhone(context),
            (view, isOn) -> AppSettings.setStartsWithPhone(context, isOn));
    }

    public void addTo(LinearLayout content) {
        content.addView(kit.sectionHeader(R.string.main_section_startup));
        content.addView(kit.card(autoStartRow));
    }
}
