import SwiftUI

struct TrackersSettingsView: View {
    @ObservedObject private var trackerManager = TrackerManager.shared
    @State private var activeTracker: TrackerID?

    var body: some View {
        List {
            ForEach(TrackerID.allCases) { tracker in
                Button {
                    activeTracker = tracker
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tracker.iconSystemName).font(.footnote)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tracker.name).font(.footnote)
                            Text(trackerManager.isLoggedIn(tracker) ? "Logged in" : "Not logged in")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 9)).foregroundColor(.secondary)
                    }
                }
            }

            Section {
                Text("Trackers need internet access. Tokens are stored in the watch Keychain and are never written to backups.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Trackers")
        .sheet(item: $activeTracker) { tracker in
            TrackerLoginView(tracker: tracker)
        }
    }
}

struct SyncSettingsView: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var sync = SyncManager.shared
    @State private var message: String?
    @State private var importURL = ""

    var body: some View {
        List {
            Section(header: Text("WatchConnectivity")) {
                Toggle("Sync enabled", isOn: settings.binding(\.syncEnabled))
                HStack {
                    Text("Status").font(.footnote)
                    Spacer()
                    Text(sync.statusText)
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                if let last = sync.lastReceived {
                    Text("Received \(Format.relativeDate(last))").font(.caption2).foregroundColor(.secondary)
                }
                if sync.pendingCount > 0 {
                    Text("\(sync.pendingCount) progress updates waiting").font(.caption2)
                }
                Button("Send Full Snapshot") {
                    sync.sendFullSnapshot()
                }
                Text("The iPhone side must implement the Aidoku watch sync protocol (docs/SYNC_PROTOCOL.md). The original Aidoku app has no watch companion, so full two-way sync needs the companion described there.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            Section(header: Text("Backup")) {
                Button("Export Backup Now") {
                    if let url = AidokuBackup.exportJSON() {
                        message = "Saved \(url.lastPathComponent)"
                    } else {
                        message = "Export failed."
                    }
                }
                TextField("Backup URL", text: $importURL).font(.caption2)
                Button("Import from URL") {
                    FileImportManager.importFromURL(importURL) { result in
                        switch result {
                        case .success(let text): message = text
                        case .failure(let error): message = error.localizedDescription
                        }
                    }
                }
                .disabled(importURL.trimmingCharacters(in: .whitespaces).isEmpty)
                Text("Aidoku .aib backups from the iPhone app can be imported: library, chapters, categories, history, progress and tracker links are merged; newer watch progress is never overwritten.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            if let message = message {
                Text(message).font(.caption2)
            }
        }
        .navigationTitle("Sync")
    }
}
