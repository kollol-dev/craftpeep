import AppKit
import Foundation
import Intelligence
import UserNotifications

/// The daily trending alert's settings. Which sources count is stored with each source, not here.
nonisolated enum AlertPreferences {
    static let enabledKey = "alerts.enabled"
    static let hourKey = "alerts.hour"
    static let minuteKey = "alerts.minute"
    static let strictnessKey = "alerts.strictness"
    static let lastRunKey = "alerts.lastRun"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var schedule: DailyAlertSchedule {
        let defaults = UserDefaults.standard
        return DailyAlertSchedule(
            hour: defaults.object(forKey: hourKey) as? Int ?? 10,
            minute: defaults.object(forKey: minuteKey) as? Int ?? 0
        )
    }

    static var strictness: AlertStrictness {
        AlertStrictness(rawValue: UserDefaults.standard.string(forKey: strictnessKey) ?? "") ?? .strong
    }

    static let topicsKey = "alerts.topicsSent"

    // The daily update: the top stories at a set time, however big they are.
    static let digestEnabledKey = "digest.enabled"
    static let digestHourKey = "digest.hour"
    static let digestMinuteKey = "digest.minute"
    static let digestLastRunKey = "digest.lastRun"

    static var isDigestEnabled: Bool { UserDefaults.standard.bool(forKey: digestEnabledKey) }

    static var digestSchedule: DailyAlertSchedule {
        let defaults = UserDefaults.standard
        return DailyAlertSchedule(
            hour: defaults.object(forKey: digestHourKey) as? Int ?? 8,
            minute: defaults.object(forKey: digestMinuteKey) as? Int ?? 0
        )
    }

    static var digestLastRun: Date? {
        get { UserDefaults.standard.object(forKey: digestLastRunKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: digestLastRunKey) }
    }

    /// A developing topic is mentioned once, then not again for three days.
    static func topicWasSent(_ label: String, now: Date) -> Bool {
        let sent = UserDefaults.standard.dictionary(forKey: topicsKey) as? [String: Date] ?? [:]
        guard let at = sent[label.lowercased()] else { return false }
        return now.timeIntervalSince(at) < 3 * 86_400
    }

    static func recordTopic(_ label: String, at date: Date) {
        var sent = UserDefaults.standard.dictionary(forKey: topicsKey) as? [String: Date] ?? [:]
        sent = sent.filter { date.timeIntervalSince($0.value) < 7 * 86_400 }
        sent[label.lowercased()] = date
        UserDefaults.standard.set(sent, forKey: topicsKey)
    }

    /// When the alert last ran, whether or not it found anything.
    static var lastRun: Date? {
        get { UserDefaults.standard.object(forKey: lastRunKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastRunKey) }
    }
}

/// Posts alert notifications and routes a click back to the story.
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let clusterKey = "clusterID"
    nonisolated static let urlKey = "url"

    /// Called on the main actor with the story a notification was for.
    var onOpen: (@MainActor (Int64, String?) -> Void)?

    override init() {
        super.init()
        // Set before the app finishes launching, so a click that launches the app is still delivered.
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asks once; afterwards macOS remembers the answer and only System Settings can change it.
    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    func post(title: String, body: String, clusterID: Int64?, url: String?) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var info: [String: Any] = [:]
        if let clusterID { info[Self.clusterKey] = clusterID }
        if let url { info[Self.urlKey] = url }
        content.userInfo = info
        let request = UNNotificationRequest(identifier: "trending-\(UUID().uuidString)", content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(request)
    }

    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // Show the banner even when CraftPeep is the frontmost app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let clusterID = (info[Self.clusterKey] as? NSNumber)?.int64Value else { return }
        let url = info[Self.urlKey] as? String
        await MainActor.run { self.onOpen?(clusterID, url) }
    }
}
