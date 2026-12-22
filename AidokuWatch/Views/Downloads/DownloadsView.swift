import SwiftUI

struct DownloadsView: View {
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var totalSize: Int64 = 0

    private var active: [DownloadRecord] {
        downloads.records.filter { $0.state != .completed }
    }

    private var completed: [DownloadRecord] {
        downloads.records.filter { $0.state == .completed }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "internaldrive").font(.footnote)
                    Text(Format.bytes(totalSize)).font(.footnote)
                    Spacer()
                    Text("\(completed.count) saved").font(.caption2).foregroundColor(.secondary)
                }
                HStack(spacing: 8) {
                    Button("Resume all") { downloads.resumeAll() }
                    Button("Pause all") { downloads.pauseAll() }
                }
                .font(.caption2)
            }

            if !active.isEmpty {
                Section(header: Text("Queue")) {
                    ForEach(active) { record in
                        activeRow(record)
                    }
                }
            }

            Section(header: Text("Downloaded")) {
                if completed.isEmpty {
                    Text("No downloaded chapters").font(.caption2).foregroundColor(.secondary)
                }
                ForEach(completed) { record in
                    downloadedRow(record)
                }
            }
        }
        .onAppear {
            downloads.refresh()
            totalSize = downloads.totalDownloadedBytes
        }
        .onReceive(downloads.$records) { _ in
            totalSize = downloads.totalDownloadedBytes
        }
    }

    @ViewBuilder private func activeRow(_ record: DownloadRecord) -> some View {
        let manga = MangaRepository.shared.manga(id: record.mangaID)
        let chapter = ChapterManager.shared.chapter(id: record.chapterID)
        VStack(alignment: .leading, spacing: 3) {
            Text(manga?.title ?? "Manga").font(.footnote).lineLimit(1)
            Text(chapter?.displayTitle ?? "Chapter").font(.system(size: 10)).foregroundColor(.secondary)
            ThinProgressBar(value: record.progress)
            HStack {
                Text(stateLabel(record)).font(.system(size: 9)).foregroundColor(.secondary)
                Spacer()
                if record.state == .downloading || record.state == .queued {
                    Button { downloads.pause(chapterID: record.chapterID) } label: {
                        Image(systemName: "pause.fill").font(.system(size: 10))
                    }.buttonStyle(.plain)
                } else if record.state == .paused || record.state == .failed {
                    Button { downloads.resume(chapterID: record.chapterID) } label: {
                        Image(systemName: "play.fill").font(.system(size: 10))
                    }.buttonStyle(.plain)
                }
                Button { downloads.cancel(chapterID: record.chapterID) } label: {
                    Image(systemName: "xmark").font(.system(size: 10))
                }.buttonStyle(.plain)
            }
            if let error = record.error {
                Text(error).font(.system(size: 9)).foregroundColor(.red).lineLimit(2)
            }
        }
    }

    @ViewBuilder private func downloadedRow(_ record: DownloadRecord) -> some View {
        let manga = MangaRepository.shared.manga(id: record.mangaID)
        let chapter = ChapterManager.shared.chapter(id: record.chapterID)
        if let manga = manga, let chapter = chapter {
            NavigationLink(destination: ReaderView(manga: manga, chapter: chapter)) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote).lineLimit(1)
                        Text(chapter.displayTitle).font(.system(size: 10)).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(Format.bytes(record.bytes)).font(.system(size: 9)).foregroundColor(.secondary)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button { downloads.delete(chapterID: record.chapterID) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } else {
            HStack {
                Text("Missing chapter data").font(.caption2)
                Spacer()
                Button { downloads.delete(chapterID: record.chapterID) } label: {
                    Image(systemName: "trash").font(.caption2)
                }.buttonStyle(.plain)
            }
        }
    }

    private func stateLabel(_ record: DownloadRecord) -> String {
        switch record.state {
        case .queued: return "Queued"
        case .downloading: return "Downloading \(record.pagesDone)/\(max(record.totalPages, 1))"
        case .paused: return "Paused"
        case .failed: return "Failed"
        case .completed: return "Done"
        }
    }
}
