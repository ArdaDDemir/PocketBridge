import Foundation

// Starting and stopping the Test Center (SelfTestRunner.swift). Its first two steps only look at the state of the app,
// the next two ask the phone: for the safety code and for an echo. The tests stop there, because a later step would
// look for the phone with the Bluetooth of this Mac.

func testTestCenter() {
    test("a run of the Test Center can be stopped while it waits for the phone") { state in
        let phone = try connectPhone(to: state)
        state.runAllDiagnostics()
        let question = try phone.receive("selftest_req")
        check("the first question", question.testName, expected: "e2ee_verify")
        phone.send(["type": "selftest_res", "testId": question.testId, "ok": true, "safetyCode": phone.safetyCode])
        check("the second question", try phone.receive("selftest_req").testName, expected: "echo")
        check("steps that are running", state.diagnosticTests.filter { $0.status == .running }.map(\.id),
              expected: ["echo"])

        state.stopDiagnostics()
        check("the run is shown as running", state.isRunningDiagnostics, expected: false)
        check("steps that are running after the stop", state.diagnosticTests.filter { $0.status == .running }.map(\.id),
              expected: [])
        run(for: 0.4)
        check("questions to the phone", phone.messages("selftest_req").count, expected: 2)
    }

    test("a run of the Test Center can be stopped between two steps") { state in
        let phone = try connectPhone(to: state)
        state.runAllDiagnostics() // the first step is over at once, and the second one begins a moment later
        state.stopDiagnostics()
        run(for: 0.4)
        check("questions to the phone", phone.messages("selftest_req").count, expected: 0)
    }

    test("a run of the Test Center can be started again right after it was stopped") { state in
        let phone = try connectPhone(to: state)
        state.runAllDiagnostics()
        state.stopDiagnostics()
        state.runAllDiagnostics()
        check("the first question", try phone.receive("selftest_req").testName, expected: "e2ee_verify")
        run(for: 0.4)
        check("questions to the phone, which would be two if both runs went on", phone.messages("selftest_req").count,
              expected: 1)
    }

    test("without a connection, every step of the Test Center fails") { state in
        state.runAllDiagnostics()
        let otherSteps = state.diagnosticTests.filter { step in
            if case .failed = step.status { return false }
            return true
        }
        check("steps that have not failed", otherSteps.map(\.id), expected: [])
        check("the run is shown as running", state.isRunningDiagnostics, expected: false)
    }
}
