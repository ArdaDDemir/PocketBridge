import Foundation
import UserNotifications

/// Takes the place of the Notification Center of macOS, so that the tests show nothing to the user of this computer.
/// The real one could not be used anyway: it ends every program that is not an app with a bundle.
///
/// It has only the methods that the app calls during these tests. If a new test ends with "unrecognized selector", the
/// method that the message names has to be added here.
final class FakeNotificationCenter: NSObject {
    static let shared = FakeNotificationCenter()

    /// What the user would see at the moment.
    var notifications: [UNNotificationRequest] { delivered.map(\.request) }
    private var delivered: [UNNotification] = []
    /// Every alert since the test began, also those that are gone or replaced.
    private(set) var alerts: [UNNotificationRequest] = []

    /// From now on, `UNUserNotificationCenter.current()` returns the stand-in, also inside the app.
    static func install() {
        guard let original = class_getClassMethod(UNUserNotificationCenter.self,
                                                  #selector(UNUserNotificationCenter.current)),
              let replacement = class_getClassMethod(FakeNotificationCenter.self,
                                                     #selector(FakeNotificationCenter.current)) else {
            fatalError("the Notification Center cannot be replaced")
        }
        method_exchangeImplementations(original, replacement)
    }

    /// Every test starts without the notifications of the one before.
    func removeAll() {
        delivered = []
        alerts = []
    }

    // MARK: What the app calls, under the names in Objective-C

    @objc static func current() -> FakeNotificationCenter { shared }

    /// A notification takes the place of an earlier one with the same identifier.
    @objc(addNotificationRequest:withCompletionHandler:)
    func add(_ request: UNNotificationRequest, completion: ((Error?) -> Void)?) {
        remove(identifiers: [request.identifier])
        delivered.append(Self.notification(for: request))
        alerts.append(request)
        completion?(nil)
    }

    @objc(removeDeliveredNotificationsWithIdentifiers:)
    func remove(identifiers: [String]) {
        delivered.removeAll { identifiers.contains($0.request.identifier) }
    }

    @objc func removeAllDeliveredNotifications() {
        delivered = []
    }

    @objc(getDeliveredNotificationsWithCompletionHandler:)
    func getDelivered(completion: @escaping ([UNNotification]) -> Void) {
        completion(delivered)
    }

    /// macOS makes these objects itself; there is no public way to do it.
    private static func notification(for request: UNNotificationRequest) -> UNNotification {
        let factory = Selector(("notificationWithRequest:date:"))
        let object = (UNNotification.self as AnyObject).perform(factory, with: request, with: Date())
        return object?.takeUnretainedValue() as! UNNotification
    }
}
