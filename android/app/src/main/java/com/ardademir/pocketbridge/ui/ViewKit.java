package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.CompoundButton;
import android.widget.LinearLayout;
import android.widget.Switch;
import android.widget.TextView;

/**
 * Makes the views the main screen consists of: cards, rows, section headers, buttons. They take their look
 * from the {@link ScreenTheme}; what they say and do is up to the caller. Sizes are in dp, text sizes in sp.
 */
public final class ViewKit {
    public final ScreenTheme theme;
    private final Context context;

    public ViewKit(Context context, ScreenTheme theme) {
        this.context = context;
        this.theme = theme;
    }

    // Cards and their rows

    /** A rounded card with the given rows, separated by thin lines. Without rows it is empty, for other views. */
    LinearLayout card(ListRow... rows) {
        LinearLayout card = column();
        card.setBackground(rounded(theme.card, 26));
        card.setClipToOutline(true); // keeps the ripples of the rows inside the rounded corners
        card.setLayoutParams(fullWidth(0));
        for (int i = 0; i < rows.length; i++) {
            if (i > 0) card.addView(divider());
            card.addView(rows[i].root);
        }
        return card;
    }

    View divider() {
        View line = new View(context);
        line.setBackgroundColor(theme.divider);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(1) / 2));
        params.leftMargin = dp(ScreenTheme.CARD_INSET_DP);
        params.rightMargin = dp(ScreenTheme.CARD_INSET_DP);
        line.setLayoutParams(params);
        return line;
    }

    /** A row with a title and a summary below it. It can be tapped; what a tap does is up to the caller. */
    ListRow row(int titleRes, String summary) {
        LinearLayout root = line();
        root.setMinimumHeight(dp(64));
        root.setPadding(dp(ScreenTheme.CARD_INSET_DP), dp(14), dp(20), dp(14));
        // The white is only the mask that limits the ripple to the row; it is never drawn.
        root.setBackground(new RippleDrawable(ColorStateList.valueOf(theme.ripple), null,
            new ColorDrawable(Color.WHITE)));
        root.setClickable(true);
        root.setFocusable(true);

        TextView title = text(17, theme.text, theme.regular);
        title.setText(titleRes);
        TextView summaryView = text(13.5f, theme.secondaryText, theme.regular);
        summaryView.setPadding(0, dp(2), 0, 0);
        summaryView.setText(summary);

        LinearLayout texts = column();
        texts.addView(title);
        texts.addView(summaryView);
        root.addView(texts, remainingWidth());
        return new ListRow(root, title, summaryView);
    }

    ListRow row(int titleRes, int summaryRes) {
        return row(titleRes, context.getString(summaryRes));
    }

    /** A row with a short text at the end, such as "On", which the caller sets. */
    ListRow rowWithEndText(int titleRes, int summaryRes, Runnable onClick) {
        ListRow row = row(titleRes, summaryRes);
        row.endText = text(14, theme.accent, theme.medium);
        row.endText.setPadding(dp(12), 0, 0, 0);
        row.root.addView(row.endText);
        row.setOnClick(onClick);
        return row;
    }

    /** A row with an arrow at the end, for a tap that leads somewhere else. */
    ListRow rowWithChevron(int titleRes, int summaryRes, Runnable onClick) {
        ListRow row = row(titleRes, summaryRes);
        TextView chevron = text(24, theme.secondaryText);
        chevron.setText("›");
        chevron.setPadding(dp(12), 0, dp(2), dp(2));
        row.root.addView(chevron);
        row.setOnClick(onClick);
        return row;
    }

    /** A row with a switch at the end; a tap anywhere on the row flips it. */
    ListRow rowWithSwitch(int titleRes, int summaryRes, boolean isOn,
                          CompoundButton.OnCheckedChangeListener onSwitched) {
        ListRow row = row(titleRes, summaryRes);
        Switch switchView = new Switch(context);
        switchView.setContentDescription(row.title.getText()); // what TalkBack calls the switch
        switchView.setChecked(isOn); // before the listener: this is not a change by the user
        switchView.setOnCheckedChangeListener(onSwitched);
        row.root.addView(switchView);
        row.setOnClick(switchView::toggle);
        return row;
    }

    // Texts and buttons

    /** The title above a card. */
    TextView sectionHeader(int textRes) {
        TextView header = text(14, theme.secondaryText, theme.medium);
        header.setText(textRes);
        header.setPadding(dp(24), dp(26), dp(24), dp(10));
        header.setAccessibilityHeading(true); // TalkBack users jump from heading to heading
        return header;
    }

    /** Small print below a card. */
    TextView footnote(int textRes) {
        TextView note = text(12, theme.secondaryText);
        note.setText(textRes);
        note.setLineSpacing(dp(2), 1f);
        note.setPadding(dp(24), dp(10), dp(24), 0);
        return note;
    }

    /** A button with round ends. */
    TextView pillButton(int textRes, int color, int textColor) {
        TextView button = text(16, textColor, theme.bold);
        button.setText(textRes);
        button.setGravity(Gravity.CENTER);
        button.setMinHeight(dp(52));
        button.setClickable(true);
        button.setBackground(tappableShape(color, 26));
        return button;
    }

    public TextView text(float sizeSp, int color, Typeface font) {
        TextView view = text(sizeSp, color);
        view.setTypeface(font);
        return view;
    }

    /** Without a font of its own the text keeps the one of the system theme; small print is set like that. */
    public TextView text(float sizeSp, int color) {
        TextView view = new TextView(context);
        view.setTextSize(sizeSp);
        view.setTextColor(color);
        return view;
    }

    // Layouts and shapes

    public LinearLayout column() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    /** Side by side, each view centered vertically. */
    LinearLayout line() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.HORIZONTAL);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }

    LinearLayout.LayoutParams fullWidth(int topMarginDp) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(topMarginDp);
        return params;
    }

    /** For the one view of a {@link #line} that takes the width the others leave. */
    LinearLayout.LayoutParams remainingWidth() {
        return new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
    }

    GradientDrawable rounded(int color, int radiusDp) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(radiusDp));
        return shape;
    }

    /** A rounded shape that shows a ripple when it is tapped. */
    Drawable tappableShape(int color, int radiusDp) {
        return new RippleDrawable(ColorStateList.valueOf(theme.ripple), rounded(color, radiusDp), null);
    }

    public int dp(int value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }
}
