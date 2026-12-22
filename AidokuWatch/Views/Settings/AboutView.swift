import SwiftUI

struct AboutView: View {
    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    var body: some View {
        List {
            Section {
                Text("Aidoku for Apple Watch").font(.headline)
                Text("Version \(version)").font(.caption2).foregroundColor(.secondary)
                Text(Platform.deviceDescription).font(.caption2).foregroundColor(.secondary)
            }

            Section(header: Text("Compatibility")) {
                Text("watchOS 8.0+ (Apple Watch Series 3). Newer features are enabled automatically on watchOS 9+.")
                    .font(.system(size: 10))
                Text("Aidoku WASM sources need the iPhone app. Local CBZ/EPUB, Komga, Kavita and Suwayomi run on the watch.")
                    .font(.system(size: 10))
                Text("Reading works offline for downloaded and synced manga.")
                    .font(.system(size: 10))
            }

            Section(header: Text("Credits")) {
                Text("Inspired by Aidoku (GPL-3.0). This is an independent watch port and is not affiliated with the Aidoku project.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("About")
    }
}
