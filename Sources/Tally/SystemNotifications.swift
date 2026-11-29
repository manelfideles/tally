import Foundation
import UserNotifications

extension AlertStatus {
    static func from(_ s: UNAuthorizationStatus) -> AlertStatus {
        switch s {
        case .authorized, .provisional: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        default: return .notDetermined
        }
    }
}

/// Shows alerts as a banner even while Tally is the active app.
private final class BannerPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

/// The adapter over the real notification center. It is the only code that names `UNUserNotificationCenter`.
/// The system calls back on an arbitrary queue; this class hops to the main thread before it calls the scheduler.
/// It also installs the banner delegate.
/// Never create it unbundled (`make run`): the center raises an exception without a bundle id.
final class SystemNotificationService: NotificationService {
    private var center: UNUserNotificationCenter { .current() }
    /// The center holds its delegate weakly, so this class keeps it alive for the whole run.
    private let presenter = BannerPresenter()

    init() { UNUserNotificationCenter.current().delegate = presenter }

    func authorizationStatus(_ completion: @escaping (AlertStatus) -> Void) {
        nonisolated(unsafe) let done = completion
        center.getNotificationSettings { settings in
            let new = AlertStatus.from(settings.authorizationStatus)
            DispatchQueue.main.async { done(new) }
        }
    }

    func requestAuthorization(_ completion: @escaping () -> Void) {
        nonisolated(unsafe) let done = completion
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async { done() }
        }
    }

    func pendingIdentifiers(_ completion: @escaping ([String]) -> Void) {
        nonisolated(unsafe) let done = completion
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier)
            DispatchQueue.main.async { done(ids) }
        }
    }

    func removePending(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ n: PlannedNotification) {
        center.add(Self.makeRequest(n)) { error in
            if let error { print("tally: could not schedule \(n.id): \(error.localizedDescription)") }
        }
    }

    /// Pure: builds the request without touching the center, so the self-test can check it unbundled.
    static func makeRequest(_ n: PlannedNotification) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: n.components, repeats: false)
        return UNNotificationRequest(identifier: n.id, content: content, trigger: trigger)
    }
}
