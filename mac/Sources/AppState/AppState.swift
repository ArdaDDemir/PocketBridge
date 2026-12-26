import AppKit
import Combine
import Foundation

/// The single source of truth for the Mac app.
///
/// One instance lives for the whole app. It owns the link to the phone, the encrypted caches on
/// disk and every piece of state the windows and the menu bar read.
///
/// Each feature lives in its own file as an extension of this class — `AppState+Messages.swift`,
/// `AppState+Clipboard.swift`, `AppState+Files.swift`, and so on. This file holds the state itself,
/// start-up and the wiring between the subsystems. Messages arriving from the phone are routed in
/// `AppState+IncomingMessages.swift`.
final class AppState: ObservableObject {

    // MARK: Phone and connection

    @Published var pairedDevices: [PairedDeviceInfo] = []
    @Published var selectedAddress: String = UserDefaults.standard.string(forKey: "lastDeviceAddress") ?? ""
    @Published var connectionState: BluetoothLink.ConnectionState = .disconnected
    @Published var remoteDeviceName: String = ""
    @Published var batteryLevel: Int?
    @Published var isCharging: Bool = false
    @Published var latencyMs: Int?
    @Published var notificationsAllowed: Bool = false
    /// macOS privacy permission for Bluetooth (System Settings → Privacy & Security → Bluetooth).
    @Published var bluetoothPermissionDenied = false

    // MARK: End-to-end encryption

    @Published var e2eeEstablished: Bool = false
    @Published var e2eeSafetyCode: String = ""
    @Published var peerIdentityFingerprint: String = ""

    // MARK: Phone app auto-update (see AppState+PhoneUpdate.swift)

    /// Version the phone reports in its hello; nil until that has arrived.
    @Published var phoneAppVersion: Int64?
    @Published var phoneUpdateStatus: String = ""
    @Published var phoneUpdateProgress: Double?
    @Published var phoneUpdateNeedsAttention: Bool = false
    var phoneUpdateAttemptedVersion: Int64?
    /// nil = not known yet.
    var phoneOnWifi: Bool?
    var phoneUpdateInFlight = false
    /// Counts the attempts, so that one that is over cannot change what is shown about the next one.
    var phoneUpdateAttempt = 0
    var phoneUpdateWaitingForUser = false
    var phoneUpdateRetryCount = 0
    var phoneUpdateRetryWork: DispatchWorkItem?

    // MARK: Settings

