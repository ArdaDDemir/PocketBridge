import Foundation

/// Runs an action once on the main thread after a delay, unless it is cancelled first. Starting it again
/// replaces the action that is still waiting. Main thread only.
final class OneShotTimer {
    private var workItem: DispatchWorkItem?

    func start(after delay: TimeInterval, _ action: @escaping () -> Void) {
        cancel()
        let item = DispatchWorkItem(block: action)
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        workItem?.cancel()
        workItem = nil
    }
}
