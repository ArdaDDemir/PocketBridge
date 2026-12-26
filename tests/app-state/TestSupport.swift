import Foundation

// What the tests of this suite share: running a test, checking a result, waiting, and an app to work with.

// MARK: Tests and checks

private(set) var finishedTests = 0
private(set) var failedTests = 0
/// What has gone wrong in the test that is running.
private var problems: [String] = []

/// Runs one test with an app of its own, without the settings of the tests before it. A check that fails does not end
/// the test, so that one run shows everything that is broken; an error does.
func test(_ name: String, _ body: (AppState) throws -> Void) {
    let watchdog = endProgramIfStuck(name)
    defer { watchdog.cancel() }
    problems = []
    forgetSettings()
    FakeNotificationCenter.shared.removeAll()
    let state = makeState()
    do {
        try body(state)
    } catch {
        problems.append("\(error)")
    }
    finishedTests += 1
    if problems.isEmpty {
        print("ok      \(name)")
        return
    }
    failedTests += 1
    let details = problems + ["The event log of the app ends with:"] + state.logs.suffix(5).map { "  \($0)" }
    print("FAILED  \(name)")
    details.forEach { print("        \($0)") }
    // When not even connecting works, every test waits in vain, and all of them together for more than ten minutes.
    if failedTests == 5 {
        print("5 tests failed; the others were not run")
        exit(1)
    }
}

/// Ends the program if the test is still running after a minute, which only happens when the main thread is blocked.
/// - Returns: to be cancelled when the test is over.
private func endProgramIfStuck(_ name: String) -> DispatchWorkItem {
    let watchdog = DispatchWorkItem {
        print("FAILED  \(name)\n        the main thread is blocked, so the program ends here")
        exit(1)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: watchdog)
    return watchdog
}

/// Compares one result with what it should be.
func check<Value: Equatable>(_ what: String, _ actual: Value, expected: Value) {
    if actual != expected {
        fail("\(what): expected \(expected), got \(actual)")
    }
}

/// Makes the test that is running fail, and lets it go on.
func fail(_ problem: String) {
    problems.append(problem)
}

/// Ends the test that is running.
struct TestError: Error, CustomStringConvertible {
    let description: String
}

// MARK: Waiting

/// Lets the app work until the condition is met. The limit is only reached when something is broken, so there is
/// plenty of room for a busy computer.
/// - Parameter mode: `.modalPanel` is the one in which the app runs while a dialog is open.
func run(until goal: String, mode: RunLoop.Mode = .default, _ condition: () -> Bool) throws {
    let limit: TimeInterval = 10
    let end = Date().addingTimeInterval(limit)
    while !condition() {
        guard Date() < end else { throw TestError(description: "waited \(Int(limit)) seconds in vain until \(goal)") }
        RunLoop.main.run(mode: mode, before: Date().addingTimeInterval(0.005))
    }
}

/// Lets the app work for this long. Only for what must NOT happen: everything else can be waited for.
func run(for duration: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(duration))
}

// MARK: The app

/// How many messages from phones the app has handled. With it, a phone knows when it can go on.
private(set) var handledMessages = 0

/// The Mac app after its start, but without windows, Bluetooth and the cache, whose key is in the keychain. A test that
/// calls this once more gets the app after a restart: it still has its settings and files, and nothing else.
func makeState() -> AppState {
    let state = AppState(demo: true)
    state.autoCopyOtp = false // the clipboard belongs to the user of this computer
    state.autoClipboardSync = false
    state.loadBlockedApps()
    state.wireCallbacks()
    let handleMessage = state.bluetooth.onMessage
    state.bluetooth.onMessage = { message in
        handleMessage?(message)
        handledMessages += 1
    }
    return state
}

/// Removes the settings that the app has made in this program. The sandbox keeps them from being saved to disk; if that
/// should ever change, this leaves none behind.
func forgetSettings() {
    UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName)
}

/// A new phone that the app has accepted.
func connectPhone(to state: AppState) throws -> FakePhone {
    let phone = FakePhone()
    try phone.connect(to: state)
    guard state.connectionState.isConnected else {
        throw TestError(description: "the app does not accept the phone: \(state.connectionState.label)")
    }
    return phone
}

extension AppState {
    /// Whether a line of the event log contains this text.
    func hasLogged(_ text: String) -> Bool {
        logs.contains { $0.contains(text) }
    }
}

// MARK: Files

/// The home folder that run.sh has made for this program. The app takes it for the user's.
let home = FileManager.default.homeDirectoryForCurrentUser

/// Ends the program unless run.sh has started it, with a home folder of its own and in the sandbox. Otherwise the app
/// would save its files among those of the user.
func refuseToRunUnprotected() {
    let realHome = String(cString: getpwuid(getuid()).pointee.pw_dir)
    if home.path == realHome || FileManager.default.isWritableFile(atPath: realHome) {
        print("FAILED  these tests run only through tests/run.sh, which keeps them away from the user's data")
        exit(1)
    }
}

/// Creates a file, for the app to send.
func makeFile(_ name: String, _ content: Data) throws -> URL {
    let file = home.appendingPathComponent(name)
    try content.write(to: file)
    return file
}

/// The content of a file that the app has saved under this name; nil = there is none. Files stay when a test is over,
/// so every test needs names of its own.
func savedFile(_ name: String, in state: AppState) -> Data? {
    try? Data(contentsOf: state.receivedFilesFolderURL.appendingPathComponent(name))
}

/// The files in which the app collects what arrives of a transfer. When it is over, there must be none.
func partialFiles(of transferId: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
        .filter { $0.contains(transferId) }
}

/// Bytes that show when a part is missing, doubled or in the wrong place: they do not repeat with the size of a chunk.
func sampleBytes(_ count: Int) -> Data {
    Data((0..<count).map { UInt8($0 % 251) })
}