    @Published var autoClipboardSync = UserDefaults.standard.object(forKey: "autoClipboardSync") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoClipboardSync, forKey: "autoClipboardSync")
            updateClipboardWatcher()
        }
    }
    @Published var autoCopyOtp = UserDefaults.standard.object(forKey: "autoCopyOtp") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoCopyOtp, forKey: "autoCopyOtp") }
    }
    /// Do not disturb: nothing is posted to the Mac Notification Center.
    @Published var dndEnabled = UserDefaults.standard.bool(forKey: "dndEnabled") {
        didSet { UserDefaults.standard.set(dndEnabled, forKey: "dndEnabled") }
    }
    @Published var launchAtLogin: Bool = LoginItemManager.isEnabled
    /// Apps, by package name, whose notifications the phone does not forward to the Mac.
    @Published var blockedPackages = Set(UserDefaults.standard.stringArray(forKey: "blockedNotifPackages") ?? [])

    // MARK: Notifications (see AppState+Notifications.swift)

    @Published var knownApps: [KnownAppEntry] = []
    @Published var notifications: [NotificationItem] = []
    /// Unsent replies by notification, so that they survive a look at another tab.
    @Published var replyDrafts: [NotificationItem.ID: String] = [:]
    /// The last one-time code spotted in a notification or message.
    @Published var lastOtp: DetectedOtp?
    /// Icons by package name, so a notification that arrives without its icon still shows one.
    var appIconCache: [String: Data] = [:]

    // MARK: Messages and contacts (see AppState+Messages.swift, AppState+Contacts.swift)

    @Published var contacts: [ContactItem] = [] {
        didSet { indexContactNames() }
    }
    /// Names by number (`normalizedAddress`). The message list looks up many names each time it is drawn, so
    /// that must not take longer with every contact.
    var contactNames: [String: String] = [:]
    @Published var smsMessages: [SmsItem] = [] {
        didSet { scheduleSmsCacheSave() }
    }
    /// Unsent texts by conversation, so that they survive a look at another conversation or tab. The text of
    /// a new message is under the empty key.
    @Published var smsDrafts: [SmsConversation.ID: String] = [:]
    @Published var smsPermissionMissing = false
    @Published var contactsPermissionMissing = false
    /// Hash of the contact list as the phone last sent it; lets the phone skip an unchanged list.
    var contactsHash: String?
    var smsCacheSaveWorkItem: DispatchWorkItem?

    // MARK: Calls (see AppState+Calls.swift)

    @Published var activeCall: CallInfo?
    @Published var callLog: [CallLogItem] = []
    @Published var callLogPermissionMissing = false
    /// Hands-Free Profile link, used to route call audio through the Mac (experimental).
    @Published var hfpConnected: Bool = false
    @Published var hfpSCOOpen: Bool = false
    @Published var hfpStatusText: String = L("HFP not connected")

    // MARK: Photos (see AppState+Photos.swift)

    @Published var phonePhotos: [PhonePhotoItem] = []
    @Published var photoThumbs: [String: NSImage] = [:]
    @Published var photosLoading = false
    @Published var photosHasMore = true
    @Published var photosPermissionMissing = false
    @Published var photoLocalURLs: [String: URL] = [:]
    @Published var photoFetching: Set<String> = []
    /// Completion blocks waiting for a full-size photo, by photo id.
    var photoWaiters: [String: [(URL?) -> Void]] = [:]
    /// Gives up on photos that do not come, see `waitForPhotos()`.
    let photoTimer = OneShotTimer()
    /// Counts the page requests, so that the time limit of an earlier one does not end the loading state
    /// of a later one.
    var photosRequestToken = 0

    // MARK: Files (see AppState+Files.swift, AppState+IncomingFiles.swift)

    @Published var transfers: [FileTransferRecord] = []
    /// Files for the phone that go over Wi-Fi when it is their turn, and how many are on their way there now.
    var filesWaitingForWifi: [OutgoingFile] = []
    var filesOnWifi = 0
    /// Sends files over Bluetooth, one after the other. Side by side, their first chunks would keep a ping waiting
    /// for so long that the connection counts as lost.
    let bluetoothFileQueue = DispatchQueue(label: "com.ardademir.pocketbridge.files", qos: .userInitiated)
    /// Files that are arriving over Bluetooth, by transfer id.
    var incomingTransfers: [String: IncomingTransfer] = [:]

    // MARK: Clipboard (see AppState+Clipboard.swift)

    var clipboardTimer: Timer?
    /// Last pasteboard change the watcher has looked at; it only acts on newer content.
    var lastObservedPasteboardCount: Int = NSPasteboard.general.changeCount
    /// Transfer ids of the images that are on their way from the phone's clipboard, and of those that got lost.
    var announcedClipboardImages: Set<String> = []
    /// The newest of them, and how often the pasteboard had changed when it was announced.
    var awaitedClipboardImage: (transferId: String, changeCount: Int)?

    // MARK: Media and quick actions (see AppState+QuickActions.swift)

    @Published var nowPlaying = NowPlayingInfo()
    @Published var isFindingPhone: Bool = false

    // MARK: Diagnostics (see SelfTestRunner.swift)

    @Published var diagnosticTests: [DiagnosticTestItem] = SelfTestRunner.defaultTests()
    @Published var isRunningDiagnostics: Bool = false

    // MARK: Event log

    @Published var logs: [String] = []
    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    // MARK: Subsystems

    /// Created on first use; in snapshot mode (`isDemo`) it installs no system hooks.
    lazy var bluetooth = BluetoothLink(registerConnectNotifications: !isDemo)
    let notificationBridge = NotificationBridge()
    let handsFree = HandsFreeController()
    let screenMirror = ScreenMirrorReceiver()
    private(set) lazy var selfTestRunner = SelfTestRunner(appState: self)

    // MARK: Callbacks for the UI

    var onMenuBarNeedsUpdate: (() -> Void)?
    var onActiveCallChanged: ((CallInfo?) -> Void)?

    // MARK: Snapshot mode

    /// true = run on sample data for UI snapshots (`tools/mac_snapshots.sh`), or with a stand-in phone for the
    /// tests (`tests/app-state`): no real cache is read, Bluetooth and notification permissions are left alone,
    /// nothing connects by itself.
    let isDemo: Bool
    /// Only used in snapshot mode; the real address comes from the Bluetooth controller.
    var demoBluetoothAddress = "AA:BB:CC:DD:EE:FF"

    var localMacBluetoothAddress: String {
        isDemo ? demoBluetoothAddress : bluetooth.localControllerAddress()
    }

    var localIdentityFingerprint: String {
        isDemo ? String(repeating: "0a1b2c3d", count: 8) : bluetooth.identityStore.localFingerprint
    }

    init(demo: Bool = false) {
        isDemo = demo
        guard !demo else { return }
        Self.removeUnfinishedFiles() // of an earlier run that crashed or was forced to quit
        loadContactsCache()
        loadSmsCache()
        loadCallLogCache()
        loadBlockedApps()
        refreshBluetoothPermission()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            // The user may have changed the permissions in System Settings.
            MainActor.assumeIsolated {
                self?.refreshBluetoothPermission()
                self?.notificationBridge.refreshPermission()
            }
        }
        wireCallbacks()
        notificationBridge.setup()
        refreshPairedDevices()
        appendLog("[Mac BT] Address: \(localMacBluetoothAddress) | Identity: \(localIdentityFingerprint.prefix(12))…")

        if !selectedAddress.isEmpty, pairedDevices.contains(where: { $0.address == selectedAddress }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.connectSelected()
            }
        }
    }

    // MARK: Wiring

    /// Connects the subsystems' callbacks to the state they update. Snapshots do without them; the tests, which
    /// also run in snapshot mode, call this themselves.
    func wireCallbacks() {
        wireBluetooth()
        wireNotificationBridge()

        screenMirror.onRequestKeyframe = { [weak self] in
            DispatchQueue.main.async { self?.bluetooth.send(.mirrorKeyframe()) }
        }
        handsFree.onStatusChanged = { [weak self] isConnected, isAudioOpen, detail in
            self?.hfpConnected = isConnected
            self?.hfpSCOOpen = isAudioOpen
            self?.hfpStatusText = detail
        }
        handsFree.onLog = { [weak self] text in self?.appendLog("[HFP] \(text)") }
    }

    private func wireBluetooth() {
        bluetooth.onStateChanged = { [weak self] newState in self?.connectionStateChanged(to: newState) }
        bluetooth.onSessionReady = { [weak self] in self?.requestInitialSync() }
        bluetooth.onMessage = { [weak self] msg in self?.handleIncoming(msg) }
        bluetooth.onLog = { [weak self] text in self?.appendLog("[BT] \(text)") }
        bluetooth.onLatencyChanged = { [weak self] milliseconds in self?.latencyMs = milliseconds }
        bluetooth.onCryptoChanged = { [weak self] established, safetyCode, phoneFingerprint in
            self?.e2eeEstablished = established
            self?.e2eeSafetyCode = safetyCode
            self?.peerIdentityFingerprint = phoneFingerprint
            self?.onMenuBarNeedsUpdate?()
        }
    }

    private func wireNotificationBridge() {
        notificationBridge.onPermissionChanged = { [weak self] granted in
            self?.notificationsAllowed = granted
            self?.appendLog(granted
                ? "[Notification] Notification Center permission is on."
                : "[Notification] Notification permission is off — turn it on in System Settings.")
        }
        notificationBridge.onReply = { [weak self] key, text in
            self?.replyFromNotificationCenter(key: key, text: text)
        }
        notificationBridge.onDismiss = { [weak self] key in self?.dismissNotification(key: key) }
        notificationBridge.onCopyCode = { [weak self] code in self?.putOnClipboard([code as NSString]) }
        notificationBridge.onButton = { [weak self] key, index in
            self?.performNotificationAction(key: key, index: index)
        }
        notificationBridge.onCallAction = { [weak self] action in self?.sendCallAction(action) }
    }

    // MARK: Diagnostics

    func runAllDiagnostics() {
        selfTestRunner.runAll()
    }

    func stopDiagnostics() {
        selfTestRunner.stop()
    }

    // MARK: Shared helpers

    func appendLog(_ text: String) {
        let stamp = timeFormatter.string(from: Date())
        logs.append("[\(stamp)] \(text)")
        if logs.count > 250 {
            logs.removeFirst(logs.count - 250)
        }
    }

    /// Writes one of the encrypted caches. Sample data is never written: it would replace the real cache, and
    /// the snapshot tool would ask for the key in the keychain.
    func saveCache<Value: Encodable>(_ value: Value, as name: String) {
        guard !isDemo else { return }
        EncryptedCache.save(value, as: name)
    }

    static func formatBytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}
