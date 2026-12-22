import SwiftUI
import WatchKit

@main
struct AidokuWatchApp: App {
    @WKApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = SettingsManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(SourceManager.shared)
                .environmentObject(DownloadManager.shared)
                .environmentObject(SyncManager.shared)
                .preferredColorScheme(settings.settings.appearance.colorScheme)
        }
    }
}
