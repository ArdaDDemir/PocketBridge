package com.ardademir.pocketbridge.ui;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Typeface;
import android.text.TextUtils;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import com.ardademir.pocketbridge.R;

import java.util.ArrayList;
import java.util.List;

/**
 * The latest lines of the event log. A tap on the header shows all of them; a long press on the lines
 * copies the complete log.
 */
public final class EventLogSection {
    private static final int LINES_COLLAPSED = 6;

    private final Context context;
    private final ViewKit kit;
    private final ListRow headerRow;
    private final TextView linesView;
    private List<String> lines = new ArrayList<>();
    private boolean isExpanded;

    public EventLogSection(Context context, ViewKit kit) {
        this.context = context;
        this.kit = kit;
        headerRow = kit.rowWithEndText(R.string.main_log_recent, R.string.main_log_copy_hint, this::toggleExpanded);
        headerRow.endText.setText(R.string.main_log_show_all);

        linesView = kit.text(11.5f, kit.theme.secondaryText, Typeface.MONOSPACE);
        linesView.setLineSpacing(kit.dp(2), 1f);
        int side = kit.dp(ScreenTheme.CARD_INSET_DP);
        linesView.setPadding(side, kit.dp(14), side, kit.dp(18));
        linesView.setText(R.string.main_log_empty);
        linesView.setOnLongClickListener(view -> {
            copyLines();
            return true;
        });
    }

    public void addTo(LinearLayout content) {
        LinearLayout card = kit.card(headerRow);
        card.addView(kit.divider());
        card.addView(linesView);
        content.addView(kit.sectionHeader(R.string.main_section_log));
        content.addView(card);
    }

    public void show(List<String> newLines) {
        lines = newLines;
        showLines();
    }

    private void toggleExpanded() {
        isExpanded = !isExpanded;
        showLines();
    }

    private void showLines() {
        int count = isExpanded ? lines.size() : Math.min(lines.size(), LINES_COLLAPSED);
        List<String> latest = lines.subList(lines.size() - count, lines.size());
        linesView.setText(latest.isEmpty()
            ? context.getString(R.string.main_log_empty) : TextUtils.join("\n", latest));
        headerRow.endText.setText(isExpanded ? R.string.main_log_collapse : R.string.main_log_show_all);
    }

    private void copyLines() {
        ClipboardManager clipboard = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
        if (clipboard == null) return;
        clipboard.setPrimaryClip(ClipData.newPlainText("PocketBridge log", TextUtils.join("\n", lines)));
        Toast.makeText(context, R.string.main_log_copied, Toast.LENGTH_SHORT).show();
    }
}
