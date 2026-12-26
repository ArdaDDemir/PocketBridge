package com.ardademir.pocketbridge.common;

import com.ardademir.pocketbridge.BluetoothBridgeService;
import com.ardademir.pocketbridge.link.PairedMac;

import java.util.List;

/** What the main screen shows about the bridge: one immutable snapshot. */
public final class BridgeState {
    /** Receives a new snapshot on the main thread whenever something in it may have changed. */
    public interface Listener {
        void onStateUpdated(BridgeState state);
    }

    public final boolean isServiceRunning;
    public final boolean isConnected;
    public final String statusText;
    /** Code to compare with the one on the Mac; empty without an encrypted session. */
    public final String safetyCode;
    public final boolean isPairingWindowOpen;
    public final boolean isFindingPhone;
    public final List<String> logLines;

    private BridgeState() {
        isServiceRunning = BluetoothBridgeService.isServiceRunning();
        isConnected = BluetoothBridgeService.isClientConnected();
        statusText = BridgeStatus.text();
        safetyCode = BridgeStatus.safetyCode();
        isPairingWindowOpen = PairedMac.isPairingWindowOpen();
        isFindingPhone = BluetoothBridgeService.isFindingPhone();
        logLines = BridgeLog.snapshot();
    }

    /** The state at this moment. Any thread. */
    static BridgeState capture() {
        return new BridgeState();
    }
}
