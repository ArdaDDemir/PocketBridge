import AppKit
import CoreBluetooth
import Foundation

// Connecting to the phone, the macOS Bluetooth permission, and the two settings that concern the
// link itself: launching at login and the pinned phone identity.

extension AppState {

    // MARK: Connecting

    func refreshPairedDevices() {
        pairedDevices = bluetooth.pairedDevices()
        if selectedAddress.isEmpty, let first = pairedDevices.first {
            selectedAddress = first.address
        }
    }

    /// The user has chosen a phone from the list. Whatever goes on with the earlier one ends, so that the app is
    /// never connected to another phone than the one the list shows. The messages, calls and notifications of the
    /// earlier phone stay until the new one connects, see `forgetDataOfAnotherPhone`.
    func selectPhone(_ address: String) {
        guard address != selectedAddress else { return }
        selectedAddress = address
        disconnect()
        disconnectHandsFree()
        remoteDeviceName = ""
        forgetPhoneUpdate()
    }

    func connectSelected() {
        guard !selectedAddress.isEmpty else {
            appendLog("Select your phone from the Bluetooth list first.")
            return
        }
        UserDefaults.standard.set(selectedAddress, forKey: "lastDeviceAddress")
        bluetooth.connect(toAddress: selectedAddress)
    }

    func disconnect() {
        stopMirroring()
        bluetooth.disconnect()
    }

    /// Called for every step of an attempt to connect as well as for a lost connection.
    func connectionStateChanged(to newState: BluetoothLink.ConnectionState) {
        connectionState = newState
        if newState.isConnected {
            syncNotificationFilterToPhone()
        } else {
            forgetPhoneStatus()
            abortFilesWaitingForWifi()
            abortIncomingTransfers()
            abandonPhotoRequests()
        }
        updateClipboardWatcher()
        onMenuBarNeedsUpdate?()
    }

    /// What the phone has told about itself is only true while it is connected.
    private func forgetPhoneStatus() {
        if activeCall != nil { notificationBridge.removeCallNotification() }
        activeCall = nil
        onActiveCallChanged?(nil)
        isFindingPhone = false
        batteryLevel = nil
        isCharging = false
        nowPlaying = NowPlayingInfo()
    }

    /// After (re)connecting, ask only for what may have changed: contacts by hash, messages since the newest one
    /// we already have, and the latest calls. An unchanged phone then has little to send.
    func requestInitialSync() {
        forgetDataOfAnotherPhone()
        let newestSms = smsMessages
            .filter(\.isPhoneRecord)
            .map(\.timestamp)
            .max()
        bluetooth.send(.smsListRequest(limit: 80, since: newestSms))
        bluetooth.send(.contactsRequest(limit: 1500, cachedHash: contacts.isEmpty ? nil : contactsHash))
        bluetooth.send(newCallsRequest)
    }

    /// Every phone counts its messages, calls and photos from one, so what the Mac has from one phone must not
    /// be mixed with what comes from the next. An app that was installed again on the same phone also has a
    /// new identity; then the Mac just asks for everything once more.
    private func forgetDataOfAnotherPhone() {
        let defaultsKey = "syncedPhoneFingerprint"
        let earlierPhone = UserDefaults.standard.string(forKey: defaultsKey)
        UserDefaults.standard.set(peerIdentityFingerprint, forKey: defaultsKey)
        guard let earlierPhone = earlierPhone, earlierPhone != peerIdentityFingerprint else { return }
        smsMessages = []
        replaceCallLog(with: [])
        replaceContacts(with: [], hash: nil)
        phonePhotos = []
        photoThumbs = [:]
        photoLocalURLs = [:]
        notifications = []
        replyDrafts = [:]
        notificationBridge.removeAll() // a reply or a button there would go to the new phone
        appendLog("[Sync] This is another phone; the data of the earlier one was removed.")
    }

    /// Whether the phone can be asked now for something the user wants. If not, the event log says so;
    /// nothing is kept to be sent later.
    func isPhoneReachable(for feature: String) -> Bool {
        if connectionState.isConnected { return true }
        appendLog("[\(feature)] Could not send: phone not connected.")
        return false
    }

    // MARK: macOS Bluetooth permission

    func refreshBluetoothPermission() {
        let authorization = CBCentralManager.authorization
        bluetoothPermissionDenied = (authorization == .denied || authorization == .restricted)
    }

    func openBluetoothPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
    }

    /// A denied permission is never asked again by macOS. Resetting this app's entry makes macOS
    /// show the permission dialog on the next launch; then the app relaunches itself.
    func resetBluetoothPermissionAndRelaunch() {
        let bundleId = Bundle.main.bundleIdentifier ?? "com.ardademir.pocketbridge"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", "BluetoothAlways", bundleId]
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            appendLog("[Permission] Could not reset the Bluetooth permission: \(error.localizedDescription)")
            openBluetoothPrivacySettings()
            return
        }
        appendLog("[Permission] Bluetooth permission reset; restarting the app.")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: Login item and identity pin

    func setLaunchAtLogin(_ enabled: Bool) {
        if let errorText = LoginItemManager.setEnabled(enabled) {
            appendLog("[Startup] Could not set: \(errorText)")
            launchAtLogin = LoginItemManager.isEnabled
        } else {
            launchAtLogin = enabled
            appendLog(enabled ? "[Startup] Start at login turned on." : "[Startup] Start at login turned off.")
        }
    }

    /// Identity of the only phone that may connect; empty if none is pinned. Unlike `peerIdentityFingerprint`
    /// it is also known while no phone is connected.
    var pinnedPhoneFingerprint: String {
        isDemo ? peerIdentityFingerprint : bluetooth.identityStore.pinnedPeerFingerprint ?? ""
    }

    /// Forgets the pinned identity of the phone. The next connection pins whatever identity it meets, so
    /// the user should compare the safety codes again.
    func resetPeerIdentityPin() {
        bluetooth.identityStore.clearPinnedPeer()
        peerIdentityFingerprint = ""
        appendLog("[Security] Pinned phone identity reset; the next connection pins the new identity.")
    }
}
