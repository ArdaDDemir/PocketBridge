import Foundation

/// One line of the Test Center: a test and its latest result.
struct DiagnosticTestItem: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    var status: TestStepStatus = .idle
    var durationMs: Int?
}

/// Result of a test. The texts are shown to the user as they are.
enum TestStepStatus: Equatable {
    case idle
    case running
    case passed(String)
    case warning(String)
    case failed(String)

    var label: String {
        switch self {
        case .idle: return L("Waiting")
        case .running: return L("Testing…")
        case .passed(let detail), .warning(let detail), .failed(let detail): return detail
        }
    }
}
