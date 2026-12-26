package android.util;

/**
 * Stand-in for the Android class of the same name, so that classes of the phone app run unchanged on a plain JVM.
 * (android.jar only has stubs that throw.) It has only what those classes use, and ignores the flags:
 * the app always encodes with NO_WRAP and decodes with DEFAULT.
 */
public final class Base64 {
    public static final int DEFAULT = 0;
    public static final int NO_WRAP = 2;

    private Base64() {}

    public static String encodeToString(byte[] input, int flags) {
        return java.util.Base64.getEncoder().encodeToString(input);
    }

    /** Skips line breaks, as Android does. */
    public static byte[] decode(String text, int flags) {
        return java.util.Base64.getMimeDecoder().decode(text);
    }
}
