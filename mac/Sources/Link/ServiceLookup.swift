import Foundation
import IOBluetooth

/// Finds the RFCOMM channel of the phone's PocketBridge service with an SDP query. Main thread only.
final class ServiceLookup: NSObject {
    var onFound: ((_ phone: IOBluetoothDevice, _ channelID: BluetoothRFCOMMChannelID) -> Void)?
    /// There is no channel to connect to: one text for the event log, one for the user.
    var onFailed: ((_ logText: String, _ reason: String) -> Void)?
    var onLog: ((String) -> Void)?

    var isRunning: Bool { phone != nil }
    /// The phone that is being asked now.
    private var phone: IOBluetoothDevice?
    private let timeout: TimeInterval = 8
    private let timer = OneShotTimer()

    private lazy var serviceUUID: IOBluetoothSDPUUID = {
        var bytes = PocketBridgeConstants.serviceUUIDBytes
        return IOBluetoothSDPUUID(bytes: &bytes, length: bytes.count)
    }()

    func start(on phone: IOBluetoothDevice) {
        // performSDPQuery(_:uuids:) never calls back on macOS 27 (seen on 27.2.1), which left the app
        // waiting for the service forever. The query for all services works.
        let status = phone.performSDPQuery(self)
        guard status == kIOReturnSuccess else {
            onLog?("Could not start the SDP query (code \(status)); trying the cached service record…")
            finish(phone, status: status, cachedRecordIsEnough: true)
            return
        }
        self.phone = phone
        // On recent macOS versions the answer may never arrive. macOS keeps the service record of earlier
        // queries, and the channel in it is usually still right.
        timer.start(after: timeout) { [weak self] in
            guard let self = self else { return }
            self.onLog?("No SDP reply within \(Int(self.timeout)) s; trying the cached service record…")
            self.finish(phone, status: kIOReturnTimeout, cachedRecordIsEnough: true)
        }
    }

    func cancel() {
        timer.cancel()
        phone = nil
    }

    /// Called by IOBluetooth when the query has ended.
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        DispatchQueue.main.async { [weak self] in
            // An answer can come too late: after the timeout, which has dealt with the query, or when the user has
            // chosen another phone.
            guard let self = self, let phone = self.phone, phone.addressString == device?.addressString else { return }
            self.finish(phone, status: status, cachedRecordIsEnough: false)
        }
    }

    private func finish(_ phone: IOBluetoothDevice, status: IOReturn, cachedRecordIsEnough: Bool) {
        cancel()
        let record = phone.getServiceRecord(for: serviceUUID)
        guard status == kIOReturnSuccess || (cachedRecordIsEnough && record != nil) else {
            onFailed?("SDP query failed (code \(status)). Is PocketBridge running on the phone?",
                      L("Phone unreachable (code %ld)", Int(status)))
            return
        }
        guard let service = record else {
            onFailed?("PocketBridge service not found on the phone. Start it on the phone.",
                      L("PocketBridge service is not running on the phone"))
            return
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        let channelStatus = service.getRFCOMMChannelID(&channelID)
        guard channelStatus == kIOReturnSuccess else {
            onFailed?("Could not read the RFCOMM channel (code \(channelStatus))", L("Could not read RFCOMM channel"))
            return
        }
        onFound?(phone, channelID)
    }
}
