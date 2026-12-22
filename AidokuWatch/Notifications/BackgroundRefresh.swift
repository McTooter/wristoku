import Foundation
import WatchKit

/// Opportunistic background library refresh. watchOS controls how often the app
/// actually wakes up; the app always reschedules the next attempt.
enum BackgroundRefresh {
    static func scheduleNext(intervalHours: Int) {
        guard intervalHours > 0 else { return }
        let date = Date().addingTimeInterval(TimeInterval(intervalHours) * 3600)
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: date, userInfo: nil) { error in
            if let error = error {
                Log.error("background refresh scheduling: \(error.localizedDescription)")
            }
        }
    }
}
