package com.ardademir.pocketbridge.link;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.util.Arrays;

/**
 * Who is on the other end: the phone's permanent identity (ECDSA on P-256) and the pinned identity of its
 * Mac. The first Mac that connects is pinned (trust on first use); from then on only the same one is
 * accepted, unless the user opens the pairing window.
 *
 * The private key lives in the Android key store. Without a Context, which is how the JVM tests use this
 * class, key and pin are only in memory. The tests compile this file without the rest of the app; only
 * E2EECrypto and WifiTransfer are there.
 *
 * Signatures travel the way CryptoKit writes them, as the 64 bytes R and S (IEEE P1363). Java works with
 * ASN.1 DER instead.
 */
public final class IdentityStore {
    private static final String KEYSTORE = "AndroidKeyStore";
    private static final String KEYSTORE_ALIAS = "pocketbridge_device_id_v1";
    private static final String PREFS_NAME = "pocketbridge_identity_tofu";
    private static final String KEY_PINNED_FINGERPRINT = "pinned_mac_identity_fp";
    private static final String TRANSCRIPT_LABEL = "PocketBridge-ID-v4";
    private static final String CURVE = "secp256r1";
    private static final String SIGNATURE_ALGORITHM = "SHA256withECDSA";

    private static final int DER_SEQUENCE = 0x30;
    private static final int DER_INTEGER = 0x02;

    private final PrivateKey privateKey;
    private final ECPublicKey publicKey;
    private final Context appContext;
    private String pinInMemory;

    public IdentityStore(Context context) throws Exception {
        appContext = context != null ? context.getApplicationContext() : null;
        KeyPair keyPair = loadOrCreateKeyPair(appContext != null);
        privateKey = keyPair.getPrivate();
        publicKey = (ECPublicKey) keyPair.getPublic();
    }

    public String getLocalIdPublicKeyBase64() {
        return Base64.encodeToString(E2EECrypto.encodePublicKey(publicKey), Base64.NO_WRAP);
    }

    /** Proves that the key and the nonce of a handshake come from this phone. */
    public String signHandshake(String ephemeralPubBase64, String nonceBase64) throws Exception {
        byte[] ephemeralKey = Base64.decode(ephemeralPubBase64, Base64.DEFAULT);
        byte[] nonce = Base64.decode(nonceBase64, Base64.DEFAULT);
        if (ephemeralKey.length != 65 || nonce.length != 16) {
            throw new IllegalArgumentException("Invalid handshake key/nonce");
        }
        Signature signer = Signature.getInstance(SIGNATURE_ALGORITHM);
        signer.initSign(privateKey);
        signer.update(transcript(ephemeralKey, nonce));
        return Base64.encodeToString(derToP1363(signer.sign()), Base64.NO_WRAP);
    }

    /** Result of a successful check: the Mac's identity, and whether it was pinned just now. */
    public static final class VerifyResult {
        public final String fingerprint;
        public final boolean newlyPinned;

        private VerifyResult(String fingerprint, boolean newlyPinned) {
            this.fingerprint = fingerprint;
            this.newlyPinned = newlyPinned;
        }
    }

    /**
     * Checks that the handshake is signed by the pinned Mac, or pins the Mac if there is none yet.
     *
     * @param allowNewPin the pairing window is open: another Mac may take the place of the pinned one
     * @throws SecurityException for a wrong signature or another Mac
     */
    public VerifyResult verifyAndPinPeer(String peerIdPubBase64, String ephemeralPubBase64, String nonceBase64,
                                         String signatureBase64, boolean allowNewPin) throws Exception {
        byte[] peerIdentityKey = Base64.decode(peerIdPubBase64, Base64.DEFAULT);
        byte[] ephemeralKey = Base64.decode(ephemeralPubBase64, Base64.DEFAULT);
        byte[] nonce = Base64.decode(nonceBase64, Base64.DEFAULT);
        byte[] signature = Base64.decode(signatureBase64, Base64.DEFAULT);
        if (peerIdentityKey.length != 65 || peerIdentityKey[0] != 0x04 || ephemeralKey.length != 65
                || nonce.length != 16 || signature.length != 64) {
            throw new SecurityException("Invalid identity key or signature length");
        }

        Signature verifier = Signature.getInstance(SIGNATURE_ALGORITHM);
        verifier.initVerify(E2EECrypto.decodePublicKey(peerIdentityKey, publicKey.getParams()));
        verifier.update(transcript(ephemeralKey, nonce));
        if (!verifier.verify(p1363ToDer(signature))) {
            throw new SecurityException("Persistent device identity signature could not be verified (possible MITM)");
        }
        return checkPin(E2EECrypto.sha256Hex(peerIdentityKey), allowNewPin);
    }

