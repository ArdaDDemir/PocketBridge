import Foundation

/// Runs the Test Center: a series of end-to-end tests of the connection and of the features that use it.
///
/// The tests run one after the other, on the main thread. Most of them send a request to the phone
/// (`selftest_req`) and wait for its answer (`selftest_res`). Results go to
/// `AppState.diagnosticTests`, which the window shows. The tests are in `SelfTestRunner+Tests.swift`.
final class SelfTestRunner {
    private weak var appState: AppState?
    private let nextTestTimer = OneShotTimer()

    /// The request whose answer the current test is waiting for.
    private var pendingRequest: (testId: String, completion: (WireMessage?) -> Void)?
    private let answerTimer = OneShotTimer()

    /// What a test method gets to work with.
    struct RunningTest {
        let state: AppState
        let index: Int
        let started: Date
        /// Records the result and goes on with the next test. Every test calls it exactly once.
        let finish: (TestStepStatus) -> Void

        var elapsed: TimeInterval { Date().timeIntervalSince(started) }
    }

    init(appState: AppState) {
        self.appState = appState
    }

    static func defaultTests() -> [DiagnosticTestItem] {
        allTests.map { DiagnosticTestItem(id: $0.id, title: $0.title, subtitle: $0.subtitle) }
    }

    // MARK: Running the tests

    func runAll() {
        guard let state = appState, !state.isRunningDiagnostics else { return }
        state.isRunningDiagnostics = true
        state.diagnosticTests = Self.defaultTests()
        state.appendLog("[Test Center] End-to-end test with \(state.diagnosticTests.count) steps started…")
        runTest(at: 0)
    }

    func stop() {
        nextTestTimer.cancel()
        answerTimer.cancel()
        pendingRequest = nil
        guard let state = appState else { return }
        state.isRunningDiagnostics = false
        if let interrupted = state.diagnosticTests.firstIndex(where: { $0.status == .running }) {
            setStatus(interrupted, .idle, durationMs: nil)
        }
    }

    private func runTest(at index: Int) {
        guard let state = appState else { return }
        guard index < state.diagnosticTests.count else {
            finishRun(state)
            return
        }
        setStatus(index, .running, durationMs: nil)
        let started = Date()
        let runningTest = RunningTest(state: state, index: index, started: started) { [weak self] status in
            self?.finishTest(at: index, started: started, status: status)
        }
        let id = state.diagnosticTests[index].id
        guard let test = Self.allTests.first(where: { $0.id == id }) else {
            runningTest.finish(.failed(L("Unknown test")))
            return
        }
        test.run(self)(runningTest)
    }

    private func finishTest(at index: Int, started: Date, status: TestStepStatus) {
        let elapsedMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
        setStatus(index, status, durationMs: elapsedMs)
        nextTestTimer.start(after: 0.12) { [weak self] in self?.runTest(at: index + 1) }
    }

    private func finishRun(_ state: AppState) {
        state.isRunningDiagnostics = false
        let passed = state.diagnosticTests.filter {
            if case .passed = $0.status { return true }
            return false
        }.count
        let failed = state.diagnosticTests.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
        state.appendLog("[Test Center] Finished: \(passed)/\(state.diagnosticTests.count) passed, \(failed) failed.")
    }

    /// Marks everything after `test` as failed with this reason and ends the run.
    func skipTests(after test: RunningTest, reason: String) {
        for index in (test.index + 1)..<test.state.diagnosticTests.count {
            setStatus(index, .failed(reason), durationMs: 0)
        }
        nextTestTimer.cancel()
        finishRun(test.state)
    }

    private func setStatus(_ index: Int, _ status: TestStepStatus, durationMs: Int?) {
        guard let state = appState, index < state.diagnosticTests.count else { return }
        state.diagnosticTests[index].status = status
        state.diagnosticTests[index].durationMs = durationMs
    }

    // MARK: Asking the phone

    /// Sends a test request; `completion` gets the phone's answer, or nil when none came in time.
    /// - Parameter testName: which check the phone should run; see "Test Center" in docs/PROTOCOL.md, and
    ///   `SelfTestResponder` in the phone app.
    func sendAndWait(
        testName: String,
        text: String? = nil,
        dataBase64: String? = nil,
        offer: WifiFileTransferServer.Offer? = nil,
        timeout: TimeInterval,
        completion: @escaping (WireMessage?) -> Void
    ) {
        guard let state = appState else { completion(nil); return }
        let testId = UUID().uuidString
        pendingRequest = (testId, completion)
        answerTimer.start(after: timeout) { [weak self] in self?.completePendingRequest(with: nil) }
        state.bluetooth.send(.selfTestRequest(
            testId: testId,
            testName: testName,
            text: text,
            dataBase64: dataBase64,
            host: offer?.host,
            port: offer?.port,
            keyBase64: offer?.keyBase64
        ))
    }

    /// An answer that arrives after its timeout, or belongs to an earlier run, is ignored.
    func handleIncomingResponse(_ msg: WireMessage) {
        guard let testId = msg.testId, testId == pendingRequest?.testId else { return }
        answerTimer.cancel()
        completePendingRequest(with: msg)
    }

    private func completePendingRequest(with answer: WireMessage?) {
        let request = pendingRequest
        pendingRequest = nil // before the completion, which may already start the next request
        request?.completion(answer)
    }
}
