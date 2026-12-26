import Foundation
import IOBluetooth

/// Experimental: lets the Mac act as a hands-free headset of the phone (Bluetooth Hands-Free Profile,
/// HFP), so that calls can be controlled and heard on the Mac.
///
/// Call audio needs a second Bluetooth channel (SCO), which can only be opened once the profile itself
/// is connected. The state and the callbacks belong to the main thread. Only the delegate methods may run
/// on another one: Apple does not say on which.
final class HandsFreeController: NSObject, IOBluetoothHandsFreeDeviceDelegate {
    var onStatusChanged: ((_ connected: Bool, _ scoOpen: Bool, _ detail: String) -> Void)?
    var onLog: ((String) -> Void)?

    private var handsFreeDevice: IOBluetoothHandsFreeDevice?
    private var isConnected = false
    private var isSCOConnected = false

    func connect(device: IOBluetoothDevice) {
        disconnect()
        log("Trying HFP (hands-free) connection: \(device.nameOrAddress ?? device.addressString ?? "?")")
        guard let handsFree = IOBluetoothHandsFreeDevice(device: device, delegate: self) else {
            log("Could not create the HFP object (the device may not advertise an HFP Audio Gateway record).")
            onStatusChanged?(false, false, L("HFP could not be started"))
            return
        }
        handsFree.supportedFeatures =
            IOBluetoothHandsFreeDeviceFeatures.ecAndOrNRFunction.rawValue |
            IOBluetoothHandsFreeDeviceFeatures.cliPresentation.rawValue |
            IOBluetoothHandsFreeDeviceFeatures.remoteVolumeControl.rawValue |
            IOBluetoothHandsFreeDeviceFeatures.enhancedCallStatus.rawValue |
            IOBluetoothHandsFreeDeviceFeatures.enhancedCallControl.rawValue
        handsFreeDevice = handsFree
        onStatusChanged?(false, false, L("HFP connecting…"))
        handsFree.connect()
    }

    func disconnect() {
        if let handsFree = handsFreeDevice {
            handsFree.disconnect()
            handsFree.delegate = nil
            handsFreeDevice = nil
        }
        isConnected = false
        isSCOConnected = false
        onStatusChanged?(false, false, L("HFP not connected"))
    }

    func dial(_ number: String) {
        let cleaned = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let handsFree = handsFreeDevice, isConnected else {
            log("HFP not connected or the number is empty.")
            return
        }
        log("HFP dialing: \(cleaned)")
        handsFree.dialNumber(cleaned)
    }

    func acceptCall() {
        log("HFP acceptCall()")
        handsFreeDevice?.acceptCall()
    }

    func endCall() {
        log("HFP endCall()")
        handsFreeDevice?.endCall()
    }

    func openSCOAudio() {
        guard let handsFree = handsFreeDevice, isConnected else {
            log("SCO audio needs an HFP connection first.")
            return
        }
        log("Opening HFP SCO audio channel (transferAudioToComputer / connectSCO)…")
        handsFree.transferAudioToComputer()
        handsFree.connectSCO()
    }

    func closeSCOAudio() {
        log("Moving HFP audio back to the phone (transferAudioToPhone / disconnectSCO)…")
        handsFreeDevice?.transferAudioToPhone()
        handsFreeDevice?.disconnectSCO()
    }

    // MARK: IOBluetoothHandsFreeDelegate

    func handsFree(_ device: IOBluetoothHandsFree!, connected status: NSNumber!) {
        let code = status?.intValue ?? -1
        log("HFP connection opened (code \(code))")
        changeStatus {
            $0.isConnected = code == Int(kIOReturnSuccess)
            return $0.isConnected ? L("HFP connected (SLC open)") : L("HFP connection error (code %ld)", code)
        }
    }

    func handsFree(_ device: IOBluetoothHandsFree!, disconnected status: NSNumber!) {
        log("HFP connection closed (code \(status?.intValue ?? 0))")
        changeStatus {
            $0.isConnected = false
            $0.isSCOConnected = false
            return L("HFP closed")
        }
    }

    func handsFree(_ device: IOBluetoothHandsFree!, scoConnectionOpened status: NSNumber!) {
        let code = status?.intValue ?? -1
        log("HFP SCO audio channel opened (code \(code))")
        changeStatus {
            $0.isSCOConnected = code == Int(kIOReturnSuccess)
            return $0.isSCOConnected
                ? L("HFP + SCO audio channel OPEN!")
                : L("Could not open the SCO audio channel (code %ld)", code)
        }
    }

    func handsFree(_ device: IOBluetoothHandsFree!, scoConnectionClosed status: NSNumber!) {
        log("HFP SCO audio channel closed (code \(status?.intValue ?? 0))")
        changeStatus {
            $0.isSCOConnected = false
            return $0.isConnected ? L("HFP connected (SCO closed)") : L("HFP not connected")
        }
    }

    // MARK: IOBluetoothHandsFreeDeviceDelegate

    func handsFree(_ device: IOBluetoothHandsFreeDevice!, incomingCallFrom number: String!) {
        log("HFP incoming call: \(number ?? "unknown")")
    }

    func handsFree(_ device: IOBluetoothHandsFreeDevice!, isCallActive: NSNumber!) {
        log("HFP call active state: \(isCallActive?.intValue ?? 0)")
    }

    func handsFree(_ device: IOBluetoothHandsFreeDevice!, callSetupMode: NSNumber!) {
        log("HFP callSetupMode: \(callSetupMode?.intValue ?? 0)")
    }

    func handsFree(_ device: IOBluetoothHandsFreeDevice!, signalStrength: NSNumber!) {
        log("HFP signal: \(signalStrength?.intValue ?? 0)/5")
    }

    func handsFree(_ device: IOBluetoothHandsFreeDevice!, batteryCharge: NSNumber!) {
        log("HFP battery indicator: \(batteryCharge?.intValue ?? 0)/5")
    }

    /// Changes the state on the main thread and reports it. `change` returns the text for the user.
    private func changeStatus(_ change: @escaping (HandsFreeController) -> String) {
        DispatchQueue.main.async { [weak self] in
            // Without a device, the user has already disconnected and this comes too late.
            guard let self = self, self.handsFreeDevice != nil else { return }
            let detail = change(self)
            self.onStatusChanged?(self.isConnected, self.isSCOConnected, detail)
        }
    }

    private func log(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(text)
        }
    }
}
