import Foundation
import UserNotifications
import AppKit

public final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public static let shared = NotificationManager()
    @Published public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private var lastNotified: [String: Date] = [:]
    private let queue = DispatchQueue(label: "stt.notification.queue")

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        updateAuthorizationStatus()
    }

    public func updateAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.authorizationStatus = settings.authorizationStatus
            }
        }
    }

    public func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            self.updateAuthorizationStatus()
            if let error = error {
                print("[NotificationManager] Permission error: \(error)")
            } else {
                print("[NotificationManager] Permission granted: \(granted)")
            }
            DispatchQueue.main.async {
                completion?(granted)
            }
        }
    }

    public func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
    }

    public func sendTestNotification(completion: ((Bool, String) -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            self.updateAuthorizationStatus()
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    self.updateAuthorizationStatus()
                    if granted {
                        self.dispatchNotification(title: "ServerCTL Notification Test", body: "Notifications are active and working properly!")
                        DispatchQueue.main.async {
                            completion?(true, "Test notification sent successfully!")
                        }
                    } else {
                        DispatchQueue.main.async {
                            completion?(false, "Notification permission was denied. Please allow notifications in macOS System Settings.")
                        }
                    }
                }
            } else if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
                self.dispatchNotification(title: "ServerCTL Notification Test", body: "Notifications are active and working properly!")
                DispatchQueue.main.async {
                    completion?(true, "Test notification sent successfully!")
                }
            } else {
                DispatchQueue.main.async {
                    completion?(false, "Notifications are disabled. Please enable them in macOS System Settings -> Notifications -> ServerCTL.")
                }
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
        center.getNotificationSettings { settings in
            self.updateAuthorizationStatus()
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    self.updateAuthorizationStatus()
                    if granted {
                        self.dispatchNotification(title: title, body: body)
                    }
                }
            } else if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
                self.dispatchNotification(title: title, body: body)
            } else {
                print("[NotificationManager] Notification blocked by system authorization settings: \(settings.authorizationStatus.rawValue)")
            }
        }
    }

    private func dispatchNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[NotificationManager] Delivery failed: \(error)")
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(macOS 11.0, *) {
            completionHandler([.banner, .sound, .badge, .list])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}


