package com.ardademir.pocketbridge.link;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothServerSocket;
import android.bluetooth.BluetoothSocket;
import android.content.Context;
import android.os.SystemClock;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.PhoneNotificationListener;
import com.ardademir.pocketbridge.R;
import com.ardademir.pocketbridge.common.BridgeLog;
import com.ardademir.pocketbridge.common.BridgeStatus;
import com.ardademir.pocketbridge.common.BridgeStatus.LinkState;
import com.ardademir.pocketbridge.common.Permissions;

import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Future;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/**
 * The Bluetooth link to the Mac: waits for the paired Mac, sets up the encrypted session and passes
 * every message on to the service.
 *
 * Threads: accepting, the handshake and reading all happen on one thread, the "reader thread".
 * Messages are encrypted and written on the write executor, in the order they were sent. The
 * watchdogs run on their own executor and only ever close the socket. {@link #closeClient} and
 * {@link #send} may be called from any thread.
 */
public final class MacConnection {
    /** Mac must complete key_exchange within this window or the socket is dropped. */
    private static final long HANDSHAKE_TIMEOUT_MS = 15_000L;
    /** Mac pings every 150 s; no inbound frame for this long means the link is dead. */
    private static final long IDLE_TIMEOUT_MS = 400_000L;
    /** Idle check cadence: rare on purpose so an idle connection barely wakes the CPU. */
    private static final long IDLE_CHECK_PERIOD_MS = 60_000L;
    private static final long BLUETOOTH_OFF_PAUSE_MS = 3_000L;
    private static final long ACCEPT_ERROR_PAUSE_MS = 2_500L;
    /** Gives RFCOMM a moment to flush an error frame before the socket is closed. */
    private static final long ERROR_FLUSH_MS = 300L;

    private final BluetoothBridgeService service;
    private final ExecutorService writeExecutor;
    private final ScheduledExecutorService watchdogExecutor;

    private volatile boolean isRunning = false;
    private Thread readerThread;
    private BluetoothServerSocket serverSocket;
    private IdentityStore identityStore;

    // The connected Mac. Set on the reader thread, cleared by closeClient() on any thread. Always
    // read the fields anew: once they are cleared, nothing more may be handled or sent.
    private volatile BluetoothSocket clientSocket;
    private volatile OutputStream clientOut;
    private volatile E2EECrypto cryptoSession;
    private volatile boolean isHandshakeDone = false;
    private volatile long lastReceivedMs = 0L;

    public MacConnection(BluetoothBridgeService service, ExecutorService writeExecutor,
                  ScheduledExecutorService watchdogExecutor) {
        this.service = service;
        this.writeExecutor = writeExecutor;
        this.watchdogExecutor = watchdogExecutor;
    }

    // Life cycle, called by the service on the main thread

    /** Loads the identity key of the phone early; a failure is logged and tried again per connection. */
    public void loadIdentity() {
        try {
            identityStore = new IdentityStore(service);
        } catch (Exception e) {
            BridgeLog.add("IdentityStore error: " + e.getMessage());
        }
    }

    public void start() {
        if (isRunning) return;
        isRunning = true;
        ensureReaderRunning();
    }

    /** Lets the loops end. Closing the sockets wakes them up; that is a separate, later step. */
    public void stop() {
        isRunning = false;
    }

    public boolean isRunning() {
        return isRunning;
    }

    public void onBluetoothStateChanged(int state) {
        if (state == BluetoothAdapter.STATE_OFF || state == BluetoothAdapter.STATE_TURNING_OFF) {
            closeClient();
            closeServer();
            showBluetoothOff();
            BridgeLog.add("Bluetooth turned off; standing by.");
        } else if (state == BluetoothAdapter.STATE_ON && isRunning) {
            BridgeLog.add("Bluetooth turned back on; restarting the RFCOMM server.");
            ensureReaderRunning();
        }
    }

    private void ensureReaderRunning() {
        if (readerThread != null && readerThread.isAlive()) return;
        readerThread = new Thread(this::acceptLoop, "PocketBridge-Reader");
        readerThread.start();
    }

    // Waiting for the Mac

