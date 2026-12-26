import Foundation
import IOBluetooth

/// Finds the RFCOMM channel of the phone's PocketBridge service with an SDP query. Main thread only.
///
/// While the phone is connected, macOS 27.3 does not ask it but answers with the list of services it already has. An
/// app that was installed or started after that list was made is missing in it, for as long as the phone stays
/// connected. So when the service is missing, the lookup closes the Bluetooth connection once and asks again.
final class ServiceLookup: NSObject {
    var onFound: ((_ phone: IOBluetoothDevice, _ channelID: BluetoothRFCOMMChannelID) -> Void)?
    /// There is no channel to connect to: one text for the event log, one for the user.
    var onFailed: ((_ logText: String, _ reason: String) -> Void)?
    var onLog: ((String) -> Void)?

    var isRunning: Bool { phone != nil }
    /// The phone that is being asked now.
    private var phone: IOBluetoothDevice?
    private let timeout: TimeInterval
    private let timer = OneShotTimer()

    /// The phone was connected before the query, so the answer may be an old list.
    private var mayBeOldList = false
    /// The connection has been closed for a new list, which this lookup now waits for.
    private var isRefreshing = false
    private var lastRefresh: Date?
    /// Closing the connection also interrupts music and calls between the two devices, so the attempts that the app
    /// makes by itself do it rarely.
    private let refreshInterval: TimeInterval = 5 * 60
    private let pauseAfterClosing: TimeInterval
    private let pollInterval: TimeInterval = 0.5
    private let pollTimer = OneShotTimer()

    private lazy var serviceUUID: IOBluetoothSDPUUID = {
        var bytes = PocketBridgeConstants.serviceUUIDBytes
        return IOBluetoothSDPUUID(bytes: &bytes, length: bytes.count)
    }()

    init(timeout: TimeInterval = 8, pauseAfterClosing: TimeInterval = 3) {
        self.timeout = timeout
        self.pauseAfterClosing = pauseAfterClosing
    }

    /// The user asks for the phone now, so the next lookup may close the connection for a new list.
    func allowRefresh() {
        lastRefresh = nil
    }

    func start(on phone: IOBluetoothDevice) {
        mayBeOldList = phone.isConnected()
        query(phone)
    }

    private func query(_ phone: IOBluetoothDevice) {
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
            // After a refresh, a phone that is connected again has been asked, even if macOS does not report it.
            let hasNewList = self.isRefreshing && phone.isConnected()
            self.finish(phone, status: hasNewList ? kIOReturnSuccess : kIOReturnTimeout, cachedRecordIsEnough: true)
        }
    }

    func cancel() {
        timer.cancel()
        pollTimer.cancel()
        phone = nil
        isRefreshing = false
    }

    // MARK: A new list

    private var canRefresh: Bool {
        guard mayBeOldList, !isRefreshing else { return false }
        return lastRefresh.map { Date().timeIntervalSince($0) >= refreshInterval } ?? true
    }

    private func refresh(_ phone: IOBluetoothDevice) {
        onLog?("PocketBridge is not in the service list, which may be an old one; reconnecting for a new list…")
        self.phone = phone
        isRefreshing = true
        lastRefresh = Date()
        phone.closeConnection()
        timer.start(after: pauseAfterClosing) { [weak self] in
            self?.query(phone)
            self?.waitForService(on: phone)
        }
    }

    /// After a reconnection, macOS fills the list without reporting the end of the query (seen on 27.3).
    private func waitForService(on phone: IOBluetoothDevice) {
        guard isRefreshing else { return }
        if phone.getServiceRecord(for: serviceUUID) != nil {
            finish(phone, status: kIOReturnSuccess, cachedRecordIsEnough: true)
        } else {
            pollTimer.start(after: pollInterval) { [weak self] in self?.waitForService(on: phone) }
        }
    }

    // MARK: The answer

    /// Called by IOBluetooth when the query has ended.
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        DispatchQueue.main.async { [weak self] in
            // An answer can come too late: after the timeout, which has dealt with the query, or when the user has
            // chosen another phone.
            guard let self = self, let phone = self.phone, phone.addressString == device?.addressString else { return }
            // During a refresh, `waitForService` and the timeout decide: the list can be filled after this call.
            if self.isRefreshing && status == kIOReturnSuccess { return }
            self.finish(phone, status: status, cachedRecordIsEnough: false)
        }
    }

    private func finish(_ phone: IOBluetoothDevice, status: IOReturn, cachedRecordIsEnough: Bool) {
        let record = phone.getServiceRecord(for: serviceUUID)
        if record == nil && status == kIOReturnSuccess && canRefresh {
            timer.cancel()
            refresh(phone)
            return
        }
        cancel()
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
