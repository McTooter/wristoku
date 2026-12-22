import Foundation
import UserNotifications

/// watchOS local notifications: new chapters, download completion, reading reminder.
final class NotificationManager {
    static let shared = NotificationManager()

    private let center = UNUserNotificationCenter.current()
    private var requested = false

    private init() {}

    func requestAuthorizationIfNeeded() {
        guard !requested else { return }
        requested = true
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                Log.error("notification permission: \(error.localizedDescription)")
            } else {
                Log.info("notification permission granted: \(granted)")
            }
        }
    }

    private var enabled: Bool {
        SettingsManager.shared.settings.notificationsEnabled
    }

    func notifyDownloadFinished(mangaTitle: String, chapterTitle: String) {
        guard enabled, SettingsManager.shared.settings.downloadNotifications else { return }
        post(title: "Download complete", body: "\(mangaTitle) · \(chapterTitle)",
             identifier: "download-\(mangaTitle)-\(chapterTitle)-\(Int(Date().timeIntervalSince1970))")
    }

    func notifyNewChapters(mangaTitle: String, count: Int, mangaID: String) {
        guard enabled, SettingsManager.shared.settings.newChapterNotifications else { return }
        let body = count == 1 ? "1 new chapter available" : "\(count) new chapters available"
        post(title: mangaTitle, body: body,
             identifier: "update-\(mangaID)-\(Int(Date().timeIntervalSince1970))")
    }

    func scheduleReadingReminder(hour: Int) {
        center.removePendingNotificationRequests(withIdentifiers: ["reading.reminder"])
        guard SettingsManager.shared.settings.readingReminderEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Reading reminder"
        content.body = "A few pages of manga before bed?"
        content.sound = .default
        var components = DateComponents()
        components.hour = min(max(0, hour), 23)
        components.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: "reading.reminder", content: content, trigger: trigger)
        center.add(request) { error in
            if let error = error { Log.error("reading reminder: \(error.localizedDescription)") }
        }
    }

    func cancelReadingReminder() {
        center.removePendingNotificationRequests(withIdentifiers: ["reading.reminder"])
    }

    private func post(title: String, body: String, identifier: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request) { error in
            if let error = error { Log.error("notification: \(error.localizedDescription)") }
        }
    }
}
