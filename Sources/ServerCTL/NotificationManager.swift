import Foundation
import UserNotifications

public final class NotificationManager {
    public static let shared = NotificationManager()
    private var lastNotified: [String: Date] = [:]
    private let queue = DispatchQueue(label: "stt.notification.queue")

    private init() {}

    public func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                print("[NotificationManager] Permission error: \(error)")
            }
        }
    }

    public func sendNotification(
        title: String,
        body: String,
        identifierKey: String? = nil,
        cooldownSeconds: TimeInterval = 120
    ) {
        if let key = identifierKey {
            var shouldSkip = false
            queue.sync {
                if let lastTime = lastNotified[key], Date().timeIntervalSince(lastTime) < cooldownSeconds {
                    shouldSkip = true
                } else {
                    lastNotified[key] = Date()
                }
            }
            if shouldSkip { return }
        }

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            center.add(request) { error in
                if let error = error {
                    print("[NotificationManager] Delivery failed: \(error)")
                }
            }
        }
    }
}
