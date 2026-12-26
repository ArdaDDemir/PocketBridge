package com.ardademir.pocketbridge.common;

import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** The event log shown in the app: the most recent lines, kept in memory only. Any thread may write. */
public final class BridgeLog {
    private static final int MAX_LINES = 150;
    /** java.time formatter: unlike SimpleDateFormat it is safe to share between threads. */
    private static final DateTimeFormatter TIME_FORMAT =
        DateTimeFormatter.ofPattern("HH:mm:ss", Locale.US).withZone(ZoneId.systemDefault());
    private static final List<String> lines = new ArrayList<>();

    private BridgeLog() {}

    public static void add(String line) {
        String entry = "[" + TIME_FORMAT.format(Instant.now()) + "] " + line;
        synchronized (lines) {
            lines.add(entry);
            if (lines.size() > MAX_LINES) {
                lines.remove(0);
            }
        }
        BridgeStatus.notifyUi();
    }

    /** A copy of the lines, oldest first. */
    static List<String> snapshot() {
        synchronized (lines) {
            return new ArrayList<>(lines);
        }
    }
}
