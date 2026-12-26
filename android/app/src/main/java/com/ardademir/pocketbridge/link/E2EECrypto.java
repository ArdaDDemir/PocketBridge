package com.ardademir.pocketbridge.link;

import android.util.Base64;

import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.ECParameterSpec;
import java.security.spec.ECPoint;
import java.security.spec.ECPublicKeySpec;
import java.util.Arrays;
import java.util.Locale;

import javax.crypto.Cipher;
import javax.crypto.KeyAgreement;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * End-to-end encryption of one Bluetooth session, byte for byte the counterpart of E2EECrypto.swift:
 *  - ephemeral ECDH on P-256 (secp256r1); public keys travel in the 65-byte X9.63 format
 *  - HKDF-SHA256 (RFC 5869) derives one AES-256-GCM key for each direction
 *  - the 12-byte nonce is the direction plus the number of the packet; a number that does not go up is
 *    refused, so a recorded packet cannot be replayed
 *  - a 6-digit safety code that has to be the same on both screens
 *
 * "M2A" stands for Mac to Android, "A2M" for the way back. Packets may be sent and received on different
 * threads. The JVM tests compile this file without the rest of the app, so it cannot use its other classes.
 */
public final class E2EECrypto {
    private static final int PUBLIC_KEY_BYTES = 65;
    private static final byte UNCOMPRESSED_POINT = 0x04;
    private static final int COORDINATE_BYTES = 32;
    private static final int HANDSHAKE_NONCE_BYTES = 16;
    private static final String RECEIVE_KEY_INFO = "PocketBridge-M2A-v1";
    private static final String SEND_KEY_INFO = "PocketBridge-A2M-v1";
    private static final byte[] RECEIVE_NONCE_PREFIX = { 'M', '2', 'A', 0x00 };
    private static final byte[] SEND_NONCE_PREFIX = { 'A', '2', 'M', 0x00 };

    private final KeyPair keyPair;
    private final byte[] localPublicKey;
    private final byte[] localNonce = new byte[HANDSHAKE_NONCE_BYTES];

    private SecretKeySpec sendKey;
    private SecretKeySpec receiveKey;
    private long lastSentSeq = 0;
    private long lastReceivedSeq = 0;
    private boolean isEstablished = false;
    private String safetyCode = "";

