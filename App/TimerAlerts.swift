import OpenWorkoutKit
import UserNotifications

/// Timer alerts go through notifications, so they arrive on time while the phone is locked.
final class TimerAlerts: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var latest: Task<Void, Never>?

    override init() {
        super.init()
        center.delegate = self
    }

    @MainActor
    func schedule(_ alerts: [SessionAlert]) {
        let previous = latest
        previous?.cancel()
        latest = Task {
            // One at a time, so an older set of alerts can never land after a newer one.
            await previous?.value
            center.removeAllPendingNotificationRequests()
            guard !alerts.isEmpty, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for (index, alert) in alerts.enumerated() {
                let wait = alert.date.timeIntervalSinceNow
                guard !Task.isCancelled, wait > 0 else { continue }
                let content = UNMutableNotificationContent()
                content.title = alert.title
                content.body = alert.body
                content.sound = Preferences.timerSounds ? .default : nil
                content.interruptionLevel = .active
                try? await center.add(UNNotificationRequest(identifier: "timer-\(index)", content: content,
                                                           trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
        }
    }

    @MainActor
    func cancel() { schedule([]) }

    /// With the app open the screen already shows the timer, so only the sound is needed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        .sound
    }
}
