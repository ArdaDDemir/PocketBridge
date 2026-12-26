import Foundation

// Calls: the banner for a call in progress, the recent calls list, and the (experimental)
// Hands-Free Profile link that routes call audio through the Mac.

extension AppState {

    // MARK: Recent calls

    /// How many call log entries are kept, in the list and on disk.
    private static let callLogCacheLimit = 300

    /// Asks for the calls that are new on the phone.
    func requestCallLog() {
        guard !isDemo, connectionState.isConnected else { return }
        bluetooth.send(newCallsRequest)
    }

    /// The phone lists a call when it ends, but with the time it began. So a long call can come after one that is
    /// newer, and the Mac asks again for the day before the newest call it has.
    var newCallsRequest: WireMessage {
        let aDay: Int64 = 24 * 60 * 60 * 1000
        return .callLogRequest(limit: 150, since: callLog.map(\.ts).max().map { $0 - aDay })
    }

    /// The refresh button of the Calls tab: asks for the whole list. What was deleted on the phone then goes away.
    func requestCallLogRefresh() {
        bluetooth.send(.callLogRequest(limit: Self.callLogCacheLimit))
    }

    func loadCallLogCache() {
        callLog = EncryptedCache.load([CallLogItem].self, from: "calllog") ?? []
    }

    /// The answer to a list request: `permission` when the phone app lacks the call log
    /// permission, otherwise the entries — merged into what we have when the request carried a
    /// timestamp, replacing it otherwise.
    func receiveCallLog(_ msg: WireMessage) {
        if msg.error == "permission" {
            callLogPermissionMissing = true
        } else if let list = msg.calls {
            callLogPermissionMissing = false
            let isDelta = (msg.ts ?? 0) > 0
            replaceCallLog(with: isDelta ? list + callLog : list)
        }
    }

    /// - Parameter list: of two entries with the same id, the first one counts.
    func replaceCallLog(with list: [CallLogItem]) {
        let byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        callLog = Array(byId.values.sorted { $0.ts > $1.ts }.prefix(Self.callLogCacheLimit))
        let snapshot = callLog
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.saveCache(snapshot, as: "calllog")
        }
    }

    // MARK: Call in progress

    /// Forwards a call command to the phone. When call audio goes through the Mac (HFP), the
    /// Hands-Free link has to accept or end the call as well.
    func sendCallAction(_ action: String, number: String = "") {
        guard isPhoneReachable(for: "Call") else { return }
        bluetooth.send(.callAction(action, number: number))
        if action == "answer" && hfpConnected {
            handsFree.acceptCall()
        } else if action == "reject" && hfpConnected {
            handsFree.endCall()
        }
        appendLog("[Call] Command sent: \(action) \(number)")
    }

    func receiveCallState(_ msg: WireMessage) {
        let state = msg.state ?? "idle"
        // Its buttons only make sense while the phone rings: Reject would end a call that was answered.
        if state != "ringing" { notificationBridge.removeCallNotification() }
        if state == "idle" {
            activeCall = nil
            onActiveCallChanged?(nil)
            appendLog("[Call] Call ended.")
            // The phone writes the call log entry a moment after the call ends.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.requestCallLog() }
        } else {
            let info = CallInfo(
                state: state,
                number: msg.number ?? "",
                contactName: msg.contactName ?? contactName(for: msg.number ?? "")
            )
            activeCall = info
            if state == "ringing" && !dndEnabled {
                notificationBridge.postIncomingCall(info)
            }
            onActiveCallChanged?(info)
            appendLog("[Call] \(state): \(info.displayName)")
        }
    }

    // MARK: Hands-Free Profile (experimental, in the Calls tab)

    func connectHandsFree() {
        guard let phone = bluetooth.device(forAddress: selectedAddress) else {
            appendLog("[HFP] Select the paired phone first.")
            return
        }
        handsFree.connect(device: phone)
    }

    func disconnectHandsFree() {
        handsFree.disconnect()
    }
}
