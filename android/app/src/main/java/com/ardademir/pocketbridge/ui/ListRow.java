package com.ardademir.pocketbridge.ui;

import android.widget.LinearLayout;
import android.widget.TextView;

/** The views of one row in a card, for the section that changes them later. Made by {@link ViewKit}. */
final class ListRow {
    final LinearLayout root;
    final TextView title;
    final TextView summary;
    /** Only in rows from {@link ViewKit#rowWithEndText}, null in all others. */
    TextView endText;

    ListRow(LinearLayout root, TextView title, TextView summary) {
        this.root = root;
        this.title = title;
        this.summary = summary;
    }

    void setOnClick(Runnable action) {
        root.setOnClickListener(view -> action.run());
    }
}
