import Foundation
import WatchKit

final class AppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        AppEnvironment.shared.bootstrap()
    }

    func applicationDidEnterBackground() {
        DispatchQueue.main.async {
            SyncManager.shared.flushNow()
        }
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let refresh = task as? WKApplicationRefreshBackgroundTask {
                AppEnvironment.shared.handleBackgroundRefresh {
                    refresh.setTaskCompletedWithSnapshot(false)
                    let hours = SettingsManager.shared.settings.updateCheckIntervalHours
                    BackgroundRefresh.scheduleNext(intervalHours: hours)
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