    private VerifyResult checkPin(String fingerprint, boolean allowNewPin) {
        String pinned = pinnedFingerprint();
        if (fingerprint.equalsIgnoreCase(pinned)) return new VerifyResult(fingerprint, false);
        boolean hasPin = pinned != null && !pinned.isEmpty();
        if (hasPin && !allowNewPin) {
            // MacConnection recognizes this case by the word "changed".
            throw new SecurityException("CRITICAL SECURITY: Mac identity changed! Expected="
                + pinned.substring(0, 12) + " Actual=" + fingerprint.substring(0, 12));
        }
        savePin(fingerprint);
        return new VerifyResult(fingerprint, true);
    }

    private String pinnedFingerprint() {
        return appContext == null ? pinInMemory : preferences().getString(KEY_PINNED_FINGERPRINT, null);
    }

    private void savePin(String fingerprint) {
        pinInMemory = fingerprint;
        if (appContext != null) preferences().edit().putString(KEY_PINNED_FINGERPRINT, fingerprint).apply();
    }

    void clearPinnedPeer() {
        pinInMemory = null;
        if (appContext != null) preferences().edit().remove(KEY_PINNED_FINGERPRINT).apply();
    }

    private SharedPreferences preferences() {
        return appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    private static KeyPair loadOrCreateKeyPair(boolean useKeyStore) throws Exception {
        if (useKeyStore) {
            try {
                return loadOrCreateInKeyStore();
            } catch (Exception ignored) {
                // The key store does not work: go on with a key that only lives until the app restarts.
            }
        }
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec(CURVE));
        return generator.generateKeyPair();
    }

    private static KeyPair loadOrCreateInKeyStore() throws Exception {
        KeyStore keyStore = KeyStore.getInstance(KEYSTORE);
        keyStore.load(null);
        if (keyStore.containsAlias(KEYSTORE_ALIAS)) {
            KeyStore.Entry entry = keyStore.getEntry(KEYSTORE_ALIAS, null);
            if (entry instanceof KeyStore.PrivateKeyEntry) {
                KeyStore.PrivateKeyEntry saved = (KeyStore.PrivateKeyEntry) entry;
                return new KeyPair(saved.getCertificate().getPublicKey(), saved.getPrivateKey());
            }
        }
        KeyPairGenerator generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE);
        generator.initialize(new KeyGenParameterSpec.Builder(
                KEYSTORE_ALIAS, KeyProperties.PURPOSE_SIGN | KeyProperties.PURPOSE_VERIFY)
            .setAlgorithmParameterSpec(new ECGenParameterSpec(CURVE))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .build());
        return generator.generateKeyPair();
    }

    /** What both sides sign in a handshake. */
    private static byte[] transcript(byte[] ephemeralKey, byte[] nonce) {
        byte[] label = TRANSCRIPT_LABEL.getBytes(StandardCharsets.UTF_8);
        return ByteBuffer.allocate(label.length + ephemeralKey.length + nonce.length)
            .put(label).put(ephemeralKey).put(nonce).array();
    }

    private static byte[] derToP1363(byte[] der) {
        if (der == null || der.length < 8 || der[0] != DER_SEQUENCE) {
            throw new IllegalArgumentException("Invalid DER signature");
        }
        boolean hasLongLength = (der[1] & 0x80) != 0;
        int offsetOfR = hasLongLength ? 2 + (der[1] & 0x7F) : 2;
        if (der[offsetOfR] != DER_INTEGER) throw new IllegalArgumentException("DER R missing");
        int endOfR = offsetOfR + 2 + (der[offsetOfR + 1] & 0xFF);
        if (der[endOfR] != DER_INTEGER) throw new IllegalArgumentException("DER S missing");
        int endOfS = endOfR + 2 + (der[endOfR + 1] & 0xFF);
        BigInteger r = new BigInteger(1, Arrays.copyOfRange(der, offsetOfR + 2, endOfR));
        BigInteger s = new BigInteger(1, Arrays.copyOfRange(der, endOfR + 2, endOfS));
        return ByteBuffer.allocate(64).put(E2EECrypto.toFixedLength(r)).put(E2EECrypto.toFixedLength(s)).array();
    }

    private static byte[] p1363ToDer(byte[] signature) {
        byte[] r = new BigInteger(1, Arrays.copyOfRange(signature, 0, 32)).toByteArray();
        byte[] s = new BigInteger(1, Arrays.copyOfRange(signature, 32, 64)).toByteArray();
        ByteArrayOutputStream der = new ByteArrayOutputStream();
        der.write(DER_SEQUENCE);
        der.write(2 + r.length + 2 + s.length); // at most 70, so one byte is enough for the length
        writeDerInteger(der, r);
        writeDerInteger(der, s);
        return der.toByteArray();
    }

    private static void writeDerInteger(ByteArrayOutputStream der, byte[] number) {
        der.write(DER_INTEGER);
        der.write(number.length);
        der.write(number, 0, number.length);
    }
}
