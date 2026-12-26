package com.ardademir.pocketbridge.features;

import android.accessibilityservice.AccessibilityService;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction;

import com.ardademir.pocketbridge.common.BridgeLog;

import java.util.List;

/**
 * The Mac keyboard for the phone: types into the text field that has the focus.
 *
 * An accessibility service cannot press keys. It replaces the whole text of the field and then puts the
 * cursor where it belongs. The work is done on the main thread, in the order of the calls.
 */
public final class RemoteKeyboard {
    private static final long HINT_INTERVAL_MS = 5_000L;

    private final AccessibilityService service;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private long lastHintMs = 0L;
    // Password fields expose only masked text, so remember what we typed into the last one.
    private AccessibilityNodeInfo passwordField;
    private String typedPassword = "";

    public RemoteKeyboard(AccessibilityService service) {
        this.service = service;
    }

    /** Inserts {@code text} at the cursor, or replaces the selection with it. */
    void type(String text) {
        if (text == null || text.isEmpty()) return;
        mainHandler.post(() -> {
            AccessibilityNodeInfo field = focusedField();
            if (field == null) return;
            int[] selection = selectionIn(field);
            replace(field, selection[0], selection[1], text);
        });
    }

    /** @param key "backspace" or "enter"; others are ignored */
    void press(String key) {
        mainHandler.post(() -> {
            AccessibilityNodeInfo field = focusedField();
            if (field == null) return;
            if ("enter".equals(key)) pressEnter(field);
            if ("backspace".equals(key)) pressBackspace(field);
        });
    }

    /** Mirroring has ended, so nobody goes on typing. Main thread. */
    public void forgetPassword() {
        passwordField = null;
        typedPassword = "";
    }

    private void pressEnter(AccessibilityNodeInfo field) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && hasAction(field, AccessibilityAction.ACTION_IME_ENTER)) {
            field.performAction(AccessibilityAction.ACTION_IME_ENTER.getId());
        } else if (field.isMultiLine()) {
            int[] selection = selectionIn(field);
            replace(field, selection[0], selection[1], "\n");
        }
    }

    private void pressBackspace(AccessibilityNodeInfo field) {
        int[] selection = selectionIn(field);
        int start = selection[0];
        int end = selection[1];
        if (start == end) {
            if (start == 0) return;
            start = textOf(field).offsetByCodePoints(start, -1); // an emoji takes two chars
        }
        replace(field, start, end, "");
    }

    private void replace(AccessibilityNodeInfo field, int start, int end, String replacement) {
        String current = textOf(field);
        String text = current.substring(0, start) + replacement + current.substring(end);
        if (setText(field, text)) setCursor(field, start + replacement.length());
    }

    /** @return null if there is none that can be typed into; the log then tells the user why */
    private AccessibilityNodeInfo focusedField() {
        AccessibilityNodeInfo field = null;
        try {
            field = service.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
            if (field != null) field.refresh(); // Android may still hand out the text before the last key
        } catch (Exception ignored) {
        }
        if (field == null || !field.isEditable()) {
            hintAtMissingField();
            return null;
        }
        if (field.isPassword() && textOf(field) == null) {
            BridgeLog.add("Keyboard: this password field is already filled on the phone (content hidden); "
                + "clear it and type again from the Mac.");
            return null;
        }
        return field;
    }

    private void hintAtMissingField() {
        long now = SystemClock.elapsedRealtime();
        if (now - lastHintMs <= HINT_INTERVAL_MS) return;
        lastHintMs = now;
        BridgeLog.add("Keyboard: tap a text field on the phone first.");
    }

    /** Field content; null for a password field whose real content we do not know. */
    private String textOf(AccessibilityNodeInfo field) {
        if (field.isShowingHintText()) return ""; // hint is not content
        CharSequence shown = field.getText();
        if (shown == null || shown.length() == 0) return "";
        if (!field.isPassword()) return shown.toString();
        boolean isKnown = field.equals(passwordField) && typedPassword.length() == shown.length();
        return isKnown ? typedPassword : null;
    }

    private boolean setText(AccessibilityNodeInfo field, String text) {
        Bundle arguments = new Bundle();
        arguments.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text);
        boolean isDone = field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, arguments);
        if (isDone && field.isPassword()) {
            passwordField = field;
            typedPassword = text;
        }
        return isDone;
    }

    /** Start and end of the selection, the same for a mere cursor; the end of the text if unknown. */
    private int[] selectionIn(AccessibilityNodeInfo field) {
        int length = textOf(field).length();
        int start = field.getTextSelectionStart();
        int end = field.getTextSelectionEnd();
        if (start < 0 || end < 0 || start > length || end > length) return new int[] { length, length };
        return new int[] { Math.min(start, end), Math.max(start, end) };
    }

    private static void setCursor(AccessibilityNodeInfo field, int position) {
        Bundle arguments = new Bundle();
        arguments.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, position);
        arguments.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, position);
        field.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, arguments);
    }

    private static boolean hasAction(AccessibilityNodeInfo field, AccessibilityAction wanted) {
        List<AccessibilityAction> actions = field.getActionList();
        if (actions == null) return false;
        for (AccessibilityAction action : actions) {
            if (action.getId() == wanted.getId()) return true;
        }
        return false;
    }
}
