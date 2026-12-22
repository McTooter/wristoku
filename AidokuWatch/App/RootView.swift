import SwiftUI

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabRootView()
            .onAppear {
                AppEnvironment.shared.bootstrap()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background {
                    ImageCacheManager.shared.purgeMemory()
                }
            }
    }
}

/// The six main sections of the watch app.
struct TabRootView: View {
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationView { HomeView() }.tag(0)
            NavigationView { LibraryView() }.tag(1)
            NavigationView { BrowseView() }.tag(2)
            NavigationView { DownloadsView() }.tag(3)
            NavigationView { HistoryView() }.tag(4)
            NavigationView { SettingsView() }.tag(5)
        }
    }
}
