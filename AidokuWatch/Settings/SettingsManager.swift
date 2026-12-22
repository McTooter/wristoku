import Foundation
import Combine

/// Central settings store. Main-thread oriented: UI reads and writes it,
/// background workers receive the values they need when a job is started.
final class SettingsManager: ObservableObject {
    static let shared = SettingsManager()

    @Published private(set) var settings: AppSettings

    private let storageKey = "app.aidoku.watch.settings.v1"
    private let modifiedKey = "app.aidoku.watch.settings.modified"
    private(set) var lastModified: Date

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        lastModified = UserDefaults.standard.object(forKey: modifiedKey) as? Date ?? .distantPast
    }

    func update(_ mutate: (inout AppSettings) -> Void) {
        var copy = settings
        mutate(&copy)
        guard copy != settings else { return }
        settings = copy
        lastModified = Date()
        UserDefaults.standard.set(lastModified, forKey: modifiedKey)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// Used by sync when applying newer settings from another device.
    func replace(with newSettings: AppSettings, updatedAt: Date) {
        guard updatedAt > lastModified else { return }
        settings = newSettings
        lastModified = updatedAt
        UserDefaults.standard.set(lastModified, forKey: modifiedKey)
        save()
    }

    var effectiveReadingDirection: ReadingDirection {
        settings.readingDirection
    }
}
