import SwiftUI

struct NotificationSettingsView: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        List {
            Toggle("Notifications", isOn: settings.binding(\.notificationsEnabled))
            Toggle("New chapters", isOn: settings.binding(\.newChapterNotifications))
            Toggle("Download finished", isOn: settings.binding(\.downloadNotifications))
            Toggle("Reading reminder", isOn: Binding(
                get: { settings.settings.readingReminderEnabled },
                set: { value in
                    settings.update { $0.readingReminderEnabled = value }
                    if value {
                        NotificationManager.shared.scheduleReadingReminder(hour: settings.settings.readingReminderHour)
                    } else {
                        NotificationManager.shared.cancelReadingReminder()
                    }
                }
            ))
            Stepper("Reminder \(settings.settings.readingReminderHour):00",
                    value: settings.binding(\.readingReminderHour), in: 0...23)
                .onChange(of: settings.settings.readingReminderHour) { hour in
                    if settings.settings.readingReminderEnabled {
                        NotificationManager.shared.scheduleReadingReminder(hour: hour)
                    }
                }
            Stepper("Check updates every \(settings.settings.updateCheckIntervalHours)h",
                    value: settings.binding(\.updateCheckIntervalHours), in: 1...24)
                .onChange(of: settings.settings.updateCheckIntervalHours) { hours in
                    BackgroundRefresh.scheduleNext(intervalHours: hours)
                }
            Text("watchOS decides when background refresh actually runs. Notifications are delivered by the watch.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .navigationTitle("Notifications")
    }
}
