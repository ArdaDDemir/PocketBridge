package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.graphics.Insets;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.ardademir.pocketbridge.R;

/**
 * The title of the screen. A large title sits low in a tall header and scrolls away with the content;
 * while it fades out, a bar with a small title fades in at the top edge.
 */
public final class CollapsingHeader {
    private static final String TITLE = "PocketBridge";
    /** Part of the screen height that the tall header takes. */
    private static final float HEADER_HEIGHT = 0.26f;
    private static final int BAR_HEIGHT_DP = 56;

    private final ViewKit kit;
    private final LinearLayout header;
    private final TextView largeTitle;
    private final TextView subtitle;
    private final FrameLayout bar;

    public CollapsingHeader(Context context, ViewKit kit) {
        this.kit = kit;
        ScreenTheme theme = kit.theme;

        largeTitle = kit.text(36, theme.text, theme.regular);
        largeTitle.setText(TITLE);
        subtitle = kit.text(15, theme.secondaryText, theme.regular);
        subtitle.setText(R.string.main_state_off);
        subtitle.setPadding(0, kit.dp(6), 0, 0);

        header = kit.column();
        header.setGravity(Gravity.BOTTOM | Gravity.START);
        header.setPadding(kit.dp(18), 0, kit.dp(18), kit.dp(26));
        int screenHeight = context.getResources().getDisplayMetrics().heightPixels;
        header.setLayoutParams(new LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, Math.round(screenHeight * HEADER_HEIGHT)));
        header.addView(largeTitle);
        header.addView(subtitle);

        TextView smallTitle = kit.text(20, theme.text, theme.bold);
        smallTitle.setText(TITLE);
        smallTitle.setGravity(Gravity.CENTER_VERTICAL);

        bar = new FrameLayout(context);
        bar.setBackgroundColor(theme.background);
        bar.setAlpha(0f);
        bar.setLayoutParams(new FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, kit.dp(BAR_HEIGHT_DP)));
        bar.addView(smallTitle, new FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.MATCH_PARENT));
    }

    public void addHeaderTo(LinearLayout content) {
        content.addView(header);
    }

    /** The bar lies on top of the scrolling content, so it has to be added after it. */
    public void addBarTo(FrameLayout screen) {
        screen.addView(bar);
    }

    public void setSubtitle(CharSequence text) {
        subtitle.setText(text);
    }

    /** The bar reaches behind the system bars; its title does not. */
    public void setSystemBars(Insets bars) {
        ViewGroup.LayoutParams params = bar.getLayoutParams();
        params.height = bars.top + kit.dp(BAR_HEIGHT_DP);
        bar.setLayoutParams(params);
        bar.setPadding(kit.dp(24) + bars.left, bars.top, kit.dp(24) + bars.right, 0);
    }

    public void onScrolled(int y) {
        int headerHeight = header.getHeight();
        if (headerHeight <= 0) return;
        float fadeStart = headerHeight * 0.35f;
        float fadeEnd = headerHeight * 0.85f;
        float progress = clamp((y - fadeStart) / (fadeEnd - fadeStart));
        largeTitle.setAlpha(1f - progress);
        subtitle.setAlpha(1f - progress);
        bar.setAlpha(progress);
        // The bar is opaque; the shadow keeps content from vanishing under a hard edge.
        bar.setElevation(kit.dp(4) * progress);
    }

    private static float clamp(float value) {
        return Math.max(0f, Math.min(1f, value));
    }
}
