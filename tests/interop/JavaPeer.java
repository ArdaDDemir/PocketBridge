package com.ardademir.pocketbridge.link;

import java.io.BufferedReader;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.concurrent.Callable;

/**
 * The phone's half of the interop test: the classes of the phone app in a plain JVM.
 *
 * <p>main.swift starts this program. Both follow the same script and exchange one "name value" line per step over
 * stdin and stdout. This side only reports what happened; main.swift compares.
 */
public final class JavaPeer {
    private static final BufferedReader FROM_MAC =
        new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
    /** System.out would encode in the charset of the system, which loses letters such as "ğ" under LANG=C. */
    private static final PrintStream TO_MAC =
        new PrintStream(new FileOutputStream(FileDescriptor.out), true, StandardCharsets.UTF_8);

    private JavaPeer() {}

    public static void main(String[] args) throws Exception {
        E2EECrypto session = shakeHands();
        receivePacket(session);
        sendPacket(session);
        downloadFile();
        refuseLargeDownload();
        abandonDownload();
        uploadFile();
    }

    /** The steps of a real handshake: exchange signed keys, pin the Mac's identity, derive the session keys. */
    private static E2EECrypto shakeHands() throws Exception {
        E2EECrypto session = new E2EECrypto();
        IdentityStore identity = new IdentityStore(null); // without a Context, key and pin stay in memory
        send("publicKey", session.getLocalPublicKeyBase64());
        send("nonce", session.getLocalNonceBase64());
        send("identityKey", identity.getLocalIdPublicKeyBase64());
        send("identitySignature",
            identity.signHandshake(session.getLocalPublicKeyBase64(), session.getLocalNonceBase64()));

        String macKey = receive("publicKey");
        String macNonce = receive("nonce");
        String macIdentityKey = receive("identityKey");
        String macSignature = receive("identitySignature");
        send("mac", outcome(() -> pin(identity, macIdentityKey, macKey, macNonce, macSignature, false)));

        // Another Mac, with a valid signature of its own for the same handshake.
        IdentityStore impostor = new IdentityStore(null);
        String impostorSignature = impostor.signHandshake(macKey, macNonce);
        send("impostor", outcome(() ->
            pin(identity, impostor.getLocalIdPublicKeyBase64(), macKey, macNonce, impostorSignature, false)));
        send("forgery", outcome(() -> pin(identity, macIdentityKey, macKey, macNonce, impostorSignature, false)));
        // "Pair New Mac" on the phone.
        send("newMac", outcome(() ->
            pin(identity, impostor.getLocalIdPublicKeyBase64(), macKey, macNonce, impostorSignature, true)));

        session.establish(macKey, macNonce);
        send("safetyCode", session.getSafetyCode());
        return session;
    }

    private static String pin(IdentityStore identity, String peerIdentityKey, String peerKey, String peerNonce,
                              String signature, boolean pairingWindowOpen) throws Exception {
        IdentityStore.VerifyResult result =
            identity.verifyAndPinPeer(peerIdentityKey, peerKey, peerNonce, signature, pairingWindowOpen);
        return result.fingerprint + " newlyPinned=" + result.newlyPinned;
    }

    /** One packet from the Mac: first with a changed bit, then as it was sent, then a second time. */
    private static void receivePacket(E2EECrypto session) throws Exception {
        long sequence = Long.parseLong(receive("sequence"));
        String ciphertext = receive("ciphertext");
        byte[] changed = Base64.getDecoder().decode(ciphertext);
        changed[0] ^= 1;
        send("changedPacket", outcome(() -> decrypt(session, sequence, Base64.getEncoder().encodeToString(changed))));
        send("packet", outcome(() -> decrypt(session, sequence, ciphertext)));
        send("replayedPacket", outcome(() -> decrypt(session, sequence, ciphertext)));
    }

    private static String decrypt(E2EECrypto session, long sequence, String ciphertext) throws Exception {
        return new String(session.decrypt(sequence, ciphertext), StandardCharsets.UTF_8);
    }

    private static void sendPacket(E2EECrypto session) throws Exception {
        E2EECrypto.EncryptedPacket packet = session.encrypt(receive("reply").getBytes(StandardCharsets.UTF_8));
        send("sequence", String.valueOf(packet.seq));
        send("ciphertext", packet.ctBase64);
        send("nextSequence", String.valueOf(session.encrypt(new byte[0]).seq));
    }

    private static void downloadFile() throws Exception {
        int port = Integer.parseInt(receive("port"));
        String key = receive("key");
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        WifiTransfer.download(new Socket(), "127.0.0.1", port, WifiTransfer.decodeKey(key), () -> content,
            Long.MAX_VALUE);
        send("sha256", E2EECrypto.sha256Hex(content.toByteArray()));
    }

    /** The same file again, but this time it is larger than allowed. */
    private static void refuseLargeDownload() throws Exception {
        int port = Integer.parseInt(receive("port"));
        String key = receive("key");
        send("tooLarge", outcome(() -> String.valueOf(WifiTransfer.download(new Socket(), "127.0.0.1", port,
            WifiTransfer.decodeKey(key), ByteArrayOutputStream::new, 1000))));
    }

    /** Connects and leaves after the first byte, as the phone does when a download is interrupted. */
    private static void abandonDownload() throws Exception {
        int port = Integer.parseInt(receive("port"));
        receive("key");
        try (Socket socket = new Socket("127.0.0.1", port)) {
            socket.getInputStream().read();
        }
    }

    private static void uploadFile() throws Exception {
        int port = Integer.parseInt(receive("port"));
        String key = receive("key");
        byte[] content = new byte[1024 * 1024];
        new SecureRandom().nextBytes(content);
        send("sha256",
            WifiTransfer.uploadStream(new ByteArrayInputStream(content), new Socket(), "127.0.0.1", port, key));
    }

    /** What the action returns, or the name of the exception it throws. */
    private static String outcome(Callable<String> action) {
        try {
            return action.call();
        } catch (Exception e) {
            return e.getClass().getSimpleName();
        }
    }

    private static void send(String name, String value) {
        TO_MAC.println(name + " " + value);
    }

    /** Waits for the next line, which has to carry the expected name: otherwise the two sides are out of step. */
    private static String receive(String name) throws IOException {
        String line = FROM_MAC.readLine();
        if (line == null) throw new EOFException("The Mac side ended before it sent \"" + name + "\"");
        if (!line.startsWith(name + " ")) {
            throw new IOException("Expected \"" + name + "\" from the Mac side, got \"" + line + "\"");
        }
        return line.substring(name.length() + 1);
    }
}