    private void acceptLoop() {
        BluetoothManager manager = (BluetoothManager) service.getSystemService(Context.BLUETOOTH_SERVICE);
        BluetoothAdapter adapter = manager != null ? manager.getAdapter() : BluetoothAdapter.getDefaultAdapter();
        if (adapter == null) {
            giveUp(R.string.bridge_status_no_bt_hardware, LinkState.WAITING);
            return;
        }
        while (isRunning) {
            if (!adapter.isEnabled()) {
                showBluetoothOff();
                if (!pause(BLUETOOTH_OFF_PAUSE_MS)) break;
                continue;
            }
            if (!Permissions.canStartBridge(service)) {
                giveUp(R.string.bridge_status_btconnect_permission_missing, LinkState.PERMISSION_REQUIRED);
                return;
            }
            try {
                acceptAndServe(adapter);
            } catch (Exception e) {
                closeServer();
                if (isRunning && adapter.isEnabled()) {
                    BridgeLog.add("Accept loop: " + e.getMessage());
                    if (!pause(ACCEPT_ERROR_PAUSE_MS)) break;
                }
            }
        }
    }

    /** Waits for one connection and serves it until it ends. */
    private void acceptAndServe(BluetoothAdapter adapter) throws Exception {
        BridgeStatus.set(service.getString(R.string.bridge_status_waiting_mac), LinkState.WAITING);
        BridgeLog.add("Bluetooth RFCOMM server opened (" + Protocol.SERVICE_NAME + ").");
        serverSocket = adapter.listenUsingRfcommWithServiceRecord(Protocol.SERVICE_NAME, Protocol.SERVICE_UUID);
        BluetoothSocket socket = serverSocket.accept();
        closeServer();
        if (!isRunning) {
            socket.close();
            return;
        }
        // Asked before the authorization, which closes the pairing window.
        boolean mayPinNewIdentity = PairedMac.isPairingWindowOpen();
        if (!PairedMac.authorize(service, socket.getRemoteDevice())) {
            sendPlainErrorAndClose(socket, "not_authorized", service.getString(R.string.bridge_err_not_authorized));
            return;
        }
        serveClient(socket, mayPinNewIdentity);
    }

    /** Without Bluetooth hardware or permission the service has nothing to do and stops itself. */
    private void giveUp(int statusTextRes, LinkState state) {
        BridgeStatus.set(service.getString(statusTextRes), state);
        isRunning = false;
        service.stopSelf();
    }

    private void showBluetoothOff() {
        BridgeStatus.set(service.getString(R.string.bridge_status_bt_off_auto), LinkState.BLUETOOTH_OFF);
    }

    /** @return false when the thread was interrupted and should end */
    private static boolean pause(long durationMs) {
        try {
            Thread.sleep(durationMs);
            return true;
        } catch (InterruptedException e) {
            return false;
        }
    }

    // One connected Mac

    /** Handshake, then the encrypted session. Any exception on the way ends the connection. */
    private void serveClient(BluetoothSocket socket, boolean mayPinNewIdentity) {
        clientSocket = socket;
        String macName = PairedMac.nameOf(socket.getRemoteDevice());
        isHandshakeDone = false;
        lastReceivedMs = SystemClock.elapsedRealtime();
        ScheduledFuture<?>[] watchdogs = startWatchdogs(socket);
        try {
            clientOut = socket.getOutputStream();
            InputStream in = socket.getInputStream();
            cryptoSession = new E2EECrypto();
            BridgeStatus.setSafetyCode("");
            PhoneNotificationListener.resetSessionIconCache();
            BridgeStatus.set(service.getString(R.string.bridge_status_handshake, macName), LinkState.WAITING);
            BridgeLog.add("Mac connected (" + macName + "); waiting for the TOFU-signed P-256 ECDH handshake...");

            if (!performHandshake(in, mayPinNewIdentity)) return;
            isHandshakeDone = true;
            BridgeStatus.setSafetyCode(cryptoSession.getSafetyCode());
            BridgeStatus.set(service.getString(R.string.bridge_status_connected, macName), LinkState.CONNECTED);
            BridgeLog.add("Encrypted session established (AES-256-GCM, TOFU). Safety code: "
                + BridgeStatus.safetyCode());

            service.onSessionEstablished();
            readMessages(socket, in);
        } catch (Exception e) {
            BridgeLog.add("Connection lost / refused: " + e.getMessage());
        } finally {
            for (ScheduledFuture<?> watchdog : watchdogs) watchdog.cancel(false);
            isHandshakeDone = false;
            closeClient(); // first: without a connection, nothing more is taken for sent
            service.onSessionEnded();
        }
    }

