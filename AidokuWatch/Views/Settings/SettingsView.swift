import SwiftUI

struct SettingsView: View {
    var body: some View {
        List {
            NavigationLink(destination: ReaderSettingsView()) {
                Label("Reading", systemImage: "book")
            }
            NavigationLink(destination: DownloadSettingsView()) {
                Label("Downloads", systemImage: "arrow.down.circle")
            }
            NavigationLink(destination: StorageSettingsView()) {
                Label("Storage", systemImage: "internaldrive")
            }
            NavigationLink(destination: SourcesSettingsView()) {
                Label("Sources", systemImage: "server.rack")
            }
            NavigationLink(destination: TrackersSettingsView()) {
                Label("Trackers", systemImage: "chart.bar")
            }
            NavigationLink(destination: SyncSettingsView()) {
                Label("Sync & Backup", systemImage: "arrow.left.arrow.right")
            }
            NavigationLink(destination: NotificationSettingsView()) {
                Label("Notifications", systemImage: "bell")
            }
            NavigationLink(destination: AboutView()) {
                Label("About", systemImage: "info.circle")
            }
        }
    }
}
