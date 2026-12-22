import SwiftUI

struct DownloadSettingsView: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        List {
            Picker("Quality", selection: settings.binding(\.downloadQuality)) {
                ForEach(DownloadQuality.allCases, id: \.self) { quality in
                    Text(quality.label).tag(quality)
                }
            }
            WatchStepper(title: "Concurrent: \(settings.settings.maxConcurrentDownloads)",
                         value: settings.binding(\.maxConcurrentDownloads), range: 1...2)
            Toggle("Auto cleanup", isOn: settings.binding(\.autoCleanupDownloads))
            Toggle("Delete after reading", isOn: settings.binding(\.deleteDownloadAfterReading))
            Text("Series 3 is limited to one download at a time to keep memory low. Downloads pause automatically when storage runs out.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .navigationTitle("Downloads")
    }
}

struct StorageSettingsView: View {
    @EnvironmentObject private var settings: SettingsManager

    @State private var databaseSize: Int64 = 0
    @State private var pageCacheSize: Int64 = 0
    @State private var coversSize: Int64 = 0
    @State private var downloadsSize: Int64 = 0
    @State private var freeSpace: Int64 = 0
    @State private var backups: [URL] = []
    @State private var message: String?
    @State private var confirmDeleteAll = false
    @State private var importURL = ""

    var body: some View {
        List {
            Section(header: Text("Used")) {
                sizeRow("Database", databaseSize)
                sizeRow("Page cache", pageCacheSize)
                sizeRow("Covers", coversSize)
                sizeRow("Downloads", downloadsSize)
                sizeRow("Free space", freeSpace)
            }

            Section(header: Text("Manage")) {
                Button("Clear Page Cache") {
                    ImageCacheManager.shared.clearDiskCache()
                    message = "Page cache cleared."
                    refresh()
                }
                Button("Trim Cache to Limit") {
                    ImageCacheManager.shared.trimDiskCache()
                    refresh()
                }
                Button("Delete All Downloads") { confirmDeleteAll = true }
                WatchStepper(title: "Reserve \(settings.settings.storageReserveMB) MB",
                             value: settings.binding(\.storageReserveMB), range: 100...2000, step: 100)
            }

            Section(header: Text("Backups")) {
                Button("Export Backup Now") {
                    if let url = AidokuBackup.exportJSON() {
                        message = "Saved \(url.lastPathComponent)"
                    } else {
                        message = "Export failed."
                    }
                    refresh()
                }
                ForEach(backups, id: \.self) { url in
                    HStack {
                        Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(1)
                        Spacer()
                        Text(Format.bytes(fileSize(url))).font(.system(size: 9)).foregroundColor(.secondary)
                    }
                    .contextMenu {
                        Button {
                            try? FileManager.default.removeItem(at: url)
                            refresh()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                TextField("Backup URL", text: $importURL).font(.caption2)
                Button("Import from URL") {
                    FileImportManager.importFromURL(importURL) { result in
                        switch result {
                        case .success(let text): message = text
                        case .failure(let error): message = error.localizedDescription
                        }
                        refresh()
                    }
                }
                .disabled(importURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let message = message {
                Text(message).font(.caption2)
            }
        }
        .navigationTitle("Storage")
        .onAppear(perform: refresh)
        .alert("Delete all downloads?", isPresented: $confirmDeleteAll) {
            Button("Delete", role: .destructive) {
                DownloadManager.shared.deleteAll()
                refresh()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func sizeRow(_ title: String, _ value: Int64) -> some View {
        HStack {
            Text(title).font(.footnote)
            Spacer()
            Text(Format.bytes(value)).font(.caption2).foregroundColor(.secondary)
        }
    }

    private func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private func refresh() {
        databaseSize = WatchDatabase.shared.databaseSize
        pageCacheSize = ImageCacheManager.shared.diskCacheSize
        coversSize = FileStore.directorySize(FileStore.coversDirectory)
        downloadsSize = DownloadStore.shared.totalSize()
        freeSpace = FileStore.availableDiskSpace()
        backups = ((try? FileManager.default.contentsOfDirectory(
            at: FileStore.backupsDirectory,
            includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