    /**
     * The Mac sends its ephemeral key signed with its identity key; the phone answers in kind.
     *
     * @return false when the Mac was refused; it has been told the reason
     */
    private boolean performHandshake(InputStream in, boolean mayPinNewIdentity) throws Exception {
        JSONObject request = Protocol.readFrame(in);
        lastReceivedMs = SystemClock.elapsedRealtime();
        if (!"key_exchange".equals(request.optString("type", ""))) {
            BridgeLog.add("SECURITY: packet rejected before the E2EE key exchange.");
            sendPlainError(clientOut, "bad_handshake", service.getString(R.string.bridge_err_bad_handshake_first));
            return false;
        }
        String macPublicKey = request.optString("pubKey", "");
        String macNonce = request.optString("nonce", "");
        if (identityStore == null) {
            identityStore = new IdentityStore(service);
        }
        if (!verifyMacIdentity(request, macPublicKey, macNonce, mayPinNewIdentity)) return false;

        JSONObject reply = new JSONObject();
        reply.put("type", "key_exchange");
        reply.put("pubKey", cryptoSession.getLocalPublicKeyBase64());
        reply.put("nonce", cryptoSession.getLocalNonceBase64());
        reply.put("idPubKey", identityStore.getLocalIdPublicKeyBase64());
        reply.put("idSig", identityStore.signHandshake(
            cryptoSession.getLocalPublicKeyBase64(), cryptoSession.getLocalNonceBase64()));
        reply.put("protocolVersion", Protocol.PROTOCOL_VERSION);
        Protocol.writeFrame(clientOut, reply);

        cryptoSession.establish(macPublicKey, macNonce);
        return true;
    }

    private boolean verifyMacIdentity(JSONObject request, String macPublicKey, String macNonce,
                                      boolean mayPinNewIdentity) {
        IdentityStore.VerifyResult identity;
        try {
            identity = identityStore.verifyAndPinPeer(request.optString("idPubKey", ""), macPublicKey, macNonce,
                request.optString("idSig", ""), mayPinNewIdentity);
        } catch (Exception e) {
            String reason = e.getMessage() != null ? e.getMessage() : e.toString();
            boolean hasChanged = reason.contains("changed");
            BridgeLog.add("SECURITY: Mac identity rejected: " + reason
                + (hasChanged ? " — tap 'Pair New Mac' and connect again." : ""));
            sendPlainError(clientOut, hasChanged ? "identity_changed" : "bad_handshake", reason);
            return false;
        }
        BridgeLog.add("TOFU Mac identity verified: " + identity.fingerprint.substring(0, 12)
            + (identity.newlyPinned ? " (NEWLY PINNED)" : " (MATCHED)"));
        return true;
    }

    /** After the handshake only encrypted "enc" envelopes are accepted. */
    private void readMessages(BluetoothSocket socket, InputStream in) throws Exception {
        while (isRunning && socket.isConnected()) {
            JSONObject envelope = Protocol.readFrame(in);
            lastReceivedMs = SystemClock.elapsedRealtime();
            if (!"enc".equals(envelope.optString("type", ""))) {
                BridgeLog.add("SECURITY: plain-text packet rejected inside the encrypted session ("
                    + envelope.optString("type") + ").");
                continue;
            }
            byte[] plain = cryptoSession.decrypt(envelope.optLong("seq", 0), envelope.optString("ct", ""));
            service.onMessage(new JSONObject(new String(plain, StandardCharsets.UTF_8)));
        }
    }

    /**
     * Closes the client socket if the handshake stalls or the link goes silent. Closing the
     * socket unblocks the reader thread, so the accept loop can listen for the Mac again
     * (BluetoothSocket has no read timeout of its own).
     */
    private ScheduledFuture<?>[] startWatchdogs(BluetoothSocket socket) {
        ScheduledFuture<?> handshake = watchdogExecutor.schedule(() -> {
            if (clientSocket != socket || isHandshakeDone) return;
            BridgeLog.add("Handshake did not complete within " + (HANDSHAKE_TIMEOUT_MS / 1000)
                + " s; closing the connection.");
            sendPlainError(clientOut, "handshake_timeout", service.getString(R.string.bridge_err_handshake_timeout));
            closeQuietly(socket);
        }, HANDSHAKE_TIMEOUT_MS, TimeUnit.MILLISECONDS);
        ScheduledFuture<?> idle = watchdogExecutor.scheduleWithFixedDelay(() -> {
            if (clientSocket != socket || !isHandshakeDone) return;
            if (SystemClock.elapsedRealtime() - lastReceivedMs > IDLE_TIMEOUT_MS) {
                BridgeLog.add("No data from the Mac for " + (IDLE_TIMEOUT_MS / 1000)
                    + " s; closing the dead connection.");
                closeQuietly(socket);
            }
        }, IDLE_CHECK_PERIOD_MS, IDLE_CHECK_PERIOD_MS, TimeUnit.MILLISECONDS);
        return new ScheduledFuture<?>[] { handshake, idle };
    }