    public E2EECrypto() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec("secp256r1"));
        keyPair = generator.generateKeyPair();
        localPublicKey = encodePublicKey((ECPublicKey) keyPair.getPublic());
        new SecureRandom().nextBytes(localNonce);
    }

    public String getLocalPublicKeyBase64() {
        return Base64.encodeToString(localPublicKey, Base64.NO_WRAP);
    }

    public String getLocalNonceBase64() {
        return Base64.encodeToString(localNonce, Base64.NO_WRAP);
    }

    boolean isEstablished() {
        return isEstablished;
    }

    public String getSafetyCode() {
        return safetyCode;
    }

    /** Derives the keys of the session from what the Mac sent in the handshake. */
    public synchronized void establish(String peerPubBase64, String peerNonceBase64) throws Exception {
        byte[] peerPublicKey = Base64.decode(peerPubBase64, Base64.DEFAULT);
        byte[] peerNonce = Base64.decode(peerNonceBase64, Base64.DEFAULT);
        if (peerPublicKey.length != PUBLIC_KEY_BYTES || peerPublicKey[0] != UNCOMPRESSED_POINT) {
            throw new IllegalArgumentException("Invalid X9.63 public key");
        }
        if (peerNonce.length != HANDSHAKE_NONCE_BYTES) {
            throw new IllegalArgumentException("Invalid nonce length");
        }

        // In both hashes the part of the Mac comes before the part of the phone.
        byte[] salt = sha256(peerNonce, localNonce);
        byte[] pseudoRandomKey = hmacSha256(salt, sharedSecretWith(peerPublicKey));
        receiveKey = expandKey(pseudoRandomKey, RECEIVE_KEY_INFO);
        sendKey = expandKey(pseudoRandomKey, SEND_KEY_INFO);
        safetyCode = formatSafetyCode(sha256(peerPublicKey, localPublicKey, peerNonce, localNonce));

        lastSentSeq = 0;
        lastReceivedSeq = 0;
        isEstablished = true;
    }

    /** One message on its way to the Mac: its number and the ciphertext with the tag. */
    public static final class EncryptedPacket {
        public final long seq;
        public final String ctBase64;

        private EncryptedPacket(long seq, String ctBase64) {
            this.seq = seq;
            this.ctBase64 = ctBase64;
        }
    }

    public synchronized EncryptedPacket encrypt(byte[] plaintext) throws Exception {
        if (!isEstablished) throw new IllegalStateException("E2EE session not established");
        long seq = ++lastSentSeq;
        byte[] ciphertext = cipher(Cipher.ENCRYPT_MODE, sendKey, SEND_NONCE_PREFIX, seq).doFinal(plaintext);
        return new EncryptedPacket(seq, Base64.encodeToString(ciphertext, Base64.NO_WRAP));
    }

    public synchronized byte[] decrypt(long seq, String ctBase64) throws Exception {
        if (!isEstablished) throw new IllegalStateException("E2EE session not established");
        if (seq <= lastReceivedSeq) {
            throw new SecurityException("Replayed/stale packet sequence rejected (seq=" + seq + ")");
        }
        byte[] ciphertext = Base64.decode(ctBase64, Base64.DEFAULT);
        byte[] plaintext = cipher(Cipher.DECRYPT_MODE, receiveKey, RECEIVE_NONCE_PREFIX, seq).doFinal(ciphertext);
        lastReceivedSeq = seq; // only now: a forged packet must not use up the number
        return plaintext;
    }

    private static Cipher cipher(int mode, SecretKeySpec key, byte[] noncePrefix, long seq)
            throws GeneralSecurityException {
        byte[] nonce = ByteBuffer.allocate(12).put(noncePrefix).putLong(seq).array();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        return cipher;
    }

    private byte[] sharedSecretWith(byte[] peerPublicKey) throws GeneralSecurityException {
        ECParameterSpec curve = ((ECPublicKey) keyPair.getPublic()).getParams();
        KeyAgreement agreement = KeyAgreement.getInstance("ECDH");
        agreement.init(keyPair.getPrivate());
        agreement.doPhase(decodePublicKey(peerPublicKey, curve), true);
        return agreement.generateSecret();
    }

    /** HKDF-Expand for 32 bytes, which is exactly the first block of the RFC. */
    private static SecretKeySpec expandKey(byte[] pseudoRandomKey, String info) throws GeneralSecurityException {
        byte[] block = hmacSha256(pseudoRandomKey, info.getBytes(StandardCharsets.UTF_8), new byte[] { 1 });
        return new SecretKeySpec(block, "AES");
    }

    private static byte[] hmacSha256(byte[] key, byte[]... parts) throws GeneralSecurityException {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(key, "HmacSHA256"));
        for (byte[] part : parts) mac.update(part);
        return mac.doFinal();
    }

    private static String formatSafetyCode(byte[] hash) {
        long number = ByteBuffer.wrap(hash).getInt() & 0xFFFFFFFFL;
        int code = (int) (number % 1_000_000L);
        return String.format(Locale.US, "%03d %03d", code / 1000, code % 1000);
    }

    // Formats that IdentityStore and the file transfers share

    static byte[] sha256(byte[]... parts) throws GeneralSecurityException {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        for (byte[] part : parts) digest.update(part);
        return digest.digest();
    }

    public static String sha256Hex(byte[] data) throws Exception {
        return toHex(sha256(data));
    }

    /** Lower-case hexadecimal, the way both apps write a SHA-256. */
    public static String toHex(byte[] bytes) {
        StringBuilder hex = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) hex.append(String.format(Locale.US, "%02x", b & 0xFF));
        return hex.toString();
    }

    /** X9.63, uncompressed: 0x04, then the coordinates X and Y with 32 bytes each. */
    static byte[] encodePublicKey(ECPublicKey key) {
        return ByteBuffer.allocate(PUBLIC_KEY_BYTES)
            .put(UNCOMPRESSED_POINT)
            .put(toFixedLength(key.getW().getAffineX()))
            .put(toFixedLength(key.getW().getAffineY()))
            .array();
    }

    /** The counterpart of {@link #encodePublicKey}. The caller has checked the length and the first byte. */
    static ECPublicKey decodePublicKey(byte[] encoded, ECParameterSpec curve) throws GeneralSecurityException {
        BigInteger x = new BigInteger(1, Arrays.copyOfRange(encoded, 1, 1 + COORDINATE_BYTES));
        BigInteger y = new BigInteger(1, Arrays.copyOfRange(encoded, 1 + COORDINATE_BYTES, PUBLIC_KEY_BYTES));
        return (ECPublicKey) KeyFactory.getInstance("EC")
            .generatePublic(new ECPublicKeySpec(new ECPoint(x, y), curve));
    }

    /** A number as exactly 32 bytes. BigInteger omits leading zeros, or adds one more in front as the sign. */
    static byte[] toFixedLength(BigInteger number) {
        byte[] raw = number.toByteArray();
        byte[] fixed = new byte[COORDINATE_BYTES];
        int length = Math.min(raw.length, COORDINATE_BYTES);
        System.arraycopy(raw, raw.length - length, fixed, COORDINATE_BYTES - length, length);
        return fixed;
    }
}
