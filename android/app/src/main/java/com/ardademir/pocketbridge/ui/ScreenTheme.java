package com.ardademir.pocketbridge.ui;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Typeface;
import android.os.Build;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;

/**
 * How the main screen looks: its colors in light and dark mode, its fonts, and a window that reaches
 * behind the system bars. Android creates the activity again when the phone changes its mode, so a theme
 * never has to change. Sizes stand next to the view they belong to, except for the one that all cards share.
 */
public final class ScreenTheme {
    // The same in light and dark mode
    static final int GREEN = Color.parseColor("#2FB86B");
    static final int ORANGE = Color.parseColor("#F29D38");
    static final int GREY = Color.parseColor("#9A9A9A");
    static final int RED = Color.parseColor("#E5484D");

    /** Distance in dp from the edge of a card to its content; rows, dividers and loose texts line up on it. */
    static final int CARD_INSET_DP = 22;

    public final int background;
    final int card;
    final int text;
    public final int secondaryText;
    final int divider;
    final int accent;
    /** Spreads over whatever is tapped. */
    final int ripple;
    /** Behind the verification code. */
    final int greenTint;
    /** Behind the main switch while the bridge is on. */
    final int accentTint;

    final Typeface regular;
    final Typeface medium;
    final Typeface bold;

    private final boolean isDark;

    public ScreenTheme(Context context) {
        int nightMode = context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
        isDark = nightMode == Configuration.UI_MODE_NIGHT_YES;

        // Light mode: white cards on light grey. Dark mode: dark grey cards on true black.
        background = pick("#F2F2F2", "#000000");
        card = pick("#FCFCFC", "#171717");
        text = pick("#000000", "#FAFAFA");
        secondaryText = pick("#7A7A7A", "#9C9C9C");
        divider = pick("#E6E6E6", "#2A2A2A");
        accent = pick("#0381FE", "#3E91FF");
        ripple = pick("#14000000", "#26FFFFFF");
        greenTint = withAlpha(GREEN, isDark ? 0.16f : 0.10f);
        accentTint = withAlpha(accent, isDark ? 0.28f : 0.14f);

        // "sans-serif" is the system font; phone makers such as Samsung put their own behind that name.
        regular = Typeface.create("sans-serif", Typeface.NORMAL);
        medium = Typeface.create("sans-serif-medium", Typeface.NORMAL);
        bold = Typeface.create("sans-serif", Typeface.BOLD);
    }

    private int pick(String light, String dark) {
        return Color.parseColor(isDark ? dark : light);
    }

    private static int withAlpha(int color, float alpha) {
        return Color.argb(Math.round(255 * alpha), Color.red(color), Color.green(color), Color.blue(color));
    }

    // The window

    /**
     * Lets the screen reach behind the status bar and the navigation bar. Android 15 enforces that for apps
     * that target it; doing the same on older versions leaves one layout to look after. The screen has to
     * keep its content clear of the bars, see {@link #systemBarInsets}.
     */
    @SuppressWarnings("deprecation")
    public static void drawBehindSystemBars(Window window) {
        // Creating the decor view sets the two contrast flags below to the defaults of the system. It has to
        // exist before they are turned off, or the navigation bar gets a translucent background after all.
        View decor = window.getDecorView();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false);
        } else {
            decor.setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        window.setNavigationBarContrastEnforced(false);
        window.setStatusBarContrastEnforced(false);
    }

    /** Dark icons in the system bars in light mode, light icons in dark mode. */
    @SuppressWarnings("deprecation")
    public void applyToSystemBarIcons(Window window) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controller = window.getInsetsController();
            if (controller != null) {
                int darkIcons = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(isDark ? 0 : darkIcons, darkIcons);
            }
        } else if (!isDark) {
            View decor = window.getDecorView();
            decor.setSystemUiVisibility(decor.getSystemUiVisibility()
                | View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        }
    }

    /** How much of the window the status bar, the navigation bar and the camera cutout cover on each side. */
    @SuppressWarnings("deprecation")
    public static Insets systemBarInsets(WindowInsets insets) {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
            ? insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout())
            : insets.getSystemWindowInsets();
    }
}