    // Sending

    /** Only true with an established encrypted session. */
    public boolean isConnected() {
        E2EECrypto crypto = cryptoSession;
        return clientOut != null && crypto != null && crypto.isEstablished();
    }

    /**
     * Encrypts and sends a message; without an encrypted session it is dropped. The message is
     * serialized later, on the write executor, so the caller must not change it afterwards.
     */
    public void send(JSONObject message) {
        OutputStream out = clientOut;
        E2EECrypto crypto = cryptoSession;
        if (out == null || crypto == null || !crypto.isEstablished()) return;
        writeExecutor.execute(() -> {
            try {
                encryptAndWrite(message, crypto, out);
            } catch (Exception e) {
                BridgeLog.add("Encrypted send error: " + e.getMessage());
            }
        });
    }

    /**
     * Like {@link #send}, but returns only when Bluetooth has taken the message. The pieces of a file go
     * this way. Otherwise a large file would queue up within seconds and keep everything else waiting for
     * minutes, the answers to the Mac's pings included, until the Mac takes the connection for dead.
     * For the file executor; on the write executor, this method would wait for itself.
     *
     * @throws IOException if there is no encrypted session, or it ended before the message was written
     */
    public void sendAndWait(JSONObject message) throws IOException, InterruptedException {
        OutputStream out = clientOut;
        E2EECrypto crypto = cryptoSession;
        if (out == null || crypto == null || !crypto.isEstablished()) {
            throw new IOException("no connection to the Mac");
        }
        Future<?> writing = writeExecutor.submit(() -> {
            encryptAndWrite(message, crypto, out);
            return null;
        });
        try {
            writing.get();
        } catch (ExecutionException e) {
            throw new IOException("the connection to the Mac was lost (" + e.getCause().getMessage() + ")", e);
        }
    }

    /** Write executor. */
    private static void encryptAndWrite(JSONObject message, E2EECrypto crypto, OutputStream out) throws Exception {
        E2EECrypto.EncryptedPacket packet = crypto.encrypt(message.toString().getBytes(StandardCharsets.UTF_8));
        JSONObject envelope = new JSONObject();
        envelope.put("type", "enc");
        envelope.put("seq", packet.seq);
        envelope.put("ct", packet.ctBase64);
        Protocol.writeFrame(out, envelope);
    }

    /** Plaintext reason frame, only valid before E2EE is established (Mac accepts it in handshake phase). */
    private static void sendPlainError(OutputStream out, String code, String detail) {
        if (out == null) return;
        try {
            JSONObject error = new JSONObject();
            error.put("type", "error");
            error.put("error", code);
            error.put("detail", detail);
            Protocol.writeFrame(out, error);
            Thread.sleep(ERROR_FLUSH_MS);
        } catch (Exception ignored) {
        }
    }

    private static void sendPlainErrorAndClose(BluetoothSocket socket, String code, String detail) {
        try {
            sendPlainError(socket.getOutputStream(), code, detail);
        } catch (Exception ignored) {
        } finally {
            closeQuietly(socket);
        }
    }

    // Closing

    /** Ends the session with the Mac, if there is one. The reader thread then waits for the next one. */
    public void closeClient() {
        clientOut = null;
        cryptoSession = null;
        BridgeStatus.setSafetyCode("");
        BluetoothSocket socket = clientSocket;
        if (socket != null) {
            closeQuietly(socket);
            clientSocket = null;
        }
        service.onClientClosed();
        BridgeStatus.notifyUi();
    }

    public void closeServer() {
        BluetoothServerSocket server = serverSocket;
        if (server != null) {
            try {
                server.close();
            } catch (Exception ignored) {
            }
            serverSocket = null;
        }
    }

    private static void closeQuietly(BluetoothSocket socket) {
        try {
            socket.close();
        } catch (Exception ignored) {
        }
    }
}
